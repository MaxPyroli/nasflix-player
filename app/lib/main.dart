import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'a_propos.dart';
import 'bienvenue.dart';
import 'connexion.dart';
import 'demarrage.dart';
import 'mouvement.dart';
import 'perf.dart';
import 'donnees.dart';
import 'ecran_accueil.dart';
import 'ecran_reglages.dart';
import 'intro.dart';
import 'fenetre.dart';
import 'theme_appli.dart';
import 'voyage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  Perf.instance.demarrer();
  enregistrerLicences();
  await windowManager.ensureInitialized();

  final config = await Config.charger();
  final theme = await ThemeAppli.charger(config.dossierConfig);
  final reprise = await Reprise.charger();

  runApp(AppFilms(config: config, theme: theme, reprise: reprise));
  // La fenêtre existe après la première image : on peint alors sa barre de titre.
  WidgetsBinding.instance.addPostFrameCallback((_) => habillerFenetre(fond: theme.fond, texte: theme.texte));
}

class AppFilms extends StatefulWidget {
  final Config config;
  final ThemeAppli theme;
  final Reprise reprise;
  const AppFilms({super.key, required this.config, required this.theme, required this.reprise});

  @override
  State<AppFilms> createState() => _EtatApp();
}

class _EtatApp extends State<AppFilms> {
  final _navigation = GlobalKey<NavigatorState>();
  late Config _config = widget.config;
  Catalogue? _catalogue;
  String? _probleme;
  late bool _intro = widget.theme.intro; // l'animation de lancement est-elle en cours ?
  bool _perf = false; // compteur d'images par seconde (Ctrl+Maj+P)

  bool _touche(KeyEvent e) {
    if (estRaccourciPerf(e)) setState(() => _perf = !_perf);
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_touche);
    _charger();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_touche);
    super.dispose();
  }

  Future<void> _charger() async {
    Catalogue? catalogue;
    String? probleme;
    if (_config.racineFilms.isEmpty && _config.adresseDistante.isEmpty) {
      probleme = 'Bienvenue ! Indique où sont tes films et le catalogue.';
    } else {
      try {
        catalogue = await Catalogue.charger(_config);
        SurveillanceNas.demarrer(_config);
      } catch (_) {
        probleme = 'Impossible de lire le catalogue dans ${_config.dossierCatalogue}.';
      }
    }
    if (mounted) {
      setState(() {
        _catalogue = catalogue;
        _probleme = probleme;
      });
    }
  }

  Future<void> _enregistrer(Config c) async {
    await c.enregistrer();
    _config = c;
    await _charger();
    _navigation.currentState?.popUntil((r) => r.isFirst);
  }

  void _ouvrirReglages(Offset? origine) {
    final navigation = _navigation.currentState;
    if (navigation == null) return;
    navigation.push(routeVoyage<void>(navigation.context, EcranReglages(config: _config, theme: widget.theme, onEnregistrer: _enregistrer, origine: origine)));
  }

  @override
  Widget build(BuildContext context) {
    final Widget accueil;
    if (_catalogue != null) {
      accueil = EcranAccueil(
          key: ValueKey(_catalogue), config: _config, theme: widget.theme, catalogue: _catalogue!, reprise: widget.reprise, onReglages: _ouvrirReglages);
    } else if (_probleme != null && _config.racineFilms.isEmpty && _config.adresseDistante.isEmpty) {
      // Premier lancement : on guide pas à pas au lieu d'ouvrir la page de réglages.
      accueil = EcranBienvenue(config: _config, theme: widget.theme, onEnregistrer: _enregistrer);
    } else if (_probleme != null) {
      accueil = EcranReglages(config: _config, theme: widget.theme, message: _probleme, onEnregistrer: _enregistrer);
    } else {
      accueil = EcranDemarrage(theme: widget.theme);
    }
    return MaterialApp(
      navigatorKey: _navigation,
      title: 'NASFlix Player',
      debugShowCheckedModeBanner: false,
      theme: widget.theme.versThemeData(),
      // L'intro passe par-dessus tout, pendant que le catalogue se charge derrière.
      builder: (context, enfant) => Stack(fit: StackFit.expand, children: [
        enfant ?? const SizedBox(),
        if (_intro && MediaQuery.maybeDisableAnimationsOf(context) != true) IntroNasflix(theme: widget.theme, onFin: () => setState(() => _intro = false)),
        if (_perf) const IncrustationPerf(),
      ]),
      // Fondu entre le démarrage et l'accueil.
      home: AnimatedSwitcher(
        duration: Mouvement.lent,
        switchInCurve: Mouvement.sortie,
        child: KeyedSubtree(key: ValueKey(accueil.runtimeType), child: accueil),
      ),
    );
  }
}
