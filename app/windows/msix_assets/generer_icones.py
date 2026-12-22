"""Icône de Nasflix : un billet de cinéma en néon. Génère l'icône Windows et les images du Microsoft Store.
Usage : python generer_icones.py   (écrit dans ce dossier et remplace runner/resources/app_icon.ico).
Trois niveaux de détail : grand (ampoules), moyen (tubes épais, moins d'ampoules), petit (billet et triangle pleins)."""
import math
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ICI = Path(__file__).parent
POLICE = ICI.parent.parent / "polices" / "Inter-800.ttf"
S = 1024
ROUGE, CHAUD, IVOIRE, FOND = (255, 35, 70), (255, 190, 80), (255, 235, 210), (10, 8, 12)
yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S


def rgb(c):
    return np.array(c, np.float32)


def masque(dessin):
    m = Image.new("L", (S * 3, S * 3), 0)
    dessin(ImageDraw.Draw(m))
    return np.asarray(m.resize((S, S), Image.LANCZOS), np.float32) / 255


def P(pts):
    return [(x * S * 3 / 100, y * S * 3 / 100) for x, y in pts]


def flou(m, r):
    return np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)), np.float32) / 255


def peindre(f, col, m):
    return f * (1 - m[..., None]) + rgb(col) * m[..., None]


def lumiere(f, col, m, op=1.0):
    return 255 - (255 - f) * (255 - rgb(col) * (m * op)[..., None]) / 255


def trait(pts, ep):
    def f(d):
        q = P(pts)
        q += q[:2]
        d.line(q, fill=255, width=int(ep * S * 3 / 100), joint="curve")
    return masque(f)


def neon(f, pts, col, ep, force=1.0):
    m = trait(pts, ep)
    f = lumiere(f, col, np.clip(flou(m, 42) * 3, 0, 1), .55 * force)
    f = lumiere(f, col, np.clip(flou(m, 13) * 1.8, 0, 1), .85 * force)
    f = peindre(f, col, m)
    return peindre(f, tuple(int(c + (255 - c) * .82) for c in col), trait(pts, ep * .42))


def billet(g, d, h, b, r, n=14):
    """Contour du billet : bords gauche g / droit d, haut h / bas b, encoches de rayon r."""
    arc = lambda cx, a0, a1: [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)), 50 + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]
    return [(g, h), (d, h)] + arc(d, 270, 90) + [(d, b), (g, b)] + arc(g, 90, -90)


def lecture(cx, cy, r):
    return [(cx - r * .7, cy - r), (cx + r, cy), (cx - r * .7, cy + r)]


def fond_nuit():
    f = rgb((20, 14, 24)) + (rgb((6, 5, 9)) - rgb((20, 14, 24))) * yy[..., None]
    halo = np.clip(1 - np.sqrt((xx - .5) ** 2 + (yy - .45) ** 2) / .75, 0, 1) ** 2
    return lumiere(f, (120, 20, 50), halo, .7)


@lru_cache(maxsize=None)
def maitre(niveau):
    f = fond_nuit()
    if niveau == "petit":
        # Billet penché avec son talon : un rectangle rouge droit avec un triangle blanc ferait penser à YouTube.
        forme = billet(5, 95, 21, 79, 14)
        b = masque(lambda d: d.polygon(P(forme), fill=255))
        points = masque(lambda d: [d.ellipse([v * S * 3 / 100 for v in (65.5, y - 4, 73.5, y + 4)], fill=255) for y in (29, 43, 57, 71)])
        jeu = masque(lambda d: d.polygon(P(lecture(41, 50, 14)), fill=255))
        tourner = lambda m: np.asarray(Image.fromarray((m * 255).astype(np.uint8)).rotate(18, resample=Image.BICUBIC), np.float32) / 255
        f = peindre(f, ROUGE, tourner(b))
        f = peindre(f, (36, 9, 20), tourner(points))
        f = peindre(f, (255, 248, 240), tourner(jeu))
    else:
        grand = niveau == "grand"
        forme = billet(12, 88, 26, 74, 9) if grand else billet(10, 90, 23, 77, 10)
        f = peindre(f, (36, 9, 20), masque(lambda d: d.polygon(P(forme), fill=255)))
        f = neon(f, forme, ROUGE, 2.8 if grand else 5.2)
        f = neon(f, lecture(51, 50, 10 if grand else 13), IVOIRE, 3 if grand else 5.5, .8)
        if grand:
            pts = [(x, y) for x in (30, 72) for y in (35, 45, 55, 65)]
            a = masque(lambda d: [d.ellipse([v * S * 3 / 100 for v in (x - 1.5, y - 1.5, x + 1.5, y + 1.5)], fill=255) for x, y in pts])
            f = lumiere(f, CHAUD, np.clip(flou(a, 14) * 3, 0, 1), .8)
            f = peindre(f, (255, 244, 214), a)
    bruit = np.random.default_rng(1).normal(0, 1.0, (S, S, 1))
    im = Image.fromarray(np.clip(f + bruit, 0, 255).astype(np.uint8)).convert("RGBA")
    coins = Image.new("L", (S * 3, S * 3), 0)
    ImageDraw.Draw(coins).rounded_rectangle((0, 0, S * 3 - 1, S * 3 - 1), int(S * 3 * .22), fill=255)
    im.putalpha(coins.resize((S, S), Image.LANCZOS))
    return im


def icone(taille):
    niveau = "petit" if taille <= 40 else "moyen" if taille <= 100 else "grand"
    return maitre(niveau).resize((taille, taille), Image.LANCZOS)


def affiche(largeur, hauteur, hauteur_icone, corps):
    """Affiche du Store : le billet, et le nom en dessous."""
    im = Image.new("RGBA", (largeur, hauteur), FOND + (255,))
    haut = (hauteur - hauteur_icone - corps) // 2
    im.alpha_composite(icone(hauteur_icone), ((largeur - hauteur_icone) // 2, haut))
    police = ImageFont.truetype(str(POLICE), corps)
    ImageDraw.Draw(im).text((largeur / 2, haut + hauteur_icone + corps * 0.35), "NASFlix Player", font=police, fill=(244, 244, 245, 255), anchor="mm")
    return im


def sur_fond(largeur, hauteur, hauteur_icone, mot=False):
    im = Image.new("RGBA", (largeur, hauteur), FOND + (255,))
    ic = icone(hauteur_icone)
    if mot:
        police = ImageFont.truetype(str(POLICE), int(hauteur_icone * 0.36))
        d = ImageDraw.Draw(im)
        tw = max(d.textlength(m, font=police) for m in ("NASFlix", "Player"))
        ecart = int(hauteur_icone * 0.18)
        x0 = int((largeur - hauteur_icone - ecart - tw) / 2)
        im.alpha_composite(ic, (x0, (hauteur - hauteur_icone) // 2))
        for m, dy in (("NASFlix", -0.21), ("Player", 0.21)):
            d.text((x0 + hauteur_icone + ecart, hauteur / 2 + dy * hauteur_icone), m, font=police, fill=(244, 244, 245, 255), anchor="lm")
    else:
        im.alpha_composite(ic, ((largeur - hauteur_icone) // 2, (hauteur - hauteur_icone) // 2))
    return im


def main():
    icone(1024).save(ICI / "icone_1024.png")
    tailles = [16, 24, 32, 48, 64, 128, 256]
    images = [icone(t) for t in tailles]
    images[-1].save(ICI.parent / "runner" / "resources" / "app_icon.ico", sizes=[(t, t) for t in tailles], append_images=images[:-1])
    for nom, t in [("Square44x44Logo", 44), ("Square44x44Logo.scale-200", 88), ("StoreLogo", 50), ("StoreLogo.scale-200", 100),
                   ("Square150x150Logo", 150), ("Square150x150Logo.scale-200", 300), ("Square310x310Logo", 310), ("Icone_store_300", 300), ("Icone_512", 512)]:
        icone(t).save(ICI / f"{nom}.png")
    for t in (16, 24, 32, 48, 256):
        icone(t).save(ICI / f"Square44x44Logo.targetsize-{t}.png")
        icone(t).save(ICI / f"Square44x44Logo.targetsize-{t}_altform-unplated.png")
    sur_fond(310, 150, 96, mot=True).save(ICI / "Wide310x150Logo.png")
    sur_fond(620, 300, 190, mot=True).save(ICI / "Wide310x150Logo.scale-200.png")
    sur_fond(620, 300, 180).save(ICI / "SplashScreen.png")
    sur_fond(1240, 600, 360).save(ICI / "SplashScreen.scale-200.png")
    affiche(720, 1080, 520, 74).save(ICI / "Affiche_720x1080.png")
    affiche(1080, 1080, 640, 100).save(ICI / "Affiche_1080x1080.png")
    apercu = Image.new("RGBA", (700, 300), (70, 70, 76, 255))
    x = 20
    for t in (256, 128, 64, 32, 16):
        apercu.alpha_composite(icone(t), (x, (300 - t) // 2))
        x += t + 20
    apercu.save(ICI / "apercu_tailles.png")


if __name__ == "__main__":
    main()
