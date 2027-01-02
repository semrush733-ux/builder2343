import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'backend.dart';
import 'config.dart';
import 'desktop.dart';
import 'window_mode.dart';
import 'input_mode.dart';
import 'screens/device.dart';
import 'screens/intro.dart';
import 'start.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart' show SnowFall, snowVisible;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  InputMode.init();
  await Store.init();
  await Backend.init();
  // Keep memory low on TV sticks with 1 GB of RAM.
  PaintingBinding.instance.imageCache.maximumSize = 300;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;
  // The remote is the main input: always show which element has focus.
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  if (!_desktop) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky).catchError((Object _) {}));
    try {
      await SystemChrome.setPreferredOrientations(
          const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }
  runApp(const B1GApp());
}

/// Windows: keyboard and mouse stand in for the remote. Esc (and the mouse's back button) is the
/// remote's Back; F11 or Alt+Enter switches between full screen and a window.
bool get _desktop => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

class _BackIntent extends Intent {
  const _BackIntent();
}

class _FullScreenIntent extends Intent {
  const _FullScreenIntent();
}

void _back() => navigatorKey.currentState?.maybePop();

final Map<ShortcutActivator, Intent>? _desktopShortcuts = _desktop
    ? {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.escape): const _BackIntent(),
        const SingleActivator(LogicalKeyboardKey.browserBack): const _BackIntent(),
        const SingleActivator(LogicalKeyboardKey.f11): const _FullScreenIntent(),
        const SingleActivator(LogicalKeyboardKey.enter, alt: true): const _FullScreenIntent(),
      }
    : null;

final Map<Type, Action<Intent>>? _desktopActions = _desktop
    ? {
        ...WidgetsApp.defaultActions,
        _BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) {
          _back();
          return null;
        }),
        _FullScreenIntent: CallbackAction<_FullScreenIntent>(onInvoke: (_) {
          unawaited(WindowMode.toggle());
          return null;
        }),
      }
    : null;

class B1GApp extends StatelessWidget {
  const B1GApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      navigatorKey: navigatorKey,
      navigatorObservers: _desktop ? [DesktopNavObserver()] : const [],
      shortcuts: _desktopShortcuts,
      actions: _desktopActions,
      // Any touch switches the player to touch controls; any key switches back to remote hints.
      // AppGate checks the licence and looks for app updates, whatever screen is open.
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          InputMode.remote = false;
          if (_desktop && (e.buttons & kBackMouseButton) != 0) _back();
        },
        child: _frame(Stack(
          fit: StackFit.expand,
          children: [
            AppGate(child: child ?? const SizedBox()),
            // Gentle snow over the whole screen of every page except the video player.
            ValueListenableBuilder<bool>(
              valueListenable: snowVisible,
              builder: (_, on, __) => on ? const SnowFall() : const SizedBox.shrink(),
            ),
          ],
        )),
      ),
      // Start animation with its sound, then the app.
      home: IntroGate(next: Backend.allowed ? startScreen() : const ActivationScreen()),
    );
  }
}

/// Windows: the picture scales with the window and has Back / minimise buttons on top.
Widget _frame(Widget app) => _desktop ? DesktopFrame(child: app) : app;
