# Alcanza Trade Desk for iPhone and iPad (v1.7.1)

The same Trade Desk as the web, desktop and Android apps, wrapped as a native iOS app. It signs in to the same Supabase project, so every phone sees the same data.

iPhone apps can only be built on a Mac with Xcode. Apple doesn't allow installing them any other way.

## What you need
- A Mac with **Xcode 15 or newer** (free from the Mac App Store).
- An **Apple ID**. A free one works for your own iPhone. To give the app to your team you need the **Apple Developer Program** ($99 a year).

## Put it on your own iPhone (free Apple ID)
1. Unzip `Alcanza-Trade-Desk-iOS-1.7.1.zip` and double-click `AlcanzaTradeDesk.xcodeproj`.
2. In Xcode, click **AlcanzaTradeDesk** at the top of the left list, then the **Signing & Capabilities** tab.
3. Under **Team**, choose your Apple ID. If it isn't there, pick **Add an Account…** and sign in.
4. If Xcode says the bundle identifier is taken, change it to something of your own, such as `com.alcanzaglobalexim.tradedesk.shafeq`.
5. Plug in your iPhone with a cable and unlock it. Choose it from the device menu at the top of Xcode.
6. Press **▶ Run**. The first time, the iPhone asks you to trust the developer: go to **Settings › General › VPN & Device Management**, tap your Apple ID and tap **Trust**. On iOS 16 and newer also turn on **Settings › Privacy & Security › Developer Mode**.

With a free Apple ID the app stops opening after 7 days. Plug the phone in and press Run again to renew it.

## Give it to the team (paid developer account)
1. Choose your company team under **Signing & Capabilities**.
2. Choose **Any iOS Device (arm64)** at the top, then **Product › Archive**.
3. In the Organizer window, click **Distribute App › App Store Connect › Upload**.
4. In App Store Connect, open the app's **TestFlight** tab and invite your team by email. They install it with Apple's TestFlight app.

## Updating the app after the web app changes
Run `sh update-web.sh` in this folder. It copies `../supabase/index.html`, `config.js` and `vendor/` into `AlcanzaTradeDesk/web/`. Then raise the **Version** and **Build** numbers in Xcode and Run or Archive again.

## How it works
- `AlcanzaTradeDesk/web/` holds the app's pages, loaded from the phone itself. Only data goes over the internet, to Supabase.
- `WebViewController.swift`:
  - Keeps you signed in between launches.
  - Opens websites, WhatsApp, email and phone links in the right iPhone app.
  - **Send quote** and exported CSV files open the iPhone share sheet, so you can send them by WhatsApp or Mail or save them to Files.
  - **Print** uses AirPrint, or saves the document as a PDF.
- The link `alcanzadesk://open#enquiries` opens the app on the Enquiries screen.
- Bundle ID: `com.alcanzaglobalexim.tradedesk`. Minimum iOS 15. Runs on iPhone and iPad.
