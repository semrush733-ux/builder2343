# Royal Net apps (client + admin)

Two native Flutter apps for Android and iPhone. They have their own screens and code,
and use the **same database** as the Royal Internet website through the plugin's app API.

| App | Who uses it | Screens |
|---|---|---|
| **Royal Net** (`client_app`) | Customers | 3D login / sign up, Home (connection, billing cycle, amount due, router login, updates), Package (change request, pay months ahead), Bills (bill details, how to pay, send payment with screenshot), Profile (edit, password, help) |
| **Royal Net Admin** (`admin_app`) | You and your staff | Dashboard (money, requests, payments to check, 6-month chart), Connections (search, filters, every action: activate, reject, suspend, resume, cancel, record payment, add charge, change package, updates, edit details, new password), Payments (screenshot, approve / reject), Bills (mark paid / unpaid, cancel), More (add customer, reports, packages, payment accounts, settings, make due bills) |

A change made in the app shows on the website at once, and the other way round.

## 1. Update the website first (required)

Upload **royal-internet-manager-plugin-v1.4.0.zip** in *Plugins → Add New → Upload Plugin* (replace the current version).
Version 1.4.0 has the app API, notifications, daily bill reminders and bill credit. It adds the app API at `/wp-json/royal-net/v1/` (login, `me/...` for customers, `admin/...` for staff).
The website itself works as before.

## 2. Set your website address

In both `client_app/lib/app_config.dart` and `admin_app/lib/app_config.dart`:

```dart
const String siteUrl = 'https://your-domain.com/';
```

It is set to your current Hostinger address. Change it when the site moves to its own domain and build again.

## 3a. Build the APKs on GitHub (no setup on your computer)

1. Create a new **private** repository on GitHub and upload this whole folder (with the `.github` folder).
2. Open the **Actions** tab. "Build Royal Net apps" starts by itself (or press *Run workflow*).
3. After about 10 minutes, open the finished run and download
   **royal-net-client-apk** and **royal-net-admin-apk**.

The iOS job only checks that the iPhone apps build. To install on iPhones or publish on the App Store you need an Apple Developer account and a Mac (step 3b).

## 3b. Build on your own computer

Needs Flutter (stable) and Android Studio. For iPhone, a Mac with Xcode.

```bash
cd royal-net-apps
dart tool/prepare.dart client      # once: creates android/ios folders, icons, splash
dart tool/prepare.dart admin
cd client_app && flutter build apk --release      # Android
cd client_app && flutter build ipa                # iPhone (Mac only, signing in Xcode)
```

APK: `client_app/build/app/outputs/flutter-apk/app-release.apk` (same for `admin_app`).

The APK is signed with Flutter's test key, so you can install and share it directly.
For Google Play, make your own upload key first (Flutter docs: "Build and release an Android app").

## Notifications and reminders

- Customers get notifications in the app (bell icon) and on the phone: new bills, payment confirmed / not confirmed, bills on credit, and messages from you.
- Daily bill reminders start **5 days before the due date** (change it in Settings) and continue every day until the bill is paid; at most one a day. They can also be emailed.
- Admin app: More → Send notification (all customers or one customer), More → Send today's bill reminders, and on a connection: Bill reminder / Notify.
- Without Firebase the customer app checks for new notifications about every 15 minutes in the background (Android) and whenever it is opened. Firebase can be added later for instant delivery.

## Bill credit

An unpaid bill can be put **on credit** till a date (admin app: open the bill → Give credit; website: Bills → Give credit). The connection is not suspended for that bill until then, the customer is told, and reminders follow the credit date.

## App signing

APKs are signed with the Royal Net key from the GitHub secrets `ROYALNET_KEYSTORE_BASE64`, `ROYALNET_KEYSTORE_PASSWORD`, `ROYALNET_KEY_ALIAS`, `ROYALNET_KEY_PASSWORD`. Keep the key file safe: updates only install over the old app when they are signed with the same key.

## How it works

- `core/` – shared code: brand colours, 3D widgets, the API client, and all screens (`lib/src/client`, `lib/src/admin`).
- The apps log in through the website's API and keep a private app token in the phone's secure storage (90 days, renewed while used). The password is never stored on the phone.
- Every screen loads its data from the API with that token (header `X-Royal-Token`). The API calls the plugin's own billing, payment and connection code, so the rules are the same as on the website.
- Customers can only use the client app; admin accounts can only use the admin app.
- Payment screenshots are taken from the gallery or camera and uploaded to the same private folder the website uses.
- The speed test opens the website's speed test page inside the app.
