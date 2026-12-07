# Alcanza Trade Desk on Supabase: setup

About 20 minutes, once. Free on Supabase's free plan (500 MB database, 50,000 monthly users).

## 1. Create the database
1. Sign up at supabase.com and click **New project**. Name it `alcanza-trade-desk`, choose region **Mumbai (ap-south-1)**, and set a strong database password. Keep the password somewhere safe.
2. Open **SQL Editor → New query**. Paste all of `01-schema.sql` and click **Run**.
3. Open a new query, paste `02-import-existing-data.sql` and click **Run**. This copies your Teja S17 product, the three Guntur suppliers, the deal, the follow-up, the sourcing request and the market study.

## 2. Sign-in by emailed code (no links)
Staff never click a link. The app emails a 6-digit code and they type it in. This works the same on the web, Windows, Mac, Android and iPhone.

1. Run `04-team.sql` if you haven't. Only emails you invite become active. Anyone else who signs up waits on "Waiting for access".
2. **Authentication → Sign In / Providers → Email**: keep Email on and keep **Allow new users to sign up** ON. Invites need it, because the first code also creates the login.
3. **Authentication → Email Templates**. In both **Magic Link** and **Confirm signup**, replace the body with a code, for example:
   `<h2>Your Alcanza Trade Desk code</h2><p>Type this code in the app: <b>{{ .Token }}</b></p><p>It works for one hour.</p>`
   Remove `{{ .ConfirmationURL }}` so there's no link to click.
4. Optional: **Authentication → URL Configuration → Site URL** = `https://alcanzaglobalexim.com`. The app doesn't use it, but then no email ever points at localhost.
5. Supabase's built-in mailer sends only a few emails an hour. For a team, add your own SMTP under **Authentication → Emails → SMTP Settings** (for example your Google Workspace or Zoho mail).

**Inviting someone:** Settings & team → Invite a team member. The app saves the invite and emails them a code. They open the app, tap **Join the team**, enter their email and type the code. They can then set a password, or keep signing in with a code from **Email me a sign-in code instead**.

## 3. Connect the app
1. Go to **Project Settings → API**. Copy the **Project URL** and the **anon public** key.
2. Put both values into `config.js` (for the desk) and into the `ALCANZA_FORM` block in `quote-form.html` (for the website form).
3. **Never use the `service_role` key** in these files.

## 4. Put it on your website
1. Upload `index.html`, `config.js` and `favicon.ico` to a folder on your hosting, for example `/desk/`. Staff open `https://alcanzaglobalexim.com/desk/` and sign in with their password or an emailed code.
2. Open `quote.html` on your site and paste the whole `quote-form.html` block where the form should appear. Each request then shows up instantly under **Website enquiries** in the desk.

## 5. Photos, videos and the document vault (v1.8)
Run `09-files-and-vault.sql` once (after 01, 04, 05 and 08). It creates the `attachments` and `file_log` tables and a private Storage bucket called `vault`.
- Everyone on the team can add photos, videos and files to buyers, suppliers, products, enquiries, samples and certificates, and view them as watermarked copies.
- Only admins and managers can download originals or create expiring share links. Supabase Storage enforces this, so a staff login can't fetch an original through the API either.
- The Supabase Free plan allows files up to 50 MB and 1 GB of storage in total. Upgrade the plan if you upload a lot of video.

## What's different from the Claude version
- Data lives in your own Postgres database, which you can export or back up from Supabase at any time.
- Who added and who last edited each record is recorded by the database itself.
- Claude-only features (drafting messages, reading pasted enquiries, writing market studies) are switched off here. They need an AI API key on a server, which can be added later.
