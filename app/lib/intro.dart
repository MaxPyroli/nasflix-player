// L'intro de lancement : un petit film. Un trait de lumière traverse le noir, puis trace NASFLIX lettre
// par lettre comme un néon (étincelles, poussière dans le faisceau). Le mot s'allume, un éclat le balaie,
// il se reflète dans le sol ; puis la caméra plonge dans l'espace entre les lettres, qui s'écartent comme
// des portes sur l'accueil. Un clic ou une touche saute directement à cette plongée.
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show PointMode, PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show KeyDownEvent;

import 'theme_appli.dart';

class IntroNasflix extends StatefulWidget {
  final ThemeAppli theme;
  final VoidCallback onFin;
  const IntroNasflix({super.key, required this.theme, required this.onFin});

  static const duree = Duration(milliseconds: 7000);
  static const debutTraversee = 0.73; // la plongée commence ici (environ 1,9 s)

  @override
  State<IntroNasflix> createState() => _EtatIntro();
}

class _EtatIntro extends State<IntroNasflix> with SingleTickerProviderStateMixin {
  // Horloge maison : une image gelée (démarrage, compilation des effets) n'avance l'animation que de 50 ms
  // au plus, au lieu de lui faire « sauter » tout ce temps d'un coup.
  late final Ticker _ticker = createTicker(_tic);
  final _t = ValueNotifier<double>(0);
  double _ms = 0;
  Duration? _dernier;
  bool _fini = false;

  // Au tout début, l'appli lit le catalogue et prépare ses affiches : quelques images arrivent en retard.
  // On reste sur le noir (image de départ de l'intro) et on ne lance l'horloge qu'une fois le rythme
  // redevenu régulier, ou après 1,5 s au plus.
  int _regulieres = 0;
  bool _partie = false;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  void _tic(Duration ecoule) {
    final dt = _dernier == null ? 0.0 : (ecoule - _dernier!).inMicroseconds / 1000;
    _dernier = ecoule;
    if (!_partie) {
      _regulieres = dt > 0 && dt < 34 ? _regulieres + 1 : 0;
      _partie = _regulieres >= 10 || ecoule.inMilliseconds >= 1500;
      return;
    }
    _ms += dt.clamp(0.0, 50.0);
    final v = (_ms / IntroNasflix.duree.inMilliseconds).clamp(0.0, 1.0);
    _t.value = v;
    if (v >= 1 && !_fini) {
      _fini = true;
      _ticker.stop();
      widget.onFin();
    }
  }

  final _focus = FocusNode();
  _Geo? _geo;

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _sauter() {
    final d = IntroNasflix.debutTraversee - 0.02;
    if (_t.value < d) _ms = d * IntroNasflix.duree.inMilliseconds;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent) _sauter();
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _sauter,
        child: LayoutBuilder(builder: (_, c) {
          final taille = Size(c.maxWidth, c.maxHeight);
          if (_geo == null || _geo!.taille != taille) _geo = _Geo(taille, widget.theme.police);
          final g = _geo!;
          return AnimatedBuilder(
            animation: _t,
            builder: (_, __) => Opacity(
              opacity: 1 - _i(_t.value, 0.96, 1.0),
              child: RepaintBoundary(child: CustomPaint(size: taille, painter: _Peintre(_t.value, g, widget.theme.accent, widget.theme.texteSecondaire))),
            ),
          );
        }),
      ),
    );
  }
}

double _i(double t, double a, double b, [Curve c = Curves.linear]) => c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));
double _mix(double a, double b, double t) => a + (b - a) * t;

/// Une lettre : un tracé (un ou plusieurs traits) dont on peut dessiner une partie.
class _Lettre {
  final Path chemin;
  final List<PathMetric> traits;
  final double longueur;
  _Lettre(this.chemin) : traits = chemin.computeMetrics().toList(), longueur = chemin.computeMetrics().fold(0.0, (s, m) => s + m.length);

  /// La portion du tracé entre les longueurs [a] et [b].
  Path portion(double a, double b) {
    final r = Path();
    var debut = 0.0;
    for (final m in traits) {
      final s = max(a, debut), e = min(b, debut + m.length);
      if (e > s) r.addPath(m.extractPath(s - debut, e - debut), Offset.zero);
      debut += m.length;
    }
    return r;
  }

  Offset? pointA(double d) {
    var debut = 0.0;
    for (final m in traits) {
      if (d <= debut + m.length) return m.getTangentForOffset((d - debut).clamp(0.0, m.length))?.position;
      debut += m.length;
    }
    return traits.isEmpty ? null : traits.last.getTangentForOffset(traits.last.length)?.position;
  }
}

/// Tout ce qui dépend de la taille de la fenêtre : lettres, positions, poussière.
class _Geo {
  final Size taille;
  final String police;
  late final double h; // hauteur des lettres
  late final List<_Lettre> lettres;
  late final Path tous;
  late final Rect boite;
  late final Rect cadre; // le billet en néon autour du mot, comme sur l'icône
  late final _Lettre billet;
  late final List<Offset> ampoules; // dans l'ordre d'allumage
  late final Offset pivot; // l'espace entre F et L : la caméra plonge ici
  late final List<(double, double, double, double)> poussiere; // x, y, profondeur, phase
  late final List<double> angles;

  static const _largeurs = [0.78, 0.9, 0.62, 0.60, 0.60, 0.0, 0.86];
  static const _espace = 0.34;

  _Geo(this.taille, this.police) {
    final total = _largeurs.fold(0.0, (s, w) => s + w) + _espace * (_largeurs.length - 1);
    h = min(min(taille.width * 0.66 / (total + 0.3), taille.height * 0.26), 150.0);
    final largeurTotale = total * h;
    // L'espace entre le S et le F est au centre de l'écran : c'est là que la caméra plonge.
    final x0 = taille.width / 2 - (_largeurs[0] + _largeurs[1] + _largeurs[2] + 2.5 * _espace) * h;
    final haut = taille.height * 0.5 - h * 0.62;
    var x = x0;
    final liste = <_Lettre>[];
    final union = Path();
    final xs = <double>[];
    for (var i = 0; i < _largeurs.length; i++) {
      final w = _largeurs[i];
      final p = _forme('NASFLIX'[i], w).transform(Float64List.fromList([h, 0, 0, 0, 0, h, 0, 0, 0, 0, 1, 0, x, haut, 0, 1])).shift(Offset.zero);
      liste.add(_Lettre(p));
      union.addPath(p, Offset.zero);
      xs.add(x);
      x += (w + _espace) * h;
    }
    lettres = liste;
    tous = union;
    boite = Rect.fromLTWH(x0, haut, largeurTotale, h);
    cadre = Rect.fromLTRB(boite.left - 0.82 * h, boite.top - 0.52 * h, boite.right + 0.82 * h, boite.bottom + 0.52 * h);
    final encoche = 0.32 * h;
    billet = _Lettre(Path()
      ..moveTo(cadre.left, cadre.top)
      ..lineTo(cadre.right, cadre.top)
      ..arcTo(Rect.fromCircle(center: Offset(cadre.right, cadre.center.dy), radius: encoche), -pi / 2, -pi, false)
      ..lineTo(cadre.right, cadre.bottom)
      ..lineTo(cadre.left, cadre.bottom)
      ..arcTo(Rect.fromCircle(center: Offset(cadre.left, cadre.center.dy), radius: encoche), pi / 2, -pi, false)
      ..close());
    ampoules = [
      for (final dy in const [-0.48, -0.16, 0.16, 0.48])
        for (final x in [boite.left - 0.32 * h, boite.right + 0.32 * h]) Offset(x, cadre.center.dy + dy * h),
    ];
    final finS = xs[2] + _largeurs[2] * h, debutF = xs[3];
    pivot = Offset((finS + debutF) / 2, haut + h / 2);
    final r = Random(11);
    poussiere = [for (var k = 0; k < 56; k++) (r.nextDouble(), r.nextDouble(), 0.25 + r.nextDouble() * 0.75, r.nextDouble() * 6.28)];
    angles = [for (var k = 0; k < 44; k++) r.nextDouble() * 6.2832];
  }

  /// La forme d'une lettre dans une case de hauteur 1 et de largeur [w] (y vers le bas).
  static Path _forme(String l, double w) {
    final p = Path();
    switch (l) {
      case 'N':
        p
          ..moveTo(0, 1)
          ..lineTo(0, 0)
          ..lineTo(w, 1)
          ..lineTo(w, 0);
      case 'A':
        p
          ..moveTo(0, 1)
          ..lineTo(w / 2, 0)
          ..lineTo(w, 1)
          ..moveTo(w * 0.2, 0.68)
          ..lineTo(w * 0.8, 0.68);
      case 'S':
        const d = pi / 180;
        p
          ..arcTo(Rect.fromCenter(center: Offset(w / 2, 0.25), width: w, height: 0.5), -40 * d, -230 * d, true)
          ..arcTo(Rect.fromCenter(center: Offset(w / 2, 0.75), width: w, height: 0.5), -90 * d, 230 * d, false);
      case 'F':
        p
          ..moveTo(0, 1)
          ..lineTo(0, 0)
          ..lineTo(w, 0)
          ..moveTo(0, 0.5)
          ..lineTo(w * 0.8, 0.5);
      case 'L':
        p
          ..moveTo(0, 0)
          ..lineTo(0, 1)
          ..lineTo(w, 1);
      case 'I':
        p
          ..moveTo(0, 0)
          ..lineTo(0, 1);
      default: // X
        p
          ..moveTo(0, 0)
          ..lineTo(w, 1)
          ..moveTo(w, 0)
          ..lineTo(0, 1);
    }
    return p;
  }
}

/// Les teintes de l'icône : l'ivoire du tube, sa lueur chaude, l'or des ampoules.
const _ivoire = Color(0xFFFFF3E6), _lueurIvoire = Color(0xFFFF8F72), _or = Color(0xFFFFBE50);

/// Le néon qui grésille en s'allumant : deux très courtes baisses de tension.
double _gresille(double t) => (t > 0.548 && t < 0.558) ? 0.35 : (t > 0.572 && t < 0.577) ? 0.55 : 1.0;

class _Peintre extends CustomPainter {
  final double t;
  final _Geo g;
  final Color accent, texte2;
  _Peintre(this.t, this.g, this.accent, this.texte2);

  @override
  bool shouldRepaint(_Peintre o) => o.t != t || o.g != g;

  Paint _trait(double largeur, Color couleur, {double flou = 0, BlendMode mode = BlendMode.srcOver, Shader? ombre}) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = largeur
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = couleur
      ..blendMode = mode;
    if (flou > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, flou);
    if (ombre != null) p.shader = ombre;
    return p;
  }

  /// Halo SANS flou gaussien : des traits de plus en plus larges et peu opaques, additionnés, dont les largeurs suivent
  /// une courbe gaussienne. Rend la même lueur qu'un flou pour une fraction du coût de dessin (le flou était la cause
  /// des saccades de l'allumage et du plongeon). [flou] est l'écart-type du flou remplacé.
  static const _z12 = [-1.7317, -1.1503, -0.8122, -0.5485, -0.3186, -0.1046, 0.1046, 0.3186, 0.5485, 0.8122, 1.1503, 1.7317];
  static const _z6 = [-1.383, -0.6745, -0.2104, 0.2104, 0.6745, 1.383];
  void _lueur(Canvas canvas, Path chemin, double largeur, Color couleur, double flou, int couches) {
    final z = couches >= 12 ? _z12 : _z6;
    final a = couleur.a / z.length;
    for (final q in z) {
      canvas.drawPath(chemin, _trait(max(1.0, largeur + 2 * flou * q), couleur.withValues(alpha: a), mode: BlendMode.plus));
    }
  }

  /// Le billet en néon rouge : il se trace pendant que les lettres finissent.
  void _billet(Canvas canvas, double force, {double reflet = 1}) {
    final h = g.h;
    final p = _i(t, 0.28, 0.50, Curves.easeInOutCubic);
    if (p <= 0 || force <= 0) return;
    final chemin = p >= 1 ? g.billet.chemin : g.billet.portion(0, g.billet.longueur * p);
    final a = force * reflet * _gresille(t);
    _lueur(canvas, chemin, h * 0.16, accent.withValues(alpha: 0.42 * a), h * 0.11, 12);
    _lueur(canvas, chemin, h * 0.07, accent.withValues(alpha: 0.85 * a), h * 0.022, 3);
    canvas.drawPath(chemin, _trait(h * 0.042, Color.lerp(accent, Colors.white, 0.12)!.withValues(alpha: force * reflet)));
    canvas.drawPath(chemin, _trait(h * 0.015, const Color(0xFFFFE3E6).withValues(alpha: a)));
    if (p < 1) {
      final tete = g.billet.pointA(g.billet.longueur * p);
      if (tete != null) canvas.drawCircle(tete, h * 0.07, Paint()..color = Colors.white..blendMode = BlendMode.plus);
    }
  }

  /// Les ampoules de la devanture : elles s'allument une à une, puis scintillent doucement.
  void _ampoules(Canvas canvas, double force) {
    final h = g.h;
    for (var k = 0; k < g.ampoules.length; k++) {
      final debut = 0.45 + (k ~/ 2) * 0.022;
      final a = _i(t, debut, debut + 0.025, Curves.easeOut) * force;
      if (a <= 0) continue;
      final scint = 0.88 + 0.12 * sin(t * 70 + k * 2.1);
      final c = g.ampoules[k];
      final halo = Rect.fromCircle(center: c, radius: h * 0.27);
      canvas.drawCircle(c, h * 0.27, Paint()..shader = RadialGradient(colors: [_or.withValues(alpha: 0.75 * a * scint), _or.withValues(alpha: 0.18 * a), Colors.transparent], stops: const [0, 0.4, 1]).createShader(halo)..blendMode = BlendMode.plus);
      canvas.drawCircle(c, h * 0.064, Paint()..color = const Color(0xFFFFF4D6).withValues(alpha: a));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final h = g.h;
    final cx = size.width / 2;
    final yLigne = g.boite.center.dy;
    final u = _i(t, IntroNasflix.debutTraversee, 1.0); // la plongée, de 0 à 1
    final f = _i(t, 0.47, 0.57, Curves.easeOutCubic); // le néon s'allume
    final flash = sin(pi * _i(t, 0.45, 0.55));

    // ── Fond : le noir se retire pendant la plongée, découvrant l'accueil.
    final fondA = 1 - _i(t, 0.93, 0.99, Curves.easeIn);
    final noir = Paint()..color = Colors.black.withValues(alpha: fondA);
    // La porte : l'espace entre le S et le F, qui grandit avec la caméra et laisse voir l'accueil.
    final porte = h * 0.095 * exp(log(110) * pow(u, 1.8)) * 1.07 * _i(u, 0.06, 0.34, Curves.easeInOut);
    if (porte > 0.5) {
      final bord = porte * 0.55;
      final g1 = g.pivot.dx - porte - bord, d1 = g.pivot.dx + porte + bord;
      if (g1 > 0) canvas.drawRect(Rect.fromLTRB(0, 0, g1, size.height), noir);
      if (d1 < size.width) canvas.drawRect(Rect.fromLTRB(d1, 0, size.width, size.height), noir);
      final zone = Rect.fromLTRB(g1, 0, d1, size.height);
      final plein = bord / (d1 - g1);
      canvas.drawRect(
        zone,
        Paint()..shader = LinearGradient(colors: [noir.color, Colors.black.withValues(alpha: 0), Colors.black.withValues(alpha: 0), noir.color], stops: [0, plein * 2, 1 - plein * 2, 1]).createShader(zone),
      );
    } else {
      canvas.drawRect(Offset.zero & size, noir);
    }

    // Lueur de fond, qui respire.
    final lueur = (_i(t, 0.05, 0.4) * (0.8 + 0.2 * sin(t * 30)) + flash * 0.4) * (1 - _i(t, 0.74, 0.86));
    if (lueur > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..shader = RadialGradient(colors: [accent.withValues(alpha: 0.30 * lueur), accent.withValues(alpha: 0.06 * lueur), Colors.transparent], stops: const [0, 0.5, 1]).createShader(Rect.fromCenter(center: Offset(cx, yLigne), width: size.width * 1.1, height: size.height * 1.3)),
      );
    }

    // ── Poussière dans l'air : de la profondeur, avant tout le reste.
    final presence = _i(t, 0.02, 0.2) * (1 - _i(t, 0.78, 0.9));
    if (presence > 0) {
      for (final (px, py, d, ph) in g.poussiere) {
        final derive = t * 0.12 * d;
        final x = ((px + sin(t * 3 + ph) * 0.01 * d) % 1.0) * size.width;
        final y = (((py - derive) % 1.0 + 1.0) % 1.0) * size.height;
        final scint = 0.5 + 0.5 * sin(t * 18 * d + ph);
        final a = (0.10 + 0.34 * scint) * d * presence;
        final c = Color.lerp(Colors.white, accent, 0.4 + 0.4 * (1 - d))!;
        final r = (1.0 + 3.2 * d) * (g.h / 110).clamp(0.5, 1.4);
        // Un halo doux (cercle large très transparent) et un cœur net : pas de flou, bien moins cher.
        canvas.drawCircle(Offset(x, y), r * 2.2, Paint()..color = c.withValues(alpha: (a * 0.28).clamp(0.0, 1.0)));
        canvas.drawCircle(Offset(x, y), r, Paint()..color = c.withValues(alpha: a.clamp(0.0, 1.0)));
      }
    }

    // ── Le trait de lumière (flare anamorphique) : il traverse l'écran puis veille comme un horizon.
    final traverse = _i(t, 0.0, 0.11, Curves.easeOutCubic);
    final veille = 1 - 0.7 * _i(t, 0.11, 0.2);
    final pic = 1 + 1.6 * flash + 2.0 * sin(pi * _i(t, IntroNasflix.debutTraversee, 0.9));
    if (traverse > 0) {
      final demi = size.width * 0.5 * traverse * 1.05;
      final rect = Rect.fromLTRB(cx - demi, yLigne - 1.5, cx + demi, yLigne + 1.5);
      final degrade = LinearGradient(colors: [Colors.transparent, accent, Colors.white, accent, Colors.transparent], stops: const [0, 0.22, 0.5, 0.78, 1]);
      final a = (veille * min(1.0, pic)).clamp(0.0, 1.0);
      // (Pas pendant la plongée : ce halo flou y dessinait un rectangle net au centre.)
      if (u <= 0) canvas.drawRect(rect.inflate(h * 0.10), Paint()..shader = degrade.createShader(rect)..color = Colors.white.withValues(alpha: 0.35 * a)..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.07));
      canvas.drawRect(rect, Paint()..shader = degrade.createShader(rect)..color = Colors.white.withValues(alpha: a));
      // Un éclat plus vif au centre au moment de l'allumage du trait.
      final spot = sin(pi * _i(t, 0.0, 0.14));
      if (spot > 0) canvas.drawOval(Rect.fromCenter(center: Offset(cx, yLigne), width: size.width * 0.5 * spot, height: h * 0.10), Paint()..color = Colors.white.withValues(alpha: 0.7 * spot)..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.05));
    }

    // ── Le logo, avec la caméra : légère avancée continue, puis plongée dans l'espace entre F et L.
    final dolly = 1 + 0.07 * _i(t, 0.0, IntroNasflix.debutTraversee, Curves.easeOut);
    final zoom = exp(log(110) * pow(u, 1.8));
    final pivot = g.pivot;
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.scale(dolly * zoom);
    canvas.translate(-pivot.dx, -pivot.dy);

    final plongee = u > 0.001;
    final epaisseur = h * _mix(0.034, 0.15, f);
    final blanc = Color.lerp(Colors.white, _ivoire, f)!;
    final haut = g.boite.top, bas = g.boite.bottom;

    // Avancement de chaque lettre : elles se tracent l'une après l'autre, en se chevauchant.
    double prog(int i) => _i(t, 0.07 + i * 0.047, 0.07 + i * 0.047 + 0.15, Curves.easeInOutCubic);

    // Rayons derrière le mot, pendant l'attente.
    final rayons = _i(t, 0.52, 0.7) * (1 - _i(t, 0.69, 0.74));
    if (rayons > 0 && !plongee) {
      final c = Offset(cx, yLigne);
      final rp = Paint()..shader = RadialGradient(colors: [accent.withValues(alpha: 0.20 * rayons), Colors.transparent]).createShader(Rect.fromCircle(center: c, radius: size.longestSide * 0.6))..blendMode = BlendMode.plus;
      for (var k = 0; k < 10; k++) {
        final a0 = k * (pi / 5) + t * 0.5, la = 0.045 + 0.02 * sin(k * 1.7);
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy)
            ..lineTo(c.dx + cos(a0 - la) * size.longestSide, c.dy + sin(a0 - la) * size.longestSide)
            ..lineTo(c.dx + cos(a0 + la) * size.longestSide, c.dy + sin(a0 + la) * size.longestSide)
            ..close(),
          rp,
        );
      }
    }

    if (!plongee) {
      // Reflet dans le sol : le mot allumé, renversé, qui s'estompe.
      if (f > 0) {
        final sol = g.cadre.bottom + h * 0.08;
        final zone = Rect.fromLTRB(0, sol, size.width, sol + h * 0.9);
        canvas.saveLayer(zone, Paint());
        canvas.clipRect(zone);
        canvas.save();
        canvas.translate(0, 2 * sol);
        canvas.scale(1, -1);
        canvas.drawPath(g.billet.chemin, _trait(h * 0.05, accent.withValues(alpha: _gresille(t))));
        canvas.drawPath(g.tous, _trait(epaisseur, _ivoire.withValues(alpha: 0.75)));
        canvas.restore();
        canvas.drawRect(
          zone,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: 0.34 * f), Colors.transparent]).createShader(zone),
        );
        canvas.restore();
      }

      final haut2 = Color.lerp(blanc, const Color(0xFFFFFBF6), f)!, bas2 = Color.lerp(blanc, const Color(0xFFFFD2B4), f)!;
      final degrade = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(haut2, Colors.white, flash * 0.85)!, Color.lerp(bas2, Colors.white, flash * 0.7)!]).createShader(Rect.fromLTRB(g.boite.left, haut, g.boite.right, bas));

      /// Halos + corps du tube pour un tracé donné (une lettre en cours de tracé, ou tout le mot).
      void tube(Path path) {
        final lueurTube = Color.lerp(accent, _lueurIvoire, f)!, n = _gresille(t);
        _lueur(canvas, path, h * _mix(0.16, 0.27, f), lueurTube.withValues(alpha: _mix(0.50, 0.34, f) * n), h * _mix(0.09, 0.14, f), 12);
        _lueur(canvas, path, h * _mix(0.07, 0.15, f), lueurTube.withValues(alpha: 0.72 * n), h * 0.026, 3);
        canvas.drawPath(path, _trait(epaisseur, Colors.white, ombre: degrade));
        if (f > 0.25) {
          canvas.save();
          canvas.translate(-h * 0.022, -h * 0.026);
          canvas.drawPath(path, _trait(h * 0.034, Colors.white.withValues(alpha: 0.40 * f)));
          canvas.restore();
        }
      }

      _billet(canvas, 1);
      _ampoules(canvas, 1);

      final toutTrace = prog(g.lettres.length - 1) >= 1;
      if (toutTrace) {
        tube(g.tous); // le mot est complet : un seul passage, pas sept
      } else {
        for (var i = 0; i < g.lettres.length; i++) {
          final l = g.lettres[i];
          final p = prog(i);
          if (p <= 0) continue;
          tube(p >= 1 ? l.chemin : l.portion(0, l.longueur * p));
          // La pointe encore chaude : du blanc sur les derniers pourcents du trait.
          if (p < 1) {
            final fin = l.longueur * p;
            canvas.drawPath(l.portion(max(0, fin - min(l.longueur * 0.16, h * 0.22)), fin), _trait(epaisseur * 1.4, Colors.white));
            final tete = l.pointA(fin);
            if (tete != null) {
              canvas.drawCircle(tete, h * 0.2, Paint()..shader = RadialGradient(colors: [Colors.white.withValues(alpha: 0.95), accent.withValues(alpha: 0.5), Colors.transparent], stops: const [0, 0.3, 1]).createShader(Rect.fromCircle(center: tete, radius: h * 0.2))..blendMode = BlendMode.plus);
            }
          }
        }
      }
      // Étincelles semées derrière la pointe de chaque lettre.
      for (var i = 0; i < g.lettres.length; i++) {
        final l = g.lettres[i];
        final p = prog(i);
        if (p <= 0) continue;
        final debut = 0.07 + i * 0.047;
        for (var k = 0; k < 12; k++) {
          final tk = debut + 0.15 * (k / 12.0) * 0.9 + 0.008;
          final age = (t - tk) / 0.07;
          if (age <= 0 || age >= 1) continue;
          final base = l.pointA(l.longueur * (k / 12.0) * min(1.0, p + 0.001));
          if (base == null) continue;
          final a = g.angles[(i * 12 + k) % g.angles.length];
          final v = h * (0.25 + 0.35 * ((k * 37) % 10) / 10.0);
          final pos = base + Offset(cos(a) * v * age, sin(a) * v * age + h * 0.35 * age * age);
          canvas.drawCircle(pos, h * 0.018 * (1 - age) + 0.8, Paint()..color = Color.lerp(Colors.white, accent, age)!.withValues(alpha: (1 - age).clamp(0.0, 1.0))..blendMode = BlendMode.plus);
        }
      }

      // Éclat qui balaie le mot allumé.
      final bal = _i(t, 0.58, 0.74, Curves.easeInOutCubic);
      if (bal > 0 && bal < 1) {
        final band = h * 1.6;
        final bx = g.boite.left - band + (g.boite.width + band * 2) * bal;
        final rect = Rect.fromLTWH(bx - band / 2, haut, band, h);
        canvas.drawPath(
          g.tous,
          _trait(epaisseur, Colors.white, mode: BlendMode.plus, ombre: LinearGradient(colors: [Colors.transparent, Colors.white.withValues(alpha: 0.55), Colors.transparent]).createShader(rect)),
        );
      }

      // Slogan.
      final ta = _i(t, 0.62, 0.72, Curves.easeOut) * (1 - _i(t, 0.69, 0.73));
      if (ta > 0) {
        final tp = TextPainter(
          text: TextSpan(text: 'TON CINÉMA, CHEZ TOI', style: TextStyle(fontFamily: g.police, color: texte2.withValues(alpha: ta), fontSize: max(11.0, h * 0.115), fontWeight: FontWeight.w500, letterSpacing: _mix(h * 0.22, h * 0.14, Curves.easeOutCubic.transform(ta)))),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2 + h * 0.07, g.cadre.bottom + h * 1.12 + 6 * (1 - ta)));
      }
    } else {
      // ── Plongée : le mot, blanc incandescent, se sépare en trois couleurs et s'écarte.
      // Le halo du néon s'éteint doucement au début, pour que le passage ne soit pas brutal.
      final devant = 1 - _i(u, 0.3, 0.62);
      if (devant > 0) {
        // Le cadre et les ampoules sont « plus près » que les lettres : ils nous dépassent avant elles.
        final avance = pow(zoom, 0.45).toDouble();
        canvas.save();
        canvas.translate(pivot.dx, pivot.dy);
        canvas.scale(avance);
        canvas.translate(-pivot.dx, -pivot.dy);
        _billet(canvas, devant);
        _ampoules(canvas, devant);
        canvas.restore();
      }
      final halo = 1 - _i(u, 0.0, 0.3);
      if (halo > 0) {
        _lueur(canvas, g.tous, h * 0.27, _lueurIvoire.withValues(alpha: 0.34 * halo), h * 0.14, 12);
        _lueur(canvas, g.tous, h * 0.15, _lueurIvoire.withValues(alpha: 0.72 * halo), h * 0.026, 3);
      }
      // Décalage des couleurs : quelques pixels à l'écran, quelle que soit l'échelle.
      final d = h * 0.05 * sin(pi * min(1.0, u * 1.6)) / (dolly * zoom);
      final chaud = Color.lerp(_ivoire, Colors.white, min(1.0, u * 4))!;
      void passe(Color canal, double dx) {
        canvas.save();
        canvas.translate(dx, 0);
        canvas.drawPath(g.tous, _trait(h * 0.15, canal, mode: BlendMode.plus));
        canvas.restore();
      }

      // Les lettres s'effacent en fin de plongée : on traverse, il ne doit rester que la lumière.
      final visibilite = 1 - _i(u, 0.7, 0.96);
      if (u > 0.62) {
        // Plus de décalage de couleurs : un seul passage, bien moins lourd quand les traits sont énormes.
        if (visibilite > 0.01) canvas.drawPath(g.tous, _trait(h * 0.15, chaud.withValues(alpha: visibilite)));
      } else if (visibilite > 0.01) {
        canvas.saveLayer(null, Paint()..color = Colors.white.withValues(alpha: visibilite));
        passe(Color.fromARGB(255, (chaud.r * 255).round(), 0, 0), -d);
        passe(Color.fromARGB(255, 0, (chaud.g * 255).round(), 0), 0);
        passe(Color.fromARGB(255, 0, 0, (chaud.b * 255).round()), d);
        canvas.restore();
      }
    }
    canvas.restore();

    // ── Plongée : la lumière qui sort de l'espace entre les lettres, et les traits de vitesse.
    if (plongee) {
      final c = Offset(pivot.dx, pivot.dy);
      final fort = sin(pi * min(1.0, u * 1.12));
      final eblouit = 1 - _i(u, 0.12, 0.5);
      final largeur = h * (0.03 + 0.9 * u * u);
      final faisceau = Rect.fromLTRB(c.dx - largeur, 0, c.dx + largeur, size.height);
      canvas.drawRect(faisceau, Paint()..shader = LinearGradient(colors: [Colors.transparent, Colors.white.withValues(alpha: 0.75 * fort * eblouit), Colors.transparent], stops: const [0, 0.5, 1]).createShader(faisceau)..blendMode = BlendMode.plus);
      canvas.drawCircle(c, h * (0.6 + 6 * u), Paint()..shader = RadialGradient(colors: [Colors.white.withValues(alpha: 0.55 * fort * eblouit), accent.withValues(alpha: 0.25 * fort * eblouit), Colors.transparent], stops: const [0, 0.4, 1]).createShader(Rect.fromCircle(center: c, radius: h * (0.6 + 6 * u)))..blendMode = BlendMode.plus);
      final lp = Paint()..strokeCap = StrokeCap.round..strokeWidth = 1.6..blendMode = BlendMode.plus;
      for (var k = 0; k < g.angles.length; k++) {
        final a = g.angles[k];
        final r0 = h * (0.5 + 9 * pow(u, 1.5) * (0.5 + (k % 5) / 5.0));
        final r1 = r0 + h * (0.5 + 7 * u);
        lp.color = Colors.white.withValues(alpha: 0.5 * fort);
        canvas.drawLine(c + Offset(cos(a), sin(a)) * r0, c + Offset(cos(a), sin(a)) * r1, lp);
      }
    }

    // ── Vignette et grain de pellicule, par-dessus tout.
    final vig = 1 - 0.85 * _i(t, 0.8, 0.97);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = RadialGradient(colors: [Colors.transparent, Colors.black.withValues(alpha: 0.55 * vig)], stops: const [0.55, 1.0], radius: 0.95).createShader(Offset.zero & size),
    );
    final r = Random((t * 48).floor());
    final pts = Float32List(2 * 380);
    for (var k = 0; k < pts.length; k++) {
      pts[k] = r.nextDouble() * (k.isEven ? size.width : size.height);
    }
    canvas.drawRawPoints(PointMode.points, pts, Paint()..color = Colors.white.withValues(alpha: 0.075 * (1 - _i(t, 0.85, 0.97)))..strokeWidth = 1.4);
  }
}
