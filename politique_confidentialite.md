# Politique de confidentialité de NASFlix Player

*Dernière mise à jour : 22 décembre 2026*

**Éditeur : Paname Dev** · **Contact : contact@panamedev.fr**

NASFlix Player est une application qui lit les films que **tu possèdes déjà** (sur ton ordinateur, un disque, un NAS ou un serveur à toi) et les présente comme une bibliothèque.

## En bref

NASFlix Player **ne collecte aucune donnée personnelle** et n'en envoie aucune à son éditeur. Pas de compte, pas de publicité, pas de pistage, pas de mesure d'audience, pas de rapport d'erreur envoyé automatiquement.

## Ce qui est enregistré, sur ton appareil uniquement

- Tes réglages : dossier des films, adresse de ton serveur, préférences d'affichage.
- Le catalogue de tes films : titres, affiches, résumés, années (dossier `%APPDATA%\Nasflix` ou celui que tu as choisi).
- L'endroit où tu en es dans chaque film (pour reprendre la lecture).
- Ta **clé TMDB** et, si tu utilises l'accès à distance, l'**identifiant et le mot de passe** de ton serveur : ils sont gardés par Windows dans le Gestionnaire d'identification, chiffrés, jamais dans un fichier de NASFlix Player.

NASFlix Player **n'écrit rien dans le dossier de tes films**.

## Services tiers et connexions réseau

NASFlix Player se connecte uniquement à :

1. **TMDB** (themoviedb.org, api.themoviedb.org, image.tmdb.org), pour retrouver l'affiche, le résumé et l'année de tes films. Pour cela, le **titre et l'année déduits du nom de tes fichiers** sont envoyés à TMDB avec ta propre clé. TMDB applique sa propre politique de confidentialité. Sans clé TMDB, aucune connexion à TMDB n'a lieu.
2. **Ton propre serveur ou NAS**, pour lire tes films. En accès par Internet, uniquement en `https` (chiffré).

Aucune autre connexion n'est faite.

## Tes films

NASFlix Player ne copie, n'envoie et ne partage aucun film. Il ne fournit aucun contenu.

## Supprimer tes données

Désinstalle NASFlix Player, puis supprime le dossier `%APPDATA%\Nasflix` (et le dossier de catalogue que tu aurais choisi) et les entrées « Nasflix (…) » dans le Gestionnaire d'identification de Windows.

## Enfants

NASFlix Player ne s'adresse pas spécifiquement aux enfants et ne collecte aucune donnée sur personne.

## Contact

contact@panamedev.fr

## Modifications

Si cette politique change, la nouvelle version sera publiée à la même adresse avec une nouvelle date.

---

© 2026 · Codé par Claude, pensé par Paname Dev · contact@panamedev.fr
