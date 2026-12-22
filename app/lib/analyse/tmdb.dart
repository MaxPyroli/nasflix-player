/// Client TMDB : recherche du bon film ou de la bonne série pour un nom de fichier.
/// Port de la classe Tmdb de catalogue/catalogue.py. La clé est celle de l'utilisateur (coffre Windows),
/// jamais écrite dans le code. Les réponses sont gardées dans un cache LOCAL (jamais sur le NAS) ;
/// les conditions de TMDB limitent ce cache à 6 mois, on le renouvelle donc après [ageMaxCache].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'noms.dart';

/// Clé TMDB refusée (erreur 401) : inutile de continuer.
class CleTmdbRefusee implements Exception {
  @override
  String toString() => 'Clé TMDB refusée (401).';
}

/// TMDB injoignable après plusieurs essais.
class TmdbInjoignable implements Exception {
  final String chemin;
  TmdbInjoignable(this.chemin);
  @override
  String toString() => 'TMDB injoignable : $chemin';
}

typedef RecuperateurTmdb = Future<Map<String, dynamic>> Function(Uri adresse);

class Tmdb {
  static const api = 'https://api.themoviedb.org/3';
  static const images = 'https://image.tmdb.org/t/p';

  /// Les données gardées plus longtemps que ça sont re-téléchargées (6 mois autorisés au maximum).
  static const ageMaxCache = Duration(days: 90);

  final String cle;
  final Directory cache;
  final RecuperateurTmdb _recuperer;

  /// Date du fichier en cours (+ 3 mois) : un film ne peut pas être sorti plus tard.
  String? dateMax;

  /// Nombre de requêtes réellement envoyées à TMDB (le reste vient du cache).
  int requetes = 0;

  Tmdb(this.cle, this.cache, {RecuperateurTmdb? recuperer}) : _recuperer = recuperer ?? _viaReseau;

  /// Réponse du réseau. {} = introuvable (404).
  static Future<Map<String, dynamic>> _viaReseau(Uri adresse) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      for (var essai = 0; essai < 4; essai++) {
        try {
          final r = await (await client.getUrl(adresse)).close().timeout(const Duration(seconds: 30));
          if (r.statusCode == 429) {
            await r.drain<void>();
            await Future<void>.delayed(Duration(seconds: 2 + essai * 2));
            continue;
          }
          if (r.statusCode == 401) {
            await r.drain<void>();
            throw CleTmdbRefusee();
          }
          if (r.statusCode == 404) {
            await r.drain<void>();
            return {};
          }
          if (r.statusCode != 200) {
            await r.drain<void>();
            throw HttpException('TMDB ${r.statusCode}');
          }
          return jsonDecode(await r.transform(utf8.decoder).join()) as Map<String, dynamic>;
        } on CleTmdbRefusee {
          rethrow;
        } on Object {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
      throw TmdbInjoignable(adresse.path);
    } finally {
      client.close(force: true);
    }
  }

  /// La clé est-elle acceptée par TMDB ? true = oui, false = refusée, null = TMDB injoignable.
  static Future<bool?> verifierCle(String cle) async {
    try {
      await _viaReseau(Uri.parse('$api/configuration').replace(queryParameters: {'api_key': cle.trim()}));
      return true;
    } on CleTmdbRefusee {
      return false;
    } on Object {
      return null;
    }
  }

  /// json.dumps(params, sort_keys=True) de Python : sert de nom au fichier de cache
  /// (le cache déjà construit par l'ancien script reste donc utilisable).
  static String _jsonPython(Map<String, Object> p) {
    String texte(String s) {
      final b = StringBuffer('"');
      for (final u in s.codeUnits) {
        switch (u) {
          case 0x22:
            b.write(r'\"');
          case 0x5c:
            b.write(r'\\');
          case 0x0a:
            b.write(r'\n');
          case 0x0d:
            b.write(r'\r');
          case 0x09:
            b.write(r'\t');
          case 0x08:
            b.write(r'\b');
          case 0x0c:
            b.write(r'\f');
          default:
            if (u < 0x20 || u > 0x7e && u != 0x7f) {
              b.write('\\u${u.toRadixString(16).padLeft(4, '0')}');
            } else {
              b.writeCharCode(u);
            }
        }
      }
      return (b..write('"')).toString();
    }

    final cles = p.keys.toList()..sort();
    return '{${cles.map((k) => '${texte(k)}: ${p[k] is String ? texte(p[k] as String) : p[k]}').join(', ')}}';
  }

  File _fichierCache(String chemin, Map<String, Object> params) =>
      File('${cache.path}${Platform.pathSeparator}${sha1.convert(utf8.encode(chemin + _jsonPython(params)))}.json');

  Future<Map<String, dynamic>> get(String chemin, {String? language, int? year, String? query, String? includeAdult}) async {
    final params = <String, Object>{
      if (includeAdult != null) 'include_adult': includeAdult,
      if (language != null) 'language': language,
      if (query != null) 'query': query,
      if (year != null) 'year': year,
    };
    final f = _fichierCache(chemin, params);
    Map<String, dynamic>? ancien;
    if (await f.exists()) {
      try {
        ancien = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        if (DateTime.now().difference(await f.lastModified()) <= ageMaxCache) return ancien;
      } on FormatException {
        // réponse gardée abîmée (coupure pendant l'écriture) : on la redemande
      }
    }
    final adresse = Uri.parse('$api$chemin').replace(queryParameters: {for (final e in params.entries) e.key: '${e.value}', 'api_key': cle});
    Map<String, dynamic> data;
    try {
      requetes++;
      data = await _recuperer(adresse);
    } on TmdbInjoignable {
      if (ancien != null) return ancien; // hors ligne : on garde l'ancien
      rethrow;
    }
    await cache.create(recursive: true);
    await f.writeAsString(jsonEncode(data));
    return data;
  }

  Set<int> _titres(Map<String, dynamic> r) => {...numeros((r['title'] as String?) ?? ''), ...numeros((r['original_title'] as String?) ?? '')};

  bool _possible(Map<String, dynamic> r) {
    final sortie = (r['release_date'] as String?) ?? '';
    if (sortie.isEmpty) return false; // pas encore sorti (ou fiche vide)
    return !(dateMax != null && sortie.compareTo(dateMax!) > 0);
  }

  /// Recherche TMDB, sans les films sortis après la date du fichier (impossible).
  Future<List<Map<String, dynamic>>> _recherche(String q, [int? annee]) async {
    final res = (await get('/search/movie', query: q, language: 'fr-FR', year: annee, includeAdult: 'false'))['results'] as List? ?? const [];
    return [for (final r in res) if (_possible(r as Map<String, dynamic>)) r];
  }

  /// Cherche la saga du film [base] et renvoie son n-ième film (classé par date de sortie).
  Future<Map<String, dynamic>?> _parCollection(String base, int n) async {
    final res = await _recherche(base);
    final vus = <int>{};
    for (final r in res.take(6)) {
      final d = await get('/movie/${r['id']}', language: 'fr-FR');
      final coll = d['belongs_to_collection'] as Map<String, dynamic>?;
      if (coll == null || vus.contains(coll['id'])) continue;
      vus.add(coll['id'] as int);
      final parts = [
        for (final p in ((await get('/collection/${coll['id']}', language: 'fr-FR'))['parts'] as List? ?? const []))
          if (((p as Map<String, dynamic>)['release_date'] as String?)?.isNotEmpty ?? false) p
      ]..sort((a, b) => (a['release_date'] as String).compareTo(b['release_date'] as String));
      if (parts.length >= n && score(base, parts[0]) >= 0.4 && _possible(parts[n - 1])) return parts[n - 1];
    }
    return null;
  }

  Map<String, dynamic> _meilleur(List<Map<String, dynamic>> l, double Function(Map<String, dynamic>) f) {
    var m = l.first;
    var s = f(m);
    for (final r in l.skip(1)) {
      final v = f(r);
      if (v > s) {
        m = r;
        s = v;
      }
    }
    return m;
  }

  double _voix(Map<String, dynamic> r) => 0.1 * ((r['vote_count'] as num?) ?? 0).clamp(0, 3000) / 3000;

  /// Meilleur résultat TMDB. Pour une suite (« Cars 2 ») on exige le bon numéro.
  Future<Map<String, dynamic>?> chercher(String titre, int? annee) async {
    final suite = numeroDeSuite(titre);
    final n = suite.numero;
    if (n == null) return _chercherSimple(titre, annee);
    final base = suite.base;
    // 1) recherche « base n » : on garde un résultat qui porte bien le numéro n
    for (final q in ['$base $n', titre]) {
      for (final avecAnnee in annee != null ? [true, false] : [false]) {
        final res = await _recherche(q, avecAnnee ? annee : null);
        final bons = [for (final r in res.take(8)) if (_titres(r).contains(n)) r];
        if (bons.isNotEmpty) {
          final meilleur = _meilleur(bons, (r) => score('$base $n', r));
          if (score('$base $n', meilleur) >= 0.55) return meilleur;
        }
      }
    }
    // 2) la saga TMDB : le n-ième film
    return _parCollection(base, n); // mieux vaut « non trouvé » que le mauvais film
  }

  Future<Map<String, dynamic>?> _chercherSimple(String titre, int? annee) async {
    final mots = titre.split(' ');
    // titre complet, puis en retirant jusqu'à 3 mots de fin (cas des noms sales)
    final plancher = mots.length - 3 > 1 ? mots.length - 3 : 1;
    final requetes = [for (var n = mots.length; n >= plancher; n--) mots.take(n).join(' ')];
    for (final q in requetes) {
      for (final avecAnnee in annee != null ? [true, false] : [false]) {
        final res = await _recherche(q, avecAnnee ? annee : null);
        if (res.isEmpty) continue;
        final meilleur = _meilleur(res.take(8).toList(), (r) => score(q, r) + _voix(r));
        final s = score(q, meilleur);
        // Seuil plus bas si l'année a été utilisée (confirmation forte)
        var ok = s >= (avecAnnee ? 0.45 : 0.6) || (res.length == 1 && avecAnnee);
        // Sans filtre d'année, un résultat d'une autre année est probablement un autre film
        if (ok && annee != null && !avecAnnee) {
          final ra = ((meilleur['release_date'] as String?) ?? '');
          final y = ra.length >= 4 ? int.tryParse(ra.substring(0, 4)) : null;
          if (y != null && (y - annee).abs() > 1) ok = false;
        }
        if (ok) return meilleur;
      }
    }
    return null;
  }

  /// Meilleure série TMDB pour un nom de dossier, ou null.
  Future<Map<String, dynamic>?> chercherSerie(String nom) async {
    final res = ((await get('/search/tv', query: nom, language: 'fr-FR', includeAdult: 'false'))['results'] as List? ?? const []).cast<Map<String, dynamic>>();
    if (res.isEmpty) return null;
    const cles = ['name', 'original_name'];
    final meilleur = _meilleur(res.take(8).toList(), (r) => score(nom, r, cles) + _voix(r));
    return score(nom, meilleur, cles) >= 0.6 ? meilleur : null;
  }

  /// Télécharge une image (taille : w500, w1280…). Null si absente ou en échec. Un fichier déjà là n'est pas retéléchargé.
  Future<String?> telecharger(String taille, String? cheminImage, File dest) async {
    if (cheminImage == null || cheminImage.isEmpty) return null;
    final nom = dest.uri.pathSegments.last;
    if (await dest.exists()) return nom;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final r = await (await client.getUrl(Uri.parse('$images/$taille$cheminImage'))).close().timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) {
        await r.drain<void>();
        return null;
      }
      await dest.parent.create(recursive: true);
      final octets = await r.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      await dest.writeAsBytes(octets);
      return nom;
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
