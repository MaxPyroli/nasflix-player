import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'a_propos.dart';
import 'analyse/analyseur.dart';
import 'analyse/sources.dart';
import 'analyse/tmdb.dart';
import 'coffre.dart';
import 'donnees.dart';
import 'theme_appli.dart';

/// Reconnaît les films du dossier choisi (titre, affiche, résumé) et construit la bibliothèque.
/// Tout est écrit sur ce PC, dans le dossier du catalogue : jamais sur le NAS ni dans le dossier des films.
class EcranAnalyse extends StatefulWidget {
  final Config config;
  final ThemeAppli theme;

  /// Appelé quand l'utilisateur ouvre sa bibliothèque (le catalogue est écrit).
  final Future<void> Function(Config) onTermine;

  /// Remplaçables dans les tests.
  final Future<bool?> Function(String) verifierCle;
  final Future<void> Function(String) ouvrirAdresse;
  const EcranAnalyse({
    super.key,
    required this.config,
    required this.onTermine,
    this.theme = const ThemeAppli(),
    this.verifierCle = Tmdb.verifierCle,
    this.ouvrirAdresse = _ouvrirDansLeNavigateur,
  });

  static const adresseCle = 'https://www.themoviedb.org/settings/api';

  static Future<void> _ouvrirDansLeNavigateur(String adresse) async {
    // Seules des adresses https écrites dans ce fichier sont ouvertes.
    if (!adresse.startsWith('https://') || !Platform.isWindows) return;
    await Process.start('rundll32', ['url.dll,FileProtocolHandler', adresse], mode: ProcessStartMode.detached);
  }

  @override
  State<EcranAnalyse> createState() => _EtatAnalyse();
}

enum _Phase { preparation, enCours, bilan, erreur }

class _EtatAnalyse extends State<EcranAnalyse> {
  final _cle = TextEditingController();
  _Phase _phase = _Phase.preparation;
  String? _verdictCle; // « ✓ … » / « ✗ … »
  bool _occupe = false;
  bool _cleDejaRangee = false;

  Progres _progres = const Progres(0, 0, '');
  int _trouves = 0;
  bool _annule = false;
  ResultatAnalyse? _resultat;
  String? _messageErreur;

  @override
  void initState() {
    super.initState();
    final connue = Coffre.lireCleTmdb();
    if (connue != null && connue.isNotEmpty) {
      _cle.text = connue;
      _cleDejaRangee = true;
    }
  }

  @override
  void dispose() {
    _annule = true;
    _cle.dispose();
    super.dispose();
  }

  Future<void> _verifier() async {
    final cle = _cle.text.trim();
    if (cle.isEmpty) return;
    setState(() {
      _occupe = true;
      _verdictCle = '… Vérification';
    });
    final ok = await widget.verifierCle(cle);
    if (!mounted) return;
    setState(() {
      _occupe = false;
      _verdictCle = ok == true
          ? '✓ Clé acceptée par TMDB'
          : ok == false
              ? '✗ TMDB refuse cette clé. Vérifie que tu as copié la « Clé API » (la courte, 32 caractères), pas le « Jeton d\'accès ».'
              : '✗ TMDB est injoignable. Vérifie ta connexion à Internet.';
    });
  }

  Map<String, int> _corrections() {
    try {
      final f = File('${widget.config.dossierCatalogue}${Platform.pathSeparator}corrections.json');
      if (!f.existsSync()) return {};
      final j = jsonDecode(f.readAsStringSync().replaceFirst('\uFEFF', '')) as Map<String, dynamic>;
      return {for (final e in j.entries) if (!e.key.startsWith('_') && e.value is int) e.key.replaceAll('\\', '/'): e.value as int};
    } on Object {
      return {};
    }
  }

  Future<void> _lancer({required bool avecCle}) async {
    final cle = _cle.text.trim();
    if (avecCle) {
      if (cle.isEmpty) return;
      if (!_cleDejaRangee || Coffre.lireCleTmdb() != cle) {
        if (!Coffre.enregistrerCleTmdb(cle)) {
          setState(() => _verdictCle = '✗ Windows n\'a pas pu ranger la clé en sécurité.');
          return;
        }
      }
    }
    setState(() {
      _phase = _Phase.enCours;
      _annule = false;
      _trouves = 0;
      _progres = const Progres(0, 0, 'Lecture du dossier…');
    });
    try {
      final c = widget.config;
      final ignores = {for (final d in c.dossiersIgnores) d.toLowerCase()};
      final source = c.racineFilms.isNotEmpty
          ? await listerDossier(c.racineFilms, ignores: ignores, annule: () => _annule, progres: (n) {
              if (mounted && n % 25 == 0) setState(() => _trouves = n);
            })
          : await listerWebdav(c.adresseDistante, enTetes: Coffre.lire()?.enTetes ?? const {}, ignores: ignores, annule: () => _annule, progres: (n) {
              if (mounted && n % 25 == 0) setState(() => _trouves = n);
            });
      if (_annule) throw AnalyseAnnulee();
      if (source.fichiers.isEmpty) {
        // On n'écrase pas la bibliothèque existante par une liste vide (NAS coupé, mauvais dossier).
        if (mounted) {
          setState(() {
            _messageErreur = 'Aucun film trouvé. Vérifie que le dossier est bien celui de tes films et que le NAS est allumé. Ta bibliothèque n\'a pas été modifiée.';
            _phase = _Phase.erreur;
          });
        }
        return;
      }
      final sortie = Directory(c.dossierCatalogue);
      final tmdb = avecCle ? Tmdb(cle, Directory('${sortie.path}${Platform.pathSeparator}cache_tmdb')) : null;
      final analyseur = Analyseur(sortie, tmdb: tmdb, corrections: _corrections());
      var dernier = DateTime.now();
      final r = await analyseur.analyser(source, annule: () => _annule, progres: (p) {
        // Pas plus de 10 rafraîchissements par seconde.
        if (mounted && DateTime.now().difference(dernier).inMilliseconds > 100) {
          dernier = DateTime.now();
          setState(() => _progres = p);
        }
      });
      if (!mounted) return;
      setState(() {
        _resultat = r;
        _phase = _Phase.bilan;
      });
    } on AnalyseAnnulee {
      if (mounted) setState(() => _phase = _Phase.preparation);
    } on CleTmdbRefusee {
      if (mounted) {
        setState(() {
          _messageErreur = 'TMDB a refusé la clé en cours de route. Vérifie-la et recommence.';
          _phase = _Phase.erreur;
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _messageErreur = 'L\'analyse s\'est arrêtée : $e';
          _phase = _Phase.erreur;
        });
      }
    }
  }

  Widget _verdict(String texte) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(texte.startsWith('✓') ? Icons.check_circle_rounded : (texte.startsWith('✗') ? Icons.error_rounded : Icons.hourglass_top_rounded),
              size: 18, color: texte.startsWith('✓') ? Colors.lightGreenAccent : Colors.orangeAccent),
          const SizedBox(width: 8),
          Expanded(child: Text(texte.replaceFirst(RegExp('^[✓✗…] '), ''))),
        ]),
      );

  Widget _etape(String numero, String texte) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 11, backgroundColor: widget.theme.accent, child: Text(numero, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
          const SizedBox(width: 10),
          Expanded(child: Text(texte, style: TextStyle(color: widget.theme.texte, height: 1.4))),
        ]),
      );

  Widget _preparation() {
    final t = widget.theme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Reconnaître tes films', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: t.texte)),
      const SizedBox(height: 8),
      Text('NASFlix Player cherche pour chaque fichier son affiche, son résumé et son année sur TMDB, une grande base de films gratuite. '
          'Pour ça, il faut ta propre clé TMDB (gratuite, 2 minutes). Elle reste sur ce PC, dans le coffre de Windows.',
          style: TextStyle(fontSize: 15, color: t.texteSecondaire, height: 1.5)),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _etape('1', 'Crée un compte gratuit sur themoviedb.org (ou connecte-toi).'),
          _etape('2', 'Ouvre la page des réglages « API » et demande une clé pour un usage personnel.'),
          _etape('3', 'Copie la « Clé API » (une suite de 32 lettres et chiffres) et colle-la ici.'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
                onPressed: () => widget.ouvrirAdresse(EcranAnalyse.adresseCle), icon: const Icon(Icons.open_in_new_rounded), label: const Text('Ouvrir la page TMDB')),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _cle,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            onChanged: (_) => setState(() => _verdictCle = null),
            decoration: const InputDecoration(labelText: 'Clé API TMDB'),
          ),
          if (_verdictCle != null) _verdict(_verdictCle!),
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: _occupe || _cle.text.trim().isEmpty ? null : _verifier, icon: const Icon(Icons.vpn_key_rounded), label: const Text('Vérifier la clé')),
            FilledButton.icon(onPressed: _occupe || _cle.text.trim().isEmpty ? null : () => _lancer(avecCle: true), icon: const Icon(Icons.auto_awesome_rounded), label: const Text('Analyser mes films')),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => _lancer(avecCle: false),
          child: const Text('Continuer sans clé (les affiches et résumés manqueront, sauf ceux déjà à côté de tes films)'),
        ),
      ),
      const SizedBox(height: 24),
      const LogoTmdb(hauteur: 14),
      const SizedBox(height: 8),
      Text(mentionTmdb, style: TextStyle(fontSize: 12, color: t.texteSecondaire)),
    ]);
  }

  Widget _enCours() {
    final t = widget.theme;
    final p = _progres;
    final fraction = p.total > 0 ? p.fait / p.total : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Analyse en cours…', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: t.texte)),
      const SizedBox(height: 8),
      Text(p.total == 0 ? 'Lecture du dossier : $_trouves fichiers vidéo trouvés.' : 'Film ${p.fait} sur ${p.total}', style: TextStyle(color: t.texteSecondaire)),
      const SizedBox(height: 20),
      ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: fraction, minHeight: 8)),
      const SizedBox(height: 12),
      Text(p.texte, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.texteSecondaire)),
      const SizedBox(height: 24),
      Text('Ça peut durer quelques minutes la première fois. Tu peux arrêter : rien n\'est abîmé, et les réponses déjà reçues sont gardées.',
          style: TextStyle(fontSize: 13, color: t.texteSecondaire)),
      const SizedBox(height: 16),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => _annule = true, child: const Text('Arrêter'))),
    ]);
  }

  Widget _bilan() {
    final t = widget.theme;
    final r = _resultat!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Icon(Icons.check_circle_rounded, color: Colors.lightGreenAccent, size: 40),
      const SizedBox(height: 16),
      Text('Ta bibliothèque est prête', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: t.texte)),
      const SizedBox(height: 12),
      Text('${r.films} film${r.films > 1 ? 's' : ''}${r.series > 0 ? ', ${r.series} série${r.series > 1 ? 's' : ''} (${r.episodes} épisodes)' : ''}.', style: const TextStyle(fontSize: 16)),
      if (r.nonTrouves.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('${r.nonTrouves.length} non reconnu${r.nonTrouves.length > 1 ? 's' : ''} : ils s\'affichent sans affiche. La liste est dans non_trouves.txt (dossier du catalogue), '
            'et on pourra les corriger à la main.',
            style: TextStyle(color: t.texteSecondaire, height: 1.4)),
      ],
      const SizedBox(height: 24),
      Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: () => widget.onTermine(widget.config), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Ouvrir ma bibliothèque'))),
    ]);
  }

  Widget _erreur() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Icon(Icons.error_rounded, color: Colors.orangeAccent, size: 40),
        const SizedBox(height: 16),
        Text(_messageErreur ?? 'Erreur', style: const TextStyle(fontSize: 16, height: 1.4)),
        const SizedBox(height: 24),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => setState(() => _phase = _Phase.preparation), child: const Text('Retour'))),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: widget.theme.fond,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: switch (_phase) {
              _Phase.preparation => _preparation(),
              _Phase.enCours => _enCours(),
              _Phase.bilan => _bilan(),
              _Phase.erreur => _erreur(),
            },
          ),
        ),
      ),
    );
  }
}
