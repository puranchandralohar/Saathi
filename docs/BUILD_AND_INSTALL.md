# Build the release APK and install it

## One-time setup (Windows)

1. **Flutter**: installed at `C:\Users\Puran\flutter`. Add `C:\Users\Puran\flutter\bin` to your PATH
   (Start → "Edit environment variables for your account" → Path → New), then open a new terminal and run:
   ```powershell
   flutter doctor
   ```
   Android SDK and Java 17 are already on this machine. If `flutter doctor` asks, run `flutter doctor --android-licenses` and accept.
2. **Signing key** (do this once and keep the file safe; you need the same key for every update, or phones will refuse to update):
   ```powershell
   cd "C:\Users\Puran\Desktop\New folder\saathi\app\android"
   keytool -genkey -v -keystore saathi-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias saathi
   ```
   Then create `app\android\key.properties`:
   ```properties
   storeFile=../saathi-release.jks
   storePassword=THE_PASSWORD_YOU_CHOSE
   keyAlias=saathi
   keyPassword=THE_PASSWORD_YOU_CHOSE
   ```
   (`storeFile` is relative to `android/app`.) Without `key.properties` the build is signed with the debug key, which works for testing.
3. **Firebase** (optional, for push alerts): put `google-services.json` in `app\android\app\` (see `FIREBASE_SETUP.md`).

## Build

Use your server URL and the same `APP_TOKEN` you set on the server:

```powershell
cd "C:\Users\Puran\Desktop\New folder\saathi\app"
flutter pub get
flutter test
flutter build apk --release --target-platform android-arm,android-arm64 `
  --dart-define=API_BASE_URL=https://YOUR-SERVICE.onrender.com `
  --dart-define=APP_TOKEN=YOUR_APP_TOKEN
```

Output: `app\build\app\outputs\flutter-apk\app-release.apk`. This one file works on any Android 8+ phone
(32-bit and 64-bit ARM, which covers practically all phones sold in India).

Want smaller files? Add `--split-per-abi` to get one APK per CPU type (`app-arm64-v8a-release.apk` fits almost all
phones from 2017 onwards; `app-armeabi-v7a-release.apk` is for very old or very cheap ones).

For local testing against a backend on your PC with an emulator, use `--dart-define=API_BASE_URL=http://10.0.2.2:3000`.
For a real phone on the same Wi-Fi, use your PC's IP (e.g. `http://192.168.1.20:3000`). Plain `http://` to a LAN
address is only for testing; use the HTTPS Render URL for real users.

## Install

**With a USB cable** (enable Developer options → USB debugging on the phone):
```powershell
adb devices
adb install -r app\build\app\outputs\flutter-apk\app-release.apk
```

**By sharing the file** (WhatsApp, Google Drive, email):
1. Send `app-release.apk` to the phone and tap it.
2. Android asks to allow "Install unknown apps" for WhatsApp/Files/Chrome → **Settings** → switch on → back → **Install**.
3. Play Protect may warn "unknown developer" → **More details** → **Install anyway**. This is normal for apps
   outside the Play Store.
4. Open Saathi and follow the setup. For seniors, a family member should do the first setup, including
   **Settings → Phone setup for alarms**, while sitting with them.

## Troubleshooting the build
- **"Gradle threw an error while downloading artifacts" / `Connection timed out`** while the browser and curl work:
  Java is trying IPv6. Run this in the same PowerShell window before building:
  ```powershell
  $env:JAVA_TOOL_OPTIONS = "-Djava.net.preferIPv4Stack=true"
  ```
  The first build downloads about 1 GB (Gradle + Android libraries) and can take 10–20 minutes; later builds take 1–3 minutes.
- **"License not accepted"**: `flutter doctor --android-licenses`.

## Updating
Build again with a higher `version:` in `app/pubspec.yaml` (e.g. `1.0.1+2`) and the **same signing key**,
then install over the old app. Data is kept.
