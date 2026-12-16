import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../api.dart';
import '../config.dart';
import '../store.dart';
import 'json.dart';
import 'session.dart';

const _taskName = 'royal-net-check-notices';
const _lastKey = 'royal_net_last_notice';
const _pushKey = 'royal_net_push_on';
const _channelId = 'royal_net_push';
const cachePrefix = 'rn_cache_';

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;

/// Background job (Android, used only when Firebase is not set up):
/// look for new notifications every ~15 minutes.
@pragma('vm:entry-point')
void royalNoticesDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    final site = '${inputData?['site'] ?? ''}';
    if (site.isEmpty) return true;
    try {
      await RoyalSiteMove.load();
      await RoyalNotifier.check(RoyalConfig(kind: RoyalAppKind.client, siteUrl: site));
    } catch (_) {
      // Try again next time.
    }
    return true;
  });
}

/// Phone notifications for the customer app.
///
/// With Firebase set up on the website, notifications arrive at once, even
/// when the app is closed. Without it, the app checks about every 15 minutes.
class RoyalNotifier {
  RoyalNotifier._();

  static StreamSubscription<RemoteMessage>? _onMessage;
  static StreamSubscription<RemoteMessage>? _onOpen;
  static StreamSubscription<String>? _onToken;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Bills and messages',
      channelDescription: 'Bills, reminders, payments and messages from Royal Net',
      importance: Importance.max,
      priority: Priority.high,
      icon: 'ic_stat_royal',
      color: Color(0xFFFBBF24),
    ),
    iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBadge: true, presentBanner: true),
  );

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_royal'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          _channelId,
          'Bills and messages',
          description: 'Bills, reminders, payments and messages from Royal Net',
          importance: Importance.max,
        ));
    _ready = true;
  }

  static Future<void> _show(String title, String body, {int id = 0}) async {
    await _init();
    await _plugin.show(
      id == 0 ? DateTime.now().millisecondsSinceEpoch ~/ 1000 : id,
      title,
      body,
      _details,
    );
  }

  /// Ask for permission, connect Firebase (instant) or start the background check.
  ///
  /// [onArrive] runs when a notification comes in while the app is open;
  /// [onOpen] when the customer taps a notification.
  static Future<void> start(
    RoyalAppSession session, {
    VoidCallback? onArrive,
    VoidCallback? onOpen,
  }) async {
    try {
      await _init();
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      } else if (Platform.isIOS) {
        await _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: true, sound: true);
      }
    } catch (_) {}

    final pushOn = await _startPush(session, onArrive: onArrive, onOpen: onOpen);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pushKey, pushOn);

    if (!Platform.isAndroid) return;
    try {
      await Workmanager().initialize(royalNoticesDispatcher);
      if (pushOn) {
        await Workmanager().cancelByUniqueName(_taskName);
      } else {
        await Workmanager().registerPeriodicTask(
          _taskName,
          _taskName,
          frequency: const Duration(minutes: 15),
          inputData: {'site': session.config.siteUri.toString()},
          constraints: Constraints(networkType: NetworkType.connected),
        );
      }
    } catch (_) {}
  }

  /// Firebase Cloud Messaging with the settings from the website.
  static Future<bool> _startPush(RoyalAppSession session, {VoidCallback? onArrive, VoidCallback? onOpen}) async {
    try {
      final info = await session.api.request('config');
      final p = info.o('push');
      if (p == null) return false;
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: p.s('api_key'),
            appId: p.s('app_id'),
            messagingSenderId: p.s('sender_id'),
            projectId: p.s('project_id'),
          ),
        );
      }
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(alert: true, badge: true, sound: true);
      await fm.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);

      Future<void> send(String? t) async {
        if (t == null || t.isEmpty) return;
        try {
          await session.post('me/push-token', {'token': t});
        } catch (_) {}
      }

      await send(await fm.getToken());
      await _onToken?.cancel();
      _onToken = fm.onTokenRefresh.listen(send);
      final topic = p.s('topic_all');
      if (topic.isNotEmpty) await fm.subscribeToTopic(topic);

      await _onMessage?.cancel();
      _onMessage = FirebaseMessaging.onMessage.listen((m) async {
        // App is open: Android does not show it by itself, so show it here.
        final n = m.notification;
        if (Platform.isAndroid && n != null) {
          await _show(n.title ?? 'Royal Net', n.body ?? '');
        }
        onArrive?.call();
      });
      await _onOpen?.cancel();
      _onOpen = FirebaseMessaging.onMessageOpenedApp.listen((_) => onOpen?.call());
      final first = await fm.getInitialMessage();
      if (first != null) onOpen?.call();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Stop notifications for this phone and clear saved data (logout).
  static Future<void> stop(RoyalAppSession session) async {
    try {
      if (Firebase.apps.isNotEmpty) {
        final fm = FirebaseMessaging.instance;
        final t = await fm.getToken();
        if (t != null) {
          try {
            await session.post('me/push-token/remove', {'token': t});
          } catch (_) {}
        }
        await fm.unsubscribeFromTopic('royal_net_all');
        await fm.deleteToken();
      }
    } catch (_) {}
    await _onMessage?.cancel();
    await _onOpen?.cancel();
    await _onToken?.cancel();
    try {
      if (Platform.isAndroid) await Workmanager().cancelByUniqueName(_taskName);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().toList()) {
        if (k.startsWith(cachePrefix) || k == _lastKey || k == _pushKey) await prefs.remove(k);
      }
    } catch (_) {}
  }

  /// Fetch new notifications. Without Firebase it also shows them on the phone.
  /// Returns the unread count.
  static Future<int> check(RoyalConfig config) async {
    final token = await RoyalStore(config.appParam).readToken();
    if (token == null) return 0;
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_lastKey);
    final pushOn = prefs.getBool(_pushKey) ?? false;
    final d = await RoyalApi(config).request('me/notices', query: {'since': '${last ?? 0}'}, token: token);
    final rows = d.list('notices');
    final newest = d.n('last_id');
    if (last == null) {
      await prefs.setInt(_lastKey, newest);
      return d.n('unread');
    }
    if (rows.isNotEmpty) {
      if (!pushOn) {
        for (final n in rows.reversed.take(5)) {
          await _show(n.s('title'), n.s('body'), id: n.n('id'));
        }
      }
      await prefs.setInt(_lastKey, newest);
    }
    return d.n('unread');
  }
}
