import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Mesure de fluidité : images par seconde, durée des images, écarts entre deux images.
/// - Ctrl+Maj+P affiche/cache le compteur.
/// - Si la variable d'environnement NASFLIX_PERF contient un chemin de fichier, un bilan par seconde y est écrit.
class Perf {
  static final instance = Perf._();
  Perf._();

  /// Dernier bilan, en une ligne lisible (pour l'incrustation).
  final resume = ValueNotifier<String>('');
  final _images = <ui.FrameTiming>[];
  IOSink? _fichier;
  final _depart = DateTime.now();
  bool _demarre = false;
  int? _derniereVsync;

  void demarrer() {
    if (_demarre) return;
    _demarre = true;
    SchedulerBinding.instance.addTimingsCallback(_images.addAll);
    final chemin = Platform.environment['NASFLIX_PERF'];
    if (chemin != null && chemin.isNotEmpty) {
      _fichier = File(chemin).openWrite();
      _fichier!.writeln('# t(s) | images/s | durée image (ms) médiane / p95 / max | build max | raster max | plus grand écart entre 2 images (ms) | images lentes | rafraîchissement (Hz)');
    }
    Timer.periodic(const Duration(seconds: 1), (_) => _bilan());
  }

  double _hz() {
    final vues = ui.PlatformDispatcher.instance.views;
    final hz = vues.isEmpty ? 60.0 : vues.first.display.refreshRate;
    return hz > 1 ? hz : 60.0;
  }

  void _bilan() {
    final lot = List<ui.FrameTiming>.of(_images);
    _images.clear();
    final t = DateTime.now().difference(_depart).inMilliseconds / 1000;
    final hz = _hz();
    final budget = 1000 / hz;
    if (lot.isEmpty) {
      resume.value = 'aucune image (rien ne bouge)';
      _fichier?.writeln('${t.toStringAsFixed(1)} | 0 | - | - | - | - | 0 | ${hz.toStringAsFixed(0)}');
      return;
    }
    double ms(Duration d) => d.inMicroseconds / 1000;
    final totaux = lot.map((f) => ms(f.totalSpan)).toList()..sort();
    final builds = lot.map((f) => ms(f.buildDuration)).toList()..sort();
    final rasters = lot.map((f) => ms(f.rasterDuration)).toList()..sort();
    // Écart entre deux images successives (début de vsync) : c'est ce qu'on voit comme une saccade.
    double ecartMax = 0;
    for (final f in lot) {
      final v = f.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      final avant = _derniereVsync;
      if (avant != null && v > avant) ecartMax = ecartMax < (v - avant) / 1000 ? (v - avant) / 1000 : ecartMax;
      _derniereVsync = v;
    }
    final lentes = totaux.where((x) => x > budget).length;
    String f1(double x) => x.toStringAsFixed(1);
    final p95 = totaux[(totaux.length * 0.95).floor().clamp(0, totaux.length - 1)];
    resume.value = '${lot.length} i/s · image ${f1(totaux[totaux.length ~/ 2])}/${f1(p95)}/${f1(totaux.last)} ms · écart max ${f1(ecartMax)} ms · lentes $lentes · ${hz.toStringAsFixed(0)} Hz';
    _fichier?.writeln('${f1(t)} | ${lot.length} | ${f1(totaux[totaux.length ~/ 2])} / ${f1(p95)} / ${f1(totaux.last)} | ${f1(builds.last)} | ${f1(rasters.last)} | ${f1(ecartMax)} | $lentes | ${hz.toStringAsFixed(0)}');
  }
}

/// Petite incrustation en haut à droite.
class IncrustationPerf extends StatelessWidget {
  const IncrustationPerf({super.key});

  @override
  Widget build(BuildContext context) => Positioned(
        top: 8,
        right: 8,
        child: IgnorePointer(
          child: ValueListenableBuilder<String>(
            valueListenable: Perf.instance.resume,
            builder: (_, texte, __) => DecoratedBox(
              decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(8)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Text(texte, style: const TextStyle(color: Color(0xFF7CFFB2), fontSize: 12, fontFeatures: [FontFeature.tabularFigures()], decoration: TextDecoration.none)),
              ),
            ),
          ),
        ),
      );
}

/// Vrai quand l'événement est Ctrl+Maj+P (appui).
bool estRaccourciPerf(KeyEvent e) =>
    e is KeyDownEvent &&
    e.logicalKey == LogicalKeyboardKey.keyP &&
    HardwareKeyboard.instance.isControlPressed &&
    HardwareKeyboard.instance.isShiftPressed;
