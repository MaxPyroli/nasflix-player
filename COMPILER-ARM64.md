# Compiler la version ARM64 native

`media_kit` ne fournit que des bibliothèques x64 pour Windows, et l'outil Flutter utilisé ici tourne en émulation. Il faut donc trois ajustements.

## 1. Cibler ARM64 dans l'outil Flutter
Dans `packages/flutter_tools/lib/src/commands/build_windows.dart` du SDK Flutter, remplacer le choix de la plateforme par :

```dart
final defaultTargetPlatform = (platform.environment['NASFLIX_X64'] == '1') ? 'windows-x64' : 'windows-arm64';
```

puis supprimer `bin/cache/flutter_tools.stamp` pour que l'outil soit reconstruit.

## 2. Bibliothèques ARM64
- **libmpv** : archive `mpv-dev-aarch64` de https://github.com/shinchiro/mpv-winbuild-cmake (version utilisée : `v0.42.0-269-gafd386480`, non modifiée). `outils-arm64/extraire7z.py` sait la décompresser. Copier son contenu dans `app/build/windows/arm64/libmpv`, avec une copie de `include/mpv/*.h` directement dans `include/`.
- **ANGLE** : `libEGL`, `libGLESv2`, `d3dcompiler_47`, `vk_swiftshader` et `vulkan-1` de l'archive Electron `43.10.1` win32-arm64 (https://github.com/electron/electron/releases), avec des `.lib` d'import créées à l'aide de `dumpbin` et `lib.exe`. Les placer dans `app/build/windows/arm64/ANGLE`.

## 3. Plugin jni
Il cherche une `jvm.lib` alors qu'il n'est pas utilisé sous Windows. Créer une bibliothèque factice à partir de `outils-arm64/jvm.def` (`lib /def:jvm.def /machine:arm64 /out:jvm.lib`), la placer dans `fakejava/lib`, puis :

```powershell
$env:JAVA_HOME = "<chemin>\fakejava"
Remove-Item build\windows\arm64\CMakeCache.txt -ErrorAction SilentlyContinue
New-Item -ItemType Directory build\native_assets\windows -Force
flutter build windows --release
```

Retirer aussi Java du `PATH` pendant la compilation.

## Paquets du Microsoft Store
`store/fabriquer_msix.ps1` compile les versions x64 et ARM64 puis les emballe. Il attend la `jvm.lib` factice dans `arm64_libs/fakejava/lib`.
