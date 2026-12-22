// Le « voyage », style d'animation de référence de Nasflix (voir mouvement.dart) : l'icône cliquée
// part de sa place, se transforme en ce qu'elle devient, et le reste se déroule à partir d'elle.
import 'dart:io';
import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'mouvement.dart';
import 'theme_appli.dart';

/// Le centre à l'écran du widget de [context] : le point de départ du voyage.
Offset? centreDe(BuildContext context) {
  final boite = context.findRenderObject() as RenderBox?;
  return boite == null || !boite.hasSize ? null : boite.localToGlobal(boite.size.center(Offset.zero));
}

/// Une route transparente : c'est l'écran lui-même qui s'anime par-dessus le précédent.
Route<T> routeVoyage<T>(BuildContext context, Widget ecran, {bool fermeAuClicDehors = false}) => PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: fermeAuClicDehors,
      barrierLabel: fermeAuClicDehors ? 'Fermer' : null,
      pageBuilder: (_, __, ___) => ecran,
      transitionDuration: Mouvement.duree(context, Mouvement.voyage),
      reverseTransitionDuration: Mouvement.duree(context, Mouvement.voyageRetour),
    );

/// Le rectangle à l'écran du widget de [context] (le bouton « Lecture » d'où le lecteur va sortir).
Rect? rectDe(BuildContext context) {
  final r = context.findRenderObject();
  if (r is! RenderBox || !r.attached || !r.hasSize) return null;
  return r.localToGlobal(Offset.zero) & r.size;
}

/// L'ouverture du lecteur : le bouton cliqué grossit jusqu'à remplir la fenêtre (rouge qui vire au noir), puis le lecteur se révèle ; ses barres arrivent en dernier. Retour : à l'envers.
Route<T> routeLecteur<T>(BuildContext context, Widget lecteur, {required ThemeAppli theme, Rect? depart, double? rayonDepart, File? affiche}) {
  if (depart == null || MediaQuery.maybeDisableAnimationsOf(context) == true) {
    return PageRouteBuilder<T>(pageBuilder: (_, __, ___) => lecteur, transitionDuration: Duration.zero, reverseTransitionDuration: const Duration(milliseconds: 200));
  }
  return PageRouteBuilder<T>(
    opaque: false,
    pageBuilder: (_, __, ___) => lecteur,
    transitionDuration: const Duration(milliseconds: 720),
    reverseTransitionDuration: const Duration(milliseconds: 480),
    transitionsBuilder: (ctx, a, _, enfant) {
      final taille = MediaQuery.sizeOf(ctx);
      final plein = Offset.zero & taille;
      final grandit = CurvedAnimation(parent: a, curve: const Interval(0, 0.62, curve: Curves.easeInOutCubic), reverseCurve: const Interval(0.3, 1, curve: Curves.easeInOutCubic));
      final virage = CurvedAnimation(parent: a, curve: const Interval(0.25, 0.7), reverseCurve: const Interval(0.3, 0.8));
      final video = CurvedAnimation(parent: a, curve: const Interval(0.62, 1, curve: Curves.easeOut), reverseCurve: const Interval(0, 0.35, curve: Curves.easeIn));
      return AnimatedBuilder(
        animation: a,
        builder: (_, __) {
          final rect = Rect.lerp(depart, plein, grandit.value)!;
          // Sans précision, l'élément cliqué est un bouton en pilule.
          final rayon = lerpDouble(rayonDepart ?? min(depart.height, depart.width) / 2, 0, grandit.value)!;
          return Stack(children: [
            Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(rayon),
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: Color.lerp(theme.accent, Colors.black, virage.value)!),
                  // Le lecteur lui-même, à sa taille réelle, révélé par la fenêtre qui grandit.
                  OverflowBox(
                    alignment: Alignment.center,
                    minWidth: taille.width,
                    maxWidth: taille.width,
                    minHeight: taille.height,
                    maxHeight: taille.height,
                    child: Opacity(opacity: video.value, child: IgnorePointer(ignoring: a.value < 0.9, child: enfant)),
                  ),
                ]),
              ),
            ),
          ]);
        },
      );
    },
  );
}

/// Un écran secondaire (recherche, réglages) : en haut le bouton retour, qui arrive en voyageant,
/// puis le titre ou la barre qui se déroule vers la droite ; dessous le contenu, en dernier.
class EcranVoyage extends StatelessWidget {
  final ThemeAppli theme;
  final Offset? origine; // centre de l'icône cliquée ; null = pas de voyage
  final IconData icone; // l'icône cliquée, qui devient la flèche retour
  final Widget enTete; // ce qui se déroule à droite du bouton
  final double? largeurEnTete; // largeur maximale de ce qui se déroule (null = toute la place)
  final Widget corps;
  const EcranVoyage({super.key, required this.theme, required this.icone, required this.enTete, required this.corps, this.origine, this.largeurEnTete});

  static const _gauche = 16.0, _haut = 12.0, _rond = 48.0, _hauteur = 52.0;

  Widget _barre(BuildContext context, Animation<double> a) {
    final montee = CurvedAnimation(parent: a, curve: const Interval(0, 0.5, curve: Curves.easeInOutCubic));
    final bascule = CurvedAnimation(parent: a, curve: const Interval(0.4, 0.65));
    final deroule = CurvedAnimation(parent: a, curve: const Interval(0.4, 1, curve: Curves.easeOutCubic));
    final marge = MediaQuery.paddingOf(context);
    final arrivee = Offset(marge.left + _gauche + _rond / 2, marge.top + _haut + _hauteur / 2);
    final depart = origine ?? arrivee;
    // Au premier lancement il n'y a rien derrière : pas de bouton retour.
    final retour = Navigator.canPop(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gauche, _haut, 24, 12),
      child: SizedBox(
        height: _hauteur,
        child: Row(children: [
          if (retour) ...[
            AnimatedBuilder(
              animation: a,
              builder: (_, __) => Transform.translate(
                offset: (depart - arrivee) * (1 - montee.value),
                child: IconButton(
                  tooltip: 'Retour',
                  style: IconButton.styleFrom(backgroundColor: theme.surface, fixedSize: const Size(_rond, _rond)),
                  icon: Stack(alignment: Alignment.center, children: [
                    Opacity(opacity: 1 - bascule.value, child: Icon(icone)),
                    Opacity(opacity: bascule.value, child: const Icon(Icons.arrow_back_rounded)),
                  ]),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
            const SizedBox(width: 14),
          ] else
            const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(builder: (_, c) {
              final plein = min(largeurEnTete ?? c.maxWidth, c.maxWidth);
              return Align(
                alignment: Alignment.centerLeft,
                child: AnimatedBuilder(
                  animation: a,
                  builder: (_, __) => Opacity(
                    opacity: min(1, deroule.value * 3),
                    child: ClipRect(
                      child: SizedBox(width: lerpDouble(min(96, plein), plein, deroule.value), child: enTete),
                    ),
                  ),
                ),
              );
            }),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final voile = CurvedAnimation(parent: a, curve: const Interval(0, 0.4, curve: Curves.easeOut));
    final contenu = CurvedAnimation(parent: a, curve: const Interval(0.5, 1, curve: Curves.easeOutCubic));
    return _EchapFerme(
      child: AnimatedBuilder(
        animation: voile,
        builder: (_, enfant) => Scaffold(backgroundColor: theme.fond.withValues(alpha: voile.value), body: enfant),
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _barre(context, a),
            Expanded(
              child: FadeTransition(
                opacity: contenu,
                child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(contenu), child: corps),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Échap ferme l'écran, même si rien n'y a été cliqué (un raccourci ordinaire a besoin qu'un
/// élément de l'écran ait le clavier, ce qui n'est pas le cas en arrivant dans les réglages).
class _EchapFerme extends StatefulWidget {
  final Widget child;
  const _EchapFerme({required this.child});

  @override
  State<_EchapFerme> createState() => _EtatEchap();
}

class _EtatEchap extends State<_EchapFerme> {
  bool _touche(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false; // un autre écran est par-dessus
    Navigator.maybePop(context);
    return true;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_touche);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_touche);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Un menu qui sort de son bouton : une pastille quitte l'icône, s'étire en titre vers la droite,
/// puis la liste se déroule vers le bas.
Future<T?> ouvrirMenuVoyage<T>(
  BuildContext context, {
  required ThemeAppli theme,
  required IconData icone,
  required String titre,
  required List<T> valeurs,
  required T actuel,
  required String Function(T) libelle,
}) {
  final origine = centreDe(context) ?? Offset.zero;
  return Navigator.push<T>(
    context,
    routeVoyage<T>(context, _MenuVoyage<T>(theme: theme, icone: icone, titre: titre, valeurs: valeurs, actuel: actuel, libelle: libelle, origine: origine),
        fermeAuClicDehors: true),
  );
}

class _MenuVoyage<T> extends StatelessWidget {
  final ThemeAppli theme;
  final IconData icone;
  final String titre;
  final List<T> valeurs;
  final T actuel;
  final String Function(T) libelle;
  final Offset origine;
  const _MenuVoyage({required this.theme, required this.icone, required this.titre, required this.valeurs, required this.actuel, required this.libelle, required this.origine});

  static const _largeur = 264.0, _rond = 48.0, _entete = 56.0, _ligne = 44.0;

  @override
  Widget build(BuildContext context) {
    final a = ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final trajet = CurvedAnimation(parent: a, curve: const Interval(0, 0.5, curve: Curves.easeInOutCubic));
    final etire = CurvedAnimation(parent: a, curve: const Interval(0.25, 0.75, curve: Curves.easeInOutCubic));
    final deroule = CurvedAnimation(parent: a, curve: const Interval(0.45, 1, curve: Curves.easeOutCubic));
    final contenu = CurvedAnimation(parent: a, curve: const Interval(0.6, 1));
    final voile = CurvedAnimation(parent: a, curve: const Interval(0, 0.5, curve: Curves.easeOut));

    return LayoutBuilder(builder: (_, c) {
      final largeur = min(_largeur, c.maxWidth - 16);
      final hauteur = min(_entete + valeurs.length * _ligne + 8, c.maxHeight - 16);
      // Bouton dans le rail de gauche : le menu s'installe à côté. Sinon (barre du haut) : sur le bouton.
      final rail = origine.dx < 90;
      final gauche = (rail ? origine.dx + 40 : origine.dx - _rond / 2).clamp(8.0, c.maxWidth - largeur - 8);
      final haut = (origine.dy - _entete / 2).clamp(8.0, c.maxHeight - hauteur - 8);
      final depart = origine - const Offset(_rond / 2, _rond / 2);

      return Stack(children: [
        Positioned.fill(
          child: IgnorePointer(child: FadeTransition(opacity: voile, child: const ColoredBox(color: Color(0x73000000)))),
        ),
        AnimatedBuilder(
          animation: a,
          builder: (_, __) {
            final coin = Offset.lerp(depart, Offset(gauche, haut), trajet.value)!;
            final l = lerpDouble(_rond, largeur, etire.value)!;
            final h = lerpDouble(_rond, hauteur, deroule.value)!;
            // Au début l'icône est au centre de la pastille, puis elle reste à gauche du titre.
            final decalageIcone = (_entete - _rond) / 2 * etire.value;
            return Positioned(
              left: coin.dx,
              top: coin.dy,
              width: l,
              height: h,
              child: Material(
                color: theme.surface,
                elevation: 12,
                shadowColor: Colors.black,
                borderRadius: BorderRadius.circular(lerpDouble(_rond / 2, 22, etire.value)!),
                clipBehavior: Clip.antiAlias,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: largeur,
                  maxWidth: largeur,
                  minHeight: hauteur,
                  maxHeight: hauteur,
                  child: Stack(children: [
                    Positioned(
                      left: 12 + decalageIcone,
                      top: 12 + decalageIcone,
                      child: Icon(icone, color: Color.lerp(theme.texte, theme.accent, etire.value)),
                    ),
                    Positioned(
                      left: 52,
                      right: 12,
                      top: 0,
                      height: _entete,
                      child: Opacity(
                        opacity: etire.value,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: _entete,
                      bottom: 0,
                      child: FadeTransition(
                        opacity: contenu,
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 8),
                          itemExtent: _ligne,
                          children: [for (final v in valeurs) _choix(context, v)],
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            );
          },
        ),
      ]);
    });
  }

  Widget _choix(BuildContext context, T v) {
    final choisi = v == actuel;
    return InkWell(
      autofocus: choisi,
      focusColor: theme.texte.withValues(alpha: 0.08),
      hoverColor: theme.texte.withValues(alpha: 0.08),
      onTap: () => Navigator.pop(context, v),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Expanded(
            child: Text(libelle(v),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: choisi ? FontWeight.w700 : FontWeight.w400, color: choisi ? theme.accent : theme.texte)),
          ),
          if (choisi) Icon(Icons.check_rounded, size: 18, color: theme.accent),
        ]),
      ),
    );
  }
}
