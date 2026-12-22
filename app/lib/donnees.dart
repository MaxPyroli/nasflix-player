import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// config.json : où est le catalogue (sur le PC) et où sont les films.
/// Les réglages de l'utilisateur sont dans %APPDATA%\Nasflix : l'appli les retrouve quelle que soit
/// la façon dont on l'ouvre, et une recompilation ne les efface pas.
/// Ordre de recherche : variable NASFLIX_CONFIG (démo, tests), ce dossier, dossier de l'exe, dossier courant.
class Config {
  final String dossierConfig;
  final String dossierCatalogue;
  final String racineFilms;
  /// Adresse https du même dossier, pour lire de partout sans VPN (vide = pas d'accès à distance).
  final String adresseDistante;
  /// Noms de dossiers à ne pas analyser (ex. « 0. A trier »), en plus des dossiers techniques des NAS.
  final List<String> dossiersIgnores;
  Config(this.dossierConfig, this.dossierCatalogue, this.racineFilms, {this.adresseDistante = '', this.dossiersIgnores = const []});

  /// Dossier personnel des réglages (null hors Windows).
  static String? get dossierUtilisateur {
    final appData = Platform.environment['APPDATA'];
    return appData == null ? null : '$appData${Platform.pathSeparator}Nasflix';
  }

  static Future<Config> charger() async {
    final sep = Platform.pathSeparator;
    final exe = File(Platform.resolvedExecutable).parent.path;
    final candidats = [
      Platform.environment['NASFLIX_CONFIG'],
      dossierUtilisateur,
      exe,
      Directory.current.path,
    ].whereType<String>();
    for (final dossier in candidats) {
      final f = File('$dossier${sep}config.json');
      if (await f.exists()) {
        try {
          final j = jsonDecode((await f.readAsString()).replaceFirst('\uFEFF', '')) as Map<String, dynamic>;
          // Réglages trouvés à côté de l'exe : on enregistrera désormais dans le dossier personnel.
          final cible = dossier == Platform.environment['NASFLIX_CONFIG'] ? dossier : (dossierUtilisateur ?? dossier);
          return Config(cible, (j['catalogue'] as String?) ?? dossier, (j['racine_films'] as String?) ?? '',
              adresseDistante: (j['adresse_distante'] as String?) ?? '',
              dossiersIgnores: List<String>.from(j['dossiers_ignores'] ?? const []));
        } catch (_) {
          return Config(dossier, dossier, ''); // fichier abîmé : on passe par l'écran de réglages
        }
      }
    }
    // Premier lancement : rien de réglé, l'écran de réglages s'ouvrira.
    final dossier = Platform.environment['NASFLIX_CONFIG'] ?? dossierUtilisateur ?? exe;
    return Config(dossier, dossier, '');
  }

  Future<void> enregistrer() async {
    await Directory(dossierConfig).create(recursive: true);
    await File('$dossierConfig${Platform.pathSeparator}config.json')
        .writeAsString(const JsonEncoder.withIndent('  ').convert({'catalogue': dossierCatalogue, 'racine_films': racineFilms, 'adresse_distante': adresseDistante, if (dossiersIgnores.isNotEmpty) 'dossiers_ignores': dossiersIgnores}));
  }

  String cheminFilm(Film f) => '$racineFilms${Platform.pathSeparator}${f.chemin.replaceAll('/', Platform.pathSeparator)}';
  File? affiche(Film f) => f.affiche == null ? null : File('$dossierCatalogue${Platform.pathSeparator}affiches${Platform.pathSeparator}${f.affiche}');
  File? fond(Film f) => f.fond == null ? null : File('$dossierCatalogue${Platform.pathSeparator}fonds${Platform.pathSeparator}${f.fond}');
}

class Film {
  final String chemin, categorie, titre;
  final String? titreOriginal, resume, affiche, fond;
  final int? annee, duree, tmdbId;
  final List<String> genres;
  final int taille;
  final DateTime dateAjout;

  /// Saga TMDB (Star Wars, Cars...) : sert à regrouper les films qui vont ensemble.
  final int? sagaId;
  final String? sagaNom;

  /// Série : ses saisons (null pour un film ou un épisode).
  final List<Saison>? saisons;

  /// Épisode : le titre de sa série et sa place (null pour un film ou une série).
  final String? serieTitre;
  final int? saison, episode;

  late final String cle = Catalogue.cleTitre(titre);

  /// Épisode : celui qui vient juste après (même saison, ou début de la saison suivante). Null pour le dernier.
  Film? suivant;

  Film.depuisJson(Map<String, dynamic> j)
      : chemin = j['chemin'],
        categorie = j['categorie'] ?? '',
        titre = j['titre'] ?? j['chemin'],
        titreOriginal = j['titre_original'],
        resume = j['resume'],
        affiche = j['affiche'],
        fond = j['fond'],
        annee = j['annee'],
        duree = j['duree'],
        tmdbId = j['tmdb_id'],
        genres = List<String>.from(j['genres'] ?? const []),
        taille = j['taille'] ?? 0,
        dateAjout = DateTime.tryParse(j['date_ajout'] ?? '') ?? DateTime(2000),
        sagaId = (j['collection'] as Map?)?['id'],
        sagaNom = (j['collection'] as Map?)?['nom'],
        saisons = null,
        serieTitre = null,
        saison = null,
        episode = null;

  /// Un épisode : c'est un « film » comme un autre pour le lecteur et la reprise de lecture.
  Film.episode(Map<String, dynamic> j, {required String serieTitre, required int saison})
      : chemin = j['chemin'],
        categorie = '',
        titre = j['titre'] ?? 'Épisode ${j['numero']}',
        titreOriginal = null,
        resume = j['resume'],
        affiche = null,
        fond = null,
        annee = null,
        duree = j['duree'],
        tmdbId = null,
        genres = const [],
        taille = j['taille'] ?? 0,
        dateAjout = DateTime.tryParse(j['date_ajout'] ?? '') ?? DateTime(2000),
        sagaId = null,
        sagaNom = null,
        saisons = null,
        serieTitre = serieTitre,
        saison = saison,
        episode = j['numero'];

  /// Une série : une fiche (affiche, résumé...) qui contient ses saisons et leurs épisodes.
  factory Film.serie(Map<String, dynamic> j) {
    final titre = (j['titre'] ?? j['chemin']) as String;
    final saisons = [
      for (final s in (j['saisons'] as List? ?? const []))
        Saison(s['numero'] as int, [
          for (final e in s['episodes'] as List) Film.episode(e as Map<String, dynamic>, serieTitre: titre, saison: s['numero'] as int),
        ]),
    ];
    final serie = Film._serie(j, titre, saisons);
    // Les épisodes « hors saison » (saison 0) ne s'enchaînent pas.
    final ordre = [for (final x in saisons.where((x) => x.numero > 0)) ...x.episodes];
    for (var i = 0; i + 1 < ordre.length; i++) {
      ordre[i].suivant = ordre[i + 1];
    }
    return serie;
  }

  Film._serie(Map<String, dynamic> j, this.titre, List<Saison> saisons)
      : chemin = j['chemin'],
        categorie = j['categorie'] ?? '',
        titreOriginal = j['titre_original'],
        resume = j['resume'],
        affiche = j['affiche'],
        fond = j['fond'],
        annee = j['annee'],
        duree = null,
        tmdbId = j['tmdb_id'],
        genres = List<String>.from(j['genres'] ?? const []),
        taille = j['taille'] ?? 0,
        dateAjout = DateTime.tryParse(j['date_ajout'] ?? '') ?? DateTime(2000),
        sagaId = null,
        sagaNom = null,
        saisons = saisons,
        serieTitre = null,
        saison = null,
        episode = null;

  bool get estSerie => saisons != null;
  bool get estEpisode => serieTitre != null;

  /// Tous les épisodes d'une série, dans l'ordre (vide pour un film).
  List<Film> get episodes => [for (final s in saisons ?? const <Saison>[]) ...s.episodes];

  /// Nom complet, pour le lecteur : « Breaking Bad · S01E02 · Cat's in the Bag... ».
  String get libelle => estEpisode ? '$serieTitre · S${(saison ?? 0).toString().padLeft(2, '0')}E${(episode ?? 0).toString().padLeft(2, '0')} · $titre' : titre;

  /// Petite ligne sous l'affiche : l'année, et le nombre de saisons pour une série.
  String? get sousTitre {
    if (!estSerie) return annee == null ? null : '$annee';
    final n = saisons!.where((s) => s.numero > 0).length;
    return [if (annee != null) '$annee', if (n > 0) '$n saison${n > 1 ? 's' : ''}'].join(' · ');
  }
}

class Saison {
  final int numero;
  final List<Film> episodes;
  const Saison(this.numero, this.episodes);
  String get libelle => numero == 0 ? 'Hors saison' : 'Saison $numero';
}

enum Groupe {
  categorie('Catégorie'),
  genre('Genre'),
  decennie('Décennie'),
  saga('Saga (films qui vont ensemble)'),
  tout('Tous les films (grille)');

  final String libelle;
  const Groupe(this.libelle);
}

enum Tri {
  titre('Titre (A → Z)'),
  anneeRecente('Année (récent d\'abord)'),
  anneeAncienne('Année (ancien d\'abord)'),
  ajoutRecent('Ajouté récemment'),
  duree('Durée (long d\'abord)');

  final String libelle;
  const Tri(this.libelle);
}

class Catalogue {
  final List<Film> films;
  final List<Film> series;
  Catalogue(this.films, {this.series = const []});

  /// Films et séries, ce qu'on affiche en affiches.
  late final List<Film> tous = [...films, ...series];

  static Future<Catalogue> charger(Config c) async {
    final f = File('${c.dossierCatalogue}${Platform.pathSeparator}catalogue.json');
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    return Catalogue(
      [for (final x in j['films'] as List) Film.depuisJson(x as Map<String, dynamic>)],
      series: [for (final x in (j['series'] as List? ?? const [])) Film.serie(x as Map<String, dynamic>)],
    );
  }

  /// Clé de tri d'un titre : minuscules, sans accents, sans « Le / La / Les / L' / The ... » au début.
  static String cleTitre(String t) {
    const de = 'àâäáãçéèêëíìîïñóòôöõúùûüýÿœ';
    const vers = 'aaaaaceeeeiiiinooooouuuuyyo';
    var s = t.toLowerCase().trim();
    s = s.split('').map((c) {
      final i = de.indexOf(c);
      return i >= 0 ? vers[i] : c;
    }).join();
    s = s.replaceFirst(RegExp(r"^(le|la|les|l'|un|une|des|the|a|an)\s*(?=\S)"), '');
    return s.replaceFirst(RegExp(r"^[^a-z0-9]+"), '');
  }

  static List<Film> trier(Iterable<Film> liste, Tri tri) {
    final l = [...liste];
    int parTitre(Film a, Film b) => a.cle.compareTo(b.cle);
    switch (tri) {
      case Tri.titre:
        l.sort(parTitre);
      case Tri.anneeRecente:
        // Les films sans année vont à la fin.
        l.sort((a, b) => (b.annee ?? -1) != (a.annee ?? -1) ? (b.annee ?? -1).compareTo(a.annee ?? -1) : parTitre(a, b));
      case Tri.anneeAncienne:
        l.sort((a, b) => (a.annee ?? 9999) != (b.annee ?? 9999) ? (a.annee ?? 9999).compareTo(b.annee ?? 9999) : parTitre(a, b));
      case Tri.ajoutRecent:
        l.sort((a, b) => b.dateAjout.compareTo(a.dateAjout));
      case Tri.duree:
        l.sort((a, b) => (b.duree ?? 0) != (a.duree ?? 0) ? (b.duree ?? 0).compareTo(a.duree ?? 0) : parTitre(a, b));
    }
    return l;
  }

  /// Regroupe les films en rangées selon [groupe], chaque rangée triée selon [tri].
  /// Pour `Groupe.tout`, une seule rangée « Tous les films ».
  Map<String, List<Film>> regrouper(Groupe groupe, Tri tri) {
    final m = <String, List<Film>>{};
    switch (groupe) {
      case Groupe.categorie:
        for (final f in tous) {
          m.putIfAbsent(f.categorie, () => []).add(f);
        }
      case Groupe.genre:
        for (final f in tous) {
          if (f.genres.isEmpty) {
            m.putIfAbsent('Sans genre', () => []).add(f);
          }
          for (final g in f.genres) {
            m.putIfAbsent(g, () => []).add(f);
          }
        }
      case Groupe.saga:
        // Une rangée par saga qui compte au moins 2 films ici ; tout le reste va dans « Autres films ».
        // (un film présent en double ne compte qu'une fois)
        final nombre = <int, Set<int>>{};
        for (final f in films) {
          if (f.sagaId != null) nombre.putIfAbsent(f.sagaId!, () => {}).add(f.tmdbId ?? f.chemin.hashCode);
        }
        for (final f in tous) {
          final saga = f.sagaId != null && (nombre[f.sagaId]?.length ?? 0) >= 2;
          m.putIfAbsent(saga ? f.sagaNom! : autres, () => []).add(f);
        }
      case Groupe.decennie:
        for (final f in tous) {
          final k = f.annee == null ? 'Année inconnue' : 'Années ${f.annee! ~/ 10 * 10}';
          m.putIfAbsent(k, () => []).add(f);
        }
      case Groupe.tout:
        m['Tous les films (${tous.length})'] = [...tous];
    }
    final cles = m.keys.toList();
    switch (groupe) {
      case Groupe.decennie:
        // Plus récent d'abord, « Année inconnue » à la fin.
        cles.sort((a, b) => a == 'Année inconnue' ? 1 : b == 'Année inconnue' ? -1 : b.compareTo(a));
      case Groupe.genre:
        cles.sort((a, b) => a == 'Sans genre' ? 1 : b == 'Sans genre' ? -1 : cleTitre(a).compareTo(cleTitre(b)));
      case Groupe.saga:
        cles.sort((a, b) => a == autres ? 1 : b == autres ? -1 : cleTitre(a).compareTo(cleTitre(b)));
      default:
        cles.sort(); // « 1. », « 2. »... donnent l'ordre voulu pour les catégories
    }
    return {for (final k in cles) k: groupe == Groupe.saga && k != autres ? chronologique(m[k]!) : trier(m[k]!, tri)};
  }

  static const autres = 'Autres films';

  /// Du plus ancien au plus récent : l'ordre dans lequel on regarde une saga.
  static List<Film> chronologique(Iterable<Film> liste) => [...liste]
    ..sort((a, b) => (a.annee ?? 9999) != (b.annee ?? 9999) ? (a.annee ?? 9999).compareTo(b.annee ?? 9999) : a.cle.compareTo(b.cle));

  /// Les films de la même saga que [f] (lui compris), dans l'ordre ; vide s'il n'y en a pas au moins deux ici.
  List<Film> saga(Film f) {
    if (f.sagaId == null) return const [];
    // Un film présent en double (deux fichiers) n'apparaît qu'une fois, et c'est [f] qui est gardé.
    final vus = <int>{f.tmdbId ?? f.chemin.hashCode};
    final l = chronologique(films.where((x) => x.sagaId == f.sagaId)).where((x) => x.chemin == f.chemin || vus.add(x.tmdbId ?? x.chemin.hashCode)).toList();
    return l.length >= 2 ? l : const [];
  }

  List<Film> recents([int n = 20]) => ([...tous]..sort((a, b) => b.dateAjout.compareTo(a.dateAjout))).take(n).toList();

  List<Film> chercher(String q) {
    String norm(String s) => s.toLowerCase();
    final n = norm(q.trim());
    if (n.isEmpty) return [];
    return tous.where((f) => norm(f.titre).contains(n) || norm(f.titreOriginal ?? '').contains(n)).toList();
  }
}

/// Positions de lecture, enregistrées localement (jamais sur le NAS).
class Reprise {
  final SharedPreferences _p;
  Reprise._(this._p);
  static Future<Reprise> charger() async => Reprise._(await SharedPreferences.getInstance());

  /// Petits réglages (mode d'affichage, tri) mémorisés sur ce PC.
  String? lire(String cle) => _p.getString('reglage:$cle');
  Future<void> ecrire(String cle, String valeur) => _p.setString('reglage:$cle', valeur);

  static const _pref = 'pos:';
  Duration? position(Film f) {
    final ms = _p.getInt('$_pref${f.chemin}');
    return ms == null ? null : Duration(milliseconds: ms);
  }

  /// A-t-on fini ce film / cet épisode ? (sert à proposer le suivant et à cocher les épisodes vus)
  static const _vuPref = 'vu:';
  bool vu(Film f) => _p.getBool('$_vuPref${f.chemin}') ?? false;

  Future<void> enregistrer(Film f, Duration pos, Duration total) async {
    // Presque fini (95 %) ou tout début : on oublie la position.
    final fini = total.inSeconds > 0 && pos.inSeconds / total.inSeconds > 0.95;
    if (fini) await _p.setBool('$_vuPref${f.chemin}', true);
    if (fini || pos.inSeconds < 10) {
      await _p.remove('$_pref${f.chemin}');
    } else {
      await _p.setInt('$_pref${f.chemin}', pos.inMilliseconds);
    }
  }

  /// Avancement d'un film commencé (0 à 1), null s'il n'est pas commencé ou si la durée est inconnue.
  double? fraction(Film f) {
    if (f.estSerie) {
      final e = episodeEnCours(f);
      return e == null ? null : fraction(e);
    }
    final p = position(f);
    if (p == null || f.duree == null || f.duree == 0) return null;
    return (p.inSeconds / (f.duree! * 60)).clamp(0.0, 1.0);
  }

  /// L'épisode commencé d'une série (le dernier dans l'ordre, s'il y en a plusieurs).
  Film? episodeEnCours(Film serie) {
    Film? r;
    for (final e in serie.episodes) {
      if (_p.containsKey('$_pref${e.chemin}')) r = e;
    }
    return r;
  }

  /// L'épisode à lire maintenant : celui en cours, sinon le premier non vu après le dernier vu,
  /// et si tout est vu, le tout premier.
  Film? prochain(Film serie) {
    final enCours = episodeEnCours(serie);
    if (enCours != null) return enCours;
    final eps = serie.episodes;
    if (eps.isEmpty) return null;
    final dernierVu = eps.lastIndexWhere(vu);
    return dernierVu + 1 < eps.length ? eps[dernierVu + 1] : eps.first;
  }

  /// Une série est « à reprendre » si un épisode est commencé, ou si on en a vu quelques-uns sans tout finir.
  bool serieAReprendre(Film serie) {
    final eps = serie.episodes;
    return episodeEnCours(serie) != null || (eps.any(vu) && !eps.every(vu));
  }

  /// Films et séries commencés, pour la rangée « Reprendre ».
  List<Film> aReprendre(Catalogue c) => [
        ...c.films.where((f) => _p.containsKey('$_pref${f.chemin}')),
        ...c.series.where(serieAReprendre),
      ];
}
