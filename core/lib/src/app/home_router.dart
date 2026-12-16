import 'package:flutter/widgets.dart';

import '../admin/admin_home.dart';
import '../client/client_home.dart';
import '../config.dart';
import 'session.dart';

/// The signed-in home screen of this app.
Widget royalHome(RoyalConfig config, String token, {String name = ''}) {
  final session = RoyalAppSession(config: config, token: token, name: name);
  return config.isAdmin ? AdminHome(session: session) : ClientHome(session: session);
}
