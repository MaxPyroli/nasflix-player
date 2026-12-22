import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasflix/donnees.dart';
import 'package:nasflix/ecran_analyse.dart';

void main() {
  for (final taille in const [Size(320, 240), Size(800, 600), Size(1920, 1080)]) {
    testWidgets('écran d\'analyse : pas de débordement à ${taille.width.toInt()}x${taille.height.toInt()}', (tester) async {
      tester.view.physicalSize = taille;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: EcranAnalyse(config: Config('x', 'x', ''), onTermine: (_) async {}, verifierCle: (_) async => true, ouvrirAdresse: (_) async {})));
      expect(find.text('Reconnaître tes films'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('clé refusée = message clair ; clé acceptée = coche', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var accepte = false;
    String? ouverte;
    await tester.pumpWidget(MaterialApp(
        home: EcranAnalyse(config: Config('x', 'x', ''), onTermine: (_) async {}, verifierCle: (_) async => accepte, ouvrirAdresse: (a) async => ouverte = a)));
    // Les boutons sont grisés tant qu'il n'y a pas de clé.
    expect(tester.widget<FilledButton>(find.ancestor(of: find.text('Analyser mes films'), matching: find.byType(FilledButton))).onPressed, isNull);
    await tester.tap(find.text('Ouvrir la page TMDB'));
    expect(ouverte, EcranAnalyse.adresseCle);
    await tester.enterText(find.byType(TextField), 'mauvaise');
    await tester.pump();
    await tester.tap(find.text('Vérifier la clé'));
    await tester.pumpAndSettle();
    expect(find.textContaining('TMDB refuse cette clé'), findsOneWidget);
    accepte = true;
    await tester.tap(find.text('Vérifier la clé'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Clé acceptée'), findsOneWidget);
    expect(find.textContaining('n\'est ni approuvée'), findsOneWidget); // mention TMDB obligatoire
  });

  testWidgets('analyse sans clé d\'un petit dossier, puis bilan', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final films = Directory.systemTemp.createTempSync('nasflix_ui_films');
    final sortie = Directory.systemTemp.createTempSync('nasflix_ui_sortie');
    addTearDown(() {
      films.deleteSync(recursive: true);
      sortie.deleteSync(recursive: true);
    });
    File('${films.path}/Armageddon.1998.mkv').writeAsStringSync('x');
    await tester.pumpWidget(MaterialApp(home: EcranAnalyse(config: Config('x', sortie.path, films.path), onTermine: (_) async {})));
    await tester.runAsync(() async {
      await tester.tap(find.textContaining('Continuer sans clé'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
    expect(find.text('Ta bibliothèque est prête'), findsOneWidget);
    expect(find.textContaining('1 film'), findsWidgets);
    expect(File('${sortie.path}/catalogue.json').existsSync(), isTrue);
  });
}
