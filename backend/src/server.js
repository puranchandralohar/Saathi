import 'dotenv/config';
import express from 'express';
import { requireAppToken } from './auth.js';
import { burstLimiter } from './rateLimit.js';
import { router } from './routes.js';
import { initFcm, fcmEnabled } from './fcm.js';
import { aiAvailable } from './ai.js';
import { startJobs } from './jobs.js';

if (!process.env.APP_TOKEN) {
  console.error('APP_TOKEN is not set. Copy .env.example to .env and fill it in.');
  process.exit(1);
}

initFcm();

const app = express();
app.set('trust proxy', 1); // Render/Railway sit behind one proxy; makes req.ip the real client IP
app.disable('x-powered-by');
app.use(express.json({ limit: '2.5mb' }));

app.get('/health', (_req, res) =>
  res.json({ ok: true, ai: aiAvailable(), push: fcmEnabled(), time: Date.now() }),
);

app.use('/v1', burstLimiter, requireAppToken, router);

app.use((_req, res) => res.status(404).json({ error: 'not_found' }));

// JSON parse errors, payload too large, and anything unexpected
app.use((err, _req, res, _next) => {
  if (err.type === 'entity.too.large') return res.status(413).json({ error: 'too_large' });
  if (err.type === 'entity.parse.failed') return res.status(400).json({ error: 'bad_json' });
  console.error('[error]', err);
  res.status(500).json({ error: 'server_error' });
});

const port = Number(process.env.PORT || 3000);
app.listen(port, () => {
  console.log(`Saathi backend on :${port}  (AI: ${aiAvailable() ? 'on' : 'OFF - set OPENROUTER_API_KEY'}, push: ${fcmEnabled() ? 'on' : 'off'})`);
  startJobs();
});
