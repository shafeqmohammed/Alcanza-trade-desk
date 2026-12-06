# Alcanza Trade Desk for Android

`Alcanza-Trade-Desk-Android-1.7.1.apk` is the same desk as the web and desktop apps, built for phones. It needs Android 7.0 or newer.

## Install on a phone
1. Send the APK to the phone, for example by WhatsApp to yourself, Google Drive or a USB cable.
2. Tap the file. Android asks you to allow installs from that app (Files, Chrome or WhatsApp). Allow it once.
3. Open **Alcanza Trade Desk** and sign in with your work email and password.

Android may warn that the app is from an unknown developer. That's normal for an app installed outside the Play Store.

## Updating
New versions install over the old one and keep you signed in. They must be signed with the same key, `signing/alcanza-release.jks`, so keep the `signing` folder safe and private.

## Building
Run `source/build-apk.sh <version> <versionCode> <android-all.jar> <keystore> <password-file>`. It needs aapt2, javac, dx, zipalign and apksigner. It packs `../supabase/index.html`, `config.js` and `vendor/` into the app.
