# Slovo API proxy (Cloudflare Workers)

Бесплатно, без Firebase Blaze. Ключи Gemini/ElevenLabs живут только здесь.

```bash
npm install
npm run secret:gemini    # вставить ключ
npm run secret:eleven
npm run deploy           # получишь https://slovo-api.<account>.workers.dev
```

В приложении: `--dart-define=API_PROXY_BASE=https://slovo-api.<account>.workers.dev`

В Firebase → Authentication включи **Anonymous**.

## Лимиты расходов

В `wrangler.toml`: `DAILY_GEMINI_USD` (доллары) и `DAILY_TTS_CHARS` (символы озвучки) — общие потолки на всех за 24 часа. После изменения — `npm run deploy`. Когда лимит исчерпан, приложение пишет, что AI временно недоступен, а в логах (`npx wrangler tail`) появляется «Дневной лимит исчерпан».

Дополнительно поставь лимит бюджета в Google Cloud и ElevenLabs: он сработает, даже если ключ утечёт.

Проверка: `npm test`.
