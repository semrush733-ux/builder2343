import 'package:flutter/material.dart';

/// Royal Net colours, taken from the website logo.
class RoyalColors {
  RoyalColors._();

  static const night = Color(0xFF040A22);
  static const navy = Color(0xFF0A1640);
  static const deep = Color(0xFF101E57);
  static const indigo = Color(0xFF3730A3);
  static const blue = Color(0xFF2563EB);
  static const gold = Color(0xFFFBBF24);
  static const goldDeep = Color(0xFFD97706);
  static const goldLight = Color(0xFFFDE68A);
  static const ink = Color(0xFFE8ECFF);
  static const muted = Color(0xFF9AA6D6);
  static const danger = Color(0xFFFF7A7A);
  static const success = Color(0xFF4ADE80);

  static const goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldLight, gold, goldDeep],
  );

  static const badgeGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [blue, indigo],
  );
}

/// App theme.
ThemeData royalTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: RoyalColors.gold,
      brightness: Brightness.dark,
      primary: RoyalColors.gold,
      surface: RoyalColors.navy,
    ),
    scaffoldBackgroundColor: RoyalColors.night,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: RoyalColors.ink,
      displayColor: RoyalColors.ink,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: RoyalColors.deep,
      contentTextStyle: TextStyle(color: RoyalColors.ink),
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: RoyalColors.gold),
  );
}
