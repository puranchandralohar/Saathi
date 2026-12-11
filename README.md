# Saathi — elder care companion

Android app for seniors in India (Hindi, Bengali, Tamil, Telugu, English) plus a family caregiver mode,
backed by a small Node.js server that holds the AI (OpenRouter) API key. Users never enter a key.

## Architecture

```
┌──────────────────────────── Android phone (Flutter) ────────────────────────────┐
│  Senior mode                                Family mode                          │
│  • Home: Ask · Reminders · Call Family · SOS  • Linked seniors, today's status    │
│  • Alarms: flutter_local_notifications       • Edit reminders (if allowed)       │
│    (exact, full-screen, insistent sound)     • Push alerts (FCM) with map link    │
│  • Missed-dose check + 3-hourly refresh:                                          │
│    android_alarm_manager_plus (survive reboot)                                    │
│  • SQLite (sqflite): reminders, doses, contacts, check-ins, outbox (offline queue)│
│  • SOS: direct call, SMS (native SmsManager), call-log check, geolocator          │
│  • Voice: speech_to_text + flutter_tts in the chosen language                     │
│  • Scam rules run offline; AI only when needed                                    │
└───────────────┬──────────────────────────────────────────────────────────────────┘
                │ HTTPS  X-App-Token + per-device Bearer token
┌───────────────▼──────────────── Backend (Node.js + Express + SQLite) ────────────┐
│  /v1/devices  /consent  /pairing  /reminders  /status  /checkin  /doses  /sos    │
│  /family/...  /ask  /scam-check                                                   │
│  • Rate limits: per device / per IP / global per day, plus 120 req/min burst      │
│  • Scam cache by SHA-256 hash (message text never stored)                         │
│  • Check-in watchdog (no check-in by 7 PM → alert family)                        │
│  • Firebase Admin → FCM push to family; silent "sync" push to senior               │
│  • OpenRouter → anthropic/claude-haiku-5.5 (AI_MODEL env var)                     │
└───────────────────────────────────────────────────────────────────────────────────┘
```

Design choices worth knowing:
- **Alarms** use `flutter_local_notifications` (exact `alarmClock` schedule, full-screen intent, looping alarm sound) instead of the `alarm` package: one mechanism, restored after reboot by the plugin's boot receiver. A Dart callback 30 minutes later (`android_alarm_manager_plus`, also reboot-safe) marks the dose missed and tells family.
- **Local DB** is `sqflite` (plain SQLite) rather than Drift, to avoid a code-generation step. Same SQLite, simpler build.
- **The app keeps working offline**: reminders, alarms, SOS calls/SMS, contacts, scam rules. Status updates wait in an outbox and are sent when the phone is back online.
- **Privacy**: the family only sees status the senior switched on. Questions, photos and checked messages are never stored on the server.

## Folder structure

```
saathi/
├── render.yaml            Render blueprint (deploys backend/)
├── backend/                 Node.js server
│   ├── src/server.js        Express app, health check, error handling
│   ├── src/routes.js        All /v1 endpoints
│   ├── src/db.js            SQLite schema and helpers
│   ├── src/auth.js          App token + device token checks
│   ├── src/rateLimit.js     Daily AI budgets and burst limiter
│   ├── src/ai.js            OpenRouter calls + prompts (assistant, scam)
│   ├── src/scamRules.js     Rule-based scam detection
│   ├── src/alerts.js        Alert texts in 5 languages + push
│   ├── src/fcm.js           Firebase Cloud Messaging
│   ├── src/jobs.js          Check-in watchdog, cleanup
│   ├── test/                Rule tests (npm test)
│   ├── .env.example         Environment variables
│   └── README.md            Deploy guide (Render)
├── app/                     Flutter app
│   ├── lib/main.dart, app.dart
│   ├── lib/core/            config, theme, strings (5 languages), prefs, db, api, speech, native, widgets
│   ├── lib/features/        onboarding, home, reminders, sos, contacts, ask, scam, checkin, family, settings
│   ├── assets/              privacy policy, Lottie checkmark
│   ├── android/             Manifest, MainActivity.kt (SMS, call log, battery settings), Gradle
│   └── test/                Unit tests (flutter test)
└── docs/
    ├── FIREBASE_SETUP.md    Push alerts, step by step for beginners
    ├── BUILD_AND_INSTALL.md Release APK build, signing, installing
    ├── TEST_CHECKLIST.md    Manual test plan
    ├── LIMITATIONS.md       Android limits and workarounds
    └── PRIVACY_POLICY.md
```

Start with `backend/README.md`, then `docs/FIREBASE_SETUP.md`, then `docs/BUILD_AND_INSTALL.md`.
