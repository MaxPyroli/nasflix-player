import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import 'certificats.dart';
import 'connexion.dart';
import 'donnees.dart';
import 'mouvement.dart';
import 'stats.dart';
import 'theme_appli.dart';

class EcranLecteur extends StatefulWidget {
  final Film film;
  final Config config;
  final ThemeAppli theme;
  final Reprise reprise;
  final Duration? positionDepart;
  const EcranLecteur({super.key, required this.film, required this.config, required this.theme, required this.reprise, this.positionDepart});

  @override
  State<EcranLecteur> createState() => _EtatLecteur();
}

class _EtatLecteur extends State<EcranLecteur> {
  // Mémoire tampon plus grande : moins de coupures quand le NAS est à distance (VPN).
  late final Player _player = Player(configuration: const PlayerConfiguration(bufferSize: 128 * 1024 * 1024));
  late final VideoController _video = VideoController(_player);
  final _focus = FocusNode();
  bool _controles = true;
  bool _pleinEcran = false; // par défaut : grand dans la fenêtre
  Timer? _cache;
  Timer? _sauvegarde;
  double _vitesse = 1.0;
  bool _stats = false;
  int _impulsion = 0; // compte les pressions lecture/pause : relance l'animation centrale
  bool _enLecture = true; // ce que la dernière pression a déclenché
  bool _aDistance = false;
  late Film _film = widget.film; // change quand on passe à l'épisode suivant
  Timer? _compteur;
  int? _compte; // secondes avant le lancement de l'épisode suivant (null = pas de compte à rebours)
  static const _delaiSuivant = 10;
  double _volumeAvant = 100; // pour revenir après « muet »
  // Faux pendant qu'un fichier s'ouvre : la position affichée par le lecteur n'est pas encore la sienne.
  bool _pret = false;

  @override
  void initState() {
    super.initState();
    _ouvrir(widget.positionDepart);
    _player.stream.completed.listen((fini) {
      if (fini && mounted) _finEpisode();
    });
    _player.stream.error.listen((_) => SurveillanceNas.verifier());
    _sauvegarde = Timer.periodic(const Duration(seconds: 5), (_) => _enregistrer());
    _montrer();
  }

  Future<void> _ouvrir(Duration? depart) async {
    _pret = false;
    // mpv ne vérifie pas les certificats par défaut : on l'exige (le mot de passe voyage en https).
    final natif = _player.platform;
    if (natif is NativePlayer) {
      final autorites = await fichierAutorites();
      if (autorites != null) await natif.setProperty('tls-ca-file', autorites);
      await natif.setProperty('tls-verify', 'yes');
    }
    if (accesActuel.value == null) await SurveillanceNas.verifier();
    final media = SurveillanceNas.media(widget.config, _film);
    _aDistance = media.uri.startsWith('https://');
    await _player.open(media, play: false);
    final p = depart;
    if (p != null) {
      // On attend que la durée soit connue avant de se placer.
      await _player.stream.duration.firstWhere((d) => d > Duration.zero, orElse: () => Duration.zero);
      if (!mounted) return;
      await _player.seek(p);
    }
    if (!mounted) return;
    _pret = true;
    await _player.play();
  }

  /// Lecture/pause avec un retour visuel au centre de l'écran.
  void _basculerLecture() {
    final va = !_player.state.playing;
    _player.playOrPause();
    setState(() {
      _impulsion++;
      _enLecture = va;
    });
  }

  void _enregistrer() {
    // Sinon, quitter pendant le chargement effaçait la reprise, ou marquait l'épisode suivant comme vu.
    if (!_pret) return;
    final s = _player.state;
    if (s.duration > Duration.zero) widget.reprise.enregistrer(_film, s.position, s.duration);
  }

  void _montrer() {
    setState(() => _controles = true);
    _cache?.cancel();
    _cache = Timer(const Duration(seconds: 3), () {
      if (mounted && _player.state.playing) setState(() => _controles = false);
    });
  }

  Future<void> _basculerPleinEcran() async {
    final plein = !_pleinEcran;
    setState(() => _pleinEcran = plein);
    await windowManager.setFullScreen(plein);
    _montrer();
  }

  /// L'épisode est fini : on le compte comme vu, et s'il y en a un après, un compte à rebours démarre.
  void _finEpisode() {
    final d = _player.state.duration;
    if (d > Duration.zero) widget.reprise.enregistrer(_film, d, d);
    if (_film.suivant == null || _compte != null) return;
    setState(() {
      _compte = _delaiSuivant;
      _controles = true;
    });
    _compteur?.cancel();
    _compteur = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final reste = (_compte ?? 0) - 1;
      if (reste <= 0) {
        _lireSuivant();
      } else {
        setState(() => _compte = reste);
      }
    });
  }

  void _annulerSuivant() {
    _compteur?.cancel();
    if (_compte != null) setState(() => _compte = null);
  }

  /// Passe à l'épisode suivant dans le même lecteur : pas de retour à l'écran d'avant, pas de coupure d'image noire.
  Future<void> _lireSuivant() async {
    final suivant = _film.suivant;
    if (suivant == null) return;
    _compteur?.cancel();
    _enregistrer();
    setState(() {
      _film = suivant;
      _compte = null;
    });
    _montrer();
    await _ouvrir(widget.reprise.position(suivant));
  }

  Future<void> _quitter() async {
    _enregistrer();
    if (_pleinEcran) await windowManager.setFullScreen(false);
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _cache?.cancel();
    _compteur?.cancel();
    _sauvegarde?.cancel();
    _enregistrer();
    _player.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _muet() {
    final v = _player.state.volume;
    if (v > 0) _volumeAvant = v;
    _player.setVolume(v > 0 ? 0 : _volumeAvant);
  }

  KeyEventResult _touche(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.mediaPlayPause) {
      _basculerLecture();
    } else if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.keyN) && _film.suivant != null && (_compte != null || k == LogicalKeyboardKey.keyN)) {
      _lireSuivant();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _player.seek(_player.state.position + const Duration(seconds: 10));
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _player.seek(_player.state.position - const Duration(seconds: 10));
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _player.setVolume((_player.state.volume + 10).clamp(0.0, 100.0));
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _player.setVolume((_player.state.volume - 10).clamp(0.0, 100.0));
    } else if (k == LogicalKeyboardKey.keyM) {
      _muet();
    } else if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11) {
      _basculerPleinEcran();
    } else if (k == LogicalKeyboardKey.keyI) {
      setState(() => _stats = !_stats);
    } else if (k == LogicalKeyboardKey.escape && _pleinEcran) {
      _basculerPleinEcran();
    } else if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
      _quitter();
    } else {
      return KeyEventResult.ignored;
    }
    _montrer();
    return KeyEventResult.handled;
  }

  String _nomPiste(String? titre, String? langue, String id) {
    final t = [if (langue != null && langue.isNotEmpty) langue, if (titre != null && titre.isNotEmpty) titre].join(' – ');
    return t.isEmpty ? 'Piste $id' : t;
  }

  Future<void> _menuAudio() async {
    final pistes = _player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final choix = await _choisir<AudioTrack>('Piste audio', [
      for (final t in pistes) (t, _nomPiste(t.title, t.language, t.id)),
    ], _player.state.track.audio);
    if (choix != null) await _player.setAudioTrack(choix);
  }

  Future<void> _menuSousTitres() async {
    final pistes = _player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final choix = await _choisir<SubtitleTrack>('Sous-titres', [
      (SubtitleTrack.no(), 'Aucun'),
      for (final t in pistes) (t, _nomPiste(t.title, t.language, t.id)),
    ], _player.state.track.subtitle);
    if (choix != null) await _player.setSubtitleTrack(choix);
  }

  Future<void> _menuVitesse() async {
    final v = await _choisir<double>('Vitesse', [for (final x in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) (x, '×$x')], _vitesse);
    if (v != null) {
      await _player.setRate(v);
      setState(() => _vitesse = v);
    }
  }

  Future<T?> _choisir<T>(String titre, List<(T, String)> options, T? actuel) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(titre),
        children: [
          if (options.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Aucune piste')),
          for (final (valeur, nom) in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, valeur),
              child: Row(children: [
                Icon(valeur == actuel ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: widget.theme.accent),
                const SizedBox(width: 12),
                Text(nom),
              ]),
            ),
        ],
      ),
    );
  }

  String _fmt(Duration d) {
    String d2(int n) => n.toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:${d2(d.inMinutes % 60)}:${d2(d.inSeconds % 60)}' : '${d2(d.inMinutes)}:${d2(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _touche,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _montrer(),
          cursor: _controles ? MouseCursor.defer : SystemMouseCursors.none,
          child: GestureDetector(
            onTap: () {
              _basculerLecture();
              _montrer();
            },
            child: Stack(
              children: [
                Positioned.fill(child: Video(controller: _video, controls: NoVideoControls)),
                // Message si le NAS disparaît pendant la lecture.
                const Positioned(left: 0, right: 0, bottom: 120, child: BandeauConnexion()),
                // Grand symbole qui grossit et s'efface à chaque lecture/pause.
                if (_impulsion > 0)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(_impulsion),
                          tween: Tween(begin: 0, end: 1),
                          duration: Mouvement.duree(context, const Duration(milliseconds: 550)),
                          curve: Mouvement.sortie,
                          builder: (_, v, __) => Opacity(
                            opacity: (1 - v).clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 0.8 + 0.5 * v,
                              child: Container(
                                width: 84,
                                height: 84,
                                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                                child: Icon(_enLecture ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 52, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // Roue pendant l'ouverture ou quand on attend le NAS.
                StreamBuilder<bool>(
                  stream: _player.stream.buffering,
                  builder: (_, snap) => (snap.data ?? true)
                      ? Center(child: CircularProgressIndicator(color: widget.theme.accent))
                      : const SizedBox(),
                ),
                AnimatedOpacity(
                  opacity: _controles ? 1 : 0,
                  duration: Mouvement.duree(context, Mouvement.normal),
                  curve: Mouvement.sortie,
                  child: IgnorePointer(ignoring: !_controles, child: _barre()),
                ),
                if (_compte != null && _film.suivant != null)
                  Positioned(
                    right: 20,
                    bottom: 130,
                    child: CarteSuivant(theme: widget.theme, suivant: _film.suivant!, secondes: _compte!, total: _delaiSuivant, onLire: _lireSuivant, onAnnuler: _annulerSuivant),
                  ),
                // Reste affiché même quand les commandes se cachent.
                if (_stats)
                  Positioned(
                    top: 64,
                    left: 12,
                    child: IgnorePointer(child: PanneauStats(player: _player, tailleFichier: _film.taille, aDistance: _aDistance)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _barre() {
    // À l'ouverture du lecteur, le titre descend du haut et les commandes montent du bas, en dernier.
    final a = ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final arrivee = CurvedAnimation(parent: a, curve: const Interval(0.7, 1, curve: Curves.easeOutCubic), reverseCurve: const Interval(0, 0.3));
    Widget glisse(Offset debut, Widget enfant) => SlideTransition(position: Tween(begin: debut, end: Offset.zero).animate(arrivee), child: FadeTransition(opacity: arrivee, child: enfant));
    return Column(
      children: [
        glisse(const Offset(0, -0.6), Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent])),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Retour',
              style: IconButton.styleFrom(backgroundColor: widget.theme.surface.withValues(alpha: 0.7)),
              onPressed: _quitter,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(_film.libelle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18))),
          ]),
        )),
        const Spacer(),
        glisse(const Offset(0, 0.6), Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          decoration: BoxDecoration(color: widget.theme.fond.withValues(alpha: 0.82), borderRadius: BorderRadius.circular(28)),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Column(children: [
            StreamBuilder(
              stream: _player.stream.position,
              builder: (_, __) {
                final s = _player.state;
                final total = s.duration.inMilliseconds.toDouble();
                return Row(children: [
                  Text(_fmt(s.position)),
                  Expanded(
                    child: Slider(
                      activeColor: widget.theme.accent,
                      value: total <= 0 ? 0 : s.position.inMilliseconds.clamp(0, s.duration.inMilliseconds).toDouble(),
                      max: total <= 0 ? 1 : total,
                      onChanged: (v) => _player.seek(Duration(milliseconds: v.round())),
                    ),
                  ),
                  Text(_fmt(s.duration)),
                ]);
              },
            ),
            Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
              IconButton(icon: const Icon(Icons.replay_10_rounded), onPressed: () => _player.seek(_player.state.position - const Duration(seconds: 10))),
              StreamBuilder(
                stream: _player.stream.playing,
                builder: (_, snap) => IconButton(
                  iconSize: 40,
                  // L'icône se retourne en fondu quand on passe de lecture à pause.
                  icon: AnimatedSwitcher(
                    duration: Mouvement.duree(context, Mouvement.rapide),
                    transitionBuilder: (enfant, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: enfant)),
                    child: Icon(_player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(_player.state.playing)),
                  ),
                  onPressed: _basculerLecture,
                ),
              ),
              IconButton(icon: const Icon(Icons.forward_10_rounded), onPressed: () => _player.seek(_player.state.position + const Duration(seconds: 10))),
              if (_film.suivant != null) IconButton(icon: const Icon(Icons.skip_next_rounded), tooltip: 'Épisode suivant (N)', onPressed: _lireSuivant),
              const SizedBox(width: 16),
              StreamBuilder<double>(
                stream: _player.stream.volume,
                builder: (_, __) {
                  final v = _player.state.volume.round();
                  return TextButton.icon(
                    onPressed: _muet,
                    icon: Icon(v == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                    label: Text('$v %'),
                  );
                },
              ),
              TextButton.icon(onPressed: _menuAudio, icon: const Icon(Icons.graphic_eq_rounded), label: const Text('Audio')),
              TextButton.icon(onPressed: _menuSousTitres, icon: const Icon(Icons.closed_caption_rounded), label: const Text('Sous-titres')),
              TextButton.icon(onPressed: _menuVitesse, icon: const Icon(Icons.speed_rounded), label: Text('×$_vitesse')),
              IconButton(
                icon: const Icon(Icons.insights_rounded),
                tooltip: 'Stats de lecture (I)',
                onPressed: () => setState(() => _stats = !_stats),
              ),
              IconButton(
                icon: Icon(_pleinEcran ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
                tooltip: _pleinEcran ? 'Quitter le plein écran (F ou Échap)' : 'Plein écran (F)',
                onPressed: _basculerPleinEcran,
              ),
            ]),
          ]),
        )),
      ],
    );
  }
}

/// « Épisode suivant dans 10 s » : arrive par la droite, avec une barre qui se vide.
class CarteSuivant extends StatelessWidget {
  final ThemeAppli theme;
  final Film suivant;
  final int secondes, total;
  final VoidCallback onLire, onAnnuler;
  const CarteSuivant({super.key, required this.theme, required this.suivant, required this.secondes, required this.total, required this.onLire, required this.onAnnuler});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Mouvement.duree(context, Mouvement.normal),
      curve: Mouvement.sortie,
      builder: (_, v, enfant) => Opacity(opacity: v, child: Transform.translate(offset: Offset(40 * (1 - v), 0), child: enfant)),
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: theme.surface.withValues(alpha: 0.96), borderRadius: BorderRadius.circular(22), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Épisode suivant dans $secondes s', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.accent)),
          const SizedBox(height: 4),
          Text('S${(suivant.saison ?? 0).toString().padLeft(2, '0')}E${(suivant.episode ?? 0).toString().padLeft(2, '0')} · ${suivant.titre}',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: TweenAnimationBuilder<double>(
              key: ValueKey(suivant.chemin),
              tween: Tween(begin: 1, end: 0),
              duration: Duration(seconds: total),
              builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 3, backgroundColor: Colors.white12, color: theme.accent),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton.icon(onPressed: onLire, icon: const Icon(Icons.skip_next_rounded), label: const Text('Lire maintenant'))),
            const SizedBox(width: 8),
            TextButton(onPressed: onAnnuler, child: const Text('Annuler')),
          ]),
        ]),
      ),
    );
  }
}
