import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// Thème personnalisable : modifie `theme.json` (à côté de config.json), pas le code.
class ThemeAppli {
  final Color fond, surface, accent, texte, texteSecondaire;
  final String police;
  final double tailleAffiche;
  final bool intro; // l'animation de lancement ("intro": false dans theme.json pour la couper)

  const ThemeAppli({
    this.fond = const Color(0xFF0A0A0B),
    this.surface = const Color(0xFF17171A),
    this.accent = const Color(0xFFFF2D3D),
    this.texte = const Color(0xFFF4F4F5),
    this.texteSecondaire = const Color(0xFF9A9AA2),
    this.police = 'Inter',
    this.tailleAffiche = 170,
    this.intro = true,
  });

  static Color _c(dynamic v, Color defaut) {
    if (v is! String) return defaut;
    final n = int.tryParse(v.replaceAll('#', ''), radix: 16);
    return n == null ? defaut : Color(0xFF000000 | n);
  }

  static Future<ThemeAppli> charger(String dossier) async {
    final f = File('$dossier${Platform.pathSeparator}theme.json');
    const d = ThemeAppli();
    if (!await f.exists()) return d;
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return ThemeAppli(
        fond: _c(j['fond'], d.fond),
        surface: _c(j['surface'], d.surface),
        accent: _c(j['accent'], d.accent),
        texte: _c(j['texte'], d.texte),
        texteSecondaire: _c(j['texte_secondaire'], d.texteSecondaire),
        police: (j['police'] as String?) ?? d.police,
        tailleAffiche: ((j['taille_affiche'] as num?) ?? d.tailleAffiche).toDouble(),
        intro: (j['intro'] as bool?) ?? d.intro,
      );
    } catch (_) {
      return d; // fichier mal écrit : on garde le thème par défaut
    }
  }

  /// Le style Nasflix : noir profond, un seul accent rouge, formes arrondies, boutons en pilule.
  ThemeData versThemeData() {
    const pilule = StadiumBorder();
    final base = ThemeData.dark();
    final contour = BorderSide(color: texte.withValues(alpha: 0.24));
    return ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: fond,
      canvasColor: fond,
      fontFamily: police,
      colorScheme: ColorScheme.dark(primary: accent, onPrimary: Colors.white, secondary: accent, surface: surface, onSurface: texte),
      textTheme: base.textTheme.apply(fontFamily: police, bodyColor: texte, displayColor: texte),
      focusColor: accent,
      splashFactory: NoSplash.splashFactory,
      appBarTheme: AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0, foregroundColor: texte),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: pilule,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundColor: texte, side: contour, shape: pilule, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: texte, shape: pilule)),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: texte, hoverColor: texte.withValues(alpha: 0.10))),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(color: texte, fontSize: 14),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: accent,
        inactiveTrackColor: texte.withValues(alpha: 0.24),
        thumbColor: accent,
        overlayColor: accent.withValues(alpha: 0.18),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: contour),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: accent, width: 2)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(10)),
        textStyle: TextStyle(color: texte, fontSize: 12),
      ),
      pageTransitionsTheme: PageTransitionsTheme(builders: {for (final p in TargetPlatform.values) p: const FadeUpwardsPageTransitionsBuilder()}),
    );
  }
}
