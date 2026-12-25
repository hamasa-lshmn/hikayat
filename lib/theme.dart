import 'package:flutter/material.dart';

/// The palette is a box of photographs: warm paper, black ink, red pen,
/// a faded blue rubber stamp. Nothing here is a default Material colour.
class PaperInk {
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
      .apply(fontFamily: Fonts.ui, bodyColor: PaperInk.ink, displayColor: PaperInk.ink)
      .copyWith(
        bodyMedium: const TextStyle(
          fontFamily: Fonts.ui,
          fontSize: 15,
          height: 1.6,
          color: PaperInk.ink,
        ),
      );
  return base.copyWith(
    scaffoldBackgroundColor: PaperInk.paper,
    canvasColor: PaperInk.paper,
    colorScheme: base.colorScheme.copyWith(
      primary: PaperInk.redPen,
      secondary: PaperInk.stampBlue,
      surface: PaperInk.paper,
      onSurface: PaperInk.ink,
    ),
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: PaperInk.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: Fonts.ruqaa,
        fontSize: 24,
        color: PaperInk.ink,
      ),
      iconTheme: IconThemeData(color: PaperInk.ink),
    ),
    dividerTheme: const DividerThemeData(color: PaperInk.paperEdge, thickness: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: PaperInk.paper,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: PaperInk.ink,
      contentTextStyle: TextStyle(fontFamily: Fonts.ui, color: PaperInk.printWhite),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
