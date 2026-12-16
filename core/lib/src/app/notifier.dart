import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../api.dart';
import '../config.dart';
import '../store.dart';
import 'json.dart';

const _taskName = 'royal-net-check-notices';
const _lastKey = 'royal_net_last_notice';

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;

/// Background job (Android): look for new notifications every ~15 minutes.
@pragma('vm:entry-point')
void royalNoticesDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    final site = '${inputData?['site'] ?? ''}';
    if (site.isEmpty) return true;
    try {
      await RoyalNotifier.check(RoyalConfig(kind: RoyalAppKind.client, siteUrl: site));
    } catch (_) {
      // Try again next time.
    }
    return true;
  });
}

/// Shows Royal Net notifications on the phone.
class RoyalNotifier {
  RoyalNotifier._();

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  /// Ask for permission and start the background check (customer app).
  static Future<void> start(RoyalConfig config) async {
    try {
      await _init();
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
        await Workmanager().initialize(royalNoticesDispatcher);
        await Workmanager().registerPeriodicTask(
          _taskName,
          _taskName,
          frequency: const Duration(minutes: 15),
          inputData: {'site': config.siteUrl},
          constraints: Constraints(networkType: NetworkType.connected),
        );
      } else if (Platform.isIOS) {
        await _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: true, sound: true);
      }
    } catch (_) {
      // Notifications are a bonus; the app works without them.
    }
  }

  /// Stop background checks (after logout).
  static Future<void> stop() async {
    try {
      if (Platform.isAndroid) await Workmanager().cancelByUniqueName(_taskName);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_lastKey);
    } catch (_) {}
  }

  /// Fetch new notifications and show them. Returns the unread count.
  static Future<int> check(RoyalConfig config) async {
    final token = await RoyalStore(config.appParam).readToken();
    if (token == null) return 0;
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_lastKey);
    final api = RoyalApi(config);
    final d = await api.request('me/notices', query: {'since': '${last ?? 0}'}, token: token);
    final rows = d.list('notices');
    final newest = d.n('last_id');
    if (last == null) {
      // First run: do not replay old notifications.
      await prefs.setInt(_lastKey, newest);
      return d.n('unread');
    }
    if (rows.isNotEmpty) {
      await _init();
      for (final n in rows.reversed.take(5)) {
        await _plugin.show(
          n.n('id'),
          n.s('title'),
          n.s('body'),
          NotificationDetails(
            android: AndroidNotificationDetails(
              'royal_net_${n.s('type') == 'message' ? 'messages' : 'bills'}',
              n.s('type') == 'message' ? 'Messages' : 'Bills and payments',
              importance: Importance.high,
              priority: Priority.high,
              styleInformation: BigTextStyleInformation(n.s('body')),
              color: const Color(0xFFFBBF24),
            ),
            iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBadge: true),
          ),
          payload: '${n.n('invoice_id')}',
        );
      }
      await prefs.setInt(_lastKey, newest);
    }
    return d.n('unread');
  }
}
