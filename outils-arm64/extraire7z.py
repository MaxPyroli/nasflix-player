"""Petit lecteur de 7z (LZMA/LZMA2 + filtre ARM64), pour les archives mpv ARM64 que ni tar ni cmake ne savent ouvrir.
Usage : python extraire7z.py archive.7z dossier_de_sortie   (vérifie les CRC32 de chaque fichier)"""
import lzma, struct, sys, os, zlib

def lire_nombre(d, p):
    premier = d[p]; p += 1
    masque = 0x80; valeur = 0
    for i in range(8):
        if premier & masque == 0:
            hautes = premier & (masque - 1)
            valeur += hautes << (8 * i)
            return valeur, p
        valeur |= d[p] << (8 * i); p += 1
        masque >>= 1
    return valeur, p

def bits(d, p, n, tous_definis_octet=True):
    if tous_definis_octet:
        tous = d[p]; p += 1
        if tous: return [True] * n, p
    r = []; oct_ = 0; m = 0
    for i in range(n):
        if m == 0: oct_ = d[p]; p += 1; m = 0x80
        r.append(bool(oct_ & m)); m >>= 1
    return r, p

def arm64(buf, debut=0):
    """Filtre ARM64 de xz/7-Zip, sens décodage."""
    b = bytearray(buf)
    for i in range(0, len(b) - 3, 4):
        pc = debut + i
        ins = struct.unpack_from('<I', b, i)[0]
        if (ins >> 26) == 0x25:
            pcw = (0 - (pc >> 2)) & 0xFFFFFFFF
            ins = 0x94000000 | ((ins + pcw) & 0x03FFFFFF)
            struct.pack_into('<I', b, i, ins)
        elif (ins & 0x9F000000) == 0x90000000:
            src = ((ins >> 29) & 3) | ((ins >> 3) & 0x001FFFFC)
            if ((src + 0x00020000) & 0x001C0000) != 0: continue
            ins &= 0x9000001F
            dest = (src + ((0 - (pc >> 12)) & 0xFFFFFFFF)) & 0xFFFFFFFF
            ins |= (dest & 3) << 29
            ins |= (dest & 0x0003FFFC) << 3
            ins |= ((0 - (dest & 0x00020000)) & 0xFFFFFFFF) & 0x00E00000
            struct.pack_into('<I', b, i, ins)
    return bytes(b)

class Dossier:  # un « folder » 7z
    def __init__(s): s.coders = []; s.liaisons = []; s.paquets = []; s.tailles = []; s.crc = None

def lire_streams(d, p):
    packpos = 0; tailles_pack = []; dossiers = []; sous = None
    while True:
        t = d[p]; p += 1
        if t == 0: break
        if t == 6:
            packpos, p = lire_nombre(d, p); n, p = lire_nombre(d, p)
            while True:
                u = d[p]; p += 1
                if u == 0: break
                if u == 9:
                    for _ in range(n):
                        v, p = lire_nombre(d, p); tailles_pack.append(v)
                elif u == 10:
                    def_, p = bits(d, p, n)
                    for x in def_:
                        if x: p += 4
        elif t == 7:
            assert d[p] == 0x0B; p += 1
            nf, p = lire_nombre(d, p); p += 1  # external = 0
            for _ in range(nf):
                f = Dossier(); nc, p = lire_nombre(d, p); nin = nout = 0
                for _ in range(nc):
                    fl = d[p]; p += 1
                    ident = d[p:p + (fl & 0xF)]; p += fl & 0xF
                    ni = no = 1
                    if fl & 0x10: ni, p = lire_nombre(d, p); no, p = lire_nombre(d, p)
                    props = b''
                    if fl & 0x20:
                        l, p = lire_nombre(d, p); props = d[p:p + l]; p += l
                    f.coders.append((bytes(ident), props, ni, no)); nin += ni; nout += no
                for _ in range(nout - 1):
                    a, p = lire_nombre(d, p); b, p = lire_nombre(d, p); f.liaisons.append((a, b))
                npack = nin - (nout - 1)
                if npack == 1:
                    f.paquets = [i for i in range(nin) if i not in [a for a, _ in f.liaisons]]
                else:
                    for _ in range(npack):
                        v, p = lire_nombre(d, p); f.paquets.append(v)
                f.nout = nout; dossiers.append(f)
            assert d[p] == 0x0C; p += 1
            for f in dossiers:
                for _ in range(f.nout):
                    v, p = lire_nombre(d, p); f.tailles.append(v)
            while True:
                u = d[p]; p += 1
                if u == 0: break
                if u == 0x0A:
                    def_, p = bits(d, p, len(dossiers))
                    for f, x in zip(dossiers, def_):
                        if x: f.crc = struct.unpack_from('<I', d, p)[0]; p += 4
        elif t == 8:
            nbs = [1] * len(dossiers); tailles = []; crcs = []
            while True:
                u = d[p]; p += 1
                if u == 0: break
                if u == 0x0D:
                    nbs = []
                    for _ in dossiers:
                        v, q = lire_nombre(d, p); p = q; nbs.append(v)
                elif u == 9:
                    for f, n in zip(dossiers, nbs):
                        if n == 0: continue
                        reste = f.tailles[-1]
                        for _ in range(n - 1):
                            v, p = lire_nombre(d, p); tailles.append(v); reste -= v
                        tailles.append(reste)
                elif u == 0x0A:
                    n_inconnus = sum(n for f, n in zip(dossiers, nbs) if not (n == 1 and f.crc is not None))
                    def_, p = bits(d, p, n_inconnus)
                    for x in def_:
                        if x: crcs.append(struct.unpack_from('<I', d, p)[0]); p += 4
                        else: crcs.append(None)
            if not tailles:
                tailles = [f.tailles[-1] for f in dossiers]
            sous = (nbs, tailles, crcs)
    return (packpos, tailles_pack, dossiers, sous), p

def decoder_dossier(f, paquet):
    donnees = paquet
    for ident, props, ni, no in reversed(f.coders) if False else f.coders:
        pass
    # chaîne simple : on applique d'abord les codecs de compression, puis les filtres
    filtres = []
    for ident, props, ni, no in f.coders:
        if ident == bytes([0x21]):
            dico = props[0]; taille = (2 | (dico & 1)) << (dico // 2 + 11) if dico < 40 else 0xFFFFFFFF
            donnees = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[{"id": lzma.FILTER_LZMA2, "dict_size": taille}]).decompress(donnees)
        elif ident == bytes([3, 1, 1]):
            lcp = props[0]; lc = lcp % 9; lp = (lcp // 9) % 5; pb = lcp // 45; dico = struct.unpack('<I', props[1:5])[0]
            donnees = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[{"id": lzma.FILTER_LZMA1, "dict_size": dico, "lc": lc, "lp": lp, "pb": pb}]).decompress(donnees, max_length=f.tailles[-1])
        elif ident == bytes([0x0A]):
            filtres.append('arm64')
        elif ident == bytes([0x03]) or ident == bytes([4]):
            raise SystemExit('filtre non géré : %r' % ident)
        else:
            raise SystemExit('codec non géré : %r' % ident)
    for fl in filtres:
        donnees = arm64(donnees)
    return donnees

def main(archive, sortie):
    d = open(archive, 'rb').read()
    assert d[:6] == b"7z\xBC\xAF\x27\x1C", 'pas une archive 7z'
    off, taille, _ = struct.unpack_from('<QQI', d, 12)
    entete = d[32 + off: 32 + off + taille]
    while entete[0] == 0x17:
        (packpos, tp, dos, _), _p = lire_streams(entete, 1)
        f = dos[0]; brut = d[32 + packpos: 32 + packpos + tp[0]]
        entete = decoder_dossier(f, brut)
        if f.crc is not None: assert zlib.crc32(entete) == f.crc, 'CRC entête'
    assert entete[0] == 1
    p = 1; flux = None; noms = []; vides = []; vides_fichier = []
    while True:
        t = entete[p]; p += 1
        if t == 0: break
        if t == 4:
            flux, p = lire_streams_wrap(entete, p)
        elif t == 5:
            nbf, p = lire_nombre(entete, p)
            while True:
                pt = entete[p]; p += 1
                if pt == 0: break
                tl, p = lire_nombre(entete, p); fin = p + tl
                if pt == 0x11:
                    p += 1
                    brut = entete[p:fin]; noms = brut.decode('utf-16le').split('\x00')[:nbf]
                elif pt == 0x0E: vides, _ = bits(entete, p, nbf, False)
                elif pt == 0x0F: vides_fichier, _ = bits(entete, p, sum(vides), False)
                p = fin
    packpos, tp, dos, sous = flux
    nbs, tailles, crcs = sous
    sorties = []; ip = 0; idx = 0
    for f, n in zip(dos, nbs):
        brut = d[32 + packpos + sum(tp[:ip]): 32 + packpos + sum(tp[:ip + 1])]; ip += 1
        sortie_f = decoder_dossier(f, brut)
        if f.crc is not None: assert zlib.crc32(sortie_f) == f.crc, 'CRC dossier'
        pos = 0
        for _ in range(n):
            sorties.append(sortie_f[pos:pos + tailles[idx]]); pos += tailles[idx]; idx += 1
    k = 0
    for i, nom in enumerate(noms):
        chemin = os.path.join(sortie, nom)
        if vides and vides[i]:
            if not (vides_fichier and False): os.makedirs(chemin, exist_ok=True)
            continue
        os.makedirs(os.path.dirname(chemin) or '.', exist_ok=True)
        open(chemin, 'wb').write(sorties[k])
        c = crcs[k] if k < len(crcs) else None
        etat = 'crc ok' if c is not None and zlib.crc32(sorties[k]) == c else ('crc ABSENT' if c is None else 'CRC FAUX')
        print(nom, len(sorties[k]), etat); k += 1

def lire_streams_wrap(entete, p):
    return lire_streams(entete, p)

main(sys.argv[1], sys.argv[2])
