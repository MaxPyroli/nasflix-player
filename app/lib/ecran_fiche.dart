import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import 'connexion.dart';
import 'donnees.dart';
import 'ecran_lecteur.dart';
import 'mouvement.dart';
import 'voyage.dart';
import 'panneau_film.dart';
import 'theme_appli.dart';

/// La fiche en plein écran (on y arrive depuis la recherche). Elle montre exactement le même
/// panneau que celui qui se déplie sur l'accueil.
class EcranFiche extends StatefulWidget {
  final Film film;
  final Config config;
  final ThemeAppli theme;
  final Reprise reprise;
  final Catalogue catalogue;
  const EcranFiche({super.key, required this.film, required this.config, required this.theme, required this.reprise, required this.catalogue});

  @override
  State<EcranFiche> createState() => _EtatFiche();
}

class _EtatFiche extends State<EcranFiche> {
  late Film _film = widget.film; // change quand on clique un autre film de la saga

  Future<void> _lire(Film f, {bool depuisLeDebut = false, Rect? depart, double? rayon}) async {
    await Navigator.push(
        context,
        routeLecteur(
          context,
          EcranLecteur(film: f, config: widget.config, theme: widget.theme, reprise: widget.reprise, positionDepart: depuisLeDebut ? null : widget.reprise.position(f)),
          theme: widget.theme,
          depart: depart, rayonDepart: rayon,
          affiche: widget.config.affiche(f.estEpisode ? (widget.catalogue.series.where((x) => x.titre == f.serieTitre).firstOrNull ?? f) : f),
        ));
    if (mounted) setState(() {}); // la progression a pu changer
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)},
      child: Focus(autofocus: true, child: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Retour',
              style: IconButton.styleFrom(backgroundColor: theme.surface.withValues(alpha: 0.85)),
              onPressed: () => Navigator.maybePop(context),
            ),
            const BandeauConnexion(),
            const SizedBox(height: 8),
            AnimatedSwitcher(
              duration: Mouvement.duree(context, Mouvement.normal),
              layoutBuilder: (actuel, precedents) => Stack(alignment: Alignment.topCenter, children: [...precedents, if (actuel != null) actuel]),
              child: PanneauFilm(
                key: ValueKey(_film.chemin),
                film: _film,
                config: widget.config,
                theme: theme,
                reprise: widget.reprise,
                saga: widget.catalogue.saga(_film),
                onLire: _lire,
                onChoisir: (f) => setState(() => _film = f),
              ),
            ),
          ]),
        ),
      ),)),
    );
  }
}
