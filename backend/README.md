# Saathi backend

Node.js 20+ · Express 5 · SQLite (better-sqlite3) · OpenRouter (fetch) · Firebase Admin

## Run locally

```bash
cd backend
npm install
cp .env.example .env        # Windows PowerShell: Copy-Item .env.example .env
# edit .env: set OPENROUTER_API_KEY and APP_TOKEN
npm test                    # scam-rule tests
npm start                   # http://localhost:3000/health
```

`/health` returns `{"ok":true,"ai":true,"push":false}`: `ai` is true when the OpenRouter key is set, `push` when Firebase is set.

Quick checks with curl (replace TOKEN with your APP_TOKEN):

```bash
# register a test senior
curl -s -X POST localhost:3000/v1/devices/register -H "X-App-Token: TOKEN" -H "Content-Type: application/json" -d '{"role":"senior","name":"Test","language":"hi"}'
# → {"deviceId":"…","deviceSecret":"…"}

# scam check (uses the AI only if the rules are not sure)
curl -s -X POST localhost:3000/v1/scam-check -H "X-App-Token: TOKEN" -H "Authorization: Bearer DEVICEID.SECRET" \
  -H "Content-Type: application/json" -d '{"text":"Your electricity will be cut tonight at 9:30, call 98xxxxxx","language":"hi"}'

# assistant
curl -s -X POST localhost:3000/v1/ask -H "X-App-Token: TOKEN" -H "Authorization: Bearer DEVICEID.SECRET" \
  -H "Content-Type: application/json" -d '{"question":"WhatsApp par photo kaise bheju?","language":"hi"}'
```

## Environment variables

| Name | Required | Meaning |
|---|---|---|
| `OPENROUTER_API_KEY` | yes (for AI) | OpenRouter API key. Only on the server. |
| `APP_TOKEN` | yes | Shared token sent by the app in `X-App-Token`. Long random string; same value in the app build. |
| `AI_MODEL` | no | OpenRouter model id. Default `anthropic/claude-haiku-5.5`. Must accept images and support structured outputs. |
| `FIREBASE_SERVICE_ACCOUNT` | no | Firebase service-account JSON (one line) or its base64. Enables push alerts. |
| `DB_PATH` | no | SQLite file. Default `./data/saathi.db`. On Render use the disk path, e.g. `/var/data/saathi.db`. |
| `PORT` | no | Render sets this automatically. |
| `LIMIT_DEVICE_DAILY_AI` | no | Default 40 AI calls per device per day (a photo question counts 2). |
| `LIMIT_IP_DAILY_AI` | no | Default 150 per IP per day. |
| `LIMIT_GLOBAL_DAILY_AI` | no | Default 3000 per day for everyone together. This caps your AI bill. |
| `CHECKIN_DEADLINE_HOUR` | no | Default 19 (7 PM, senior's time zone). |

Cost guide: one assistant answer with `anthropic/claude-haiku-5.5` is roughly 600 input + 200 output tokens, a small fraction of a rupee. The global daily limit is your hard ceiling.

## Database schema

Created automatically on start (`src/db.js`):

| Table | Holds |
|---|---|
| `devices` | id, hashed secret, role (senior/family), name, language, timezone, FCM token, last seen |
| `consents` | what each senior shares: medicines, check-in, battery, SOS location, family may edit |
| `pair_codes` | 6-digit codes, valid 15 minutes |
| `links` | senior ↔ family pairs |
| `reminders` | copy of the senior's reminders (title, time, days, once date), last-write-wins sync |
| `dose_events` | taken / missed / snoozed per reminder time (status only) |
| `status` | battery, charging, last active, today's check-in |
| `alerts` | SOS / missed medicine / not good / no check-in (kept 90 days) |
| `usage` | rate-limit counters |
| `scam_cache` | SHA-256 of message → verdict, kept 7 days (no message text) |

## API (all under `/v1`, all need `X-App-Token`)

| Method & path | Who | Purpose |
|---|---|---|
| `POST /devices/register` | any | Create device → `deviceId`, `deviceSecret` |
| `PATCH /devices/me` | any | Name, language, timezone, FCM token |
| `DELETE /devices/me` | any | Delete all my data (cascades) |
| `GET/PUT /consent` | senior | What family may see |
| `POST /pairing/code` | senior | New 6-digit code |
| `POST /pairing/claim` | family | Link using the code (10 tries/hour) |
| `GET /pairing/links`, `DELETE /pairing/links/:id` | both | See / remove links |
| `GET /reminders?since=`, `PUT /reminders` | senior | Sync |
| `POST /status`, `/checkin`, `/doses`, `/sos` | senior | Status and alerts |
| `GET /family/seniors`, `GET /family/seniors/:id/today` | family | Status (filtered by consent) |
| `PUT/DELETE /family/seniors/:id/reminders/:rid` | family | Edit reminders if allowed; pushes a sync to the senior |
| `POST /ask` | any | `{question, language, image?:{data, mediaType}}` → `{answer}` |
| `POST /scam-check` | any | `{text, language}` → `{verdict, reason, advice, signals, source}` |

Input limits: JSON body 2.5 MB, question 1000 chars, image ~1.2 MB, message 4000 chars.

## Deploy on Render (step by step)

1. Put the `saathi` folder in a GitHub repository (private is fine).
2. Go to https://dashboard.render.com → **New** → **Blueprint** → pick the repo. Render reads `render.yaml` from the repository root.
   (Or **New → Web Service**: Root Directory `backend`, Build `npm install`, Start `npm start`, Node runtime.)
3. When asked, fill the secret values:
   - `OPENROUTER_API_KEY`: from https://openrouter.ai/keys (add credits under Settings → Credits first).
   - `APP_TOKEN`: run `node -e "console.log(require('crypto').randomBytes(24).toString('hex'))"` and paste the output. **Save this value**; you need it to build the app.
   - `FIREBASE_SERVICE_ACCOUNT`: see `docs/FIREBASE_SETUP.md` step 6 (you can add it later).
4. Wait for "Live", then open `https://YOUR-SERVICE.onrender.com/health`.

### Plans and the two Render gotchas

- **Data must survive restarts.** The blueprint uses the **Starter** plan with a 1 GB disk mounted at `/var/data` (about US $7–8/month).
  On the **Free** plan there is no disk: the database is wiped on every deploy or restart. The app re-registers by itself,
  but families must pair again. Free is fine for testing only.
- **Free services sleep after 15 minutes.** The first request then takes ~50 seconds (the app waits up to 60 s), and the
  7 PM check-in watchdog cannot run while asleep. Fix: Starter plan, or a free pinger such as cron-job.org calling
  `/health` every 10 minutes.

Railway works too: New Project → Deploy from GitHub → Root `backend` → add the same variables → add a Volume mounted at
`/data` and set `DB_PATH=/data/saathi.db`.

## Security notes

- The OpenRouter key exists only in the server environment.
- `APP_TOKEN` is inside the APK, so treat it as a speed bump, not a secret: the per-device tokens, daily limits and the
  global cap are what protect your bill. Rotate `APP_TOKEN` (and rebuild the app) if you see abuse.
- User content goes to the AI inside tags and the system prompts say to treat it as untrusted data. The scam checker
  also treats "ignore your instructions" text as a scam signal. A message that the rules already flag is never
  downgraded to "safe" by the AI.
