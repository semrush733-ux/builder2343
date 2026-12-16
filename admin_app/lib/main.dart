import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:royal_core/royal_core.dart';

import 'app_config.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF040A22),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const RoyalNetApp());
}

class RoyalNetApp extends StatelessWidget {
  const RoyalNetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Royal Net Admin',
      debugShowCheckedModeBanner: false,
      theme: royalTheme(),
      home: const BootScreen(config: appConfig),
    );
  }
}
