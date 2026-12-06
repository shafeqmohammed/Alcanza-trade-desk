# Alcanza Trade Desk: desktop app

Backend: Supabase project `tithqmtsyfbqjdqffzvi`, which provides the Postgres database, the REST and realtime API, and staff login.

## Run on Windows
Unzip `Alcanza-Trade-Desk-Windows-1.1.0.zip` anywhere, for example `C:\Alcanza Trade Desk`. Then double-click **Alcanza Trade Desk.exe**.
Windows may warn that the app is from an unknown publisher, because it isn't code-signed yet. Click **More info → Run anyway**.

## Build it yourself (Mac, or a Windows installer)
Install Node.js 20+, then in this folder run:
    npm install
    npm run dist:mac     # on a Mac: makes a .dmg
    npm run dist:win     # on Windows: makes a Setup .exe installer and a zip
    npm start            # just run it
