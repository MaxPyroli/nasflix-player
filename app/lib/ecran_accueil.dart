import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import 'connexion.dart';
import 'donnees.dart';
import 'mouvement.dart';
import 'ecran_fiche.dart';
import 'ecran_lecteur.dart';
import 'ecran_recherche.dart';
import 'theme_appli.dart';
import 'panneau_film.dart';
import 'voyage.dart';
import 'widgets.dart';

class EcranAccueil extends StatefulWidget {
  final Config config;
  final ThemeAppli theme;
  final Catalogue catalogue;
  final Reprise reprise;
  final void Function(Offset? origine)? onReglages; // origine = place de la roue dentée
  const EcranAccueil({super.key, required this.config, required this.theme, required this.catalogue, required this.reprise, this.onReglages});

  @override
  State<EcranAccueil> createState() => _EtatAccueil();
}

class _EtatAccueil extends State<EcranAccueil> with TickerProviderStateMixin {
  late Groupe _groupe = Groupe.values.asNameMap()[widget.reprise.lire('groupe')] ?? Groupe.categorie;
  late Tri _tri = Tri.values.asNameMap()[widget.reprise.lire('tri')] ?? Tri.titre;
  final _defile = ScrollController();
  Film? _ouvert; // film dont le panneau de détails est déplié
  String? _ouvertDans; // dans quelle rangée (un même film figure dans plusieurs rangées)
  final _cles = <String, GlobalKey>{}; // une clé par rangée, pour retrouver où est son panneau à l'écran

  // Le défilement qui accompagne l'ouverture : même durée et même courbe que le dépliage du panneau.
  // On suit le haut du panneau image par image : quoi qu'il se passe au-dessus (un ancien panneau qui
  // se replie, des rangées qui se mesurent), il glisse régulièrement de sa place actuelle vers le haut de l'écran.
  late final AnimationController _anim = AnimationController(vsync: this, duration: Mouvement.panneau)..addListener(_pasDefilement);
  String? _suivi; // rangée dont on suit le panneau
  double _ecranDepart = 0; // où était son haut à l'écran au départ
  static const _marge = 12.0;

  // L'affiche qui voyage : elle quitte la rangée pour sa place dans le panneau, et y retourne à la fermeture.
  late final AnimationController _vol = AnimationController(vsync: this)
    ..addListener(_pasVol)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _atterrir();
    });
  final _volRect = ValueNotifier<Rect>(Rect.zero);
  final _volInclinaison = ValueNotifier<double>(0); // léger penché de l'affiche en vol, en radians
  bool _volRetour = false;
  bool _volSefface = false;
  int _volJeton = 0; // pour annuler un vol qui attend encore son image nette
  OverlayEntry? _volEntree;
  Rect _volDepart = Rect.zero;
  double _volRemontee = 0; // au retour : de combien la rangée va remonter quand le panneau se replie
  Rect? Function()? _volArrivee;
  BuildContext? _carte; // la carte cliquée, pour y revenir
  String? _volFilm;
  GlobalKey? _cleAffiche; // l'affiche dans le panneau
  bool _afficheCachee = false;

  static Rect? _rectDe(BuildContext? c) {
    if (c == null || !c.mounted) return null;
    final r = c.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize || r.size.isEmpty) return null;
    return r.localToGlobal(Offset.zero) & r.size;
  }

  /// L'affiche seule dans la carte (sans sa marge ni le titre).
  static Rect? _rectCarte(BuildContext? c) {
    final r = _rectDe(c);
    return r == null ? null : Rect.fromLTWH(r.left + 8, r.top + 8, r.width - 16, (r.width - 16) * 1.5);
  }

  /// [largeurCarte] : la largeur des affiches de la grille, pour reprendre leur image déjà chargée.
  Future<void> _envoler(Rect depart, Rect? Function() arrivee, Film f, Duration duree, {double remontee = 0, required double largeurCarte, bool sefface = false, bool retour = false}) async {
    final image = widget.config.affiche(f);
    if (image == null || duree == Duration.zero) return;
    _volEntree?.remove();
    _volEntree = null;
    final jeton = ++_volJeton;
    // L'affiche du panneau se cache tout de suite ; le vol ne part qu'une fois l'image NETTE décodée (quelques ms),
    // pour ne jamais montrer la petite image agrandie. Au-delà de 200 ms, on part quand même.
    setState(() => _afficheCachee = true);
    var nette = true;
    await precacheImage(ResizeImage(FileImage(image), width: Mouvement.resolutionAffiche), context, onError: (_, __) => nette = false)
        .timeout(const Duration(milliseconds: 200), onTimeout: () => nette = false);
    if (!mounted || jeton != _volJeton) return;
    _volDepart = depart;
    _volRemontee = remontee;
    _volRetour = retour;
    _volSefface = sefface;
    _volInclinaison.value = 0;
    _volArrivee = arrivee;
    _volRect.value = depart;
    _afficheCachee = true;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // La petite image est déjà en mémoire : elle s'affiche tout de suite. La grande, nette, la recouvre en fondu
    // dès qu'elle est décodée (plus de « pop » flou puis net).
    Widget calque(int largeur, {bool enFondu = false}) => Image(
          image: ResizeImage(FileImage(image), width: largeur),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          frameBuilder: enFondu
              ? (_, enfant, image, synchrone) => synchrone ? enfant : AnimatedOpacity(opacity: image == null ? 0 : 1, duration: const Duration(milliseconds: 140), child: enfant)
              : null,
        );
    final contenu = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))]),
        child: ClipRRect(borderRadius: BorderRadius.circular(15), child: Stack(fit: StackFit.expand, children: [if (!nette) calque((largeurCarte * dpr).round()), calque(Mouvement.resolutionAffiche, enFondu: !nette)])),
      ),
    );
    _volEntree = OverlayEntry(
      builder: (_) => ListenableBuilder(
        listenable: Listenable.merge([_volRect, _volInclinaison]),
        builder: (_, __) => Positioned.fromRect(
          rect: _volRect.value,
          child: IgnorePointer(
            child: Transform.rotate(angle: _volInclinaison.value, child: sefface ? FadeTransition(opacity: ReverseAnimation(_vol), child: contenu) : contenu),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_volEntree!);
    _vol.duration = duree;
    _vol.forward(from: 0);
  }

  void _pasVol() {
    final vers = _volArrivee?.call(); // suivie image par image : la page défile en même temps
    if (vers == null) {
      if (_vol.value > 0.35) _finVol(); // pas de place où atterrir
      return;
    }
    // Position et taille ont chacune leur courbe, et le trajet s'arrondit : l'affiche se soulève, se penche un peu
    // et se pose avec un léger ressort, au lieu de glisser en ligne droite.
    final tp = (_volRetour ? Mouvement.volRetour : Mouvement.volPosition).transform(_vol.value);
    final ts = (_volRetour ? Mouvement.volRetour : Mouvement.volTaille).transform(_vol.value);
    // On vise d'emblée la place finale, sinon l'affiche plonge vers la rangée avant de remonter avec elle.
    final but = Rect.lerp(vers.translate(0, -_volRemontee), vers, tp * tp * tp)!;
    final centre = Offset.lerp(_volDepart.center, but.center, tp)!;
    final taille = Size.lerp(_volDepart.size, but.size, ts)!;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    double px(double v) => (v * dpr).round() / dpr;
    final r = Rect.fromCenter(center: centre, width: max(1.0, taille.width), height: max(1.0, taille.height));
    _volRect.value = Rect.fromLTRB(px(r.left), px(r.top), px(r.right), px(r.bottom));
  }

  /// Fin du vol : la page défile en même temps, et l'affiche lisait sa place avant ce défilement (une image de retard).
  /// On attend la mise en page de l'image en cours, on se cale sur la vraie place, puis seulement on passe le relais.
  void _atterrir() {
    final jeton = _volJeton;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || jeton != _volJeton) return;
      final vraie = _volArrivee?.call();
      if (vraie != null && !_volSefface) _volRect.value = vraie;
      _volInclinaison.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && jeton == _volJeton) _finVol();
      });
      WidgetsBinding.instance.scheduleFrame();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _finVol() {
    _volJeton++;
    _vol.stop();
    final entree = _volEntree;
    _volEntree = null;
    if (mounted && _afficheCachee) {
      // L'affiche du panneau réapparaît AVANT que celle qui vole ne disparaisse : sinon une image de vide (clignotement).
      setState(() => _afficheCachee = false);
      WidgetsBinding.instance.addPostFrameCallback((_) => entree?.remove());
    } else {
      entree?.remove();
    }
  }

  final _clavier = FocusNode(debugLabel: 'accueil');
  final _loupe = GlobalKey();

  String? _volRangee; // la rangée dont le panneau porte le repère de l'affiche

  GlobalKey? _cleAffichePour(String ou) => ou == _volRangee ? _cleAffiche : null;

  GlobalKey _cle(String ou) => _cles.putIfAbsent(ou, GlobalKey.new);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _anim.duration = Mouvement.duree(context, Mouvement.panneau);
  }

  @override
  void dispose() {
    _volEntree?.remove();
    _volEntree = null;
    _vol.dispose();
    _volRect.dispose();
    _volInclinaison.dispose();
    _clavier.dispose();
    _anim.dispose();
    _defile.dispose();
    super.dispose();
  }

  RenderBox? _boite(String? ou) {
    final r = ou == null ? null : _cles[ou]?.currentContext?.findRenderObject();
    return r is RenderBox && r.attached && r.hasSize ? r : null;
  }

  /// Position du haut de la boîte dans la zone qui défile (0 = collée en haut de l'écran).
  double? _yEcran(RenderBox b) {
    final viewport = RenderAbstractViewport.maybeOf(b);
    return viewport == null ? null : b.localToGlobal(Offset.zero, ancestor: viewport as RenderObject).dy;
  }

  void _pasDefilement() {
    final b = _boite(_suivi);
    final y = b == null ? null : _yEcran(b);
    if (y == null || !_defile.hasClients) return;
    final voulu = lerpDouble(_ecranDepart, _marge, Mouvement.courbePanneau.transform(_anim.value))!;
    // Jamais plus loin que le bas de la page à cet instant (le panneau grandit en même temps).
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Calé sur les pixels réels : à mi-pixel, le bord du panneau et de l'affiche scintille d'une image à l'autre.
    final cible = (((_defile.offset + y - voulu) * dpr).round() / dpr).clamp(0.0, _defile.position.maxScrollExtent);
    if ((cible - _defile.offset).abs() > 0.01) _defile.jumpTo(cible);
  }

  /// Clic sur une affiche : déplie le panneau au-dessus de sa rangée. Re-cliquer le même film le referme.
  void _choisir(Film f, String ou, BuildContext carte) {
    if (_ouvertDans == ou && _ouvert?.chemin == f.chemin) return _fermer();
    _finVol();
    final depart = _rectCarte(carte);
    final dejaOuvert = _ouvertDans == ou;
    final b = _boite(ou);
    final y = b == null ? null : _yEcran(b);
    // Les images du panneau se chargent dès le clic, pas au milieu de l'animation.
    final grande = widget.config.affiche(f), decor = widget.config.fond(f);
    if (grande != null) precacheImage(ResizeImage(FileImage(grande), width: Mouvement.resolutionAffiche), context, onError: (_, __) {});
    if (decor != null && b != null) {
      precacheImage(ResizeImage(FileImage(decor), width: ((b.size.width - 32) * MediaQuery.devicePixelRatioOf(context)).round()), context, onError: (_, __) {});
    }
    // Le panneau n'a une grande affiche que s'il est assez large.
    final large = b != null && b.size.width - 32 >= 640;
    final cle = GlobalKey();
    setState(() {
      _ouvert = f;
      _ouvertDans = ou;
      _carte = carte;
      _volFilm = f.chemin;
      _cleAffiche = cle;
      _volRangee = ou;
    });
    if (large && depart != null) _envoler(depart, () => _rectDe(cle.currentContext), f, Mouvement.duree(context, Mouvement.panneau), largeurCarte: depart.width);
    if (y == null) return;
    // Panneau déjà visible : on ne bouge pas la page. Sinon on le glisse tout en haut.
    final doitDefiler = dejaOuvert ? y < 0 : (y - _marge).abs() > 24;
    if (doitDefiler) {
      _suivi = ou;
      _ecranDepart = y;
      _anim.forward(from: 0);
    }
  }

  /// Clic sur une affiche de la saga, dans le panneau : le panneau change de film sans bouger.
  void _changer(Film f) => setState(() => _ouvert = f);

  void _fermer() {
    if (_ouvert == null) return;
    _anim.stop();
    final f = _ouvert!;
    // Retour par le même chemin, si on voit encore le film cliqué.
    final depart = f.chemin == _volFilm ? _rectDe(_cleAffiche?.currentContext) : null;
    final carte = _carte;
    final hauteurPanneau = _boite(_volRangee)?.size.height ?? 0;
    _finVol();
    setState(() {
      _ouvert = null;
      _ouvertDans = null;
    });
    _clavier.requestFocus();
    // Le retour se joue toujours, même si la rangée est sortie de l'écran : l'affiche part vers sa place.
    final ecran = Offset.zero & MediaQuery.sizeOf(context);
    if (depart == null || !ecran.overlaps(depart)) return;
    final duree = Mouvement.duree(context, Mouvement.panneauRetour);
    final but = _rectCarte(carte);
    if (but != null) {
      _envoler(depart, () => _rectCarte(carte), f, duree, remontee: hauteurPanneau, largeurCarte: but.width, retour: true);
    } else {
      // La carte n'existe plus (rangée très loin) : l'affiche se retire en s'effaçant.
      final petit = Rect.fromCenter(center: depart.center, width: depart.width * 0.6, height: depart.height * 0.6);
      _envoler(depart, () => petit, f, duree, largeurCarte: depart.width, sefface: true, retour: true);
    }
  }

  Future<void> _ouvrir(Film f) async {
    await Navigator.push(context, Mouvement.routeDouce(
      (_) => EcranFiche(film: f, config: widget.config, theme: widget.theme, reprise: widget.reprise, catalogue: widget.catalogue)));
    if (mounted) setState(() {}); // la rangée « Reprendre » a pu changer
  }

  Future<void> _lire(Film f, {bool depuisLeDebut = false, Rect? depart, double? rayon}) async {
    await Navigator.push(context, routeLecteur(
      context,
      EcranLecteur(film: f, config: widget.config, theme: widget.theme, reprise: widget.reprise, positionDepart: depuisLeDebut ? null : widget.reprise.position(f)),
      theme: widget.theme,
      depart: depart, rayonDepart: rayon,
      // Un épisode n'a pas d'affiche : on prend celle de sa série.
      affiche: widget.config.affiche(f.estEpisode ? (widget.catalogue.series.where((x) => x.titre == f.serieTitre).firstOrNull ?? f) : f),
    ));
    if (mounted) setState(() {});
  }

  void _rechercher(Offset? origine) => Navigator.push(context, routeVoyage<void>(context,
      EcranRecherche(config: widget.config, theme: widget.theme, catalogue: widget.catalogue, onOuvrir: _ouvrir, origine: origine)));

  void _haut() {
    if (_defile.hasClients) _defile.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
    _fermer();
  }

  Widget _menu<T extends Enum>({
    required IconData icone,
    required String infobulle,
    required List<T> valeurs,
    required T actuel,
    required String Function(T) libelle,
    required void Function(T) surChoix,
  }) {
    // Builder : on a besoin de la place du bouton, c'est de là que le menu sort.
    return Builder(
      builder: (bouton) => IconButton(
        icon: Icon(icone),
        tooltip: infobulle,
        onPressed: () async {
          final choix = await ouvrirMenuVoyage<T>(bouton, theme: widget.theme, icone: icone, titre: infobulle, valeurs: valeurs, actuel: actuel, libelle: libelle);
          if (choix != null && mounted) surChoix(choix);
        },
      ),
    );
  }

  /// Les boutons de navigation : en colonne dans le rail (fenêtre large), en ligne en haut (fenêtre étroite).
  List<Widget> _boutons({required bool rail}) {
    final t = widget.theme;
    return [
      IconButton(
        icon: const Icon(Icons.home_rounded),
        tooltip: 'Accueil',
        style: IconButton.styleFrom(backgroundColor: t.accent, foregroundColor: Colors.white),
        onPressed: _haut,
      ),
      Builder(
          key: _loupe,
          builder: (bouton) => IconButton(icon: const Icon(Icons.search_rounded), tooltip: 'Rechercher', onPressed: () => _rechercher(centreDe(bouton)))),
      _menu<Groupe>(
        icone: Icons.grid_view_rounded,
        infobulle: 'Regrouper par',
        valeurs: Groupe.values,
        actuel: _groupe,
        libelle: (g) => g.libelle,
        surChoix: (g) {
          _finVol();
          setState(() {
            _groupe = g;
            _ouvert = null;
            _ouvertDans = null;
            _cles.clear();
          });
          widget.reprise.ecrire('groupe', g.name);
        },
      ),
      _menu<Tri>(
        icone: Icons.sort_rounded,
        infobulle: 'Trier par',
        valeurs: Tri.values,
        actuel: _tri,
        libelle: (x) => x.libelle,
        surChoix: (x) {
          setState(() => _tri = x);
          widget.reprise.ecrire('tri', x.name);
        },
      ),
    ];
  }

  Widget _reglages() => Builder(
      builder: (bouton) => IconButton(icon: const Icon(Icons.settings_rounded), tooltip: 'Réglages (NAS)', onPressed: () => widget.onReglages!(centreDe(bouton))));

  Widget _rail() {
    final t = widget.theme;
    return Container(
      width: 60,
      margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
      child: LayoutBuilder(builder: (_, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: IntrinsicHeight(
            child: Column(children: [
              const SizedBox(height: 10),
              ..._boutons(rail: true).expand((b) => [b, const SizedBox(height: 6)]),
              const Spacer(),
              if (widget.onReglages != null) _reglages(),
              const SizedBox(height: 10),
            ]),
          ),
        ),
      )),
    );
  }

  Widget _barreHaute() {
    final t = widget.theme;
    // Boutons plus serrés : tout tient même sur une très petite fenêtre.
    return Theme(
      data: Theme.of(context).copyWith(visualDensity: VisualDensity.compact),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
        child: Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('NASFLIX', style: TextStyle(color: t.accent, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 18)),
            ),
          ),
          ..._boutons(rail: false),
          if (widget.onReglages != null) _reglages(),
        ]),
      ),
    );
  }

  static String _categorie(String s) => s.replaceFirst(RegExp(r'^\d+\.\s*'), '');

  @override
  Widget build(BuildContext context) {
    final c = widget.catalogue;
    final t = widget.theme;
    final groupes = c.regrouper(_groupe, _tri);
    final reprendre = widget.reprise.aReprendre(c);

    final recents = c.films.isEmpty ? <Film>[] : c.recents(20);

    ZonePanneau zone(String ou) => ZonePanneau(
          key: _cle(ou),
          film: _ouvertDans == ou ? _ouvert : null,
          config: widget.config,
          theme: t,
          reprise: widget.reprise,
          sagaDe: c.saga,
          onLire: _lire,
          onChoisir: _changer,
          onFermer: _fermer,
          vol: _volFilm,
          cleAffiche: _cleAffichePour(ou),
          afficheCachee: _afficheCachee,
        );

    final Widget corps;
    if (_groupe == Groupe.tout) {
      final films = groupes.values.first;
      corps = LayoutBuilder(builder: (context, k) {
        // Même découpage qu'une grille classique, mais ligne par ligne : le panneau s'insère entre deux lignes.
        final l = largeurAffiche(context, t);
        final colonnes = max(1, ((k.maxWidth - 32) / (l + 24)).ceil());
        final cellule = (k.maxWidth - 32) / colonnes;
        final largeur = cellule - 16;
        return ListView.builder(
          controller: _defile,
          padding: const EdgeInsets.only(top: 8, bottom: 40),
          itemCount: (films.length / colonnes).ceil(),
          itemBuilder: (_, i) {
            final ligne = films.sublist(i * colonnes, min((i + 1) * colonnes, films.length));
            final ou = 'grille:$i';
            return Column(children: [
              zone(ou),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  height: hauteurCarte(largeur),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final f in ligne)
                      SizedBox(
                        width: cellule,
                        child: Builder(
                            builder: (carte) => CarteFilm(
                          film: f,
                          config: widget.config,
                          theme: t,
                          largeur: largeur,
                          progression: widget.reprise.fraction(f),
                          selectionne: _ouvertDans == ou && _ouvert?.chemin == f.chemin,
                          onTap: () => _choisir(f, ou, carte),
                        )),
                      ),
                  ]),
                ),
              ),
            ]);
          },
        );
      });
    } else {
      Widget rangee(String titre, List<Film> films, {int? nombre}) {
        final ou = 'rangee:$titre';
        return Rangee(
          titre: titre,
          nombre: nombre,
          films: films,
          config: widget.config,
          theme: t,
          reprise: widget.reprise,
          ouvert: _ouvertDans == ou ? _ouvert : null,
          panneau: zone(ou),
          onOuvrir: (f, carte) => _choisir(f, ou, carte),
        );
      }

      corps = ListView(
        controller: _defile,
        padding: const EdgeInsets.only(top: 4, bottom: 40),
        children: [
          if (reprendre.isNotEmpty) rangee('Reprendre', reprendre),
          if (_groupe == Groupe.categorie) rangee('Ajoutés récemment', recents),
          for (final e in groupes.entries) rangee(_groupe == Groupe.categorie ? _categorie(e.key) : e.key, e.value, nombre: e.value.length),
        ],
      );
    }

    return LayoutBuilder(builder: (context, k) {
      final large = k.maxWidth >= 700;
      final contenu = Column(children: [
        if (!large) _barreHaute(),
        const BandeauConnexion(),
        Expanded(
          // Si l'utilisateur prend la main (molette, clic), le défilement automatique s'arrête aussitôt.
          child: Listener(onPointerSignal: (_) => _anim.stop(), onPointerDown: (_) => _anim.stop(), child: corps),
        ),
      ]);
      // Raccourcis : Échap ferme le film ouvert ; Ctrl+F ou « / » ouvre la recherche.
      void chercher() => _rechercher(_loupe.currentContext == null ? null : centreDe(_loupe.currentContext!));
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _fermer,
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): chercher,
          const CharacterActivator('/'): chercher,
        },
        child: Focus(
          focusNode: _clavier,
          autofocus: true,
          child: Scaffold(
            body: SafeArea(child: large ? Row(children: [_rail(), Expanded(child: contenu)]) : contenu),
          ),
        ),
      );
    });
  }
}
