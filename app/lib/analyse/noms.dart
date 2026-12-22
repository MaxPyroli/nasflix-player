/// Nettoyage des noms de fichiers et comparaison de titres.
/// Port fidèle de catalogue/nettoyage.py et catalogue/series.py : mêmes règles, mêmes résultats.
library;

const romains = {'ii': 2, 'iii': 3, 'iv': 4, 'v': 5, 'vi': 6, 'vii': 7, 'viii': 8, 'ix': 9, 'x': 10};

// Mots qui marquent la fin du titre (tout ce qui suit est ignoré).
final _junk = RegExp(
  r'^(\d{3,4}p|4k|uhd|hdr\d*|hdr10\+?|dv|dovi|sdr|x26[45]|h26[45]|hevc|avc|xvid|divx|10bits?|8bits?|'
  r'bluray|blu-?ray|bdrip|brrip|dvdrip|dvdscr|webrip|web-?dl|web|hdrip|hdtv|remux|hdlight|hd|'
  r'dts(-?hd)?|dts-?x|ma|truehd|eac3|e-?ac-?3|ac3|aac|dd|ddp\d*|dd\+|atmos|flac|mp3|'
  r'multi|multi\d*|vff|vfq|vf2?|vfi|vo|vostfr|subfrench|truefrench|french|fr|eng|english|german|'
  r'proper|repack|extended|unrated|remastered|imax|complete)(-.*)?$',
  caseSensitive: false,
);

bool _estAnnee(String tok) {
  if (!RegExp(r'^(19|20)\d\d$').hasMatch(tok)) return false;
  return int.parse(tok) <= DateTime.now().year + 1;
}

String _retirer(String s, String caracteres) {
  var a = 0, b = s.length;
  while (a < b && caracteres.contains(s[a])) {
    a++;
  }
  while (b > a && caracteres.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

String _espaces(String s) => s.replaceAll(RegExp(r'\s+'), ' ');

/// 'Armageddon.1998.MULTi.mkv' -> ('Armageddon', 1998).
({String titre, int? annee}) nettoyer(String nomFichier) {
  final stem = nomFichier.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,4}$'), '');
  var s = stem.replaceAll('_', ' ').replaceAll('.', ' ');
  s = s.replaceAllMapped(RegExp(r'[\[\(\{]\s*((?:19|20)\d\d)\s*[\]\)\}]'), (m) => ' ${m[1]} '); // (2013) -> 2013
  s = s.replaceAll(RegExp(r'[\[\{][^\]\}]*[\]\}]'), ' '); // [groupe], {tag}
  s = _espaces(s).trim();

  final tokens = s.split(' ');
  final titreTokens = <String>[];
  int? annee;
  for (var i = 0; i < tokens.length; i++) {
    final tok = tokens[i];
    if (_estAnnee(tok) && i > 0) {
      annee = int.parse(tok);
      break;
    }
    if (i > 0 && _junk.hasMatch(_retirer(tok, '-()'))) {
      // une année peut suivre plus loin ("... - 1080p - 2013 - Multi")
      for (final t2 in tokens.skip(i + 1)) {
        if (_estAnnee(t2)) {
          annee = int.parse(t2);
          break;
        }
      }
      break;
    }
    titreTokens.add(tok);
  }

  var titre = _retirer(titreTokens.join(' '), ' -');
  // "Man of steel - Man of steel -" -> doublon, on garde une fois
  final parts = titre.split(RegExp(r'\s+-\s+')).map((p) => p.trim()).where((p) => _retirer(p, ' -').isNotEmpty).toList();
  final vus = <String>[];
  for (final p in parts) {
    if (!vus.any((v) => v.toLowerCase() == p.toLowerCase())) vus.add(p);
  }
  titre = vus.length <= 1 ? vus.join(' ') : vus.join(' - ');
  titre = titre.replaceFirst(RegExp(r'\s+-\s*$'), '');
  titre = _retirer(titre, ' -');
  titre = _espaces(titre);
  if (titre.isEmpty) titre = _espaces(s); // tout a été retiré : on garde le nom brut
  return (titre: titre, annee: annee);
}

final _motsEpisode = RegExp(r'(?<![\p{L}\p{N}_])(?:episode|épisode|chapitre|chapter)(?![\p{L}\p{N}_])', caseSensitive: false, unicode: true);

/// Tous les numéros (chiffres 1-2 caractères, romains II-X) présents dans un texte.
Set<int> numeros(String texte) {
  final res = <int>{};
  for (final m in RegExp(r'[A-Za-z]+|\d+').allMatches(texte)) {
    final tok = m[0]!;
    if (RegExp(r'^\d+$').hasMatch(tok)) {
      if (tok.length <= 2) res.add(int.parse(tok));
    } else if (romains.containsKey(tok.toLowerCase())) {
      res.add(romains[tok.toLowerCase()]!);
    }
  }
  return res;
}

/// 'Cars Ii' -> ('Cars', 2) ; 'Jurassic Park 3' -> ('Jurassic Park', 3) ; sinon (titre, null).
({String base, int? numero}) numeroDeSuite(String titre) {
  if (_motsEpisode.hasMatch(titre)) return (base: titre, numero: null);
  final m = RegExp(r'^(.*?)[\s-]+(\d{1,2}|[IVXivx]{2,4})\s*-?\s*$').firstMatch(titre.trim());
  if (m == null || _retirer(m[1]!, ' -').isEmpty) return (base: titre, numero: null);
  final tok = m[2]!;
  final n = RegExp(r'^\d+$').hasMatch(tok) ? int.parse(tok) : romains[tok.toLowerCase()];
  if (n == null || n < 2 || n > 9) return (base: titre, numero: null);
  return (base: _retirer(m[1]!, ' -'), numero: n);
}

final _mots = r'(?:saga|collection|trilogie|quadrilogie|anthologie|série de films|film series)';

/// « Toy Story - Saga » / « Saga Harry Potter » / « Star Wars Collection » -> le nom seul.
String nomSaga(String nom) {
  var n = nom.replaceFirst(RegExp('\\s*[-–:(]*\\s*$_mots\\s*\\)?\\s*\$', caseSensitive: false), '');
  n = n.replaceFirst(RegExp('^$_mots\\s*(?:de |des |du |d\')?\\s*', caseSensitive: false), '');
  n = _retirer(n, ' -–:');
  return n.isEmpty ? nom : n;
}

// ---- Séries ----
final _sxxeyy = RegExp(r'(?<![a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,3})(?!\d)', caseSensitive: false);
final _nxnn = RegExp(r'(?<![a-z0-9])(\d{1,2})x(\d{2,3})(?![a-z0-9])', caseSensitive: false);
final _troisChiffres = RegExp(r'(?<![a-z0-9])(\d)(\d{2})(?![a-z0-9])', caseSensitive: false);
final _episode = RegExp(r'(?<![a-z0-9])(?:episode|épisode|ep|e)[ ._-]?(\d{1,3})(?![a-z0-9])', caseSensitive: false);
final _saisonDossier = RegExp(r'(?:saison|season)[ ._-]*(\d{1,2})(?!\d)|(?<![a-z0-9])s(\d{1,2})(?![a-z0-9])', caseSensitive: false);

int? _saisonDuDossier(List<String> dossiers) {
  for (final d in dossiers.reversed) {
    final m = _saisonDossier.firstMatch(d);
    if (m != null) return int.parse(m[1] ?? m[2]!);
  }
  return null;
}

/// (saison, épisode) d'un fichier de série d'après son chemin relatif, ou null si on ne sait pas.
({int saison, int episode})? numeroter(String cheminRelatif) {
  final parts = cheminRelatif.replaceAll('\\', '/').split('/');
  final nom = parts.last;
  final dossiers = parts.sublist(0, parts.length - 1);
  // Beaucoup de téléchargements mettent le même nom dans un sous-dossier : on regarde aussi lui.
  for (final texte in [nom, ...dossiers.reversed.where(_sxxeyy.hasMatch)]) {
    final m = _sxxeyy.firstMatch(texte);
    if (m != null) return (saison: int.parse(m[1]!), episode: int.parse(m[2]!));
  }
  var m = _nxnn.firstMatch(nom);
  if (m != null) return (saison: int.parse(m[1]!), episode: int.parse(m[2]!));
  m = _troisChiffres.firstMatch(nom);
  if (m != null) return (saison: int.parse(m[1]!), episode: int.parse(m[2]!));
  m = _episode.firstMatch(nom);
  if (m != null) return (saison: _saisonDuDossier(dossiers) ?? 1, episode: int.parse(m[1]!));
  return null;
}

String nomSerie(String dossier) => _espaces(dossier.replaceAll(RegExp(r'[._]'), ' ')).trim();

// ---- Comparaison de titres (équivalent de difflib.SequenceMatcher.ratio) ----

int _correspondances(String a, int a0, int a1, String b, int b0, int b1) {
  // plus long bloc commun ; à égalité, le plus tôt dans a puis dans b (comme difflib)
  var meilleur = 0, ia = 0, ib = 0;
  var precedent = List<int>.filled(b1 - b0 + 1, 0);
  for (var i = a0; i < a1; i++) {
    final courant = List<int>.filled(b1 - b0 + 1, 0);
    for (var j = b0; j < b1; j++) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        final k = precedent[j - b0] + 1;
        courant[j - b0 + 1] = k;
        if (k > meilleur) {
          meilleur = k;
          ia = i - k + 1;
          ib = j - k + 1;
        }
      }
    }
    precedent = courant;
  }
  if (meilleur == 0) return 0;
  return meilleur + _correspondances(a, a0, ia, b, b0, ib) + _correspondances(a, ia + meilleur, a1, b, ib + meilleur, b1);
}

double ressemblance(String a, String b) {
  final total = a.length + b.length;
  if (total == 0) return 1.0;
  return 2.0 * _correspondances(a, 0, a.length, b, 0, b.length) / total;
}

/// Un titre mis en forme pour comparer : minuscules, ponctuation retirée, chiffres romains -> chiffres.
String normaliser(String x) {
  final propre = x.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), ' ');
  return propre.split(RegExp(r'\s+')).where((m) => m.isNotEmpty).map((m) => romains[m]?.toString() ?? m).join(' ');
}

double score(String q, Map<String, dynamic> r, [List<String> cles = const ['title', 'original_title']]) {
  final a = normaliser(q);
  var meilleur = 0.0;
  for (final k in cles) {
    final v = ressemblance(a, normaliser((r[k] as String?) ?? ''));
    if (v > meilleur) meilleur = v;
  }
  return meilleur;
}
