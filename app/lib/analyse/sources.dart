/// D'où viennent les fichiers à analyser, et les informations déjà présentes à côté d'eux (.nfo, affiche).
/// Tout est lu : rien n'est jamais écrit dans le dossier des films.
library;

import 'dart:convert';
import 'dart:io';

const extensionsVideo = {'.mkv', '.avi', '.mp4', '.mov', '.m4v', '.wmv'};

/// Dossiers techniques des NAS et des systèmes (jamais des films).
const dossiersTechniques = {'.temporaryitems', '@eadir', '#recycle', '@recycle', '@tmp', r'$recycle.bin', 'system volume information'};

/// Un fichier vidéo trouvé : chemin relatif (avec des /), catégorie (premier dossier), taille, date.
class FichierSource {
  final String rel, categorie;
  final int taille;
  final DateTime date;

  /// Chemin réel sur le disque (null si la source n'est pas un dossier).
  final String? cheminLocal;
  const FichierSource(this.rel, this.categorie, this.taille, this.date, {this.cheminLocal});

  String get nom => rel.split('/').last;
}

class ListeSource {
  final List<FichierSource> fichiers;
  final List<String> iso; // images disque ignorées
  ListeSource(this.fichiers, this.iso);
}

bool _ignore(String nom, Set<String> ignores) {
  final n = nom.toLowerCase();
  return n.startsWith('@') || ignores.contains(n) || dossiersTechniques.contains(n);
}

/// Parcourt un dossier de films (lecture seule). [ignores] : noms de dossiers à sauter, en minuscules.
Future<ListeSource> listerDossier(String racine, {Set<String> ignores = const {}, void Function(int)? progres, bool Function()? annule}) async {
  final sep = Platform.pathSeparator;
  final fichiers = <FichierSource>[];
  final iso = <String>[];
  final base = Directory(racine);
  final categories = <Directory>[];
  final direct = <File>[];
  await for (final e in base.list(followLinks: false)) {
    final nom = e.path.split(sep).last;
    if (e is Directory && !_ignore(nom, ignores)) categories.add(e);
    if (e is File) direct.add(e);
  }
  categories.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

  Future<void> ajouter(File f, String cat) async {
    final nom = f.path.split(sep).last;
    final dot = nom.lastIndexOf('.');
    final ext = dot < 0 ? '' : nom.substring(dot).toLowerCase();
    final rel = f.path.substring(base.path.length).replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    if (ext == '.iso') {
      iso.add(rel);
    } else if (extensionsVideo.contains(ext) && !nom.startsWith('.')) {
      final st = await f.stat();
      fichiers.add(FichierSource(rel, cat, st.size, st.modified, cheminLocal: f.path));
      progres?.call(fichiers.length);
    }
  }

  for (final f in direct) {
    if (annule?.call() ?? false) break;
    await ajouter(f, 'Films');
  }
  for (final cat in categories) {
    final catNom = cat.path.split(sep).last;
    await for (final e in cat.list(recursive: true, followLinks: false).handleError((_) {})) {
      if (annule?.call() ?? false) break;
      if (e is! File) continue;
      // Un dossier ignoré quelque part sur le chemin : on saute.
      final chemin = e.path.substring(cat.path.length + 1).split(sep);
      if (chemin.take(chemin.length - 1).any((d) => _ignore(d, ignores))) continue;
      await ajouter(e, catNom);
    }
  }
  fichiers.sort((a, b) => a.rel.compareTo(b.rel));
  return ListeSource(fichiers, iso);
}

/// Ce qu'on sait d'un film sans TMDB : son .nfo (format Kodi) et son affiche voisine.
class InfosLocales {
  String? titre, titreOriginal, resume;
  int? annee, duree, tmdbId;
  List<String> genres = [];
  File? affiche;
  bool get vide => titre == null && resume == null && annee == null && tmdbId == null && affiche == null;
}

String _balise(String xml, String nom) {
  final m = RegExp('<$nom(?:\\s[^>]*)?>([\\s\\S]*?)</$nom>', caseSensitive: false).firstMatch(xml);
  if (m == null) return '';
  var t = m[1]!.trim();
  final cdata = RegExp(r'^<!\[CDATA\[([\s\S]*?)\]\]>$').firstMatch(t);
  if (cdata != null) t = cdata[1]!.trim();
  return t
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}

/// Lit le .nfo d'un film (même nom que le fichier, ou movie.nfo) et cherche une affiche à côté.
Future<InfosLocales?> lireInfosLocales(FichierSource f) async {
  final chemin = f.cheminLocal;
  if (chemin == null) return null;
  final sep = Platform.pathSeparator;
  final dossier = File(chemin).parent.path;
  final nom = chemin.split(sep).last;
  final stem = nom.contains('.') ? nom.substring(0, nom.lastIndexOf('.')) : nom;
  final infos = InfosLocales();

  // movie.nfo, poster.jpg… décrivent le dossier : ils ne comptent que si ce film y est seul.
  var seul = true;
  try {
    var n = 0;
    await for (final e in Directory(dossier).list(followLinks: false)) {
      final x = e.path.split(sep).last.toLowerCase();
      final dot = x.lastIndexOf('.');
      if (e is File && dot >= 0 && extensionsVideo.contains(x.substring(dot)) && ++n > 1) {
        seul = false;
        break;
      }
    }
  } on Object {
    seul = false;
  }

  for (final candidat in ['$dossier$sep$stem.nfo', if (seul) '$dossier${sep}movie.nfo']) {
    final nfo = File(candidat);
    if (!await nfo.exists()) continue;
    try {
      final xml = (await nfo.readAsString()).replaceFirst('\uFEFF', '');
      if (!xml.toLowerCase().contains('<movie')) continue; // pas la fiche d'un film
      final titre = _balise(xml, 'title');
      infos.titre = titre.isEmpty ? null : titre;
      final orig = _balise(xml, 'originaltitle');
      infos.titreOriginal = orig.isEmpty ? null : orig;
      final plot = _balise(xml, 'plot');
      infos.resume = plot.isEmpty ? null : plot;
      infos.annee = int.tryParse(_balise(xml, 'year'));
      infos.duree = int.tryParse(_balise(xml, 'runtime'));
      infos.genres = [for (final m in RegExp(r'<genre>([\s\S]*?)</genre>', caseSensitive: false).allMatches(xml)) m[1]!.trim()];
      final id = _balise(xml, 'tmdbid');
      final uid = RegExp(r'<uniqueid[^>]*type="tmdb"[^>]*>(\d+)</uniqueid>', caseSensitive: false).firstMatch(xml)?[1];
      infos.tmdbId = int.tryParse(id.isNotEmpty ? id : (uid ?? ''));
      break;
    } on Object {
      // fichier illisible : on l'ignore
    }
  }

  for (final candidat in ['$dossier$sep$stem-poster.jpg', '$dossier$sep$stem.jpg', if (seul) ...['$dossier${sep}poster.jpg', '$dossier${sep}folder.jpg', '$dossier${sep}cover.jpg']]) {
    final img = File(candidat);
    if (await img.exists()) {
      infos.affiche = img;
      break;
    }
  }
  return infos.vide ? null : infos;
}

// ---------------- Accès par Internet (WebDAV en https) ----------------

String _decoder(String s) {
  try {
    return Uri.decodeFull(s);
  } on Object {
    return s;
  }
}

final _reponse = RegExp(r'<(?:\w+:)?response>([\s\S]*?)</(?:\w+:)?response>', caseSensitive: false);

/// Parcourt un dossier distant (WebDAV, https uniquement) : un seul sens, lecture seule (PROPFIND).
/// [enTetes] : en-têtes d'authentification ; [recuperer] remplaçable dans les tests.
Future<ListeSource> listerWebdav(
  String base, {
  Map<String, String> enTetes = const {},
  Set<String> ignores = const {},
  void Function(int)? progres,
  bool Function()? annule,
  Future<String?> Function(Uri, Map<String, String>)? recuperer,
}) async {
  final racine = Uri.parse(base.trim());
  if (racine.scheme != 'https') throw ArgumentError('Seul https est accepté');
  final fichiers = <FichierSource>[];
  final iso = <String>[];
  final prefixe = '/${racine.pathSegments.where((s) => s.isNotEmpty).join('/')}/';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);

  Future<String?> propfind(Uri u, Map<String, String> h) async {
    try {
      final r = await client.openUrl('PROPFIND', u).timeout(const Duration(seconds: 20));
      r.followRedirects = false;
      r.headers.set('Depth', '1');
      h.forEach(r.headers.set);
      final rep = await r.close().timeout(const Duration(seconds: 30));
      final texte = await rep.transform(utf8.decoder).join();
      return rep.statusCode == 207 ? texte : null;
    } on Object {
      return null;
    }
  }

  final lire = recuperer ?? propfind;
  final aVisiter = <String>[prefixe]; // chemins (encodés) des dossiers
  try {
    while (aVisiter.isNotEmpty) {
      if (annule?.call() ?? false) break;
      final chemin = aVisiter.removeLast();
      final corps = await lire(racine.replace(path: chemin), enTetes);
      if (corps == null) continue;
      for (final m in _reponse.allMatches(corps)) {
        final bloc = m[1]!;
        final href = RegExp(r'<(?:\w+:)?href>([\s\S]*?)</(?:\w+:)?href>', caseSensitive: false).firstMatch(bloc)?[1]?.trim();
        if (href == null) continue;
        var p = href;
        final u = Uri.tryParse(href);
        if (u != null && u.hasScheme) p = u.path;
        final dossier = RegExp(r'<(?:\w+:)?collection\s*/?>', caseSensitive: false).hasMatch(bloc);
        final decode = _decoder(p);
        final decodeBase = _decoder(prefixe);
        if (!decode.startsWith(decodeBase)) continue;
        var rel = decode.substring(decodeBase.length);
        if (rel.endsWith('/')) rel = rel.substring(0, rel.length - 1);
        if (rel.isEmpty) continue; // le dossier lui-même
        final nom = rel.split('/').last;
        if (dossier) {
          if (_ignore(nom, ignores) || rel.split('/').any((d) => _ignore(d, ignores))) continue;
          final enc = p.endsWith('/') ? p : '$p/';
          if (enc != chemin) aVisiter.add(enc);
          continue;
        }
        final dot = nom.lastIndexOf('.');
        final ext = dot < 0 ? '' : nom.substring(dot).toLowerCase();
        if (ext == '.iso') {
          iso.add(rel);
        } else if (extensionsVideo.contains(ext) && !nom.startsWith('.')) {
          final taille = int.tryParse(RegExp(r'<(?:\w+:)?getcontentlength>(\d+)<', caseSensitive: false).firstMatch(bloc)?[1] ?? '') ?? 0;
          DateTime date;
          try {
            date = HttpDate.parse(RegExp(r'<(?:\w+:)?getlastmodified>([^<]+)<', caseSensitive: false).firstMatch(bloc)![1]!.trim()).toLocal();
          } on Object {
            date = DateTime.now();
          }
          final morceaux = rel.split('/');
          fichiers.add(FichierSource(rel, morceaux.length > 1 ? morceaux.first : 'Films', taille, date));
          progres?.call(fichiers.length);
        }
      }
    }
  } finally {
    client.close(force: true);
  }
  fichiers.sort((a, b) => a.rel.compareTo(b.rel));
  return ListeSource(fichiers, iso);
}
