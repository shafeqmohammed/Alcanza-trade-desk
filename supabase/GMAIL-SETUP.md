# Email in Trade Desk: Gmail setup (one time, about 15 minutes)

Trade Desk 1.18 shows each person's own Gmail on the **Email** page and on buyer, supplier and customer records.
Mail stays in Gmail: nothing is copied into Supabase, and each person only sees their own inbox.
Company addresses (name@ and role@alcanzaglobalexim.com) are forwarded into each person's Gmail by Cloudflare, so they show up too.

Do this once, signed in to Google with shafeq.m.alcanza@gmail.com.

1. **Create a project.** Open https://console.cloud.google.com/projectcreate, name it `Alcanza Trade Desk`, and create it.
2. **Turn on the Gmail API.** Open https://console.cloud.google.com/apis/library/gmail.googleapis.com and click **Enable**.
3. **Set up sign-in.** Open https://console.cloud.google.com/auth/overview and click **Get started**.
   - App name: `Alcanza Trade Desk`. Support email: your Gmail.
   - Audience: **External**.
   - Contact email: your Gmail. Agree and **Create**.
4. **Add the team as test users.** In **Audience › Test users**, click **Add users** and add every Gmail that will use email in Trade Desk (start with shafeq.m.alcanza@gmail.com). Up to 100 people. Leave the app in **Testing**: publishing would need a paid Google security review.
5. **Allow Gmail access.** In **Data access › Add or remove scopes**, tick `.../auth/gmail.modify` and `.../auth/gmail.send`, then **Update** and **Save**.
6. **Create the client.** In **Clients › Create client**: type **Web application**, name `Trade Desk web`, and under **Authorised JavaScript origins** add `https://shafeqmohammed.github.io`. Click **Create** and copy the **Client ID** (it ends in `.apps.googleusercontent.com`). No client secret is needed.
7. **Paste it into Trade Desk.** Open Trade Desk in the browser, go to **Pipeline › Email**, paste the Client ID and click **Save Client ID** (admins and managers only).

## Each person

- Open **Email** and tap **Connect Gmail**. Google shows "Google hasn't verified this app": choose **Continue**, then tick **Read, compose and send emails** and allow.
- A Google sign-in lasts about an hour; after that, one tap on **Reconnect Gmail**.
- To send from the company address, add it in Gmail under **Settings › Accounts › Send mail as** (already done if you set up Gmail SMTP). Trade Desk then offers it in the **From** list and uses it by default.
- Email works in the browser version (laptop or phone). Google blocks Gmail sign-in inside the installed Android, iPhone and desktop apps, so those show an **Open in browser** button.

## New teammate

Add their Gmail under **Audience › Test users** (step 4). Nothing else changes.
