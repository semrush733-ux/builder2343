#!/usr/bin/env node
/*
 * BWP Billing - applies the few project-level settings that cannot live in the plugin.
 * Runs after "cap sync" (npm run sync / npm run setup). Every step is idempotent and only
 * edits a file when the expected text is found; otherwise it prints what to do by hand.
 *
 * Android (android/)
 *   - AndroidManifest.xml : allowBackup=false, App Links intent filter for the allowed hosts
 *   - app/build.gradle    : loads app/bwp-signing.gradle (release signing from keystore.properties),
 *                           version name from package.json, version code from $BUILD_NUMBER (CI)
 *   - styles.xml          : splash background colour on Android 12+
 *   - .gitignore          : keystore files are never committed
 *
 * iOS (ios/App/)
 *   - Info.plist : camera / photo library / Face ID usage texts, downloaded files visible in the
 *                  Files app, export-compliance flag (standard HTTPS only), home-screen quick actions
 *   - SceneDelegate.swift : hands home-screen quick actions to the BwpNative plugin
 *   - project.pbxproj     : version from package.json, build number from $BUILD_NUMBER (CI)
 */
import { existsSync, readFileSync, writeFileSync, copyFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const app = JSON.parse(readFileSync(join(root, 'src', 'app-config.json'), 'utf8'));
const hosts = Array.isArray(app.allowedHosts) && app.allowedHosts.length ? app.allowedHosts : ['bill.bwpexperts.com'];
const background = /^#[0-9a-f]{6}$/i.test(app.backgroundColor || '') ? app.backgroundColor : '#FFFFFF';
const xml = (text) => String(text).replace(/[<>&]/g, (c) => ({ '<': '&lt;', '>': '&gt;', '&': '&amp;' }[c]));
const appName = xml(app.appName || 'this app');
const pkg = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
const version = /^\d+\.\d+(\.\d+)?$/.test(pkg.version || '') ? pkg.version : '1.0.0';
// Set by the CI workflows (GitHub run number), so every build has a higher number than the last.
const buildNumber = /^\d{1,9}$/.test(process.env.BUILD_NUMBER || '') ? String(Number(process.env.BUILD_NUMBER)) : '';
const appId = /^[a-zA-Z][\w]*(\.[a-zA-Z][\w]*)+$/.test(app.appId || '') ? app.appId : 'com.bwpexperts.billing';

/** Home-screen quick actions from app-config.json ("path" is relative to the site of homeUrl). */
function quickActions() {
  const list = Array.isArray(app.quickActions) ? app.quickActions : [];
  const result = [];
  for (const action of list) {
    const id = String((action && action.id) || '').toLowerCase().replace(/[^a-z0-9-]/g, '');
    const title = String((action && action.title) || '').trim();
    if (!id || !title || result.length >= 4) continue;
    let url = '';
    if (id !== 'settings') {
      try {
        url = action.path ? new URL(String(action.path), app.homeUrl).href : String(action.url || '');
      } catch (e) {
        url = '';
      }
      if (!url.startsWith('https://')) continue;
    }
    result.push({ id, title, url, icon: String(action.icon || '') });
  }
  return result;
}

const done = [];
const manual = [];
const read = (file) => readFileSync(file, 'utf8');
const write = (file, text) => writeFileSync(file, text);

function configureAndroid() {
  const android = join(root, 'android');
  if (!existsSync(android)) {
    console.log('android/ not found - skipping Android configuration.');
    return;
  }

  // --- AndroidManifest.xml
  const manifestFile = join(android, 'app', 'src', 'main', 'AndroidManifest.xml');
  if (existsSync(manifestFile)) {
    let manifest = read(manifestFile);
    const before = manifest;

    if (manifest.includes('android:allowBackup="true"')) {
      // Login cookies must not be copied to cloud backups / other devices.
      manifest = manifest.replace('android:allowBackup="true"', 'android:allowBackup="false"');
      done.push('AndroidManifest: allowBackup set to false');
    } else if (!manifest.includes('android:allowBackup="false"')) {
      manual.push('AndroidManifest.xml: add android:allowBackup="false" to <application>.');
    }

    const marker = '<!-- BWP deep links';
    const markerEnd = '<!-- /BWP deep links -->';
    const dataTags = hosts.map((host) => `                <data android:scheme="https" android:host="${host}" />`).join('\n');
    const filter = [
      `            ${marker}: open https links of the billing site inside the app (see docs/DEEP_LINKS.md) -->`,
      '            <intent-filter android:autoVerify="true">',
      '                <action android:name="android.intent.action.VIEW" />',
      '                <category android:name="android.intent.category.DEFAULT" />',
      '                <category android:name="android.intent.category.BROWSABLE" />',
      dataTags,
      '            </intent-filter>',
      `            ${markerEnd}`,
    ].join('\n');
    if (manifest.includes(marker) && manifest.includes(markerEnd)) {
      const start = manifest.lastIndexOf('\n', manifest.indexOf(marker)) + 1;
      const end = manifest.indexOf(markerEnd) + markerEnd.length;
      manifest = manifest.slice(0, start) + filter + manifest.slice(end);
    } else if (/android:name="[\w.]*\.?MainActivity"/.test(manifest) && manifest.includes('</activity>')) {
      const at = manifest.indexOf('</activity>');
      const lineStart = manifest.lastIndexOf('\n', at) + 1;
      manifest = manifest.slice(0, lineStart) + filter + '\n' + manifest.slice(lineStart);
      done.push('AndroidManifest: App Links intent filter added');
    } else {
      manual.push('AndroidManifest.xml: MainActivity not found - add the App Links intent filter from docs/DEEP_LINKS.md.');
    }

    if (manifest !== before) write(manifestFile, manifest);
  } else {
    manual.push('android/app/src/main/AndroidManifest.xml not found.');
  }

  // --- release signing
  const signingSource = join(root, 'native-config', 'android', 'bwp-signing.gradle');
  const appDir = join(android, 'app');
  const gradleFile = join(appDir, 'build.gradle');
  if (existsSync(gradleFile)) {
    copyFileSync(signingSource, join(appDir, 'bwp-signing.gradle'));
    let gradle = read(gradleFile);
    const original = gradle;
    if (!gradle.includes('bwp-signing.gradle')) {
      gradle = gradle.replace(/\s*$/, '\n') + "\n// BWP Billing: release signing from android/keystore.properties (never committed)\napply from: 'bwp-signing.gradle'\n";
      done.push('app/build.gradle: release signing hook added');
    }
    // Version shown in the app settings and in the phone's app info.
    gradle = gradle.replace(/versionName\s+"[^"]*"/, `versionName "${version}"`);
    if (buildNumber) {
      gradle = gradle.replace(/versionCode\s+\d+/, `versionCode ${buildNumber}`);
    }
    if (gradle !== original) {
      write(gradleFile, gradle);
      done.push(`app/build.gradle: version ${version}${buildNumber ? ` (build ${buildNumber})` : ''}`);
    }
  } else {
    manual.push('android/app/build.gradle not found (Kotlin DSL project?) - add release signing by hand, see README.');
  }
  copyFileSync(join(root, 'native-config', 'android', 'keystore.properties.example'), join(android, 'keystore.properties.example'));

  // --- splash background (Android 12+ system splash)
  const stylesFile = join(appDir, 'src', 'main', 'res', 'values', 'styles.xml');
  if (existsSync(stylesFile)) {
    let styles = read(stylesFile);
    const launch = /(<style name="AppTheme\.NoActionBarLaunch" parent="Theme\.SplashScreen">)([\s\S]*?)(\n\s*<\/style>)/;
    const item = `<item name="windowSplashScreenBackground">${background}</item>`;
    if (styles.includes('windowSplashScreenBackground')) {
      styles = styles.replace(/<item name="windowSplashScreenBackground">[^<]*<\/item>/, item);
      write(stylesFile, styles);
    } else if (launch.test(styles)) {
      styles = styles.replace(launch, (all, open, body, close) => `${open}${body}\n        ${item}${close}`);
      write(stylesFile, styles);
      done.push('styles.xml: splash background colour set');
    }
  }

  // --- never commit signing material
  const ignoreFile = join(android, '.gitignore');
  const ignoreLines = ['keystore.properties', '*.jks', '*.keystore'];
  let ignore = existsSync(ignoreFile) ? read(ignoreFile) : '';
  const missing = ignoreLines.filter((line) => !ignore.split(/\r?\n/).includes(line));
  if (missing.length) {
    ignore = ignore.replace(/\s*$/, '\n') + '\n# BWP Billing: signing keys stay out of source control\n' + missing.join('\n') + '\n';
    write(ignoreFile, ignore);
    done.push('android/.gitignore: keystore files ignored');
  }
}

const QUICK_ACTION_SYMBOLS = { plus: 'plus.circle', bell: 'bell', search: 'magnifyingglass', settings: 'gearshape', home: 'house' };

/** UIApplicationShortcutItems for Info.plist, or '' when there are none. */
function quickActionsPlist() {
  const items = quickActions().map((action) => [
    '\t\t<dict>',
    '\t\t\t<key>UIApplicationShortcutItemType</key>',
    `\t\t\t<string>${xml(appId)}.${action.id}</string>`,
    '\t\t\t<key>UIApplicationShortcutItemTitle</key>',
    `\t\t\t<string>${xml(action.title)}</string>`,
    '\t\t\t<key>UIApplicationShortcutItemIconSymbolName</key>',
    `\t\t\t<string>${QUICK_ACTION_SYMBOLS[action.icon] || 'arrow.up.right.square'}</string>`,
    '\t\t\t<key>UIApplicationShortcutItemUserInfo</key>',
    '\t\t\t<dict>',
    '\t\t\t\t<key>url</key>',
    `\t\t\t\t<string>${xml(action.url)}</string>`,
    '\t\t\t</dict>',
    '\t\t</dict>',
  ].join('\n'));
  return items.length ? `<key>UIApplicationShortcutItems</key>\n\t<array>\n${items.join('\n')}\n\t</array>` : '';
}

function configureIos() {
  const appDir = join(root, 'ios', 'App', 'App');
  const plistFile = join(appDir, 'Info.plist');
  if (!existsSync(plistFile)) {
    console.log('ios/App/App/Info.plist not found - skipping iOS configuration.');
    return;
  }
  let plist = read(plistFile);
  const original = plist;
  const entries = [
    ['NSCameraUsageDescription', `<string>Take a photo to attach it in ${appName}.</string>`],
    ['NSPhotoLibraryUsageDescription', `<string>Choose a photo or document to attach it in ${appName}.</string>`],
    ['NSPhotoLibraryAddUsageDescription', `<string>Save images and documents from ${appName} to your photo library.</string>`],
    ['NSMicrophoneUsageDescription', `<string>Used only if you record a video to attach in ${appName}.</string>`],
    // Required by iOS before the app lock may use Face ID.
    ['NSFaceIDUsageDescription', `<string>Unlock ${appName} with Face ID.</string>`],
    ['UIFileSharingEnabled', '<true/>'],
    ['LSSupportsOpeningDocumentsInPlace', '<true/>'],
    ['ITSAppUsesNonExemptEncryption', '<false/>'],
  ];
  const additions = entries
    .filter(([key]) => !plist.includes(`<key>${key}</key>`))
    .map(([key, value]) => `\t<key>${key}</key>\n\t${value}`);
  if (additions.length) {
    const end = plist.lastIndexOf('</dict>');
    if (end === -1) {
      manual.push('Info.plist: could not find the closing </dict> - add the usage descriptions by hand (README, iOS section).');
    } else {
      plist = plist.slice(0, end) + additions.join('\n') + '\n' + plist.slice(end);
      done.push(`Info.plist: ${additions.length} entr${additions.length === 1 ? 'y' : 'ies'} added`);
    }
  }

  // Home-screen quick actions (long-press the app icon). Replaced on every run.
  const shortcuts = quickActionsPlist();
  const existing = /<key>UIApplicationShortcutItems<\/key>\s*<array>[\s\S]*?<\/array>/;
  if (existing.test(plist)) {
    plist = plist.replace(existing, shortcuts);
  } else if (shortcuts) {
    const end = plist.lastIndexOf('</dict>');
    if (end !== -1) {
      plist = plist.slice(0, end) + '\t' + shortcuts + '\n' + plist.slice(end);
      done.push('Info.plist: home-screen quick actions added');
    }
  }
  if (plist !== original) write(plistFile, plist);

  connectQuickActions(appDir);

  // Version shown in the app settings and in the App Store / TestFlight.
  const pbxFile = join(root, 'ios', 'App', 'App.xcodeproj', 'project.pbxproj');
  if (existsSync(pbxFile)) {
    let pbx = read(pbxFile);
    const before = pbx;
    pbx = pbx.replace(/MARKETING_VERSION = [^;]+;/g, `MARKETING_VERSION = ${version};`);
    if (buildNumber) {
      pbx = pbx.replace(/CURRENT_PROJECT_VERSION = [^;]+;/g, `CURRENT_PROJECT_VERSION = ${buildNumber};`);
    }
    if (pbx !== before) {
      write(pbxFile, pbx);
      done.push(`project.pbxproj: version ${version}${buildNumber ? ` (build ${buildNumber})` : ''}`);
    }
  }
}

/**
 * Quick actions arrive in the SceneDelegate (or, in projects without scenes, the AppDelegate),
 * which the plugin cannot reach. These few lines pass them on as a notification that the
 * BwpNative plugin listens to ("BwpQuickAction").
 */
function connectQuickActions(appDir) {
  const marker = 'BWP Billing: home-screen quick action';
  const post = 'NotificationCenter.default.post(name: Notification.Name("BwpQuickAction"), object: nil, userInfo: ["type": item.type, "url": item.userInfo?["url"] as? String ?? ""])';
  const handler = (signature) => [
    '',
    `    // ${marker} while the app is running (added by scripts/configure-native.mjs).`,
    `    ${signature} {`,
    '        let item = shortcutItem',
    `        ${post}`,
    '        completionHandler(true)',
    '    }',
    '',
  ].join('\n');

  const sceneFile = join(appDir, 'SceneDelegate.swift');
  if (existsSync(sceneFile)) {
    let scene = read(sceneFile);
    if (scene.includes(marker)) return;
    const anchor = /([ \t]*SceneDelegateProxy\.shared\.scene\(scene, willConnectTo: session, options: connectionOptions\)\r?\n)/;
    if (!anchor.test(scene) || scene.lastIndexOf('}') === -1) {
      manual.push('SceneDelegate.swift: layout not recognised - home-screen quick actions will not open their pages.');
      return;
    }
    scene = scene.replace(anchor, (line) => line + [
      `        // ${marker} that started the app (added by scripts/configure-native.mjs).`,
      '        if let item = connectionOptions.shortcutItem {',
      `            ${post}`,
      '        }',
      '',
    ].join('\n'));
    const end = scene.lastIndexOf('}');
    scene = scene.slice(0, end) + handler(
      'func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void)'
    ) + scene.slice(end);
    write(sceneFile, scene);
    done.push('SceneDelegate.swift: home-screen quick actions connected');
    return;
  }

  const delegateFile = join(appDir, 'AppDelegate.swift');
  if (existsSync(delegateFile)) {
    let delegate = read(delegateFile);
    if (delegate.includes(marker)) return;
    const end = delegate.lastIndexOf('}');
    if (end === -1) return;
    delegate = delegate.slice(0, end) + handler(
      'func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void)'
    ) + delegate.slice(end);
    write(delegateFile, delegate);
    done.push('AppDelegate.swift: home-screen quick actions connected');
  }
}

configureAndroid();
configureIos();

console.log(done.length ? `\nNative configuration applied:\n  - ${done.join('\n  - ')}` : '\nNative configuration is already up to date.');
if (manual.length) {
  console.warn(`\nPlease check by hand:\n  - ${manual.join('\n  - ')}`);
}
