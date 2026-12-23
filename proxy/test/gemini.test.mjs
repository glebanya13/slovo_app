import assert from 'node:assert/strict';
import { test } from 'node:test';
import worker from '../src/index.js';

const PROJECT = 'test-project';
const b64 = (v) => Buffer.from(v).toString('base64url');

/** Запрос с настоящей подписью; наружу уходит только подменённый fetch. */
async function callGemini(body) {
  const { publicKey, privateKey } = await crypto.subtle.generateKey(
    { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
    true,
    ['sign', 'verify'],
  );
  const kid = crypto.randomUUID();
  const jwk = { ...(await crypto.subtle.exportKey('jwk', publicKey)), kid };
  const now = Math.floor(Date.now() / 1000);
  const head = `${b64(JSON.stringify({ alg: 'RS256', typ: 'JWT', kid }))}.${b64(
    JSON.stringify({
      iss: `https://securetoken.google.com/${PROJECT}`,
      aud: PROJECT,
      sub: crypto.randomUUID(),
      iat: now,
      exp: now + 600,
    }),
  )}`;
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', privateKey, new TextEncoder().encode(head));

  let sent;
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    if (String(url).includes('jwk')) return Response.json({ keys: [jwk] });
    sent = { url: String(url), body: JSON.parse(init.body) };
    return new Response('data: {}\n\n');
  };
  try {
    const res = await worker.fetch(
      new Request('https://proxy.test/geminiStream', {
        method: 'POST',
        headers: { Authorization: `Bearer ${head}.${b64(Buffer.from(sig))}` },
        body: JSON.stringify(body),
      }),
      { GEMINI_API_KEY: 'k', FIREBASE_PROJECT_ID: PROJECT },
    );
    return { status: res.status, text: await res.text(), sent };
  } finally {
    globalThis.fetch = realFetch;
  }
}

const contents = [{ role: 'user', parts: [{ text: 'Привет' }] }];

for (const model of ['gemini-3.5-flash-lite', 'gemini-2.5-flash', undefined]) {
  test(`модель от клиента: ${model}`, async () => {
    const { status, text, sent } = await callGemini({
      model,
      contents,
      generationConfig: { temperature: 0.6, maxOutputTokens: 2400 },
    });
    assert.equal(status, 200, text);
    assert.match(sent.url, /models\/gemini-3\.5-flash-lite:streamGenerateContent\?alt=sse$/);
    assert.deepEqual(sent.body.generationConfig, {
      maxOutputTokens: 2400,
      thinkingConfig: { thinkingLevel: 'minimal' },
    });
  });
}
