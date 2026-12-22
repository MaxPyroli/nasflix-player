// Identifiant et mot de passe de l'accès à distance, rangés dans le
// Gestionnaire d'identification de Windows (chiffrés par Windows, jamais dans un fichier).
// Android aura besoin d'une autre version de ce fichier.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

class Identifiants {
  final String utilisateur, motDePasse;
  const Identifiants(this.utilisateur, this.motDePasse);

  /// En-tête HTTP d'authentification (uniquement envoyé en https).
  Map<String, String> get enTetes => {'Authorization': 'Basic ${base64Encode(utf8.encode('$utilisateur:$motDePasse'))}'};
}

final class _Credential extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> targetName;
  external Pointer<Utf16> comment;
  @Uint32()
  external int lastWrittenLow;
  @Uint32()
  external int lastWrittenHigh;
  @Uint32()
  external int blobSize;
  external Pointer<Uint8> blob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> targetAlias;
  external Pointer<Utf16> userName;
}

class Coffre {
  static const _cible = 'Nasflix (acces a distance)';
  static const _cibleTmdb = 'Nasflix (cle TMDB)';
  static const _generique = 1, _surCeMachine = 2;

  /// La clé TMDB de l'utilisateur (la sienne, jamais celle d'un autre), gardée par Windows comme le mot de passe.
  static String? lireCleTmdb() => lire(cibleNom: _cibleTmdb)?.motDePasse;
  static bool enregistrerCleTmdb(String cle) => enregistrer(Identifiants('TMDB', cle.trim()), cibleNom: _cibleTmdb);

  static Identifiants? lire({String cibleNom = _cible}) {
    if (!Platform.isWindows) return null;
    final advapi = DynamicLibrary.open('advapi32.dll');
    final credRead = advapi.lookupFunction<Int32 Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Pointer<_Credential>>),
        int Function(Pointer<Utf16>, int, int, Pointer<Pointer<_Credential>>)>('CredReadW');
    final credFree = advapi.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('CredFree');
    final cible = cibleNom.toNativeUtf16();
    final sortie = calloc<Pointer<_Credential>>();
    try {
      if (credRead(cible, _generique, 0, sortie) == 0) return null;
      final c = sortie.value.ref;
      final mdp = String.fromCharCodes(c.blob.cast<Uint16>().asTypedList(c.blobSize ~/ 2));
      final utilisateur = c.userName.toDartString();
      credFree(sortie.value.cast());
      return Identifiants(utilisateur, mdp);
    } finally {
      calloc.free(cible);
      calloc.free(sortie);
    }
  }

  static bool enregistrer(Identifiants i, {String cibleNom = _cible}) {
    if (!Platform.isWindows) return false;
    final credWrite = DynamicLibrary.open('advapi32.dll')
        .lookupFunction<Int32 Function(Pointer<_Credential>, Uint32), int Function(Pointer<_Credential>, int)>('CredWriteW');
    final unites = Uint16List.fromList(i.motDePasse.codeUnits);
    final blob = calloc<Uint16>(unites.length + 1);
    blob.asTypedList(unites.length).setAll(0, unites);
    final cible = cibleNom.toNativeUtf16();
    final utilisateur = i.utilisateur.toNativeUtf16();
    final c = calloc<_Credential>();
    try {
      c.ref
        ..type = _generique
        ..targetName = cible
        ..userName = utilisateur
        ..blob = blob.cast<Uint8>()
        ..blobSize = unites.length * 2
        ..persist = _surCeMachine;
      return credWrite(c, 0) != 0;
    } finally {
      calloc.free(c);
      calloc.free(blob);
      calloc.free(cible);
      calloc.free(utilisateur);
    }
  }
}
