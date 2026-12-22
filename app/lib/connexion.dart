import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'coffre.dart';
import 'donnees.dart';

/// local = dossier du NAS (maison ou VPN) ; distant = adresse https (de partout).
enum Acces { local, distant }

/// true = les films sont accessibles ; false = injoignables ; null = pas encore vérifié.
final nasEnLigne = ValueNotifier<bool?>(null);
final accesActuel = ValueNotifier<Acces?>(null);

/// Vrai si le NAS répond à distance mais refuse le mot de passe.
bool motDePasseRefuse = false;

/// Le dossier répond-il ? (lecture seule, 6 s maximum)
Future<bool> dossierJoignable(String chemin) async {
  if (chemin.trim().isEmpty) return false;
  try {
    return await Directory(chemin).exists().timeout(const Duration(seconds: 6));
  } catch (_) {
    return false;
  }
}

/// Adresse https d'un film : https://hote:port/video + « 5. Comédies/Film.mkv ».
Uri adresseFilm(String base, String chemin) {
  final u = Uri.parse(base.trim());
  return u.replace(pathSegments: [...u.pathSegments.where((s) => s.isNotEmpty), ...chemin.split('/')]);
}

/// Interroge l'adresse à distance. Renvoie le code HTTP (207 = tout va bien), ou null si injoignable.
/// Seul https est accepté, avec un certificat valide.
Future<int?> testerAdresse(String base, Identifiants? identifiants) async {
  final uri = Uri.tryParse(base.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final requete = await client.openUrl('PROPFIND', uri).timeout(const Duration(seconds: 10));
    requete.followRedirects = false;
    requete.headers.set('Depth', '0');
    identifiants?.enTetes.forEach(requete.headers.set);
    final reponse = await requete.close().timeout(const Duration(seconds: 10));
    await reponse.drain<void>();
    return reponse.statusCode;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Cherche le meilleur chemin vers les films, au démarrage puis toutes les 15 secondes.
/// Le dossier local est préféré (le NAS n'a alors rien à chiffrer).
class SurveillanceNas {
  static Timer? _minuterie;
  static Config? _config;
  static Future<void>? _enCours;

  static void demarrer(Config config) {
    _config = config;
    nasEnLigne.value = null;
    accesActuel.value = null;
    _enCours = null;
    _minuterie?.cancel();
    _minuterie = Timer.periodic(const Duration(seconds: 15), (_) => verifier());
    verifier();
  }

  static Future<void> verifier() => _enCours ??= _verifier().whenComplete(() => _enCours = null);

  static Future<void> _verifier() async {
    final config = _config;
    if (config == null) return;
    final distant = config.adresseDistante.isEmpty ? Future<int?>.value() : testerAdresse(config.adresseDistante, Coffre.lire());
    final localOk = await dossierJoignable(config.racineFilms);
    final code = localOk ? null : await distant;
    if (config != _config) return;
    motDePasseRefuse = code == 401;
    accesActuel.value = localOk ? Acces.local : (code == 207 ? Acces.distant : null);
    nasEnLigne.value = accesActuel.value != null;
  }

  /// Ce que le lecteur doit ouvrir.
  static Media media(Config config, Film film) {
    // Jamais de mot de passe en clair : https seulement, même si config.json a été modifié à la main.
    final distant = config.adresseDistante.startsWith('https://') && (accesActuel.value == Acces.distant || config.racineFilms.isEmpty);
    if (!distant) return Media(config.cheminFilm(film));
    return Media(adresseFilm(config.adresseDistante, film.chemin).toString(), httpHeaders: Coffre.lire()?.enTetes);
  }
}

/// Bandeau rouge quand le NAS ne répond pas (invisible sinon).
class BandeauConnexion extends StatelessWidget {
  const BandeauConnexion({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool?>(
      valueListenable: nasEnLigne,
      builder: (_, enLigne, __) {
        if (enLigne != false) return const SizedBox.shrink();
        return Material(
          color: const Color(0xFF8A1C1C),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(children: [
              const Icon(Icons.cloud_off, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                    motDePasseRefuse
                        ? 'NAS joint, mais mot de passe refusé. Vérifie les réglages.'
                        : 'NAS injoignable. Vérifie ta connexion et les réglages.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white)),
              ),
              TextButton(onPressed: SurveillanceNas.verifier, child: const Text('Réessayer', style: TextStyle(color: Colors.white))),
            ]),
          ),
        );
      },
    );
  }
}
