/// Construit catalogue.json (films, séries, affiches) à partir d'une liste de fichiers.
/// Port de la fonction main() de catalogue/catalogue.py. Tout est écrit dans [sortie], sur le PC :
/// jamais dans le dossier des films.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'noms.dart';
import 'sources.dart';
import 'tmdb.dart';

class Progres {
  final int fait, total;
  final String texte;
  const Progres(this.fait, this.total, this.texte);
}

class ResultatAnalyse {
  final int films, series, episodes;
  final List<String> nonTrouves, doublons, iso, seriesAPart;
  const ResultatAnalyse(this.films, this.series, this.episodes, this.nonTrouves, this.doublons, this.iso, this.seriesAPart);
}

final _ripDvd = RegExp(r'_(Title|Titre|SCN)_\d|VOL\d?_\d\d_', caseSensitive: false);

String _sansAccents(String s) {
  const a = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
  const b = 'aaaaaaceeeeiiiinooooouuuuyy';
  final out = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = a.indexOf(c);
    out.write(i < 0 ? c : b[i]);
  }
  return out.toString();
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 19);
String _jour(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Analyseur {
  /// Sans TMDB (pas de clé) : on se contente du nom des fichiers et de ce qui est à côté (.nfo, affiche).
  final Tmdb? tmdb;
  final Directory sortie;

  /// Corrections à la main : « chemin/relatif » -> id TMDB (ou « serie:Catégorie/Dossier » pour une série). 0 = ne pas chercher.
  final Map<String, int> corrections;

  /// Les catégories (premier dossier) dont le nom contient ce mot contiennent des séries.
  final String motSeries;

  /// Lecture des .nfo / affiches voisines (remplaçable dans les tests).
  final Future<InfosLocales?> Function(FichierSource) infosLocales;

  Analyseur(this.sortie, {this.tmdb, this.corrections = const {}, this.motSeries = 'serie', this.infosLocales = lireInfosLocales});

  /// Le dernier catalogue construit (pour les tests et l'affichage du bilan).
  Map<String, dynamic>? dernierCatalogue;

  bool _estSerie(String cat) => _sansAccents(cat).contains(motSeries);

  Future<ResultatAnalyse> analyser(ListeSource source, {void Function(Progres)? progres, bool Function()? annule, bool ecrire = true}) async {
    final sep = Platform.pathSeparator;
    final affiches = Directory('${sortie.path}${sep}affiches');
    final fonds = Directory('${sortie.path}${sep}fonds');
    if (ecrire) {
      await affiches.create(recursive: true);
      await fonds.create(recursive: true);
    }
    final fichiers = source.fichiers;
    final nonTrouves = <String>[];
    final seriesIgnorees = <String>[];
    final seriesFichiers = <(String, String), List<FichierSource>>{};
    final films = <Map<String, dynamic>>[];

    var i = 0;
    for (final f in fichiers) {
      if (annule?.call() ?? false) throw AnalyseAnnulee();
      i++;
      if (_estSerie(f.categorie)) {
        final morceaux = f.rel.split('/');
        if (morceaux.length >= 3) {
          seriesFichiers.putIfAbsent((f.categorie, morceaux[1]), () => []).add(f); // « Séries/<Série>/... » : un dossier = une série
        } else {
          seriesIgnorees.add(f.rel);
        }
        continue;
      }
      progres?.call(Progres(i, fichiers.length, f.nom));
      final nettoye = nettoyer(f.nom);
      final titre = nettoye.titre;
      final annee = nettoye.annee;
      final t = tmdb;
      if (t != null) {
        var dateMax = _jour(f.date.add(const Duration(days: 90)));
        if (annee != null) {
          final fin = '${annee + 1}-12-31'; // l'année du nom prime sur une date de fichier douteuse
          if (fin.compareTo(dateMax) > 0) dateMax = fin;
        }
        t.dateMax = dateMax;
      }
      final locales = await infosLocales(f);
      int? tid;
      if (corrections.containsKey(f.rel)) {
        tid = corrections[f.rel];
      } else if (locales?.tmdbId != null && t != null) {
        tid = locales!.tmdbId;
      } else if (t != null && !_ripDvd.hasMatch(f.nom)) {
        tid = (await t.chercher(titre, annee))?['id'] as int?;
      }
      if (tid == 0) tid = null;
      final base = {'chemin': f.rel, 'categorie': f.categorie, 'taille': f.taille, 'date_ajout': _iso(f.date)};

      Map<String, dynamic> d = {};
      if (tid != null && t != null) d = await t.get('/movie/$tid', language: 'fr-FR');
      if (tid == null || d.isEmpty) {
        // Pas de TMDB : on utilise ce qui est à côté du fichier, sinon juste le nom nettoyé.
        if (tid != null) nonTrouves.add('${f.rel}    (id TMDB $tid inexistant)');
        if (tid == null && locales == null) nonTrouves.add("${f.rel}    (cherché : $titre ${annee ?? ''})");
        String? affiche;
        if (ecrire && locales?.affiche != null) {
          final nom = 'loc_${sha1.convert(utf8.encode(f.rel)).toString().substring(0, 16)}.jpg';
          try {
            await locales!.affiche!.copy('${affiches.path}$sep$nom');
            affiche = nom;
          } on Object {
            affiche = null;
          }
        }
        if (tid != null && d.isEmpty && locales == null) continue; // id inexistant : comme l'ancien script, on écarte
        films.add({
          ...base,
          'titre': locales?.titre ?? titre,
          'titre_original': locales?.titreOriginal,
          'annee': locales?.annee ?? annee,
          'resume': locales?.resume,
          'genres': locales?.genres ?? <String>[],
          'duree': locales?.duree,
          'affiche': affiche,
          'fond': null,
          'tmdb_id': null,
        });
        continue;
      }
      final coll = d['belongs_to_collection'] as Map<String, dynamic>?;
      final sortieFilm = d['release_date'] as String?;
      films.add({
        ...base,
        if (coll != null) 'collection': {'id': coll['id'], 'nom': nomSaga((coll['name'] as String?) ?? '')},
        'titre': (d['title'] as String?)?.isNotEmpty == true ? d['title'] : titre,
        'titre_original': d['original_title'],
        'annee': sortieFilm != null && sortieFilm.length >= 4 ? int.parse(sortieFilm.substring(0, 4)) : annee,
        'resume': (d['overview'] as String?)?.isNotEmpty == true ? d['overview'] : null,
        'genres': [for (final g in (d['genres'] as List? ?? const [])) (g as Map)['name']],
        'duree': (d['runtime'] as num?) == null || d['runtime'] == 0 ? null : d['runtime'],
        'affiche': ecrire ? await t!.telecharger('w500', d['poster_path'] as String?, File('${affiches.path}$sep$tid.jpg')) : null,
        'fond': ecrire ? await t!.telecharger('w1280', d['backdrop_path'] as String?, File('${fonds.path}$sep$tid.jpg')) : null,
        'tmdb_id': tid,
      });
    }

    // Séries : un dossier = une série, ses épisodes classés par saison.
    final series = <Map<String, dynamic>>[];
    final doublons = <String>[];
    final nonNumerotes = <String>[];
    final cles = seriesFichiers.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    var s = 0;
    for (final cle in cles) {
      if (annule?.call() ?? false) throw AnalyseAnnulee();
      final (cat, dossier) = cle;
      progres?.call(Progres(fichiers.length, fichiers.length, 'Série : $dossier (${++s}/${cles.length})'));
      final corr = corrections['serie:$cat/$dossier'];
      int? tid;
      if (corr != null) {
        tid = corr;
      } else if (tmdb != null) {
        tid = (await tmdb!.chercherSerie(nomSerie(dossier)))?['id'] as int?;
      }
      if (tid == 0) tid = null;
      final serie = await _construireSerie(cat, dossier, seriesFichiers[cle]!, tid, doublons, nonNumerotes, ecrire: ecrire, affiches: affiches, fonds: fonds);
      if (tid == null) nonTrouves.add('$cat/$dossier    (série cherchée : ${nomSerie(dossier)})');
      series.add(serie);
    }

    var episodes = 0;
    for (final x in series) {
      for (final sa in x['saisons'] as List) {
        episodes += ((sa as Map)['episodes'] as List).length;
      }
    }
    dernierCatalogue = {'genere_le': _iso(DateTime.now()), 'films': films, 'series': series};
    if (ecrire) {
      await sortie.create(recursive: true);
      // Écrit à côté puis renommé : une coupure en plein milieu n'abîme pas la bibliothèque.
      final provisoire = File('${sortie.path}${sep}catalogue.json.tmp');
      await provisoire.writeAsString(const JsonEncoder.withIndent(' ').convert(dernierCatalogue), flush: true);
      await provisoire.rename('${sortie.path}${sep}catalogue.json');
      await File('${sortie.path}${sep}non_trouves.txt').writeAsString('${nonTrouves.join('\n')}\n');
    }
    return ResultatAnalyse(films.length, series.length, episodes, nonTrouves, doublons, source.iso, seriesIgnorees);
  }

  Future<Map<String, dynamic>> _construireSerie(String cat, String dossier, List<FichierSource> fichiers, int? tid, List<String> doublons,
      List<String> nonNumerotes, {required bool ecrire, required Directory affiches, required Directory fonds}) async {
    final sep = Platform.pathSeparator;
    final episodes = <(int, int), FichierSource>{};
    final horsSaison = <FichierSource>[];
    for (final f in [...fichiers]..sort((a, b) => a.rel.compareTo(b.rel))) {
      final n = numeroter(f.rel);
      if (n == null) {
        horsSaison.add(f);
        nonNumerotes.add(f.rel);
        continue;
      }
      final cle = (n.saison, n.episode);
      final existant = episodes[cle];
      if (existant != null) {
        // deux versions du même épisode : on garde la plus lourde (meilleure qualité)
        final garde = existant.taille >= f.taille ? existant : f;
        final autre = identical(garde, existant) ? f : existant;
        episodes[cle] = garde;
        doublons.add('${autre.rel}    (même épisode que ${garde.rel})');
      } else {
        episodes[cle] = f;
      }
    }

    final nom = nomSerie(dossier);
    final t = tmdb;
    final d = tid != null && t != null ? await t.get('/tv/$tid', language: 'fr-FR') : <String, dynamic>{};
    final detail = <int, Map<int, Map<String, dynamic>>>{};
    final numerosSaisons = (episodes.keys.map((k) => k.$1).toSet().toList()..sort());
    for (final ns in numerosSaisons) {
      if (tid != null && t != null) {
        final dd = await t.get('/tv/$tid/season/$ns', language: 'fr-FR');
        detail[ns] = {
          for (final e in (dd['episodes'] as List? ?? const []))
            if ((e as Map<String, dynamic>)['episode_number'] != null) e['episode_number'] as int: e
        };
      }
    }

    Map<String, dynamic> fiche(FichierSource f, int numero, int saison) {
      final e = detail[saison]?[numero] ?? const <String, dynamic>{};
      var nomEp = (e['name'] as String?) ?? '';
      if (nomEp.isEmpty || RegExp(r'^(?:épisode|episode)\s*\d+$', caseSensitive: false).hasMatch(nomEp)) nomEp = 'Épisode $numero';
      return {
        'chemin': f.rel, 'numero': numero, 'titre': nomEp,
        'resume': (e['overview'] as String?)?.isNotEmpty == true ? e['overview'] : null,
        'duree': (e['runtime'] as num?) == null || e['runtime'] == 0 ? null : e['runtime'],
        'taille': f.taille, 'date_ajout': _iso(f.date),
      };
    }

    final saisons = <Map<String, dynamic>>[];
    for (final ns in numerosSaisons) {
      final cles = episodes.keys.where((k) => k.$1 == ns).toList()..sort((a, b) => a.$2.compareTo(b.$2));
      saisons.add({'numero': ns, 'episodes': [for (final k in cles) fiche(episodes[k]!, k.$2, ns)]});
    }
    if (horsSaison.isNotEmpty) {
      saisons.add({
        'numero': 0,
        'episodes': [
          for (final (i, f) in horsSaison.indexed)
            {...fiche(f, i + 1, 0), 'titre': f.nom.contains('.') ? f.nom.substring(0, f.nom.lastIndexOf('.')) : f.nom}
        ]
      });
    }
    final toutes = [for (final sa in saisons) ...(sa['episodes'] as List).cast<Map<String, dynamic>>()];
    final premiere = d['first_air_date'] as String?;
    return {
      'chemin': '$cat/$dossier', 'categorie': cat,
      'titre': (d['name'] as String?)?.isNotEmpty == true ? d['name'] : nom,
      'titre_original': d['original_name'],
      'annee': premiere != null && premiere.length >= 4 ? int.parse(premiere.substring(0, 4)) : null,
      'resume': (d['overview'] as String?)?.isNotEmpty == true ? d['overview'] : null,
      'genres': [for (final g in (d['genres'] as List? ?? const [])) (g as Map)['name']],
      'affiche': tid != null && t != null && ecrire ? await t.telecharger('w500', d['poster_path'] as String?, File('${affiches.path}${sep}tv$tid.jpg')) : null,
      'fond': tid != null && t != null && ecrire ? await t.telecharger('w1280', d['backdrop_path'] as String?, File('${fonds.path}${sep}tv$tid.jpg')) : null,
      'tmdb_id': tid,
      'taille': toutes.fold<int>(0, (a, e) => a + (e['taille'] as int)),
      'date_ajout': toutes.map((e) => e['date_ajout'] as String).reduce((a, b) => a.compareTo(b) > 0 ? a : b),
      'saisons': saisons,
    };
  }
}

class AnalyseAnnulee implements Exception {}
