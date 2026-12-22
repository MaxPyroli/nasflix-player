import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import 'donnees.dart';
import 'mouvement.dart';
import 'theme_appli.dart';
import 'voyage.dart';

typedef Lire = void Function(Film film, {bool depuisLeDebut, Rect? depart, double? rayon});

/// L'emplacement du panneau de détails, juste au-dessus d'une rangée.
/// Il se déplie (hauteur + fondu) quand [film] apparaît, se replie quand il redevient null,
/// et change de contenu en fondu quand on clique un autre film de la même rangée.
class ZonePanneau extends StatefulWidget {
  final Film? film; // null = fermé
  final Config config;
  final ThemeAppli theme;
  final Reprise reprise;
  final List<Film> Function(Film) sagaDe;
  final Lire onLire;
  final void Function(Film) onChoisir;
  final VoidCallback onFermer;
  // L'affiche qui voyage entre la rangée et le panneau : le film concerné, son repère, et si elle est en route.
  final String? vol;
  final GlobalKey? cleAffiche;
  final bool afficheCachee;
  const ZonePanneau({
    super.key,
    required this.film,
    required this.config,
    required this.theme,
    required this.reprise,
    required this.sagaDe,
    required this.onLire,
    required this.onChoisir,
    required this.onFermer,
    this.vol,
    this.cleAffiche,
    this.afficheCachee = false,
  });

  @override
  State<ZonePanneau> createState() => _EtatZone();
}

class _EtatZone extends State<ZonePanneau> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Mouvement.panneau, reverseDuration: Mouvement.panneauRetour);
  late final Animation<double> _taille = CurvedAnimation(parent: _c, curve: Mouvement.courbePanneau, reverseCurve: Mouvement.courbePanneau);
  // Le contenu apparaît un peu après le début de l'ouverture, et disparaît tout de suite à la fermeture.
  late final Animation<double> _contenu = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.25, 1.0, curve: Curves.easeOut),
    reverseCurve: const Interval(0.5, 1.0, curve: Curves.easeIn),
  );

  Film? _montre; // reste affiché pendant le repli

  @override
  void initState() {
    super.initState();
    _montre = widget.film;
    if (_montre != null) _c.value = 1;
    _c.addStatusListener((s) {
      if (s == AnimationStatus.dismissed && widget.film == null && mounted) setState(() => _montre = null);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.duration = Mouvement.duree(context, Mouvement.panneau);
    _c.reverseDuration = Mouvement.duree(context, Mouvement.panneauRetour);
  }

  @override
  void didUpdateWidget(ZonePanneau ancien) {
    super.didUpdateWidget(ancien);
    if (widget.film != null) {
      _montre = widget.film;
      if (_c.status != AnimationStatus.completed && _c.status != AnimationStatus.forward) _c.forward();
    } else if (ancien.film != null) {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = _montre;
    if (f == null) return const SizedBox(width: double.infinity);
    // Toujours la même hauteur, quel que soit le film : elle ne dépend que de la fenêtre.
    // (Trop petite fenêtre : le panneau prend la hauteur de son contenu et la page défile.)
    final dispo = MediaQuery.sizeOf(context).height - 120;
    final double? hauteur = dispo >= 520 ? min(dispo, 620.0) : null;
    // Pendant qu'il se déplie, le panneau garde ses coins du bas arrondis (au lieu d'être coupé droit).
    return ClipRRect(
      clipper: const _BasArrondi(),
      child: SizeTransition(
      sizeFactor: _taille,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _contenu,
        child: AnimatedBuilder(
          animation: _contenu,
          builder: (_, enfant) {
            // Décalage en pixels entiers : à mi-pixel, le bord haut du panneau laisse passer un filet clair qui scintille.
            final dpr = MediaQuery.devicePixelRatioOf(context);
            return Transform.translate(offset: Offset(0, (-16 * (1 - _contenu.value) * dpr).round() / dpr), child: enfant);
          },
          child: AnimatedSize(
            duration: Mouvement.duree(context, Mouvement.normal),
            curve: Mouvement.sortie,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: Mouvement.duree(context, Mouvement.normal),
              layoutBuilder: (actuel, precedents) => Stack(alignment: Alignment.topCenter, children: [...precedents, if (actuel != null) actuel]),
              child: Padding(
                key: ValueKey(f.chemin),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                // Calque à part : l'ouverture ne redessine pas tout le contenu à chaque image.
                child: RepaintBoundary(child: PanneauFilm(
                  film: f,
                  config: widget.config,
                  theme: widget.theme,
                  reprise: widget.reprise,
                  saga: widget.sagaDe(f),
                  onLire: widget.onLire,
                  onChoisir: widget.onChoisir,
                  onFermer: widget.onFermer,
                  hauteur: hauteur,
                  cleAffiche: f.chemin == widget.vol ? widget.cleAffiche : null,
                  afficheCachee: f.chemin == widget.vol && widget.afficheCachee,
                )),
              ),
            ),
          ),
        ),
      ),
    ));
  }
}

/// Découpe qui suit le bord bas du panneau : marges de 16 sur les côtés et 4 en bas, comme le panneau lui-même.
class _BasArrondi extends CustomClipper<RRect> {
  const _BasArrondi();

  @override
  RRect getClip(Size size) {
    final rayon = Radius.circular(size.width - 32 < 640 ? 18 : 26);
    return RRect.fromLTRBAndCorners(16, 0, max(16.0, size.width - 16), max(0.0, size.height - 4), bottomLeft: rayon, bottomRight: rayon);
  }

  @override
  bool shouldReclip(_BasArrondi ancien) => false;
}

/// Tout ce qu'on sait d'un film ou d'une série : affiche, titres, durée, genres, résumé complet,
/// boutons de lecture, films de la même saga, épisodes par saison, emplacement du fichier.
/// Sert dans le panneau déplié de l'accueil et sur la fiche plein écran (depuis la recherche).
class PanneauFilm extends StatefulWidget {
  final Film film;
  final Config config;
  final ThemeAppli theme;
  final Reprise reprise;
  final List<Film> saga;
  final Lire onLire;
  final void Function(Film) onChoisir;
  final VoidCallback? onFermer; // null = pas de croix (fiche plein écran)
  final GlobalKey? cleAffiche; // repère de l'affiche quand elle arrive en voyageant
  final bool afficheCachee; // vrai tant qu'elle est en route
  final double? hauteur; // hauteur imposée (panneau de l'accueil) ; null = selon le contenu
  const PanneauFilm({
    super.key,
    required this.film,
    required this.config,
    required this.theme,
    required this.reprise,
    required this.onLire,
    required this.onChoisir,
    this.saga = const [],
    this.onFermer,
    this.cleAffiche,
    this.afficheCachee = false,
    this.hauteur,
  });

  static String duree(int minutes) => minutes >= 60 ? '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}' : '$minutes min';

  static String taille(int octets) {
    if (octets <= 0) return '';
    const go = 1024 * 1024 * 1024;
    return octets >= go ? '${(octets / go).toStringAsFixed(1).replaceAll('.', ',')} Go' : '${(octets / (1024 * 1024)).round()} Mo';
  }

  static String _categorie(String s) => s.replaceFirst(RegExp(r'^\d+\.\s*'), '');

  static String _horloge(Duration d) {
    String d2(int n) => n.toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:${d2(d.inMinutes % 60)}:${d2(d.inSeconds % 60)}' : '${d2(d.inMinutes)}:${d2(d.inSeconds % 60)}';
  }

  static String codeEpisode(Film e) => 'S${(e.saison ?? 0).toString().padLeft(2, '0')}E${(e.episode ?? 0).toString().padLeft(2, '0')}';

  @override
  State<PanneauFilm> createState() => _EtatPanneau();
}

class _EtatPanneau extends State<PanneauFilm> with SingleTickerProviderStateMixin {
  Film get film => widget.film;
  ThemeAppli get theme => widget.theme;
  Reprise get reprise => widget.reprise;

  // Le contenu arrive par étapes pendant que le panneau s'ouvre.
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();
  late int? _saison = _saisonDeDepart();
  // Vérifié une seule fois : le NAS peut être lent à répondre.
  late final Future<bool> _fichierPresent = widget.config.racineFilms.isEmpty || film.estSerie
      ? Future.value(true)
      : File(widget.config.cheminFilm(film)).exists().catchError((_) => true);

  int? _saisonDeDepart() {
    if (!film.estSerie) return null;
    final suivant = reprise.prochain(film);
    return suivant?.saison ?? film.saisons!.firstOrNull?.numero;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) _anim.value = 1;
  }

  ScrollController? _defileSaga;

  @override
  void dispose() {
    _defileSaga?.dispose();
    _anim.dispose();
    super.dispose();
  }

  Widget _etape(double debut, double fin, Widget enfant) => AnimatedBuilder(
        animation: _anim,
        child: enfant,
        builder: (_, enf) {
          final t = Interval(debut, fin, curve: Mouvement.sortie).transform(_anim.value);
          return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: enf));
        },
      );

  Widget _puce(String texte) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
        child: Text(texte, style: TextStyle(fontSize: 12.5, color: theme.texte.withValues(alpha: 0.9))),
      );

  Widget _boutons() {
    final Film? cible = film.estSerie ? reprise.prochain(film) : film;
    if (cible == null) return const SizedBox();
    final pos = reprise.position(cible);
    final code = film.estSerie ? ' ${PanneauFilm.codeEpisode(cible)}' : '';
    final commence = pos != null || (film.estSerie && reprise.serieAReprendre(film));
    final String texte = pos != null
        ? 'Reprendre$code à ${PanneauFilm._horloge(pos)}'
        : commence
            ? 'Continuer$code'
            : film.estSerie
                ? 'Lecture$code'
                : 'Lecture';
    return Wrap(spacing: 8, runSpacing: 8, children: [
      Builder(
        builder: (bouton) => FilledButton.icon(
          autofocus: true,
          onPressed: () => widget.onLire(cible, depart: rectDe(bouton)),
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(texte),
        ),
      ),
      if (pos != null)
        Builder(builder: (bouton) => TextButton(
          onPressed: () => widget.onLire(cible, depuisLeDebut: true, depart: rectDe(bouton)),
          style: TextButton.styleFrom(backgroundColor: theme.surface.withValues(alpha: 0.9), padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
          child: const Text('Depuis le début'),
        )),
    ]);
  }

  Widget _saga(bool etroit) {
    final nom = film.sagaNom ?? 'saga';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dans la même saga · $nom', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.texteSecondaire)),
      const SizedBox(height: 8),
      Wrap(spacing: 14, runSpacing: 14, children: [
        for (final x in widget.saga) _mini(x, etroit ? 92.0 : 118.0),
      ]),
    ]);
  }

  /// La saga sur une seule ligne (panneau à hauteur fixe) : glisser à la souris ou flèches.
  Widget _sagaEnLigne(double largeur) {
    final nom = film.sagaNom ?? 'saga';
    final pas = largeur + 14;
    return LayoutBuilder(builder: (context, c) {
      final total = widget.saga.length * pas - 14;
      final deborde = total > c.maxWidth;
      // On montre d'emblée le film courant, avec celui d'avant.
      final rang = widget.saga.indexWhere((x) => x.chemin == film.chemin);
      final defile = _defileSaga ??= ScrollController(initialScrollOffset: ((rang - 1) * pas).clamp(0.0, max(0.0, total - c.maxWidth)).toDouble());
      void glisser(int sens) {
        if (!defile.hasClients) return;
        final cible = (defile.offset + sens * c.maxWidth * 0.8).clamp(0.0, defile.position.maxScrollExtent);
        defile.animateTo(cible, duration: Mouvement.duree(context, Mouvement.normal), curve: Mouvement.sortie);
      }

      Widget fleche(IconData i, int sens) => IconButton(icon: Icon(i, size: 20), visualDensity: VisualDensity.compact, onPressed: () => glisser(sens));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 36,
          child: Row(children: [
            Expanded(
              child: Text('Dans la même saga · $nom',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.texteSecondaire)),
            ),
            if (deborde) ...[fleche(Icons.chevron_left_rounded, -1), fleche(Icons.chevron_right_rounded, 1)],
          ]),
        ),
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
          child: SingleChildScrollView(
            controller: defile,
            scrollDirection: Axis.horizontal,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final x in widget.saga) Padding(padding: const EdgeInsets.only(right: 14), child: _mini(x, largeur)),
            ]),
          ),
        ),
      ]);
    });
  }

  /// Une affiche de la saga : assez grande pour la reconnaître, l'année dessous pour l'ordre de sortie.
  Widget _mini(Film x, double l) {
    final img = widget.config.affiche(x);
    final actuel = x.chemin == film.chemin;
    final vide = Container(color: theme.surface, alignment: Alignment.center, padding: const EdgeInsets.all(6), child: Text(x.titre, maxLines: 5, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: theme.texteSecondaire)));
    return Tooltip(
      message: '${x.titre}${x.annee == null ? '' : ' (${x.annee})'}',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: actuel ? null : () => widget.onChoisir(x),
        child: SizedBox(
          width: l,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AnimatedContainer(
              duration: Mouvement.duree(context, Mouvement.normal),
              width: l,
              height: l * 1.5,
              foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: actuel ? theme.accent : Colors.transparent, width: 2.5)),
              child: Opacity(
                opacity: actuel ? 1 : 0.88,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: img == null ? vide : Image.file(img, fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_, __, ___) => vide),
                ),
              ),
            ),
            if (x.annee != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 2),
                child: Text('${x.annee}', style: TextStyle(fontSize: 12, fontWeight: actuel ? FontWeight.w700 : FontWeight.w500, color: actuel ? theme.accent : theme.texteSecondaire)),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _episodes({bool remplit = false}) {
    final saisons = film.saisons!;
    if (saisons.isEmpty) return const SizedBox();
    final courante = saisons.firstWhere((s) => s.numero == _saison, orElse: () => saisons.first);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (saisons.length > 1) _choixSaisons(saisons, courante, enLigne: remplit),
      if (saisons.length > 1) const SizedBox(height: 10),
      _cadreEpisodes(remplit, Container(
        constraints: remplit ? null : const BoxConstraints(maxHeight: 310),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.28), borderRadius: BorderRadius.circular(16)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ListView.builder(
            shrinkWrap: !remplit,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: courante.episodes.length,
            itemBuilder: (_, i) => _ligneEpisode(courante.episodes[i]),
          ),
        ),
      )),
    ]);
  }

  /// À hauteur fixe, les saisons tiennent sur une ligne (qui défile) pour laisser la place aux épisodes.
  Widget _choixSaisons(List<Saison> saisons, Saison courante, {required bool enLigne}) {
    final puces = [
      for (final s in saisons)
        ChoiceChip(
          label: Text(s.libelle),
          selected: s.numero == courante.numero,
          showCheckmark: false,
          onSelected: (_) => setState(() => _saison = s.numero),
        ),
    ];
    if (!enLigne) return Wrap(spacing: 8, runSpacing: 8, children: puces);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [for (final p in puces) Padding(padding: const EdgeInsets.only(right: 8), child: p)]),
      ),
    );
  }

  Widget _cadreEpisodes(bool remplit, Widget liste) => remplit ? Expanded(child: liste) : liste;

  Widget _ligneEpisode(Film e) {
    final fraction = reprise.fraction(e);
    final vu = reprise.vu(e);
    final enCours = reprise.position(e) != null;
    return _LigneSurbrillance(
      accent: theme.accent,
      // Le rouge part du cadre allumé (sans la marge autour) et garde ses coins.
      onTap: (ligne) {
        final r = rectDe(ligne);
        widget.onLire(e, depart: r == null ? null : _LigneSurbrillance.marge.deflateRect(r), rayon: _LigneSurbrillance.rayon);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(children: [
          SizedBox(width: 34, child: Text('${e.episode}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: theme.texteSecondaire))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              if (e.resume != null) Text(e.resume!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: theme.texteSecondaire)),
              if (fraction != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: fraction, minHeight: 3, backgroundColor: Colors.white12, color: theme.accent)),
                ),
            ]),
          ),
          if (e.duree != null) ...[
            const SizedBox(width: 12),
            Text(PanneauFilm.duree(e.duree!), style: TextStyle(fontSize: 12, color: theme.texteSecondaire)),
          ],
          const SizedBox(width: 12),
          Icon(vu ? Icons.check_circle_rounded : (enCours ? Icons.play_circle_rounded : Icons.play_arrow_rounded), size: 20, color: vu || enCours ? theme.accent : theme.texteSecondaire),
        ]),
      ),
    );
  }

  Widget _fichier() {
    final infos = [film.chemin, PanneauFilm.taille(film.taille)].where((s) => s.isNotEmpty).join('  ·  ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(infos, style: TextStyle(fontSize: 12, color: theme.texteSecondaire.withValues(alpha: 0.9))),
      FutureBuilder<bool>(
        future: _fichierPresent,
        builder: (_, snap) => snap.data == false
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('⚠ Fichier introuvable (NAS éteint ou hors réseau ?) : ${widget.config.cheminFilm(film)}', style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
              )
            : const SizedBox(),
      ),
    ]);
  }

  List<Widget> _entete(String dessus, List<String> puces, bool etroit, bool fixe) => [
                  Padding(
                    padding: EdgeInsets.only(right: widget.onFermer == null ? 0 : 44),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _etape(0.0, 0.4, Text(dessus, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: theme.accent, fontWeight: FontWeight.w600))),
                      const SizedBox(height: 4),
                      _etape(
                          0.06,
                          0.5,
                          Text(film.titre,
                              maxLines: fixe ? 2 : 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: etroit ? 24 : 38, fontWeight: FontWeight.w800, letterSpacing: etroit ? -0.8 : -1.4, height: 1.03))),
                      if (film.titreOriginal != null && film.titreOriginal != film.titre)
                        _etape(0.08, 0.52, Padding(padding: const EdgeInsets.only(top: 4), child: Text(film.titreOriginal!, style: TextStyle(color: theme.texteSecondaire)))),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  _etape(0.14, 0.6, Wrap(spacing: 8, runSpacing: 6, children: [for (final p in puces) _puce(p)])),
                  const SizedBox(height: 14),
                  _etape(0.22, 0.7, _boutons()),
                  const SizedBox(height: 14),
      ];

  Widget _grandeAffiche(File image, double largeur) => Container(
        width: largeur,
        height: largeur * 1.5,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.file(image, fit: BoxFit.cover, cacheWidth: Mouvement.resolutionAffiche, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final serie = film.estSerie;
    final pos = serie ? null : reprise.position(film);
    final suivant = serie ? reprise.prochain(film) : null;
    final String dessus = pos != null
        ? (film.duree == null ? 'Reprendre · ${pos.inMinutes} min' : 'Reprendre · ${pos.inMinutes} min sur ${PanneauFilm.duree(film.duree!)}')
        : serie && suivant != null && reprise.serieAReprendre(film)
            ? 'À suivre · ${PanneauFilm.codeEpisode(suivant)}'
            : serie
                ? 'Série'
                : PanneauFilm._categorie(film.categorie);
    final nbEpisodes = film.episodes.length;
    final nbSaisons = film.saisons?.where((s) => s.numero > 0).length ?? 0;
    final puces = [
      if (film.annee != null) '${film.annee}',
      if (serie && nbSaisons > 0) '$nbSaisons saison${nbSaisons > 1 ? 's' : ''}',
      if (serie) '$nbEpisodes épisode${nbEpisodes > 1 ? 's' : ''}',
      if (!serie && film.duree != null) PanneauFilm.duree(film.duree!),
      ...film.genres,
    ];
    final fond = widget.config.fond(film);
    final affiche = widget.config.affiche(film);

    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final etroit = w < 640;
      final marge = etroit ? 16.0 : 28.0;
      final largeurAffiche = min(210.0, w * 0.2);
      final fixe = widget.hauteur != null && !etroit;
      final styleResume = TextStyle(fontSize: 14.5, height: 1.5, color: theme.texte.withValues(alpha: 0.9));
      final boite = ClipRRect(
        borderRadius: BorderRadius.circular(etroit ? 18 : 26),
        child: Stack(children: [
          // Fond : l'image du film (ou un dégradé teinté) sous un voile sombre qui garde le texte lisible.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [theme.accent.withValues(alpha: 0.22), theme.surface]),
              ),
            ),
          ),
          if (fond != null)
            Positioned.fill(
              child: Image.file(fond,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  cacheWidth: (w * MediaQuery.devicePixelRatioOf(context)).round(),
                  errorBuilder: (_, __, ___) => const SizedBox()),
            ),
          Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: fond == null ? 0 : 0.30))),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [theme.fond.withValues(alpha: 0.96), theme.fond.withValues(alpha: 0.86), theme.fond.withValues(alpha: fond == null ? 0.3 : 0.55)],
                  stops: const [0, 0.55, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(marge),
            child: Row(crossAxisAlignment: fixe ? CrossAxisAlignment.stretch : CrossAxisAlignment.start, children: [
              if (!etroit && affiche != null)
                Padding(
                  padding: const EdgeInsets.only(right: 28),
                  child: SizedBox(
                    width: largeurAffiche,
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      widget.cleAffiche == null
                          ? _etape(0.0, 0.5, _grandeAffiche(affiche, largeurAffiche))
                          // Arrivée en voyageant : pas d'autre animation, sinon elle sauterait à l'atterrissage.
                          : KeyedSubtree(key: widget.cleAffiche, child: Opacity(opacity: widget.afficheCachee ? 0 : 1, child: _grandeAffiche(affiche, largeurAffiche))),
                      // À hauteur fixe, l'emplacement du fichier tient sous l'affiche.
                      if (fixe && !serie) Flexible(child: Padding(padding: const EdgeInsets.only(top: 12), child: SingleChildScrollView(child: _etape(0.5, 1.0, _fichier())))),
                    ]),
                  ),
                ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!fixe) ..._entete(dessus, puces, etroit, fixe),
                  if (fixe) ...[
                    // Titre, boutons et résumé : si ça ne tient pas, cette zone défile (rien n'est coupé).
                    if (serie) ...[
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            ..._entete(dessus, puces, etroit, fixe),
                            _etape(0.3, 0.8, Text(film.resume ?? 'Pas de résumé.', maxLines: 2, overflow: TextOverflow.ellipsis, style: styleResume)),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(child: _etape(0.45, 1.0, _episodes(remplit: true))),
                    ] else
                      Expanded(
                        child: SizedBox.expand(
                          child: SingleChildScrollView(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              ..._entete(dessus, puces, etroit, fixe),
                              _etape(0.3, 0.8, Text(film.resume ?? 'Pas de résumé.', style: styleResume)),
                            ]),
                          ),
                        ),
                      ),
                    if (widget.saga.length > 1) ...[
                      const SizedBox(height: 8),
                      _etape(0.4, 0.9, _sagaEnLigne((widget.hauteur! * 0.18).clamp(92.0, 108.0))),
                    ],
                    if (affiche == null && !serie) Padding(padding: const EdgeInsets.only(top: 8), child: _fichier()),
                  ] else ...[
                    _etape(0.3, 0.8, Text(film.resume ?? 'Pas de résumé.', style: styleResume)),
                    if (widget.saga.length > 1) ...[
                      const SizedBox(height: 18),
                      _etape(0.4, 0.9, _saga(etroit)),
                    ],
                    if (serie) ...[
                      const SizedBox(height: 18),
                      _etape(0.45, 1.0, _episodes()),
                    ] else ...[
                      const SizedBox(height: 16),
                      _etape(0.5, 1.0, _fichier()),
                    ],
                  ],
                ]),
              ),
            ]),
          ),
          if (widget.onFermer != null)
            Positioned(
              top: 10,
              right: 10,
              child: IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Fermer',
                style: IconButton.styleFrom(backgroundColor: theme.surface.withValues(alpha: 0.85)),
                onPressed: widget.onFermer,
              ),
            ),
        ]),
      );
      return fixe ? SizedBox(height: widget.hauteur, child: boite) : boite;
    });
  }
}

/// Une ligne d'épisode qui s'allume en rouge, comme le néon de l'intro, au survol de la souris
/// ou quand on y arrive au clavier.
class _LigneSurbrillance extends StatefulWidget {
  static const marge = EdgeInsets.symmetric(horizontal: 6, vertical: 1);
  static const rayon = 12.0;
  final Color accent;
  final void Function(BuildContext) onTap;
  final Widget child;
  const _LigneSurbrillance({required this.accent, required this.onTap, required this.child});

  @override
  State<_LigneSurbrillance> createState() => _EtatLigne();
}

class _EtatLigne extends State<_LigneSurbrillance> {
  bool _survol = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final allume = _survol || _focus;
    final a = widget.accent;
    return AnimatedContainer(
      duration: Mouvement.duree(context, const Duration(milliseconds: 160)),
      margin: _LigneSurbrillance.marge,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_LigneSurbrillance.rayon),
        color: a.withValues(alpha: allume ? 0.18 : 0),
        border: Border.all(color: a.withValues(alpha: allume ? 1 : 0), width: 1.5),
        boxShadow: [BoxShadow(color: a.withValues(alpha: allume ? 0.7 : 0), blurRadius: 10, blurStyle: BlurStyle.outer)],
      ),
      // Le calque Material laisse voir le contenu au-dessus du fond sombre de la liste.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onHover: (v) => setState(() => _survol = v),
          onFocusChange: (v) => setState(() => _focus = v),
          onTap: () => widget.onTap(context),
          child: widget.child,
        ),
      ),
    );
  }
}
