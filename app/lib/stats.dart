// Panneau « stats pour les curieux » du lecteur : est-ce que ça lit bien ?
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Une phrase qui résume, à partir des mesures de la dernière seconde.
String verdictLecture({required bool attente, required double reserve, required int imagesPerduesRecentes}) {
  if (attente) return 'Ça coince : le NAS ou le réseau ne suit pas';
  if (imagesPerduesRecentes > 2) return 'Ça saccade : cet appareil peine à décoder ou afficher';
  if (reserve < 3) return 'Juste : presque pas d\'avance';
  return 'Tout va bien';
}

String mbits(double bitsParSeconde) => '${(bitsParSeconde / 1e6).toStringAsFixed(1)} Mbit/s';

class PanneauStats extends StatefulWidget {
  final Player player;
  final int tailleFichier; // octets
  final bool aDistance;
  const PanneauStats({super.key, required this.player, required this.tailleFichier, required this.aDistance});

  @override
  State<PanneauStats> createState() => _EtatStats();
}

class _EtatStats extends State<PanneauStats> {
  Timer? _minuterie;
  List<(String, String)> _lignes = const [];
  String _verdict = 'Mesure en cours…';
  double _debitMax = 0;
  int? _perduesAvant; // null : première mesure, on ne juge pas le passé
  int _coupures = 0;
  bool _attenteAvant = false;

  @override
  void initState() {
    super.initState();
    _minuterie = Timer.periodic(const Duration(seconds: 1), (_) => _mesurer());
    _mesurer();
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  Future<void> _mesurer() async {
    final natif = widget.player.platform;
    if (natif is! NativePlayer) return;
    Future<String> lire(String p) async {
      try {
        return await natif.getProperty(p);
      } catch (_) {
        return '';
      }
    }

    double nombre(String s) => double.tryParse(s) ?? 0;

    final reserve = nombre(await lire('demuxer-cache-duration'));
    final debit = nombre(await lire('cache-speed')) * 8; // octets/s -> bits/s
    final attente = await lire('paused-for-cache') == 'yes';
    final perduesAffichage = nombre(await lire('frame-drop-count')).toInt();
    final perduesDecodage = nombre(await lire('decoder-frame-drop-count')).toInt();
    final codec = await lire('video-format');
    final l = await lire('video-params/w'), h = await lire('video-params/h');
    final ips = nombre(await lire('container-fps'));
    final materiel = await lire('hwdec-current');
    final audio = await lire('audio-codec-name');
    final canaux = await lire('audio-params/channel-count');
    if (!mounted) return;

    final perdues = perduesAffichage + perduesDecodage;
    final recentes = max(0, perdues - (_perduesAvant ?? perdues));
    _perduesAvant = perdues;
    if (attente && !_attenteAvant) _coupures++;
    _attenteAvant = attente;
    _debitMax = max(_debitMax, debit);

    final duree = widget.player.state.duration.inMilliseconds / 1000;
    final moyen = duree > 0 ? widget.tailleFichier * 8 / duree : 0.0;

    setState(() {
      _verdict = verdictLecture(attente: attente, reserve: reserve, imagesPerduesRecentes: recentes);
      _lignes = [
        ('Source', widget.aDistance ? 'à distance (https)' : 'dossier local'),
        ('Besoin moyen du film', moyen > 0 ? mbits(moyen) : '?'),
        ('Débit reçu', debit > 0 ? '${mbits(debit)}  (max ${mbits(_debitMax)})' : 'en pause, mémoire pleine  (max ${mbits(_debitMax)})'),
        ('Avance en mémoire', '${reserve.toStringAsFixed(0)} s'),
        ('Coupures', '$_coupures'),
        ('Vidéo', '${codec.toUpperCase()}  $l×$h  ${ips.toStringAsFixed(2)} i/s'),
        ('Décodage', materiel.isEmpty || materiel == 'no' ? 'processeur' : 'carte graphique ($materiel)'),
        ('Images perdues', '$perdues'),
        ('Son', audio.isEmpty ? 'aucun' : '${audio.toUpperCase()}  $canaux canaux'),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final bien = _verdict == 'Tout va bien';
    return Container(
      width: 340,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(8)),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 12, color: Colors.white),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_verdict, style: TextStyle(fontWeight: FontWeight.bold, color: bien ? Colors.lightGreenAccent : Colors.orangeAccent)),
          const SizedBox(height: 6),
          for (final (nom, valeur) in _lignes)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 130, child: Text(nom, style: const TextStyle(color: Colors.white60))),
              Expanded(child: Text(valeur)),
            ]),
        ]),
      ),
    );
  }
}
