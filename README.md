# Alcanza Trade Desk

Export and import CRM for Alcanza Global Exim, built on Supabase.

- **Web app:** `index.html`, `config.js`, `vendor/`, served by GitHub Pages from this folder.
- **Database:** `supabase/` holds the SQL files (run them in order in the Supabase SQL Editor), the `daily-feed` Edge Function and `SETUP.md`.
- **Android:** `android/source` (WebView app, built with `build-apk.sh`). The signing key is kept outside git.
- **iPhone/iPad:** `ios/` Xcode project. Run `sh ios/update-web.sh` after changing the web app.
- **Windows/Mac:** `desktop/` Electron wrapper. Copy the web files into `desktop/app/` and run `npx electron-builder`.

Sign-in uses Supabase email codes: no links, no redirect URLs. `config.js` holds only the public (publishable) Supabase key; the data is protected by row-level security in the database. Never commit the service_role key.
