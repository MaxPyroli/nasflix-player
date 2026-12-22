// Barre de titre Windows aux couleurs de Nasflix (Windows 11 ; ignoré ailleurs ou sur Windows 10).
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/painting.dart';

int _colorref(Color c) => (c.r * 255).round() | ((c.g * 255).round() << 8) | ((c.b * 255).round() << 16);

void habillerFenetre({required Color fond, required Color texte}) {
  if (!Platform.isWindows) return;
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final dwm = DynamicLibrary.open('dwmapi.dll');
    final chercher = user32.lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
    final proprietaire = user32.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
    final attribuer = dwm.lookupFunction<Int32 Function(IntPtr, Uint32, Pointer<Uint32>, Uint32),
        int Function(int, int, Pointer<Uint32>, int)>('DwmSetWindowAttribute');

    // Seulement la fenêtre de CE processus (d'autres Nasflix peuvent être ouverts).
    final classe = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final idProcessus = calloc<Uint32>();
    final valeur = calloc<Uint32>();
    try {
      var h = 0;
      while ((h = chercher(0, h, classe, nullptr)) != 0) {
        proprietaire(h, idProcessus);
        if (idProcessus.value != pid) continue;
        void poser(int attribut, int v) {
          valeur.value = v;
          attribuer(h, attribut, valeur, 4);
        }

        poser(20, 1); // thème sombre pour la barre
        poser(35, _colorref(fond)); // couleur de la barre de titre
        poser(36, _colorref(texte)); // couleur du titre
        poser(34, _colorref(fond)); // liseré de la fenêtre
        break;
      }
    } finally {
      calloc.free(classe);
      calloc.free(idProcessus);
      calloc.free(valeur);
    }
  } catch (_) {
    // Pas grave : la barre de titre garde l'apparence par défaut de Windows.
  }
}
