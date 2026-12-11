# Firebase setup for push alerts (beginner guide)

Push alerts let a family member's phone buzz when the senior presses SOS, misses a medicine, says "Not good",
or has not checked in by evening. Firebase Cloud Messaging (FCM) is free.

You will do two things: put one file in the app (`google-services.json`) and give the server one key
(`FIREBASE_SERVICE_ACCOUNT`). It takes about 10 minutes.

> The app builds and works without Firebase. Only push alerts are off, and the family screen says so.

## 1. Create a Firebase project
1. Open https://console.firebase.google.com and sign in with a Google account.
2. Click **Create a project** (or **Add project**).
3. Name it `saathi`. Click **Continue**.
4. Google Analytics: switch it **off** (not needed). Click **Create project**, wait, then **Continue**.

## 2. Add the Android app
1. On the project home page click the **Android** icon ("Add app").
2. **Android package name**: type exactly `org.saathi.saathi`.
   (It must match `applicationId` in `app/android/app/build.gradle.kts`.)
3. App nickname: `Saathi`. Leave "Debug signing certificate" empty.
4. Click **Register app**.

## 3. Download google-services.json
1. Click **Download google-services.json**.
2. Put the file here: `saathi/app/android/app/google-services.json`
   (next to `build.gradle.kts`, **not** inside `src`).
3. Click **Next** through the remaining steps (the Gradle changes are already done in this project) and **Continue to console**.

## 4. Turn on Cloud Messaging
1. In the left menu: gear icon ⚙ → **Project settings** → **Cloud Messaging** tab.
2. Under "Firebase Cloud Messaging API (V1)" it should say **Enabled**. If it says Disabled, click the ⋮ menu → **Manage API in Google Cloud Console** → **Enable**.

## 5. Create the server key (service account)
1. Still in **Project settings**, open the **Service accounts** tab.
2. Click **Generate new private key** → **Generate key**. A `.json` file downloads.
3. Keep this file secret. Never put it in the app or in GitHub.

## 6. Give the key to the server
The server needs the whole JSON in the environment variable `FIREBASE_SERVICE_ACCOUNT`.

Easiest is base64 (one line, no quoting problems):
- Windows PowerShell:
  ```powershell
  [Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\path\to\saathi-firebase-adminsdk.json")) | Set-Clipboard
  ```
- macOS / Linux:
  ```bash
  base64 -w0 saathi-firebase-adminsdk.json     # macOS: base64 -i file.json
  ```
Then:
- **Render**: your service → **Environment** → add `FIREBASE_SERVICE_ACCOUNT` = paste → **Save** (Render restarts it).
- **Local**: put the same line in `backend/.env`.

Check: open `https://YOUR-SERVER/health`. It should show `"push":true`.

## 7. Build the app again
After adding `google-services.json`, rebuild the APK (see `BUILD_AND_INSTALL.md`). The build log no longer prints
"building WITHOUT push alerts".

## Test it
1. Install the app on two phones: one as **Senior**, one as **Family**.
2. On the senior phone: Settings → Family and privacy → Share with family → **I agree. Show my code.**
3. On the family phone: **Link a family member** → type the 6 digits.
4. On the senior phone press **SOS** and let the countdown finish (tell your contacts it is a test first!).
   The family phone should get "SOS from …" with a map link within a few seconds.

## Troubleshooting
- `"push": false` in /health → the variable is missing or not valid JSON/base64. The server log says which.
- Family phone gets nothing → open the family app once after installing (it registers its token then), check
  notifications are allowed for Saathi, and check the phone is not in battery-saver "restricted" mode.
- Build error "File google-services.json is missing" → the file is in the wrong folder (step 3).
- Build error "No matching client found for package name" → the package name in Firebase is not `org.saathi.saathi`.
