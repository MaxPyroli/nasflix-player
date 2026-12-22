import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'coffre.dart';
import 'connexion.dart';
import 'donnees.dart';
import 'ecran_analyse.dart';
import 'mouvement.dart';
import 'theme_appli.dart';

/// Où sont les films ? Les trois façons de répondre.
enum SourceFilms {
  local('Sur ce PC ou un disque', Icons.folder_rounded, 'Un dossier de ce PC, un disque dur externe ou une clé USB.'),
  reseau('Sur un NAS ou un autre PC', Icons.dns_rounded, 'Un dossier partagé de ton réseau, à la maison.'),
  internet('Par Internet', Icons.public_rounded, 'Une adresse https sécurisée (WebDAV), pour lire de partout.');

  final String titre, aide;
  final IconData icone;
  const SourceFilms(this.titre, this.icone, this.aide);
}

const _extensionsVideo = {'.mkv', '.avi', '.mp4', '.mov', '.m4v', '.wmv'};
const _dossiersIgnores = {'@eadir', '#recycle', '@recycle', '@tmp', '.temporaryitems'};

/// Combien de fichiers vidéo dans ce dossier (sous-dossiers compris) ? Lecture seule : rien n'est écrit.
/// S'arrête après [duree] ou [maximum] fichiers et le dit (`partiel`), pour ne pas faire ramer un vieux NAS.
Future<({int films, bool partiel})> compterFilms(String dossier, {Duration duree = const Duration(seconds: 20), int maximum = 20000}) async {
  var n = 0;
  var partiel = false;
  final fin = DateTime.now().add(duree);
  final flux = Directory(dossier).list(recursive: true, followLinks: false).handleError((_) {});
  final fini = Completer<void>();
  late final StreamSubscription<FileSystemEntity> abonnement;
  abonnement = flux.listen(
    (e) {
      if (e is! File) return;
      final chemin = e.path.toLowerCase();
      if (_dossiersIgnores.any((d) => chemin.contains('${Platform.pathSeparator}$d${Platform.pathSeparator}'))) return;
      final point = chemin.lastIndexOf('.');
      if (point < 0 || !_extensionsVideo.contains(chemin.substring(point))) return;
      n++;
      if (n >= maximum || DateTime.now().isAfter(fin)) {
        partiel = true;
        abonnement.cancel();
        if (!fini.isCompleted) fini.complete();
      }
    },
    onDone: () {
      if (!fini.isCompleted) fini.complete();
    },
    cancelOnError: false,
  );
  await fini.future;
  return (films: n, partiel: partiel);
}

/// Premier lancement : on guide pas à pas jusqu'au dossier de films, puis on vérifie qu'il répond.
class EcranBienvenue extends StatefulWidget {
  final Config config;
  final ThemeAppli theme;
  final Future<void> Function(Config) onEnregistrer;

  /// Remplaçable dans les tests : ouvre la fenêtre « choisir un dossier » de Windows.
  final Future<String?> Function() choisirDossier;
  const EcranBienvenue({super.key, required this.config, required this.onEnregistrer, this.theme = const ThemeAppli(), this.choisirDossier = _choisirDossierWindows});

  static Future<String?> _choisirDossierWindows() => getDirectoryPath(confirmButtonText: 'Choisir ce dossier');

  @override
  State<EcranBienvenue> createState() => _EtatBienvenue();
}

class _EtatBienvenue extends State<EcranBienvenue> {
  SourceFilms? _source;
  final _chemin = TextEditingController();
  final _adresse = TextEditingController();
  final _utilisateur = TextEditingController();
  final _motDePasse = TextEditingController();
  bool _occupe = false;
  bool _verifie = false; // le dossier répond : on peut continuer
  String? _bilan; // lignes « ✓ … » / « ✗ … »
  Config? _prete; // dossier enregistré, mais pas encore de catalogue : place à la reconnaissance des films

  @override
  void dispose() {
    for (final c in [_chemin, _adresse, _utilisateur, _motDePasse]) {
      c.dispose();
    }
    super.dispose();
  }

  void _choisir(SourceFilms s) => setState(() {
        _source = s;
        _verifie = false;
        _bilan = null;
      });

  Future<void> _parcourir() async {
    final dossier = await widget.choisirDossier();
    if (dossier == null || !mounted) return;
    setState(() {
      _chemin.text = dossier;
      _verifie = false;
      _bilan = null;
    });
  }

  Identifiants? get _identifiants {
    final nom = _utilisateur.text.trim();
    return nom.isEmpty || _motDePasse.text.isEmpty ? null : Identifiants(nom, _motDePasse.text);
  }

  Future<void> _verifier() async {
    final source = _source;
    if (source == null) return;
    setState(() {
      _occupe = true;
      _verifie = false;
      _bilan = '… Vérification en cours';
    });
    final lignes = <String>[];
    var ok = false;
    if (source == SourceFilms.internet) {
      final adresse = _adresse.text.trim();
      if (!adresse.startsWith('https://')) {
        lignes.add('✗ L\'adresse doit commencer par https:// (une adresse non chiffrée est refusée pour protéger ton mot de passe).');
      } else if (_identifiants == null) {
        lignes.add('✗ Il manque l\'identifiant ou le mot de passe.');
      } else {
        final code = await testerAdresse(adresse, _identifiants);
        if (code == 207) {
          lignes.add('✓ Connexion réussie');
          ok = true;
        } else if (code == 401) {
          lignes.add('✗ Identifiant ou mot de passe refusé.');
        } else if (code == 403) {
          lignes.add('✗ Ce compte n\'a pas le droit de lire ce dossier.');
        } else if (code == null) {
          lignes.add('✗ Adresse injoignable (vérifie l\'adresse, le port, ta connexion et que le certificat est valide).');
        } else {
          lignes.add('✗ Réponse inattendue du serveur ($code).');
        }
      }
    } else {
      final chemin = _chemin.text.trim();
      if (chemin.isEmpty) {
        lignes.add('✗ Indique ou choisis un dossier.');
      } else if (!await dossierJoignable(chemin)) {
        lignes.add(source == SourceFilms.reseau
            ? '✗ Dossier introuvable. Vérifie le nom (par exemple \\\\MonNAS\\video), que le NAS est allumé et que tu es sur le même réseau.'
            : '✗ Dossier introuvable. Vérifie qu\'il existe et que le disque est branché.');
      } else {
        lignes.add('✓ Dossier trouvé');
        final r = await compterFilms(chemin);
        if (r.films == 0) {
          lignes.add('✗ Aucun film trouvé dedans (formats lus : mkv, mp4, avi, mov, m4v, wmv). Est-ce le bon dossier ?');
        } else {
          lignes.add('✓ ${r.partiel ? 'Plus de ' : ''}${r.films} film${r.films > 1 ? 's' : ''} trouvé${r.films > 1 ? 's' : ''}');
          ok = true;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _occupe = false;
      _verifie = ok;
      _bilan = lignes.join('\n');
    });
  }

  Future<void> _terminer() async {
    final source = _source;
    if (source == null || !_verifie) return;
    final internet = source == SourceFilms.internet;
    if (internet) {
      final id = _identifiants;
      if (id == null || !Coffre.enregistrer(id)) {
        setState(() => _bilan = '✗ Windows n\'a pas pu ranger le mot de passe en sécurité.');
        return;
      }
    }
    final c = Config(widget.config.dossierConfig, widget.config.dossierCatalogue, internet ? '' : _chemin.text.trim(),
        adresseDistante: internet ? _adresse.text.trim() : '', dossiersIgnores: widget.config.dossiersIgnores);
    final catalogue = File('${c.dossierCatalogue}${Platform.pathSeparator}catalogue.json');
    if (await catalogue.exists()) {
      await widget.onEnregistrer(c);
    } else {
      // Le dossier est retenu ; la liste des films et les affiches se créent à l'étape suivante.
      await c.enregistrer();
      if (mounted) setState(() => _prete = c);
    }
  }

  Widget _tuile(SourceFilms s) {
    final t = widget.theme;
    final choisi = _source == s;
    return Expanded(
      child: AnimatedContainer(
        duration: Mouvement.rapide,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: choisi ? t.accent : Colors.transparent, width: 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _choisir(s),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(s.icone, size: 30, color: choisi ? t.accent : t.texte),
              const SizedBox(height: 12),
              Text(s.titre, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(s.aide, style: TextStyle(fontSize: 13, color: t.texteSecondaire)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _champ(TextEditingController c, String libelle, {String? exemple, bool secret = false, Widget? fin}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c,
          obscureText: secret,
          enableSuggestions: !secret,
          autocorrect: false,
          onChanged: (_) => setState(() {
            _verifie = false;
            _bilan = null;
          }),
          decoration: InputDecoration(labelText: libelle, hintText: exemple, suffixIcon: fin),
        ),
      );

  List<Widget> _formulaire() {
    switch (_source) {
      case null:
        return const [];
      case SourceFilms.local:
        return [
          _champ(_chemin, 'Dossier des films', exemple: r'D:\Films',
              fin: IconButton(tooltip: 'Parcourir…', onPressed: _parcourir, icon: const Icon(Icons.folder_open_rounded))),
        ];
      case SourceFilms.reseau:
        return [_champ(_chemin, 'Dossier partagé', exemple: r'\\MonNAS\video')];
      case SourceFilms.internet:
        return [
          _champ(_adresse, 'Adresse https', exemple: 'https://monnas.exemple.net:5006/video'),
          _champ(_utilisateur, 'Identifiant'),
          _champ(_motDePasse, 'Mot de passe', secret: true),
        ];
    }
  }

  Widget _lignesBilan(String texte) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final l in texte.split('\n'))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(l.startsWith('✓') ? Icons.check_circle_rounded : (l.startsWith('✗') ? Icons.error_rounded : Icons.hourglass_top_rounded),
                    size: 18, color: l.startsWith('✓') ? Colors.lightGreenAccent : Colors.orangeAccent),
                const SizedBox(width: 8),
                Expanded(child: Text(l.replaceFirst(RegExp('^[✓✗…] '), ''))),
              ]),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    if (_prete != null) return EcranAnalyse(config: _prete!, theme: t, onTermine: widget.onEnregistrer);
    return Scaffold(
      backgroundColor: t.fond,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Bienvenue sur NASFlix Player', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: t.texte)),
                    const SizedBox(height: 8),
                    Text('Ta propre vitrine de films. Dis-moi où ils sont rangés : NASFlix Player ne fait que les lire, il ne modifie rien.',
                        style: TextStyle(fontSize: 15, color: t.texteSecondaire, height: 1.5)),
                    const SizedBox(height: 28),
                    Text('Où sont tes films ?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: t.texte)),
                    const SizedBox(height: 12),
                    IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final (i, s) in SourceFilms.values.indexed) ...[if (i > 0) const SizedBox(width: 12), _tuile(s)],
                      ]),
                    ),
                    AnimatedSize(
                      duration: Mouvement.normal,
                      curve: Mouvement.sortie,
                      alignment: Alignment.topCenter,
                      child: _source == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 24),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                ..._formulaire(),
                                if (_source == SourceFilms.internet)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Text('Le mot de passe est gardé par Windows, jamais dans un fichier de l’appli.',
                                        style: TextStyle(fontSize: 13, color: t.texteSecondaire)),
                                  ),
                                Row(children: [
                                  OutlinedButton.icon(onPressed: _occupe ? null : _verifier, icon: const Icon(Icons.search_rounded), label: const Text('Vérifier')),
                                  const SizedBox(width: 12),
                                  FilledButton.icon(onPressed: _verifie && !_occupe ? _terminer : null, icon: const Icon(Icons.arrow_forward_rounded), label: const Text('Continuer')),
                                ]),
                                if (_bilan != null) ...[const SizedBox(height: 16), _lignesBilan(_bilan!)],
                              ]),
                            ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }
}
