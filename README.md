# NASFlix Player

Ta bibliothèque de films, belle comme un service de streaming, pour les films que **tu possèdes déjà** (sur ton PC, un disque, un NAS ou un serveur à toi). NASFlix Player ne fournit aucun film : il les lit là où tu les as rangés, et n'écrit jamais dans leur dossier.

- Lecture fluide (mpv), reprise là où tu t'es arrêté, séries regroupées, sagas.
- Reconnaissance des films avec TMDB (ta propre clé, gardée dans le coffre de Windows) ou avec les fichiers `.nfo` et affiches déjà à côté de tes films.
- Accès à distance sécurisé en https (WebDAV), sans VPN.
- Windows, en x64 et en ARM64 natif.

## Licence

NASFlix Player est un logiciel libre, distribué sous licence **GNU GPL version 3** (fichier `LICENSE`), parce qu'il embarque des composants GPL (FFmpeg avec x264/x265 dans la version ARM64). Titulaire : **Paname Dev**.

Composants tiers : Flutter (BSD), mpv et FFmpeg (GPL/LGPL), ANGLE (BSD), police Inter (SIL OFL 1.1). Les données des films viennent de TMDB.

*Cette application utilise TMDB et l'API TMDB mais n'est ni approuvée, ni certifiée par TMDB.*

Code source : https://github.com/MaxPyroli/nasflix-player

## Construire

Prérequis : Flutter (Windows), Visual Studio Build Tools. Depuis `app/` :

```powershell
flutter pub get
flutter test
flutter build windows --release
```

Pour la version ARM64 native (libmpv et ANGLE pour ARM64), voir `COMPILER-ARM64.md`.

## Confidentialité

Voir `politique_confidentialite.md`.

---

© 2026 · Codé par Claude, pensé par Paname Dev · contact@panamedev.fr
