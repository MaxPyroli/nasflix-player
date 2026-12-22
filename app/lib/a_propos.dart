import 'dart:ffi' show Abi;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'theme_appli.dart';

const versionAppli = '1.0.0';

/// Pour quel processeur cette copie de Nasflix a été compilée.
String get processeurAppli {
  final a = Abi.current();
  if (a == Abi.windowsArm64) return 'ARM64';
  if (a == Abi.windowsX64) return 'x64';
  return a.toString().split('_').last;
}

/// La phrase exigée par TMDB, mot pour mot (conditions d'utilisation de l'API, §3).
const mentionTmdb = 'Cette application utilise TMDB et l\'API TMDB mais n\'est ni approuvée, ni certifiée par TMDB.';

/// Le texte original de TMDB (anglais), affiché aussi pour être sûr de respecter leur exigence.
const mentionTmdbOriginale = 'This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.';

/// Le logo officiel de TMDB, volontairement plus petit que le nom de Nasflix (exigence de leurs conditions).
class LogoTmdb extends StatelessWidget {
  final double hauteur;
  const LogoTmdb({super.key, this.hauteur = 16});

  @override
  Widget build(BuildContext context) => Semantics(label: 'TMDB', child: SvgPicture.asset('images/tmdb_logo.svg', height: hauteur));
}

const aucunFilm = 'NASFlix Player ne fournit, ne télécharge et ne partage aucun film : il lit uniquement les fichiers que tu possèdes, là où tu les as rangés.';

const editeur = 'Paname Dev';
const contact = 'contact@panamedev.fr';
const adresseCode = 'https://github.com/MaxPyroli/nasflix-player';
const ligneCredit = '© 2026 · Codé par Claude, pensé par Paname Dev · $contact';
const dateConfidentialite = '22 décembre 2026';

/// La politique de confidentialité (même texte que politique_confidentialite.md).
const politiqueConfidentialite = '''Éditeur : $editeur · Contact : $contact · Mise à jour : $dateConfidentialite

En bref : NASFlix Player ne collecte aucune donnée personnelle et n'en envoie aucune à son éditeur. Pas de compte, pas de publicité, pas de pistage, pas de rapport d'erreur envoyé.

Ce qui est enregistré, sur ton ordinateur uniquement : tes réglages ; le catalogue de tes films (titres, affiches, résumés) ; l'endroit où tu en es dans chaque film. La clé TMDB et le mot de passe de ton accès à distance sont gardés par Windows (Gestionnaire d'identification), jamais dans un fichier de l'appli. NASFlix Player n'écrit rien dans le dossier de tes films.

Services tiers utilisés : (1) TMDB (themoviedb.org), pour retrouver les affiches et résumés, avec ta propre clé : le titre et l'année déduits du nom de tes fichiers lui sont envoyés. Sans clé, aucune connexion à TMDB. TMDB applique sa propre politique de confidentialité. (2) Ton propre NAS ou serveur, pour lire tes films ; en accès par Internet, uniquement en https. Aucune autre connexion n'est faite.

Pour tout effacer : désinstalle l'appli, supprime le dossier %APPDATA%\\Nasflix et les entrées « Nasflix » du Gestionnaire d'identification de Windows.''';

class _Composant {
  final String nom, licence, source;
  const _Composant(this.nom, this.licence, this.source);
}

const _composants = [
  _Composant('Flutter et ses extensions (Dart)', 'BSD / MIT / Apache 2.0 (voir « Toutes les licences »)', 'flutter.dev'),
  _Composant('mpv (lecteur vidéo)', 'GPL ou LGPL selon la version embarquée', 'mpv.io'),
  _Composant('FFmpeg (décodage audio et vidéo)', 'LGPL v2.1+/v3 ; la version ARM64 inclut des modules GPL', 'ffmpeg.org'),
  _Composant('ANGLE (affichage)', 'BSD 3 clauses', 'github.com/google/angle'),
  _Composant('Inter (police de caractères)', 'SIL Open Font License 1.1', 'rsms.me/inter'),
  _Composant('TMDB (affiches et résumés)', 'Données fournies par TMDB, selon ses conditions d\'utilisation', 'themoviedb.org'),
];

bool _enregistre = false;

/// Ajoute au registre de licences de Flutter celles des composants qui ne sont pas des paquets Dart.
void enregistrerLicences() {
  if (_enregistre) return;
  _enregistre = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['mpv'],
        'mpv est un logiciel libre distribué sous licence GNU GPL version 2 ou ultérieure (ou LGPL version 2.1 ou ultérieure selon la compilation).\n'
        'Code source : https://github.com/mpv-player/mpv\n'
        'Les versions de libmpv livrées avec NASFlix Player sont des compilations non modifiées ; leur code source est disponible auprès de leurs auteurs '
        '(https://github.com/media-kit/libmpv-win32-video-build, https://github.com/shinchiro/mpv-winbuild-cmake).');
    yield const LicenseEntryWithLineBreaks(['FFmpeg'],
        'FFmpeg est distribué sous licence GNU LGPL version 2.1 ou ultérieure ; certaines compilations activent des modules sous GNU GPL (par exemple x264, x265).\n'
        'Code source : https://ffmpeg.org/download.html\n'
        'FFmpeg est une marque de Fabrice Bellard, utilisée ici seulement pour désigner le logiciel.');
    yield const LicenseEntryWithLineBreaks(['ANGLE'],
        'ANGLE — Copyright The ANGLE Project Authors. Licence BSD 3 clauses. https://github.com/google/angle');
    yield const LicenseEntryWithLineBreaks(['TMDB'], '$mentionTmdb\nhttps://www.themoviedb.org');
    try {
      yield LicenseEntryWithLineBreaks(['Inter'], await rootBundle.loadString('polices/OFL.txt'));
    } on Object {
      yield const LicenseEntryWithLineBreaks(['Inter'], 'Inter — SIL Open Font License 1.1. https://rsms.me/inter');
    }
  });
}

/// À propos, mentions légales, licences et confidentialité.
class EcranAPropos extends StatelessWidget {
  final ThemeAppli theme;
  const EcranAPropos({super.key, this.theme = const ThemeAppli()});

  Widget _titre(String t) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 10),
        child: Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final aide = TextStyle(color: theme.texteSecondaire, height: 1.5);
    return Scaffold(
      backgroundColor: theme.fond,
      appBar: AppBar(backgroundColor: theme.fond, title: const Text('À propos')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('NASFlix Player', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: theme.accent)),
              Text('Version $versionAppli · $processeurAppli', style: aide),
              const SizedBox(height: 12),
              Text(aucunFilm, style: aide),
              _titre('TMDB'),
              const LogoTmdb(hauteur: 18),
              const SizedBox(height: 10),
              Text(mentionTmdb, style: aide),
              const SizedBox(height: 6),
              Text(mentionTmdbOriginale, style: aide.copyWith(fontSize: 13)),
              _titre('Licence'),
              Text('NASFlix Player est un logiciel libre, distribué sous licence GNU GPL version 3 : tu peux lire son code source, le modifier et le partager.', style: aide),
              const SizedBox(height: 6),
              SelectableText('Code source : $adresseCode', style: aide),
              _titre('Composants utilisés'),
              for (final c in _composants)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.nom, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${c.licence} · ${c.source}', style: aide.copyWith(fontSize: 13)),
                  ]),
                ),
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: () => showLicensePage(context: context, applicationName: 'NASFlix Player', applicationVersion: '$versionAppli · $processeurAppli'),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Toutes les licences'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EcranConfidentialite(theme: theme))),
                  icon: const Icon(Icons.privacy_tip_outlined),
                  label: const Text('Politique de confidentialité'),
                ),
              ]),
              const SizedBox(height: 32),
              Text(ligneCredit, style: aide.copyWith(fontSize: 13)),
            ]),
          ),
        ),
      ),
    );
  }
}


/// La page de confidentialité, lisible sans Internet.
class EcranConfidentialite extends StatelessWidget {
  final ThemeAppli theme;
  const EcranConfidentialite({super.key, this.theme = const ThemeAppli()});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: theme.fond,
      appBar: AppBar(backgroundColor: theme.fond, title: const Text('Politique de confidentialité')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(politiqueConfidentialite, style: TextStyle(color: theme.texte, height: 1.6)),
              const SizedBox(height: 32),
              Text(ligneCredit, style: TextStyle(color: theme.texteSecondaire, fontSize: 13)),
            ]),
          ),
        ),
      ),
    );
  }
}
