import 'dart:io';

import 'package:flutter/material.dart';

import 'a_propos.dart';
import 'coffre.dart';
import 'connexion.dart';
import 'donnees.dart';
import 'ecran_analyse.dart';
import 'theme_appli.dart';
import 'voyage.dart';

/// Choisir le NAS (ou n'importe quel dossier de films) sans éditer de fichier.
class EcranReglages extends StatefulWidget {
  final Config config;
  final ThemeAppli theme;
  final Offset? origine; // centre de la roue dentée cliquée
  final String? message; // pourquoi on arrive ici (premier lancement, catalogue absent...)
  final Future<void> Function(Config) onEnregistrer;
  const EcranReglages({super.key, required this.config, required this.onEnregistrer, this.message, this.theme = const ThemeAppli(), this.origine});

  @override
  State<EcranReglages> createState() => _EtatReglages();
}

class _EtatReglages extends State<EcranReglages> {
  late final _films = TextEditingController(text: widget.config.racineFilms);
  late final _catalogue = TextEditingController(text: widget.config.dossierCatalogue);
  late final _adresse = TextEditingController(text: widget.config.adresseDistante);
  final Identifiants? _connus = Coffre.lire();
  late final _utilisateur = TextEditingController(text: _connus?.utilisateur ?? '');
  final _motDePasse = TextEditingController();
  String? _resultat;
  bool _occupe = false;

  @override
  void dispose() {
    for (final c in [_films, _catalogue, _adresse, _utilisateur, _motDePasse]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Mot de passe laissé vide = on garde celui déjà enregistré.
  Identifiants? get _identifiants {
    final mdp = _motDePasse.text.isNotEmpty ? _motDePasse.text : _connus?.motDePasse;
    final nom = _utilisateur.text.trim();
    return mdp == null || nom.isEmpty ? null : Identifiants(nom, mdp);
  }

  Config get _saisie => Config(widget.config.dossierConfig, _catalogue.text.trim(), _films.text.trim(), adresseDistante: _adresse.text.trim(), dossiersIgnores: widget.config.dossiersIgnores);

  Future<void> _tester() async {
    setState(() {
      _occupe = true;
      _resultat = 'Vérification…';
    });
    final c = _saisie;
    final lignes = <String>[];
    final catalogueOk = await File('${c.dossierCatalogue}${Platform.pathSeparator}catalogue.json').exists();
    lignes.add(catalogueOk ? '✓ Catalogue trouvé' : '✗ Pas de catalogue.json dans ce dossier');

    if (c.racineFilms.isNotEmpty) {
      final ok = await dossierJoignable(c.racineFilms);
      lignes.add(ok ? '✓ Dossier local trouvé' : '✗ Dossier local injoignable (normal hors de chez toi)');
    }
    if (c.adresseDistante.isNotEmpty) {
      if (!c.adresseDistante.startsWith('https://')) {
        lignes.add('✗ L\'adresse à distance doit commencer par https://');
      } else {
        final code = await testerAdresse(c.adresseDistante, _identifiants);
        lignes.add(switch (code) {
          207 => '✓ Accès à distance : tout marche',
          401 => '✗ Accès à distance : identifiant ou mot de passe refusé',
          403 => '✗ Accès à distance : ce compte n\'a pas le droit de lire ce dossier',
          null => '✗ Accès à distance : injoignable (adresse, port ou certificat)',
          _ => '✗ Accès à distance : réponse inattendue ($code)',
        });
      }
    }
    if (!mounted) return;
    setState(() {
      _occupe = false;
      _resultat = lignes.join('\n');
    });
  }

  /// Ouvre la reconnaissance des films avec ce qui est saisi ici (le mot de passe est rangé avant).
  Future<void> _analyser() async {
    final c = _saisie;
    final id = _identifiants;
    if (c.adresseDistante.isNotEmpty && id != null) Coffre.enregistrer(id);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EcranAnalyse(config: c, theme: widget.theme, onTermine: widget.onEnregistrer)));
  }

  Future<void> _enregistrer() async {
    final c = _saisie;
    if (c.adresseDistante.isNotEmpty && !c.adresseDistante.startsWith('https://')) {
      setState(() => _resultat = '✗ L\'adresse à distance doit commencer par https://');
      return;
    }
    // Le catalogue est indispensable ; le NAS peut être coupé au moment où l'on règle.
    if (!await File('${c.dossierCatalogue}${Platform.pathSeparator}catalogue.json').exists()) {
      await _analyser();
      return;
    }
    final id = _identifiants;
    if (c.adresseDistante.isNotEmpty && id != null && !Coffre.enregistrer(id)) {
      setState(() => _resultat = '✗ Windows n\'a pas pu enregistrer le mot de passe');
      return;
    }
    await widget.onEnregistrer(c);
  }

  Widget _champ(TextEditingController c, String libelle, {String? exemple, bool secret = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
          controller: c,
          obscureText: secret,
          enableSuggestions: !secret,
          autocorrect: false,
          decoration: InputDecoration(labelText: libelle, hintText: exemple),
        ),
      );

  /// Un bloc de réglages : une carte arrondie avec son icône et son titre.
  Widget _carte(IconData icone, String titre, String aide, List<Widget> champs) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
        decoration: BoxDecoration(color: widget.theme.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icone, color: widget.theme.accent, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text(titre, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 4),
          Text(aide, style: TextStyle(fontSize: 13, color: widget.theme.texteSecondaire)),
          const SizedBox(height: 16),
          ...champs,
        ]),
      );

  /// Le résultat d'un test : une ligne par vérification, avec une icône verte ou orange.
  Widget _bilan(String texte) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final l in texte.split('\n'))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(
                  l.startsWith('✓') ? Icons.check_circle_rounded : (l.startsWith('✗') ? Icons.error_rounded : Icons.hourglass_top_rounded),
                  size: 18,
                  color: l.startsWith('✓') ? Colors.lightGreenAccent : Colors.orangeAccent,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(l.replaceFirst(RegExp('^[✓✗] '), ''))),
              ]),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return EcranVoyage(
      theme: t,
      origine: widget.origine,
      icone: Icons.settings_rounded,
      enTete: const Text('Réglages', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
      corps: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (widget.message != null) ...[Text(widget.message!, style: const TextStyle(color: Colors.orangeAccent)), const SizedBox(height: 16)],
                    _carte(Icons.home_rounded, 'À la maison', 'Sur le même réseau que le NAS, ou avec le VPN.', [
                      _champ(_films, 'Dossier des films', exemple: r'\\MonNAS\video  ou  D:\Films'),
                    ]),
                    _carte(Icons.public_rounded, 'À distance', 'Facultatif : lire ses films sans VPN.', [
                      _champ(_adresse, 'Adresse https', exemple: 'https://monnas.synology.me:12345/video'),
                      _champ(_utilisateur, 'Identifiant'),
                      _champ(_motDePasse, _connus == null ? 'Mot de passe' : 'Mot de passe (vide = inchangé)', secret: true),
                    ]),
                    _carte(Icons.video_library_rounded, 'Catalogue', 'La liste des films et les affiches, sur ce PC.', [
                      _champ(_catalogue, 'Dossier du catalogue'),
                    ]),
                    Wrap(alignment: WrapAlignment.end, spacing: 12, runSpacing: 8, children: [
                      OutlinedButton.icon(onPressed: _occupe ? null : _tester, icon: const Icon(Icons.wifi_tethering_rounded), label: const Text('Tester')),
                      OutlinedButton.icon(onPressed: _occupe ? null : _analyser, icon: const Icon(Icons.auto_awesome_rounded), label: const Text('Analyser mes films')),
                      FilledButton.icon(onPressed: _occupe ? null : _enregistrer, icon: const Icon(Icons.check_rounded), label: const Text('Enregistrer')),
                    ]),
                    if (_resultat != null) _bilan(_resultat!),
                    const SizedBox(height: 16),
                    Center(
                      child: TextButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EcranAPropos(theme: t))),
                        icon: const Icon(Icons.info_outline_rounded),
                        label: const Text('À propos, licences et confidentialité'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Les films ne sont que lus. Le mot de passe est gardé par Windows, pas dans un fichier.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.texteSecondaire, fontSize: 13),
                    ),
                  ]),
                ),
              ),
            ),
    );
  }
}
