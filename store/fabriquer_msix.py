"""Fabrique les paquets du Microsoft Store (x64 + ARM64) dans paquets/.

Usage : store/fabriquer_msix.ps1 (qui appelle « preparer », compile avec Flutter, puis « emballer »).
La compilation se fait dans un dossier neutre : le programme compilé garde le chemin de ses sources,
qui contiendrait sinon le nom de session Windows. Rien n'est signé : le Store signe à la réception.
"""
import os, shutil, subprocess, sys
from pathlib import Path

VERSION = '1.0.0.0'
NOM = 'PanameDev.NASFlixPlayer'
EDITEUR = 'CN=7F1E09F2-DEDF-4730-B10D-33524DDCE3C7'
AFFICHE = 'NASFlix Player'

racine = Path(__file__).resolve().parents[1]
app = racine / 'app'
neutre = Path(r'C:\PanameDev\build-nasflix')
paquets = racine / 'paquets'
sdk = Path(r'C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64')
redist = sorted(Path(r'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC').glob('14*'))[-1]

def lancer(cmd, cwd=None, env=None):
    r = subprocess.run([str(c) for c in cmd], cwd=cwd, env=env, capture_output=True, text=True, errors='replace')
    if r.returncode:
        sys.exit(f'ÉCHEC : {" ".join(map(str, cmd))}\n{r.stdout[-3000:]}\n{r.stderr[-2000:]}')

def synchroniser():
    dest = neutre / 'app'
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(app, dest, ignore=shutil.ignore_patterns('build', '.dart_tool', '.idea', 'ephemeral', '__pycache__', '.flutter-plugins-dependencies'))
    # Les bibliothèques vidéo déjà présentes, pour ne rien retélécharger.
    for arch in ('x64', 'arm64'):
        src = app / 'build' / 'windows' / arch
        cible = dest / 'build' / 'windows' / arch
        cible.mkdir(parents=True)
        for x in src.iterdir():
            if x.name in ('libmpv', 'ANGLE'):
                shutil.copytree(x, cible / x.name)
            elif x.suffix == '.7z':
                shutil.copy2(x, cible / x.name)
    (dest / 'build' / 'native_assets' / 'windows').mkdir(parents=True)
    return dest

MANIFESTE = f'''<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
  xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
  xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
  IgnorableNamespaces="uap rescap">
  <Identity Name="{NOM}" Publisher="{EDITEUR}" Version="{VERSION}" ProcessorArchitecture="@ARCH@" />
  <Properties>
    <DisplayName>{AFFICHE}</DisplayName>
    <PublisherDisplayName>Paname Dev</PublisherDisplayName>
    <Logo>Assets\\StoreLogo.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.26100.0" />
  </Dependencies>
  <Resources>
    <Resource Language="fr-FR" />
  </Resources>
  <Applications>
    <Application Id="App" Executable="nasflix.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="{AFFICHE}" Description="Tes films, présentés comme au cinéma."
        BackgroundColor="transparent" Square150x150Logo="Assets\\Square150x150Logo.png" Square44x44Logo="Assets\\Square44x44Logo.png">
        <uap:DefaultTile Wide310x150Logo="Assets\\Wide310x150Logo.png" Square310x310Logo="Assets\\Square310x310Logo.png" />
        <uap:SplashScreen Image="Assets\\SplashScreen.png" BackgroundColor="#0A0A0B" />
      </uap:VisualElements>
    </Application>
  </Applications>
  <Capabilities>
    <Capability Name="internetClient" />
    <Capability Name="privateNetworkClientServer" />
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
'''

def assembler(release, arch):
    scene = neutre / 'contenu' / arch
    if scene.exists():
        shutil.rmtree(scene)
    # dartjni : greffon sans usage sous Windows, qui réclame Java.
    shutil.copytree(release, scene, ignore=shutil.ignore_patterns('*.pdb', '*.lib', '*.exp', 'dartjni.dll'))
    for dll in next((redist / arch).glob('*.CRT')).glob('*.dll'):
        shutil.copy2(dll, scene / dll.name)
    shutil.copy2(racine / 'LICENSE', scene / 'LICENSE.txt')
    assets = scene / 'Assets'
    assets.mkdir()
    for motif in ('StoreLogo*.png', 'Square*.png', 'Wide*.png', 'SplashScreen*.png'):
        for f in (app / 'windows' / 'msix_assets').glob(motif):
            shutil.copy2(f, assets / f.name)
    (scene / 'AppxManifest.xml').write_text(MANIFESTE.replace('@ARCH@', arch), encoding='utf-8')
    config = neutre / f'priconfig_{arch}.xml'
    lancer([sdk / 'makepri.exe', 'createconfig', '/cf', config, '/dq', 'fr-FR', '/o'])
    texte = config.read_text(encoding='utf-8')
    if '<packaging>' in texte:  # un seul resources.pri, pas un par échelle
        texte = texte[:texte.index('<packaging>')] + texte[texte.index('</packaging>') + len('</packaging>'):]
        config.write_text(texte, encoding='utf-8')
    lancer([sdk / 'makepri.exe', 'new', '/pr', scene, '/cf', config, '/mn', scene / 'AppxManifest.xml', '/of', scene / 'resources.pri', '/o'])
    return scene

def verifier_anonymat(scene):
    session = os.environ['USERNAME'].lower()
    interdits = [f'users/{session}', f'users\\{session}', 'documents/nasflix', 'documents\\nasflix']
    # Mots propres à ce PC (adresses, e-mail...), un par ligne, dans un fichier qui n'est jamais publié.
    liste = racine / 'store' / 'interdits_locaux.txt'
    if liste.exists():
        interdits += [l.strip().lower() for l in liste.read_text(encoding='utf-8').splitlines() if l.strip()]

    trouves = []
    for f in scene.rglob('*'):
        if not f.is_file():
            continue
        octets = f.read_bytes().lower()
        for mot in interdits:
            if mot.encode() in octets or mot.encode('utf-16-le') in octets:
                trouves.append(f'{f.relative_to(scene)} : {mot}')
    if trouves:
        sys.exit('DONNÉES PERSONNELLES TROUVÉES, paquet refusé :\n' + '\n'.join(trouves))

def emballer():
    paquets.mkdir(exist_ok=True)
    lot = neutre / 'lot'
    if lot.exists():
        shutil.rmtree(lot)
    lot.mkdir()
    for arch in ('x64', 'arm64'):
        scene = assembler(neutre / 'app' / 'build' / 'windows' / arch / 'runner' / 'Release', arch)
        verifier_anonymat(scene)
        msix = lot / f'NASFlixPlayer_{VERSION}_{arch}.msix'
        lancer([sdk / 'makeappx.exe', 'pack', '/d', scene, '/p', msix, '/o'])
        shutil.copy2(msix, paquets / msix.name)
        print(f'{arch} : {msix.stat().st_size / 1e6:.1f} Mo, {sum(1 for f in scene.rglob("*") if f.is_file())} fichiers, aucune donnée personnelle trouvée')
    ensemble = paquets / f'NASFlixPlayer_{VERSION}.msixbundle'
    lancer([sdk / 'makeappx.exe', 'bundle', '/d', lot, '/p', ensemble, '/bv', VERSION, '/o'])
    print(f'ensemble : {ensemble.name}, {ensemble.stat().st_size / 1e6:.1f} Mo')

{'preparer': synchroniser, 'emballer': emballer}[sys.argv[1]]()
