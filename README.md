# Royal Net apps (client + admin)

Two Flutter apps for Android and iPhone, both connected to the Royal Internet website:

| App | Who uses it | After login it opens |
|---|---|---|
| **Royal Net** (`client_app`) | Customers | Their account: package, bills, invoices, payments, speed test |
| **Royal Net Admin** (`admin_app`) | You and your staff | The Royal Internet admin panel: dashboard, connections, payments, invoices, more |

Login, sign up and "check your email" are the apps' own 3D royal screens.
Everything else is the website itself, so a change on the website shows in the apps right away.

## 1. Update the website first (required)

Upload **royal-internet-manager-plugin-v1.2.0.zip** in *Plugins → Add New → Upload Plugin* (replace the current version).
Version 1.2.0 adds the app connection at `/wp-json/royal-net/v1/`. Nothing else changes for the website.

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

## How it works

- `core/` – shared code: brand colours, 3D widgets (animated backdrop, crown badge, gold wordmark, glass cards, 3D buttons, package cards), the website API client and all screens.
- The app logs in through the website's API and keeps a private app token in the phone's secure storage (90 days, renewed on every use).
- The token is turned into a one-time, 2-minute sign-in link that logs the in-app browser in. The password is never stored on the phone.
- Customers can only use the client app; admin accounts can only use the admin app.
- Inside the apps the website hides the WordPress toolbar and sidebar. The admin app has its own bottom menu.
- Logging out in the app (or from the website's Log out link) removes the token on the website too.
- Payment screenshots: the upload button on the website opens the phone's gallery or camera.
- Phone, WhatsApp, email and outside links open in their own apps.
