// Le lecteur (mpv) n'a aucune liste d'autorités de certification : on lui donne
// celle de Windows, sinon il ne peut pas vérifier le certificat du NAS.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class _CertContext extends Struct {
  @Uint32()
  external int encodage;
  external Pointer<Uint8> octets;
  @Uint32()
  external int taille;
  external Pointer<Void> info;
  external Pointer<Void> magasin;
}

const _autorites = ['Internet Security Research Group', 'DigiCert', 'GlobalSign', 'USERTrust', 'Sectigo', 'Google Trust Services', 'Amazon', 'Go Daddy', 'Starfield'];

String? _fichier;

/// Écrit (une fois par lancement) les autorités de Windows au format PEM et renvoie le chemin.
Future<String?> fichierAutorites() async {
  if (!Platform.isWindows) return null;
  if (_fichier != null) return _fichier;
  final crypt = DynamicLibrary.open('crypt32.dll');
  final ouvrir = crypt.lookupFunction<Pointer<Void> Function(IntPtr, Pointer<Utf16>), Pointer<Void> Function(int, Pointer<Utf16>)>('CertOpenSystemStoreW');
  final suivant = crypt.lookupFunction<Pointer<_CertContext> Function(Pointer<Void>, Pointer<_CertContext>),
      Pointer<_CertContext> Function(Pointer<Void>, Pointer<_CertContext>)>('CertEnumCertificatesInStore');
  final fermer = crypt.lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>('CertCloseStore');

  final pem = StringBuffer();
  final nom = 'ROOT'.toNativeUtf16();
  final magasin = ouvrir(0, nom);
  calloc.free(nom);
  if (magasin == nullptr) return null;
  var c = suivant(magasin, nullptr);
  while (c != nullptr) {
    final der = c.ref.octets.asTypedList(c.ref.taille);
    // Un seul certificat illisible pour le lecteur lui fait rejeter toute la liste :
    // on ne garde que les grandes autorités qui certifient les serveurs web.
    final texte = latin1.decode(der);
    if (!_autorites.any(texte.contains)) {
      c = suivant(magasin, c);
      continue;
    }
    final b64 = base64Encode(der);
    pem.writeln('-----BEGIN CERTIFICATE-----');
    for (var i = 0; i < b64.length; i += 64) {
      pem.writeln(b64.substring(i, i + 64 > b64.length ? b64.length : i + 64));
    }
    pem.writeln('-----END CERTIFICATE-----');
    c = suivant(magasin, c);
  }
  fermer(magasin, 0);
  final f = File('${Directory.systemTemp.path}${Platform.pathSeparator}nasflix_autorites.pem');
  await f.writeAsString(pem.toString());
  return _fichier = f.path;
}
