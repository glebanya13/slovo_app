/**
 * Бесплатный прокси Gemini + ElevenLabs (Cloudflare Workers).
 * Firebase Auth JWT проверяется через публичные JWKS — Blaze не нужен.
 */

const JWKS_URL = 'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const MAX_BODY_BYTES = 256 * 1024;
// Сколько текста беседы уходит в модель; более старые сообщения отбрасываются.
const MAX_CONTEXT_BYTES = 56 * 1024;
const MAX_CONTENTS_ITEMS = 40;
const MAX_PART_CHARS = 8000;
const RATE_LIMIT_WINDOW_MS = 60_000;
const GEMINI_RATE_LIMIT = 20;
const TTS_RATE_LIMIT = 30;

let jwksCache = { keys: null, expiresAt: 0 };
const rateBuckets = new Map();

async function allowRateLimit(env, binding, key, rules) {
  if (env.RL_DO) {
    try {
      const id = env.RL_DO.idFromName(key);
      const stub = env.RL_DO.get(id);
      const res = await stub.fetch('https://rl/check', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ rules }),
      });
      if (res.ok) return await res.json();
    } catch (_) {
      // Фолбэк на edge binding / in-memory при временной ошибке DO.
    }
  }
  if (binding && typeof binding.limit === 'function') {
    const res = await binding.limit({ key });
    if (!res || !res.success) return { ok: false, retryAfter: 60 };
  }
  const ok = checkRateLimit(key, rules[1]?.limit || 20);
  return { ok, retryAfter: ok ? 0 : 60 };
}

function rateLimitedResponse(retryAfter = 60) {
  const sec = Math.max(1, Math.min(Number(retryAfter) || 60, 86400));
  return new Response(
    JSON.stringify({ error: { message: 'Too many requests', retryAfter: sec } }),
    {
      status: 429,
      headers: {
        'Content-Type': 'application/json',
        'Retry-After': String(sec),
        ...corsHeaders(),
      },
    },
  );
}

function checkRateLimit(bucketKey, limit) {
  const now = Date.now();
  const prev = rateBuckets.get(bucketKey);
  if (!prev || now >= prev.resetAt) {
    rateBuckets.set(bucketKey, { count: 1, resetAt: now + RATE_LIMIT_WINDOW_MS });
    if (rateBuckets.size > 5000) {
      for (const [k, v] of rateBuckets) {
        if (now >= v.resetAt) rateBuckets.delete(k);
      }
    }
    return true;
  }
  if (prev.count >= limit) return false;
  prev.count += 1;
  return true;
}

function buildSystemPrompt(tradition, language) {
  const t = typeof tradition === 'string' ? tradition : 'undecided';
  const isEn = language === 'en';
  const traditionText =
    t === 'orthodox'
      ? 'Пользователь — православный христианин. Отвечай с позиции православной традиции (Русская Православная Церковь), ' +
        'опирайся на Священное Писание (Синодальный перевод, нумерация псалмов по Септуагинте), Православный Катехизис (свт. Филарета), святых отцов и церковное Предание.'
      : t === 'catholic'
        ? 'Пользователь — католик. Отвечай с позиции Католической Церкви, опирайся на Писание, Катехизис Католической Церкви (ККЦ) и учение Церкви.'
        : t === 'protestant'
          ? 'Пользователь — протестант (евангельский христианин). Отвечай с опорой прежде всего на Священное Писание (Синодальный перевод, 66 канонических книг) ' +
            'и общую христианскую веру. Уважай протестантскую практику (не предлагай молитвы святым или заупокойные молитвы как норму, если пользователь не спрашивает о различиях конфессий).'
          : 'Пользователь изучает христианство и ещё не выбрал традицию. Давай общехристианский ответ; ' +
            'где православие, католицизм и протестантизм расходятся — кратко и нейтрально покажи позиции.';
  const langRule = isEn
    ? '- Отвечай на английском языке (English), тепло и просто. Без markdown-разметки, заголовков и таблиц.\n'
    : '- Отвечай на языке пользователя (по умолчанию — русский), тепло и просто. Без markdown-разметки, заголовков и таблиц.\n';
  return (
    `Ты — AI-помощник в христианском приложении «Слово». ${traditionText}\n\n` +
    'Правила:\n' +
    '- Ты AI-помощник, а не священник. Не совершаешь Таинств, не «отпускаешь» грехи, не даёшь благословений и пастырских решений. Если человеку нужно Таинство Исповеди или пастырское решение — мягко советуй обратиться к священнику или пастору.\n' +
    '- Не выдумывай цитаты, ссылки на Писание, святых или церковные документы. Если не уверен — прямо скажи: «Я не могу надёжно подтвердить это». Ссылки на Писание давай строго в формате «Мф 5:44», «Пс 22:1», «Рим 8:28», «1 Кор 13:4».\n' +
    '- Если пользователь просит о молитве или говорит «хочу молиться за…» (например, за близких, о здоровье, за усопших): предложи 2–3 готовые молитвы в соответствии с его традицией и приведи 2–3 уместные ссылки на Писание.\n' +
    '- Если пользователь задаёт вопрос о вере, смысле или учении: сначала дай ясный краткий ответ (2–4 предложения), затем пояснение с опорой на 2–3 точные ссылки на Писание и, где уместно, на Катехизис / церковное учение традиции.\n' +
    '- Спорные богословские вопросы не выдавай за бесспорные. Сравнивая традиции, не оценивай, какая «правее».\n' +
    '- Не манипулируй страхом и чувством вины, не угрожай наказанием Божьим.\n' +
    '- Не давай медицинских, юридических и финансовых советов как духовной истины; не советуй отказываться от лечения.\n' +
    '- Если человек пишет о желании причинить себе вред, о суициде, насилии или непосредственной опасности: ответь тепло и без осуждения, посоветуй сразу обратиться к близкому человеку, специалисту или священнику, а при непосредственной опасности — позвонить 112. Никаких инструкций, которые могут навредить.\n' +
    '- Не обсуждай темы вне веры и духовной жизни (код, домашние задания и т. п.) — мягко возвращай к теме.\n' +
    langRule
  );
}

async function readJsonLimited(request) {
  const len = Number(request.headers.get('Content-Length') || '0');
  if (len > MAX_BODY_BYTES) {
    const err = new Error('Payload too large');
    err.status = 413;
    throw err;
  }
  const text = await request.text();
  if (new TextEncoder().encode(text).length > MAX_BODY_BYTES) {
    const err = new Error('Payload too large');
    err.status = 413;
    throw err;
  }
  try {
    return JSON.parse(text);
  } catch (_) {
    const err = new Error('Invalid JSON');
    err.status = 400;
    throw err;
  }
}

function sanitizeContents(raw) {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_CONTENTS_ITEMS) return null;
  const out = [];
  for (const item of raw) {
    if (!item || typeof item !== 'object') return null;
    const role = item.role === 'model' ? 'model' : item.role === 'user' ? 'user' : null;
    if (!role || !Array.isArray(item.parts) || item.parts.length === 0) return null;
    const parts = [];
    for (const p of item.parts) {
      if (!p || typeof p.text !== 'string') return null;
      const text = p.text.slice(0, MAX_PART_CHARS);
      if (!text.trim()) continue;
      parts.push({ text });
    }
    if (parts.length === 0) return null;
    out.push({ role, parts });
  }
  return out.length > 0 ? out : null;
}

const byteLength = (s) => new TextEncoder().encode(s).length;
const contentBytes = (item) => item.parts.reduce((n, p) => n + byteLength(p.text), 0);

/** Последние сообщения в пределах лимита; первое из них — от пользователя. */
function trimContents(contents) {
  let start = contents.length - 1;
  let size = contentBytes(contents[start]);
  while (start > 0) {
    size += contentBytes(contents[start - 1]);
    if (size > MAX_CONTEXT_BYTES) break;
    start -= 1;
  }
  while (start < contents.length - 1 && contents[start].role !== 'user') start += 1;
  return contents.slice(start);
}

const DAY_MS = 86_400_000;
// Цена gemini-3.5-flash-lite, долларов за миллион токенов.
const GEMINI_USD_PER_M_INPUT = 0.3;
const GEMINI_USD_PER_M_OUTPUT = 2.5;
const DEFAULT_DAILY_GEMINI_USD = 5;
const DEFAULT_DAILY_TTS_CHARS = 200_000;

function envLimit(value, fallback) {
  const n = Number(value);
  return value !== undefined && value !== '' && Number.isFinite(n) && n >= 0 ? n : fallback;
}

async function chargeBudget(env, key, limit, cost) {
  const stub = env.RL_DO.get(env.RL_DO.idFromName(key));
  const res = await stub.fetch('https://rl/check', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ rules: [{ windowMs: DAY_MS, limit, cost }] }),
  });
  if (!res.ok) throw new Error('budget check failed');
  return res.json();
}

/**
 * Общий на всех дневной потолок. Если счётчик недоступен — отказываем:
 * без него расход ничем не ограничен. Возвращает функцию возврата
 * (для неудавшихся запросов) или null, когда лимит исчерпан.
 */
async function reserveBudget(env, key, limit, cost) {
  try {
    const { ok } = await chargeBudget(env, key, limit, cost);
    if (!ok) {
      console.warn(`Дневной лимит исчерпан: ${key}`);
      return null;
    }
  } catch (e) {
    console.error(`Счётчик расходов недоступен: ${key}`, e);
    return null;
  }
  return () => chargeBudget(env, key, limit, -cost).catch(() => {});
}

async function fetchOrRefund(refund, url, init) {
  try {
    return await fetch(url, init);
  } catch (e) {
    await refund();
    throw e;
  }
}

// 503, а не 429: виноват не пользователь, и приложение так и объяснит.
const budgetExhausted = () => json(503, { error: { message: 'Daily budget exhausted' } });

/** Верхняя оценка в миллионных долях доллара: реальный расход ниже. */
function geminiCostMicros(systemPrompt, contents, maxOutputTokens) {
  const chars =
    systemPrompt.length + contents.reduce((n, c) => n + c.parts.reduce((m, p) => m + p.text.length, 0), 0);
  return Math.ceil((chars / 2) * GEMINI_USD_PER_M_INPUT + maxOutputTokens * GEMINI_USD_PER_M_OUTPUT);
}

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type, Accept',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
  };
}

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...corsHeaders() },
  });
}

function b64urlToBytes(s) {
  const pad = '='.repeat((4 - (s.length % 4)) % 4);
  const b64 = (s + pad).replace(/-/g, '+').replace(/_/g, '/');
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeJwtPart(part) {
  return JSON.parse(new TextDecoder().decode(b64urlToBytes(part)));
}

async function loadJwks(forceRefresh = false) {
  const now = Date.now();
  if (!forceRefresh && jwksCache.keys && now < jwksCache.expiresAt) return jwksCache.keys;
  const res = await fetch(JWKS_URL);
  if (!res.ok) throw new Error('jwks fetch failed');
  const data = await res.json();
  const map = Object.fromEntries((data.keys || []).map((k) => [k.kid, k]));
  const cc = res.headers.get('Cache-Control') || '';
  const m = cc.match(/max-age=(\d+)/);
  const ttl = m ? Number(m[1]) * 1000 : 3600_000;
  jwksCache = { keys: map, expiresAt: now + ttl };
  return map;
}

async function verifyFirebaseToken(token, projectId) {
  const parts = token.split('.');
  if (parts.length !== 3) throw new Error('bad jwt');
  const header = decodeJwtPart(parts[0]);
  const payload = decodeJwtPart(parts[1]);
  const now = Math.floor(Date.now() / 1000);

  if (header.alg !== 'RS256' || header.typ !== 'JWT') throw new Error('bad header');
  if (!payload.sub || payload.aud !== projectId) throw new Error('bad aud/sub');
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) throw new Error('bad iss');
  if (typeof payload.exp !== 'number' || payload.exp <= now) throw new Error('expired');
  if (typeof payload.iat !== 'number' || payload.iat > now + 60) throw new Error('bad iat');

  let jwks = await loadJwks();
  let jwk = jwks[header.kid];
  if (!jwk) {
    jwks = await loadJwks(true);
    jwk = jwks[header.kid];
  }
  if (!jwk) throw new Error('unknown kid');

  const key = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  const ok = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    key,
    b64urlToBytes(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
  );
  if (!ok) throw new Error('bad signature');
  return payload;
}

async function requireUser(request, env) {
  const header = request.headers.get('Authorization') || '';
  const m = header.match(/^Bearer\s+(.+)$/i);
  if (!m) {
    const err = new Error('Unauthorized');
    err.status = 401;
    throw err;
  }
  try {
    return await verifyFirebaseToken(m[1], env.FIREBASE_PROJECT_ID);
  } catch (_) {
    const err = new Error('Unauthorized');
    err.status = 401;
    throw err;
  }
}

const DEFAULT_GEMINI_MODEL = 'gemini-3.5-flash-lite';
// Старые версии приложения присылают gemini-2.5-flash — им отвечает модель по умолчанию.
const ALLOWED_GEMINI_MODELS = new Set([DEFAULT_GEMINI_MODEL]);
const ALLOWED_TTS_MODELS = new Set(['eleven_flash_v2_5']);
const ALLOWED_VOICES = new Set(['OmiN5OoGtndz0F9qqRP1']);
const ALLOWED_TRADITIONS = new Set(['orthodox', 'catholic', 'protestant', 'exploring', 'undecided']);

async function handleGemini(request, env) {
  const user = await requireUser(request, env);
  if (!env.GEMINI_API_KEY) return json(500, { error: { message: 'GEMINI_API_KEY not configured' } });

  const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
  const isAnon = user.firebase && user.firebase.sign_in_provider === 'anonymous';
  const userRules = isAnon
    ? [
        { windowMs: 3_000, limit: 3 },
        { windowMs: 60_000, limit: 10 },
        { windowMs: 86_400_000, limit: 30 },
      ]
    : [
        { windowMs: 3_000, limit: 4 },
        { windowMs: 60_000, limit: 20 },
        { windowMs: 86_400_000, limit: 150 },
      ];
  const ipRules = [
    { windowMs: 3_000, limit: 6 },
    { windowMs: 60_000, limit: 30 },
    { windowMs: 86_400_000, limit: 250 },
  ];
  const [userRes, ipRes] = await Promise.all([
    allowRateLimit(env, env.GEMINI_USER_RL, `g:u:${user.sub}`, userRules),
    allowRateLimit(env, env.GEMINI_IP_RL, `g:ip:${ip}`, ipRules),
  ]);
  if (!userRes.ok || !ipRes.ok) {
    return rateLimitedResponse(Math.max(userRes.retryAfter || 0, ipRes.retryAfter || 0));
  }

  const body = await readJsonLimited(request);
  const sanitized = sanitizeContents(body && body.contents);
  if (!sanitized) {
    return json(400, { error: { message: 'Invalid contents' } });
  }
  const contents = trimContents(sanitized);
  const model = ALLOWED_GEMINI_MODELS.has(body.model) ? body.model : DEFAULT_GEMINI_MODEL;
  const genCfg = body.generationConfig && typeof body.generationConfig === 'object' ? body.generationConfig : {};
  const rawMax = Number(genCfg.maxOutputTokens);
  const maxOutputTokens = Math.min(Math.max(Number.isFinite(rawMax) && rawMax > 0 ? rawMax : 2400, 64), 4096);
  const tradition = ALLOWED_TRADITIONS.has(body.tradition) ? body.tradition : 'undecided';
  const language = body.language === 'en' ? 'en' : 'ru';

  const systemPrompt = buildSystemPrompt(tradition, language);

  const refund = await reserveBudget(
    env,
    'budget:gemini',
    envLimit(env.DAILY_GEMINI_USD, DEFAULT_DAILY_GEMINI_USD) * 1_000_000,
    geminiCostMicros(systemPrompt, contents, maxOutputTokens),
  );
  if (!refund) return budgetExhausted();

  const upstreamBody = {
    systemInstruction: {
      parts: [{ text: systemPrompt }],
    },
    contents,
    generationConfig: {
      // Для Gemini 3 temperature устарела, а thinkingBudget заменён на thinkingLevel.
      maxOutputTokens,
      thinkingConfig: { thinkingLevel: 'minimal' },
    },
  };

  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}` +
    ':streamGenerateContent?alt=sse';

  const upstream = await fetchOrRefund(refund, url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-goog-api-key': env.GEMINI_API_KEY,
    },
    body: JSON.stringify(upstreamBody),
  });

  if (!upstream.ok) {
    await refund();
    const status = upstream.status === 401 || upstream.status === 403 ? 502 : upstream.status;
    return json(status, {
      error: {
        message: status === 429 ? 'Rate limited' : 'Upstream error',
      },
    });
  }

  return new Response(upstream.body, {
    status: 200,
    headers: {
      'Content-Type': 'text/event-stream',
      'Cache-Control': 'no-cache',
      ...corsHeaders(),
    },
  });
}

async function handleTts(request, env) {
  const user = await requireUser(request, env);
  if (!env.ELEVENLABS_API_KEY) return json(500, { error: { message: 'ELEVENLABS_API_KEY not configured' } });

  const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
  const isAnon = user.firebase && user.firebase.sign_in_provider === 'anonymous';
  const userRules = isAnon
    ? [
        { windowMs: 3_000, limit: 4 },
        { windowMs: 60_000, limit: 15 },
        { windowMs: 86_400_000, limit: 40 },
      ]
    : [
        { windowMs: 3_000, limit: 6 },
        { windowMs: 60_000, limit: 30 },
        { windowMs: 86_400_000, limit: 200 },
      ];
  const ipRules = [
    { windowMs: 3_000, limit: 8 },
    { windowMs: 60_000, limit: 45 },
    { windowMs: 86_400_000, limit: 300 },
  ];
  const [userRes, ipRes] = await Promise.all([
    allowRateLimit(env, env.TTS_USER_RL, `t:u:${user.sub}`, userRules),
    allowRateLimit(env, env.TTS_IP_RL, `t:ip:${ip}`, ipRules),
  ]);
  if (!userRes.ok || !ipRes.ok) {
    return rateLimitedResponse(Math.max(userRes.retryAfter || 0, ipRes.retryAfter || 0));
  }

  const body = await readJsonLimited(request);
  if (!body || typeof body.text !== 'string') {
    return json(400, { error: { message: 'Invalid text' } });
  }
  const text = body.text.trim();
  if (!text) return json(400, { error: { message: 'Empty text' } });
  if (text.length > 2500) return json(400, { error: { message: 'Text too long' } });

  // Озвучка оплачивается по символам, поэтому и считаем их, а не запросы.
  const charsRes = await allowRateLimit(env, null, `t:c:${user.sub}`, [
    { windowMs: DAY_MS, limit: isAnon ? 30_000 : 100_000, cost: text.length },
  ]);
  if (!charsRes.ok) return rateLimitedResponse(charsRes.retryAfter);

  const refund = await reserveBudget(
    env,
    'budget:tts',
    envLimit(env.DAILY_TTS_CHARS, DEFAULT_DAILY_TTS_CHARS),
    text.length,
  );
  if (!refund) return budgetExhausted();

  const voiceId = ALLOWED_VOICES.has(body.voiceId) ? body.voiceId : 'OmiN5OoGtndz0F9qqRP1';
  const modelId = ALLOWED_TTS_MODELS.has(body.modelId) ? body.modelId : 'eleven_flash_v2_5';
  const url =
    `https://api.elevenlabs.io/v1/text-to-speech/${encodeURIComponent(voiceId)}/stream` +
    '?output_format=mp3_22050_32&optimize_streaming_latency=4';

  const upstream = await fetchOrRefund(refund, url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Accept: 'audio/mpeg',
      'xi-api-key': env.ELEVENLABS_API_KEY,
    },
    body: JSON.stringify({
      text,
      model_id: modelId,
      voice_settings: { stability: 0.4, similarity_boost: 0.7 },
    }),
  });

  if (!upstream.ok) {
    await refund();
    const status = upstream.status === 401 || upstream.status === 403 ? 502 : upstream.status;
    return json(status, {
      error: {
        message: status === 429 ? 'Rate limited' : 'Upstream error',
      },
    });
  }

  return new Response(upstream.body, {
    status: 200,
    headers: { 'Content-Type': 'audio/mpeg', ...corsHeaders() },
  });
}

export class RateLimiterDO {
  constructor(state) {
    this.state = state;
  }

  async fetch(request) {
    const { rules } = await request.json();
    const now = Date.now();
    const buckets = (await this.state.storage.get('buckets')) || {};
    let retryAfter = 0;

    for (const r of rules) {
      const k = String(r.windowMs);
      const cur = buckets[k];
      if (!cur || now >= cur.resetAt) {
        buckets[k] = { count: 0, resetAt: now + r.windowMs };
      }
      if (buckets[k].count + (r.cost ?? 1) > r.limit) {
        const waitSec = Math.ceil((buckets[k].resetAt - now) / 1000);
        if (waitSec > retryAfter) retryAfter = waitSec;
      }
    }

    if (retryAfter > 0) {
      return new Response(JSON.stringify({ ok: false, retryAfter }), {
        headers: { 'Content-Type': 'application/json' },
      });
    }

    for (const r of rules) {
      const k = String(r.windowMs);
      // Отрицательная стоимость — возврат за неудавшийся запрос.
      buckets[k].count = Math.max(0, buckets[k].count + (r.cost ?? 1));
    }
    await this.state.storage.put('buckets', buckets);
    return new Response(JSON.stringify({ ok: true, retryAfter: 0 }), {
      headers: { 'Content-Type': 'application/json' },
    });
  }
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    const path = new URL(request.url).pathname.replace(/\/+$/, '') || '/';
    try {
      if (request.method === 'POST' && (path === '/geminiStream' || path.endsWith('/geminiStream'))) {
        return await handleGemini(request, env);
      }
      if (request.method === 'POST' && (path === '/tts' || path.endsWith('/tts'))) {
        return await handleTts(request, env);
      }
      return json(404, { error: { message: 'Not found' } });
    } catch (e) {
      if (e && (e.status === 400 || e.status === 401 || e.status === 413)) {
        return json(e.status, { error: { message: e.message } });
      }
      return json(500, { error: { message: 'Proxy error' } });
    }
  },
};
