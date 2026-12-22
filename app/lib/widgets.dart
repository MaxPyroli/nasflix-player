import 'dart:async';
import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import 'donnees.dart';
import 'mouvement.dart';
import 'theme_appli.dart';

/// Largeur d'une affiche selon la fenêtre : petite fenêtre = petites affiches.
/// `theme.tailleAffiche` (theme.json) reste la taille maximale.
double largeurAffiche(BuildContext context, ThemeAppli theme) {
  final w = MediaQuery.sizeOf(context).width;
  return min(theme.tailleAffiche, max(96.0, w / 6.2));
}

/// Hauteur d'une carte (affiche + titre + année).
double hauteurCarte(double largeur) => largeur * 1.5 + 72;

/// Une rangée horizontale d'affiches : molette+Maj, glisser à la souris ou flèches.
/// Elle apparaît en fondu quand elle entre à l'écran.
class Rangee extends StatefulWidget {
  final String titre;
  final int? nombre;
  final List<Film> films;
  final Config config;
  final ThemeAppli theme;
  final void Function(Film, BuildContext carte) onOuvrir; // clic sur une affiche (carte = d'où elle part)
  final Film? ouvert; // le film dont le panneau est déplié au-dessus de CETTE rangée (cercle rouge)
  final Widget? panneau; // le panneau de détails lui-même, posé au-dessus du titre de la rangée
  final Reprise reprise; // pour la barre d'avancement
  const Rangee({
    super.key,
    required this.titre,
    required this.films,
    required this.config,
    required this.theme,
    required this.onOuvrir,
    required this.reprise,
    this.nombre,
    this.ouvert,
    this.panneau,
  });

  @override
  State<Rangee> createState() => _EtatRangee();
}

class _EtatRangee extends State<Rangee> {
  final _defile = ScrollController();

  /// Les rangées déjà montrées. La liste détruit puis reconstruit celles qui sortent de l'écran :
  /// sans ça elles rejouaient leur apparition à chaque retour, et l'accueil clignotait.
  static final _dejaVues = <String>{};
  late final bool _nouvelle;

  @override
  void initState() {
    super.initState();
    _nouvelle = _dejaVues.add(widget.titre);
  }

  @override
  void dispose() {
    _defile.dispose();
    super.dispose();
  }

  void _avancer(int sens) {
    if (!_defile.hasClients) return;
    final p = _defile.position;
    _defile.animateTo((p.pixels + sens * p.viewportDimension * 0.85).clamp(0.0, p.maxScrollExtent),
        duration: const Duration(milliseconds: 380), curve: Mouvement.sortie);
  }

  Widget _fleche(IconData icone, int sens) => IconButton(
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        style: IconButton.styleFrom(backgroundColor: widget.theme.surface),
        icon: Icon(icone),
        onPressed: () => _avancer(sens),
      );

  @override
  Widget build(BuildContext context) {
    final l = largeurAffiche(context, widget.theme);
    final t = widget.theme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _nouvelle ? 0 : 1, end: 1),
      duration: Mouvement.duree(context, Mouvement.lent),
      curve: Mouvement.sortie,
      builder: (_, v, enfant) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: enfant)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.panneau != null) widget.panneau!,
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 16, 4),
            child: Row(children: [
              Expanded(
                child: Row(children: [
                  Flexible(
                    child: Text(widget.titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
                  ),
                  if (widget.nombre != null) ...[
                    const SizedBox(width: 10),
                    Text('${widget.nombre}', style: TextStyle(fontSize: 14, color: t.texteSecondaire)),
                  ],
                ]),
              ),
              _fleche(Icons.chevron_left_rounded, -1),
              const SizedBox(width: 6),
              _fleche(Icons.chevron_right_rounded, 1),
            ]),
          ),
          SizedBox(
            height: hauteurCarte(l),
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
              child: ListView.builder(
                controller: _defile,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: widget.films.length,
                itemBuilder: (_, i) {
                  final f = widget.films[i];
                  return Builder(
                      builder: (carte) => CarteFilm(
                    film: f,
                    config: widget.config,
                    theme: t,
                    largeur: l,
                    progression: widget.reprise.fraction(f),
                    selectionne: f.chemin == widget.ouvert?.chemin,
                    onTap: () => widget.onOuvrir(f, carte),
                  ));
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Une affiche vivante : elle grossit avec un léger rebond au survol ou au focus (souris, clavier,
/// télécommande), s'enfonce quand on appuie, s'entoure de la couleur d'accent et d'une lueur rouge.
class CarteFilm extends StatefulWidget {
  final Film film;
  final Config config;
  final ThemeAppli theme;
  final FutureOr<void> Function() onTap;
  final double? largeur;
  final double? progression;
  final bool selectionne;
  final void Function(Film)? onSurvol;
  const CarteFilm({
    super.key,
    required this.film,
    required this.config,
    required this.theme,
    required this.onTap,
    this.largeur,
    this.progression,
    this.selectionne = false,
    this.onSurvol,
  });

  @override
  State<CarteFilm> createState() => _EtatCarte();
}

class _EtatCarte extends State<CarteFilm> {
  bool _actif = false;
  bool _appuye = false;

  void _change(bool actif) {
    setState(() => _actif = actif);
    if (actif) widget.onSurvol?.call(widget.film);
  }

  @override
  Widget build(BuildContext context) {
    final film = widget.film, theme = widget.theme;
    final l = widget.largeur ?? largeurAffiche(context, theme);
    final img = widget.config.affiche(film);
    const rayon = 14.0;
    final sansImage = Container(
      color: theme.surface,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: Text(film.titre, textAlign: TextAlign.center, maxLines: 5, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.texteSecondaire, fontSize: 13)),
    );
    final Widget image = img == null
        ? sansImage
        : Image.file(img,
            fit: BoxFit.cover,
            cacheWidth: (l * MediaQuery.devicePixelRatioOf(context)).round(),
            errorBuilder: (_, __, ___) => sansImage);

    final cercle = widget.selectionne || _actif;
    final echelle = _appuye ? 0.96 : (_actif ? 1.05 : 1.0);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: InkWell(
        // InkWell gère le focus clavier / télécommande (utile pour Android TV)
        onTap: () => widget.onTap(),
        onHover: _change,
        onFocusChange: _change,
        onHighlightChanged: (p) => setState(() => _appuye = p),
        borderRadius: BorderRadius.circular(rayon),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: AnimatedScale(
          scale: echelle,
          duration: Mouvement.duree(context, _appuye ? Mouvement.rapide : Mouvement.normal),
          curve: _appuye ? Curves.easeOut : Mouvement.ressort,
          child: SizedBox(
            width: l,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: Mouvement.duree(context, Mouvement.normal),
                  curve: Mouvement.sortie,
                  width: l,
                  height: l * 1.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(rayon),
                    // Lueur rouge discrète sous l'affiche survolée.
                    boxShadow: [
                      BoxShadow(
                        color: (_actif ? theme.accent.withValues(alpha: 0.35) : Colors.transparent),
                        blurRadius: 26,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(rayon),
                    border: Border.all(color: cercle ? theme.accent : Colors.transparent, width: 2),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(rayon),
                    child: Stack(fit: StackFit.expand, children: [
                      image,
                      if (widget.progression != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 4,
                            color: Colors.black54,
                            alignment: Alignment.centerLeft,
                            // La barre se remplit à l'apparition de la carte.
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: widget.progression!),
                              duration: Mouvement.duree(context, Mouvement.lent),
                              curve: Mouvement.sortie,
                              builder: (_, v, __) => FractionallySizedBox(widthFactor: v, child: Container(color: theme.accent)),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                AnimatedDefaultTextStyle(
                  duration: Mouvement.duree(context, Mouvement.normal),
                  style: TextStyle(fontFamily: theme.police, fontSize: 13, fontWeight: FontWeight.w500, color: cercle ? theme.texte : theme.texte.withValues(alpha: 0.82)),
                  child: Text(film.titre, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (film.sousTitre != null) Text(film.sousTitre!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: theme.texteSecondaire)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
