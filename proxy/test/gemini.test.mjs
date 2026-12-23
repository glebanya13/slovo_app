import assert from 'node:assert/strict';
import { test } from 'node:test';
import worker, { RateLimiterDO } from '../src/index.js';

const PROJECT = 'test-project';
const b64 = (v) => Buffer.from(v).toString('base64url');

/** Durable Objects в памяти: на каждый ключ свой счётчик. */
function fakeDurableObjects() {
  const objects = new Map();
  return {
    idFromName: (name) => name,
    get(name) {
      if (!objects.has(name)) {
        const data = new Map();
        const storage = { get: async (k) => structuredClone(data.get(k)), put: async (k, v) => void data.set(k, v) };
        objects.set(name, new RateLimiterDO({ storage }));
      }
      return { fetch: (url, init) => objects.get(name).fetch(new Request(url, init)) };
    },
  };
}

/** Запрос с настоящей подписью; наружу уходит только подменённый fetch. */
async function call(path, body, { env = {}, sub = crypto.randomUUID(), upstream } = {}) {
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
      sub,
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
    return upstream ? upstream() : new Response('data: {}\n\n');
  };
  try {
    const res = await worker.fetch(
      new Request(`https://proxy.test/${path}`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${head}.${b64(Buffer.from(sig))}`,
          // Каждый запрос — с нового адреса, чтобы не упереться в лимит по IP.
          'CF-Connecting-IP': crypto.randomUUID(),
        },
        body: JSON.stringify(body),
      }),
      { GEMINI_API_KEY: 'k', ELEVENLABS_API_KEY: 'k', FIREBASE_PROJECT_ID: PROJECT, RL_DO: fakeDurableObjects(), ...env },
    );
    return { status: res.status, text: await res.text(), sent };
  } finally {
    globalThis.fetch = realFetch;
  }
}

const contents = [{ role: 'user', parts: [{ text: 'Привет' }] }];

for (const model of ['gemini-3.5-flash-lite', 'gemini-2.5-flash', undefined]) {
  test(`модель от клиента: ${model}`, async () => {
    const { status, text, sent } = await call('geminiStream', {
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

test('длинная беседа обрезается, а не отклоняется', async () => {
  const long = 'я'.repeat(6000);
  const chat = Array.from({ length: 23 }, (_, i) => ({
    role: i % 2 ? 'model' : 'user',
    parts: [{ text: `${i} ${long.slice(0, 5000)}` }],
  }));
  const { status, text, sent } = await call('geminiStream', { contents: chat });
  assert.equal(status, 200, text);
  const kept = sent.body.contents;
  assert.ok(kept.length > 1 && kept.length < chat.length);
  assert.equal(kept[0].role, 'user');
  assert.deepEqual(kept.at(-1), chat.at(-1));
});

test('дневной лимит Gemini общий для всех пользователей', async () => {
  const env = { RL_DO: fakeDurableObjects(), DAILY_GEMINI_USD: '0.02' };
  const statuses = [];
  for (let i = 0; i < 5; i++) statuses.push((await call('geminiStream', { contents }, { env })).status);
  assert.equal(statuses[0], 200);
  assert.equal(statuses.at(-1), 503);
  const blocked = await call('geminiStream', { contents }, { env });
  assert.equal(blocked.sent, undefined, 'запрос в Gemini не должен уходить');
});

test('неудавшийся запрос не тратит лимит', async () => {
  const env = { RL_DO: fakeDurableObjects(), DAILY_GEMINI_USD: '0.01' };
  const upstream = () => new Response('{}', { status: 500 });
  const fail = () => {
    throw new Error('network');
  };
  for (let i = 0; i < 3; i++) {
    assert.equal((await call('geminiStream', { contents }, { env, upstream })).status, 500);
    assert.equal((await call('geminiStream', { contents }, { env, upstream: fail })).status, 500);
  }
  assert.equal((await call('geminiStream', { contents }, { env })).status, 200);
});

test('без счётчика и при нулевом лимите запросы не уходят', async () => {
  for (const env of [{ RL_DO: undefined }, { DAILY_GEMINI_USD: '0' }]) {
    const { status, sent } = await call('geminiStream', { contents }, { env });
    assert.equal(status, 503);
    assert.equal(sent, undefined);
  }
});

test('озвучка: общий лимит и лимит пользователя в символах', async () => {
  const say = { text: 'а'.repeat(2000) };
  const env = { RL_DO: fakeDurableObjects(), DAILY_TTS_CHARS: '5000' };
  const statuses = [];
  for (let i = 0; i < 3; i++) statuses.push((await call('tts', say, { env })).status);
  assert.deepEqual(statuses, [200, 200, 503]);

  // Один пользователь почти исчерпал свои 100 000 символов.
  const own = { RL_DO: fakeDurableObjects() };
  const sub = 'listener';
  await own.RL_DO.get(`t:c:${sub}`).fetch('https://rl/check', {
    method: 'POST',
    body: JSON.stringify({ rules: [{ windowMs: 86_400_000, limit: 100_000, cost: 99_000 }] }),
  });
  assert.equal((await call('tts', say, { env: own, sub })).status, 429);
  assert.equal((await call('tts', say, { env: own })).status, 200);
});
