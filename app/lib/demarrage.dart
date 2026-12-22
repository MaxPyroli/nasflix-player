import 'package:flutter/material.dart';

import 'mouvement.dart';
import 'theme_appli.dart';

/// Écran affiché pendant le chargement du catalogue : le logo apparaît, ses lettres se resserrent
/// et un filet rouge se trace dessous.
class EcranDemarrage extends StatelessWidget {
  final ThemeAppli theme;
  const EcranDemarrage({super.key, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Mouvement.duree(context, const Duration(milliseconds: 1100)),
          curve: Mouvement.sortie,
          builder: (_, v, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Opacity(
                opacity: v.clamp(0.0, 1.0),
                child: Text('NASFLIX', style: TextStyle(color: theme.accent, fontWeight: FontWeight.w900, fontSize: 34, letterSpacing: 14 - 9 * v)),
              ),
              const SizedBox(height: 14),
              Container(width: 150 * v, height: 3, decoration: BoxDecoration(color: theme.accent, borderRadius: BorderRadius.circular(3))),
            ],
          ),
        ),
      ),
    );
  }
}
