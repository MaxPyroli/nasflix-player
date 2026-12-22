// La « charte » du mouvement de Nasflix : toutes les animations utilisent ces durées et ces courbes,
// pour que l'appli ait un seul rythme. Pour changer le ressenti, modifie ce fichier.
import 'package:flutter/material.dart';

//
// STYLE DE RÉFÉRENCE (le « voyage », voir voyage.dart) :
//   1. l'élément cliqué voyage depuis sa place jusqu'à sa destination ;
//   2. il se transforme en ce qu'il devient (la loupe devient la flèche retour) ;
//   3. le reste se déroule à partir de lui, sans attendre la fin du voyage.
// Le fond se voile tôt, le contenu arrive en dernier. Au retour, le même chemin à l'envers, plus vite.
class Mouvement {
  /// Retour immédiat d'un geste (appui, survol).
  static const rapide = Duration(milliseconds: 140);

  /// Changement d'état (cercle, couleur, bouton).
  static const normal = Duration(milliseconds: 260);

  /// Apparition d'un élément ou d'un écran.
  static const lent = Duration(milliseconds: 450);

  /// Le panneau de détails qui se déplie, et le défilement qui l'accompagne : même durée, même courbe,
  /// pour que page et panneau bougent d'un seul mouvement.
  static const panneau = Duration(milliseconds: 460);
  static const panneauRetour = Duration(milliseconds: 340);
  static const courbePanneau = Curves.easeInOutCubic;

  /// Le vol de l'affiche (carte -> panneau). La position part vite et se pose longuement ; la taille suit un peu
  /// après et dépasse légèrement sa cible avant de s'y poser (effet de ressort) ; au retour, un mouvement plus sec.
  static const volPosition = Cubic(0.25, 0.8, 0.25, 1.0);
  static const volTaille = Cubic(0.25, 0.8, 0.25, 1.0);
  static const volRetour = Cubic(0.40, 0.0, 0.20, 1.0);

  /// Largeur à laquelle on décode les grandes affiches (les fichiers font 500 px) : nette dans le vol comme dans le panneau.
  static const resolutionAffiche = 500;
  /// Vol de l'affiche entre la carte et le panneau : retiré (flou en vol). L'affiche du panneau, elle, reste. Passer à true pour le remettre.
  static const bool grandeAffiche = false;
  /// Largeur de décodage de l'image de fond (w1280 chez TMDB), utilisée comme grande image du panneau.
  static const int resolutionFond = 1280;

  /// Le « voyage » (voyage.dart) : l'icône qui part, se transforme, et le reste qui se déroule.
  static const voyage = Duration(milliseconds: 560);
  static const voyageRetour = Duration(milliseconds: 380);

  /// Démarre vite, finit doucement : pour tout ce qui apparaît ou glisse.
  static const sortie = Curves.easeOutCubic;

  /// Petit dépassement puis retour : pour ce qui grossit (affiche survolée). Donne le côté « vivant ».
  static const ressort = Cubic(0.34, 1.35, 0.64, 1);

  /// Ouverture d'un écran (fiche, lecteur) : fondu avec un très léger zoom, sortie un peu plus vive.
  static Route<T> routeDouce<T>(WidgetBuilder construire) => PageRouteBuilder<T>(
        pageBuilder: (c, _, __) => construire(c),
        transitionDuration: const Duration(milliseconds: 340),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        transitionsBuilder: (c, a, _, enfant) {
          if (MediaQuery.maybeDisableAnimationsOf(c) == true) return enfant;
          final courbe = CurvedAnimation(parent: a, curve: sortie, reverseCurve: Curves.easeIn);
          return FadeTransition(opacity: courbe, child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(courbe), child: enfant));
        },
      );

  /// Respecte le réglage Windows « Effets d'animation » : s'il est coupé, plus aucun mouvement.
  static Duration duree(BuildContext context, Duration d) => MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : d;
}
