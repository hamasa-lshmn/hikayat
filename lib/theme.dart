import 'package:flutter/material.dart';

/// The palette is a box of photographs: warm paper, black ink, red pen,
/// a faded blue rubber stamp. Nothing here is a default Material colour.
class Ink {
  static const paper = Color(0xFFF3EBDD);
  static const paperDeep = Color(0xFFE8DCC7);
  static const paperEdge = Color(0xFFD6C5A6);
  static const ink = Color(0xFF1B1815);
  static const inkSoft = Color(0xFF4A423A);
  static const inkFaint = Color(0xFF8B7F6D);
  static const redPen = Color(0xFFB23A2E);
  static const stampBlue = Color(0xFF2E5B76);
  static const printWhite = Color(0xFFFFFDF7);
  static const manila = Color(0xFFE2CEA4);
  static const manilaDeep = Color(0xFFCDB386);
}

class Fonts {
  static const ui = 'PlexArabic';
  static const naskh = 'Naskh';
  static const ruqaa = 'Ruqaa';
}

ThemeData buildTheme() {
  final base = ThemeData.light(useMaterial3: true);
  final text = base.textTheme
      .apply(fontFamily: Fonts.ui, bodyColor: Ink.ink, displayColor: Ink.ink)
      .copyWith(
        bodyMedium: const TextStyle(
          fontFamily: Fonts.ui,
          fontSize: 15,
          height: 1.6,
          color: Ink.ink,
        ),
      );
  return base.copyWith(
    scaffoldBackgroundColor: Ink.paper,
    canvasColor: Ink.paper,
    colorScheme: base.colorScheme.copyWith(
      primary: Ink.redPen,
      secondary: Ink.stampBlue,
      surface: Ink.paper,
      onSurface: Ink.ink,
    ),
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: Ink.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: Fonts.ruqaa,
        fontSize: 24,
        color: Ink.ink,
      ),
      iconTheme: IconThemeData(color: Ink.ink),
    ),
    dividerTheme: const DividerThemeData(color: Ink.paperEdge, thickness: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Ink.paper,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Ink.ink,
      contentTextStyle: TextStyle(fontFamily: Fonts.ui, color: Ink.printWhite),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
