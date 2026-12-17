import 'package:flutter/material.dart';
import '../features/routing/domain/levels.dart';

/// One visual language for the whole app: ground = blue, elevated = green, underground = purple,
/// stairs = amber, elevator = purple marker, unknown / unverified = grey / orange warning.
/// Colour is never the only signal: icons, dashes and text carry the same meaning.
class JColors {
  static const ink = Color(0xFF0F1B2D), mint = Color(0xFF2EE6A6);
  static const ground = Color(0xFF2F6BFF), elevated = Color(0xFF16A34A), underground = Color(0xFF7C3AED);
  static const stairs = Color(0xFFF59E0B), elevator = Color(0xFF9333EA), ramp = Color(0xFF0D9488);
  static const unknown = Color(0xFF6B7280), warn = Color(0xFFEA580C);

  static Color forLevelKind(LevelKind k) => switch (k) {
        LevelKind.ground => ground,
        LevelKind.elevated => elevated,
        LevelKind.underground => underground,
        LevelKind.unknown => unknown,
      };

  static Color forTransition(String kind) => switch (kind) {
        'steps' => stairs,
        'elevator' => elevator,
        'ramp' => ramp,
        _ => warn,
      };
}

ThemeData jauntTheme(Brightness b) => ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: ColorScheme.fromSeed(seedColor: JColors.ink, brightness: b, primary: b == Brightness.dark ? JColors.mint : JColors.ink),
      fontFamily: 'Roboto',
      cardTheme: CardThemeData(elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    );
