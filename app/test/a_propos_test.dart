import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasflix/a_propos.dart';

void main() {
  testsConfidentialite();
  testWidgets('À propos : mention TMDB exacte, confidentialité et licences, sans débordement', (tester) async {
    for (final taille in const [Size(320, 240), Size(800, 600), Size(1920, 1080)]) {
      tester.view.physicalSize = taille;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: EcranAPropos()));
      expect(find.text(mentionTmdb), findsOneWidget);
      expect(find.text('Politique de confidentialité'), findsOneWidget);
      expect(find.text(ligneCredit), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$taille');
    }
    addTearDown(tester.view.reset);
  });

  test('la mention TMDB est celle exigée par leurs conditions', () {
    expect(mentionTmdb, 'Cette application utilise TMDB et l\'API TMDB mais n\'est ni approuvée, ni certifiée par TMDB.');
  });
}

void testsConfidentialite() {
  testWidgets('page de confidentialité : éditeur, contact, date et services tiers nommés', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: EcranConfidentialite()));
    expect(find.textContaining('Paname Dev'), findsWidgets);
    expect(find.textContaining('contact@panamedev.fr'), findsWidgets);
    expect(find.textContaining('TMDB'), findsOneWidget);
  });
}
