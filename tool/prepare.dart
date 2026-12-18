// Prepares an app folder for building: creates the Android and iOS projects,
// sets the app name and permissions, then makes the icons and splash screen.
//
// From the royal-net-apps folder:
//   dart tool/prepare.dart client
//   dart tool/prepare.dart admin
//
// Safe to run again: it only adds what is missing.

import 'dart:io';

const _apps = {
  'client': ('client_app', 'royal_net_client', 'Royal Net'),
  'admin': ('admin_app', 'royal_net_admin', 'Royal Net Admin'),
};

Future<void> main(List<String> args) async {
  if (args.isEmpty || !_apps.containsKey(args.first)) {
    stderr.writeln('Usage: dart tool/prepare.dart client|admin');
    exit(64);
  }
  final (folder, package, label) = _apps[args.first]!;
  final root = File.fromUri(Platform.script).parent.parent.path;
  final dir = Directory('$root${Platform.pathSeparator}$folder');

  if (!Directory('${dir.path}/android').existsSync() || !Directory('${dir.path}/ios').existsSync()) {
    await _run('flutter', ['create', '--org', 'pk.royalnet', '--project-name', package, '--platforms', 'android,ios', '.'], dir);
    final sample = File('${dir.path}/test/widget_test.dart');
    if (sample.existsSync()) sample.deleteSync();
  }

  _patchAndroid(dir, label);
  _patchSigning(dir);
  _patchDesugaring(dir);
  _patchSdk(dir);
  _addNotificationIcon(root, dir);
  _addWhatsAppBridge(dir);
  _patchIos(dir, label);

  await _run('flutter', ['pub', 'get'], dir);
  await _run('dart', ['run', 'flutter_launcher_icons'], dir);
  await _run('dart', ['run', 'flutter_native_splash:create'], dir);
  stdout.writeln('\n$label is ready. Build it with:  cd $folder  then  flutter build apk --release');
}

void _patchAndroid(Directory dir, String label) {
  final f = File('${dir.path}/android/app/src/main/AndroidManifest.xml');
  var s = f.readAsStringSync();
  if (!s.contains('android.permission.POST_NOTIFICATIONS')) {
    s = s.replaceFirst('<application', '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n    <application');
  }
  if (!s.contains('android.permission.INTERNET')) {
    s = s.replaceFirst('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application');
  }
  s = s.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="$label"');
  f.writeAsStringSync(s);
  stdout.writeln('Android: name "$label", internet permission set.');
}

/// Release signing: uses android/key.properties when it exists (written by the
/// build from the GitHub secrets), otherwise Flutter's debug key.
void _patchSigning(Directory dir) {
  final f = File('${dir.path}/android/app/build.gradle.kts');
  if (!f.existsSync()) return;
  var s = f.readAsStringSync();
  if (s.contains('keystorePropertiesFile')) return;
  s = 'import java.io.FileInputStream\nimport java.util.Properties\n\n$s';
  s = s.replaceFirst(
    'android {',
    'val keystoreProperties = Properties()\n'
        'val keystorePropertiesFile = rootProject.file("key.properties")\n'
        'if (keystorePropertiesFile.exists()) {\n'
        '    keystoreProperties.load(FileInputStream(keystorePropertiesFile))\n'
        '}\n\n'
        'android {',
  );
  s = s.replaceFirst(
    RegExp(r'\n(\s*)buildTypes \{'),
    '\n    signingConfigs {\n'
        '        create("release") {\n'
        '            keyAlias = keystoreProperties["keyAlias"] as String?\n'
        '            keyPassword = keystoreProperties["keyPassword"] as String?\n'
        '            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }\n'
        '            storePassword = keystoreProperties["storePassword"] as String?\n'
        '        }\n'
        '    }\n\n'
        '    buildTypes {',
  );
  s = s.replaceFirst(
    'signingConfig = signingConfigs.getByName("debug")',
    'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
  );
  f.writeAsStringSync(s);
  stdout.writeln('Android: release signing ready (used when key.properties exists).');
}

/// flutter_local_notifications needs Java 8+ library desugaring.
/// Google Play needs new apps to target Android 16 (API 36) or newer.
void _patchSdk(Directory dir) {
  final f = File('${dir.path}/android/app/build.gradle.kts');
  if (!f.existsSync()) return;
  var s = f.readAsStringSync();
  s = s.replaceFirst('compileSdk = flutter.compileSdkVersion', 'compileSdk = maxOf(flutter.compileSdkVersion, 36)');
  s = s.replaceFirst('targetSdk = flutter.targetSdkVersion', 'targetSdk = maxOf(flutter.targetSdkVersion, 36)');
  f.writeAsStringSync(s);
  stdout.writeln('Android: target API 36 or newer.');
}

void _patchDesugaring(Directory dir) {
  final f = File('${dir.path}/android/app/build.gradle.kts');
  if (!f.existsSync()) return;
  var s = f.readAsStringSync();
  if (s.contains('isCoreLibraryDesugaringEnabled')) return;
  s = s.replaceFirst('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true');
  s = '$s\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n';
  f.writeAsStringSync(s);
  stdout.writeln('Android: library desugaring on (for notifications).');
}

/// Small white status-bar icon for notifications, and Firebase defaults.
void _addNotificationIcon(String root, Directory dir) {
  for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
    final src = File('$root/tool/notif_icon/$d.png');
    if (!src.existsSync()) continue;
    final out = Directory('${dir.path}/android/app/src/main/res/drawable-$d')..createSync(recursive: true);
    src.copySync('${out.path}/ic_stat_royal.png');
  }
  final f = File('${dir.path}/android/app/src/main/AndroidManifest.xml');
  var s = f.readAsStringSync();
  if (!s.contains('default_notification_icon')) {
    s = s.replaceFirst(
      '</application>',
      '    <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="@drawable/ic_stat_royal"/>\n'
          '        <meta-data android:name="com.google.firebase.messaging.default_notification_color" android:resource="@color/royal_gold"/>\n'
          '        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="royal_net_push"/>\n'
          '    </application>',
    );
    f.writeAsStringSync(s);
  }
  final colors = File('${dir.path}/android/app/src/main/res/values/royal_colors.xml');
  colors.parent.createSync(recursive: true);
  colors.writeAsStringSync('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="royal_gold">#FBBF24</color>\n</resources>\n');
  stdout.writeln('Android: notification icon and Firebase defaults set.');
}

/// Native code that opens WhatsApp straight in the customer's chat with the
/// bill picture and the message (channel "royal_net/whatsapp").
void _addWhatsAppBridge(Directory dir) {
  final kt = Directory('${dir.path}/android/app/src/main/kotlin')
      .listSync(recursive: true)
      .whereType<File>()
      .firstWhere((f) => f.path.endsWith('MainActivity.kt'));
  final pkg = RegExp(r'^package\s+([\w.]+)', multiLine: true).firstMatch(kt.readAsStringSync())!.group(1)!;
  kt.writeAsStringSync(_mainActivity.replaceAll('__PKG__', pkg));
  final xml = File('${dir.path}/android/app/src/main/res/xml/rn_file_paths.xml');
  xml.parent.createSync(recursive: true);
  xml.writeAsStringSync('<?xml version="1.0" encoding="utf-8"?>\n<paths>\n    <cache-path name="rn_cache" path="."/>\n</paths>\n');
  final f = File('${dir.path}/android/app/src/main/AndroidManifest.xml');
  var s = f.readAsStringSync();
  if (!s.contains('.rn_files')) {
    s = s.replaceFirst(
      '</application>',
      '    <provider android:name=".RnFileProvider" android:authorities="\${applicationId}.rn_files" android:exported="false" android:grantUriPermissions="true">\n'
          '            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/rn_file_paths"/>\n'
          '        </provider>\n'
          '    </application>',
    );
    const wa = '<package android:name="com.whatsapp"/>\n        <package android:name="com.whatsapp.w4b"/>';
    s = s.contains('<queries>')
        ? s.replaceFirst('<queries>', '<queries>\n        $wa')
        : s.replaceFirst('</manifest>', '    <queries>\n        $wa\n    </queries>\n</manifest>');
    f.writeAsStringSync(s);
  }
  final g = File('${dir.path}/android/app/build.gradle.kts');
  if (g.existsSync() && !g.readAsStringSync().contains('androidx.core:core')) {
    g.writeAsStringSync('${g.readAsStringSync()}\ndependencies {\n    implementation("androidx.core:core:1.13.1")\n}\n');
  }
  stdout.writeln('Android: WhatsApp bill sending ready.');
}

const _mainActivity = r'''
package __PKG__

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class RnFileProvider : FileProvider()

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "royal_net/whatsapp").setMethodCallHandler { call, result ->
            if (call.method != "sendImage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val phone = call.argument<String>("phone") ?: ""
            val path = call.argument<String>("path") ?: ""
            val text = call.argument<String>("text") ?: ""
            try {
                val uri = FileProvider.getUriForFile(this, packageName + ".rn_files", File(path))
                for (app in listOf("com.whatsapp", "com.whatsapp.w4b")) {
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "image/png"
                        setPackage(app)
                        putExtra(Intent.EXTRA_STREAM, uri)
                        putExtra(Intent.EXTRA_TEXT, text)
                        if (phone.isNotEmpty()) putExtra("jid", phone + "@s.whatsapp.net")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    try {
                        startActivity(intent)
                        result.success(app)
                        return@setMethodCallHandler
                    } catch (e: ActivityNotFoundException) {
                        // Try the next WhatsApp.
                    }
                }
                result.success(null)
            } catch (e: Exception) {
                result.error("failed", e.message, null)
            }
        }
    }
}
''';

void _patchIos(Directory dir, String label) {
  final f = File('${dir.path}/ios/Runner/Info.plist');
  var s = f.readAsStringSync();
  s = s.replaceFirst(
    RegExp(r'<key>CFBundleDisplayName</key>\s*<string>[^<]*</string>'),
    '<key>CFBundleDisplayName</key>\n\t<string>$label</string>',
  );
  const extra = {
    'NSPhotoLibraryUsageDescription': 'Choose a payment screenshot to upload to your account.',
    'NSCameraUsageDescription': 'Take a photo of your payment receipt to upload it.',
  };
  extra.forEach((key, text) {
    if (!s.contains('<key>$key</key>')) {
      final end = s.lastIndexOf('</dict>');
      s = '${s.substring(0, end)}\t<key>$key</key>\n\t<string>$text</string>\n${s.substring(end)}';
    }
  });
  f.writeAsStringSync(s);
  stdout.writeln('iOS: name "$label", photo and camera notes set.');
}

Future<void> _run(String cmd, List<String> args, Directory dir) async {
  stdout.writeln('\n> $cmd ${args.join(' ')}');
  final p = await Process.start(cmd, args, workingDirectory: dir.path, runInShell: true, mode: ProcessStartMode.inheritStdio);
  final code = await p.exitCode;
  if (code != 0) {
    stderr.writeln('"$cmd ${args.join(' ')}" failed (exit code $code).');
    exit(code);
  }
}
