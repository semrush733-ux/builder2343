import 'package:flutter/material.dart';

import '../widgets/royal_background.dart';
import '../app/ricons.dart';

/// Scrollable page on the royal backdrop, centred and width-limited for tablets.
class AuthLayout extends StatelessWidget {
  const AuthLayout({super.key, required this.children, this.onBack});

  final List<Widget> children;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: RoyalBackground(
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ),
              if (onBack != null)
                Positioned(
                  left: 4,
                  top: 4,
                  child: IconButton(
                    tooltip: 'Back',
                    onPressed: onBack,
                    icon: const RIcon(RI.arrowBackIosNew, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small text heading inside a glass card.
class AuthHeading extends StatelessWidget {
  const AuthHeading(this.title, this.subtitle, {super.key});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 6),
        Text(subtitle, style: const TextStyle(fontSize: 14.5, color: Color(0xFFB4BEE6), height: 1.35)),
      ],
    );
  }
}

/// Red message box for a form-level error.
class FormAlert extends StatelessWidget {
  const FormAlert(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFF7A7A).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFF7A7A).withValues(alpha: 0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const RIcon(RI.errorOutline, color: Color(0xFFFF9C9C), size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(message, style: const TextStyle(color: Color(0xFFFFD2D2), height: 1.35))),
          ],
        ),
      ),
    );
  }
}

/// Device name sent with logins so the website can show where the app is used.
String deviceLabel(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS ? 'iPhone app' : 'Android app';
}
