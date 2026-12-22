// Essai réel (réseau) sur 3 faux fichiers : ne tourne que si la variable TMDB_API_KEY existe. La clé n'est jamais affichée.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasflix/analyse/analyseur.dart';
import 'package:nasflix/analyse/sources.dart';
import 'package:nasflix/analyse/tmdb.dart';

void main() {
  final cle = Platform.environment['TMDB_API_KEY'];
  test('analyse réelle de 3 fichiers (clé de l\'environnement)', () async {
    if (cle == null || cle.isEmpty) {
      markTestSkipped('pas de TMDB_API_KEY');
      return;
    }
    expect(await Tmdb.verifierCle('0000'), isFalse);
    expect(await Tmdb.verifierCle(cle), isTrue);
    final films = Directory.systemTemp.createTempSync('nasflix_vrais_films');
    final sortie = Directory.systemTemp.createTempSync('nasflix_vraie_sortie');
    addTearDown(() {
      films.deleteSync(recursive: true);
      sortie.deleteSync(recursive: true);
    });
    Directory('${films.path}/Comedies').createSync();
    for (final n in ['Armageddon.1998.MULTi.1080p.mkv', 'Cars 2 (2011).avi', 'Film inconnu xyzzy qwerty.mkv']) {
      File('${films.path}/Comedies/$n').writeAsStringSync('x');
    }
    final source = await listerDossier(films.path);
    expect(source.fichiers.length, 3);
    final analyseur = Analyseur(sortie, tmdb: Tmdb(cle, Directory('${sortie.path}/cache_tmdb')), infosLocales: (_) async => null);
    final r = await analyseur.analyser(source);
    final cat = analyseur.dernierCatalogue!;
    final f = {for (final x in cat['films'] as List) x['titre'] as String: x};
    // ignore: avoid_print
    print('titres : ${f.keys.toList()}, non trouvés : ${r.nonTrouves.length}');
    expect(f['Armageddon']?['tmdb_id'], isNotNull);
    expect(f['Cars 2']?['tmdb_id'], 49013);
    expect(File('${sortie.path}/affiches/49013.jpg').existsSync(), isTrue);
    expect(File('${sortie.path}/catalogue.json').existsSync(), isTrue);
    expect(r.nonTrouves.length, 1);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
