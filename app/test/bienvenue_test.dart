import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasflix/bienvenue.dart';
import 'package:nasflix/donnees.dart';

void main() {
  late Directory films;
  setUp(() {
    films = Directory.systemTemp.createTempSync('nasflix_films');
    Directory('${films.path}/Action').createSync();
    Directory('${films.path}/@eaDir').createSync();
    File('${films.path}/Action/A.mkv').writeAsStringSync('x');
    File('${films.path}/Action/B.MP4').writeAsStringSync('x');
    File('${films.path}/Action/notes.txt').writeAsStringSync('x');
    File('${films.path}/@eaDir/mini.mkv').writeAsStringSync('x'); // dossier du NAS : ignoré
  });
  tearDown(() => films.deleteSync(recursive: true));

  test('compter les films : vidéos seulement, dossiers du NAS ignorés', () async {
    final r = await compterFilms(films.path);
    expect(r.films, 2);
    expect(r.partiel, isFalse);
  });

  test('compter les films : s\'arrête au maximum et le dit', () async {
    final r = await compterFilms(films.path, maximum: 1);
    expect(r.partiel, isTrue);
  });

  for (final taille in const [Size(320, 240), Size(450, 350), Size(800, 600), Size(1920, 1080)]) {
    testWidgets('assistant : pas de débordement à ${taille.width.toInt()}x${taille.height.toInt()}', (tester) async {
      tester.view.physicalSize = taille;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: EcranBienvenue(config: Config('x', 'x', ''), onEnregistrer: (_) async {}, choisirDossier: () async => null),
      ));
      for (final nom in ['Sur ce PC ou un disque', 'Sur un NAS ou un autre PC', 'Par Internet']) {
        await tester.tap(find.text(nom));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: nom);
      }
    });
  }

  testWidgets('assistant : choisir un dossier local, vérifier, continuer', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Config? enregistre;
    await tester.pumpWidget(MaterialApp(
      home: EcranBienvenue(
        config: Config(films.path, films.path, ''),
        onEnregistrer: (c) async => enregistre = c,
        choisirDossier: () async => films.path,
      ),
    ));
    await tester.tap(find.text('Sur ce PC ou un disque'));
    await tester.pumpAndSettle();
    // « Continuer » est grisé tant que rien n'est vérifié.
    expect(tester.widget<FilledButton>(find.ancestor(of: find.text('Continuer'), matching: find.byType(FilledButton))).onPressed, isNull);
    await tester.tap(find.byTooltip('Parcourir…'));
    await tester.pumpAndSettle();
    expect(find.text(films.path), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Vérifier'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('2 films trouvés'), findsOneWidget);
    // Sans catalogue, l'assistant retient le dossier puis annonce l'étape suivante (rien n'est lu par onEnregistrer).
    await tester.runAsync(() async {
      await tester.tap(find.text('Continuer'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(enregistre, isNull);
    expect(find.text('Reconnaître tes films'), findsOneWidget);
  });

  testWidgets('assistant : dossier introuvable = message clair, pas de suite possible', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: EcranBienvenue(config: Config('x', 'x', ''), onEnregistrer: (_) async {})));
    await tester.tap(find.text('Sur un NAS ou un autre PC'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '${films.path}/n_existe_pas');
    await tester.runAsync(() async {
      await tester.tap(find.text('Vérifier'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('Dossier introuvable'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.ancestor(of: find.text('Continuer'), matching: find.byType(FilledButton))).onPressed, isNull);
  });
}
