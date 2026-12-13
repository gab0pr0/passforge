#!/usr/bin/env python3
"""Genera tests/fixtures/documento-prueba.jpg: una credencial FICTICIA (85.6 × 54 mm) sobre una mesa,
fotografiada en ángulo con una cámara estenopeica realista (gran angular de iPhone, ≈ 26 mm equivalentes).
Así la prueba de macOS comprueba que el recorte recupera la proporción real del documento.

Uso: python3 -I tests/fixtures/generar_foto.py tests/fixtures/documento-prueba.jpg
Requiere Pillow y numpy.
"""
import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = sys.argv[1] if len(sys.argv) > 1 else "documento-prueba.jpg"
W, H = 2400, 1800
PX_PER_MM = 20
CARD_MM = (85.6, 54.0)
CW, CH = round(CARD_MM[0] * PX_PER_MM), round(CARD_MM[1] * PX_PER_MM)
FONT_DIR = "/usr/share/fonts/truetype/dejavu/"


def font(name, size):
    try:
        return ImageFont.truetype(FONT_DIR + name, size)
    except OSError:
        return ImageFont.load_default()


def card():
    """La credencial plana, con esquinas redondeadas de 3.18 mm (ISO/IEC 7810 ID-1)."""
    img = Image.new("RGB", (CW, CH))
    grad = np.linspace(0, 1, CW)[None, :] * 0.6 + np.linspace(0, 1, CH)[:, None] * 0.4
    base = np.array([232, 236, 242]) * (1 - grad[..., None]) + np.array([196, 204, 216]) * grad[..., None]
    img = Image.fromarray(base.astype(np.uint8))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, CW, 200], fill=(32, 62, 120))
    d.text((70, 58), "DOCUMENTO DE PRUEBA", font=font("DejaVuSans-Bold.ttf", 80), fill="white")
    d.text((1260, 78), "PASSFORGE · DEMO", font=font("DejaVuSans.ttf", 40), fill=(190, 205, 230))
    d.rounded_rectangle([70, 270, 470, 880], radius=14, fill=(172, 182, 198))
    d.ellipse([185, 360, 355, 530], fill=(110, 122, 145))
    d.chord([115, 520, 425, 900], 180, 360, fill=(110, 122, 145))
    d.rectangle([115, 705, 425, 850], fill=(110, 122, 145))
    label, value = font("DejaVuSans.ttf", 40), font("DejaVuSans-Bold.ttf", 58)
    rows = [("NOMBRE", "ANA EJEMPLO MUESTRA"), ("DOMICILIO", "CALLE FICTICIA 123, COL. CENTRO"),
            ("CLAVE", "XXXX000000XXXXXX00"), ("NACIMIENTO", "01/01/1990     VIGENCIA 2030")]
    y = 270
    for k, v in rows:
        d.text((530, y), k, font=label, fill=(95, 105, 125))
        d.text((530, y + 44), v, font=value, fill=(15, 20, 30))
        y += 150
    small = font("DejaVuSans.ttf", 30)
    d.text((70, 900), "Texto pequeño de prueba para comprobar la legibilidad del póster en Wallet: 0123456789 ÁÉÍÓÚ Ñ",
           font=small, fill=(70, 78, 95))
    d.text((70, 940), "Este documento es ficticio y sólo sirve para probar el recorte automático de PassForge.",
           font=small, fill=(70, 78, 95))
    d.rectangle([60, 990, CW - 60, 1060], fill=(236, 236, 236))
    d.text((80, 995), "IDXXX<<0000000000<<<<<<<<<<<<<<<0000000X0XXX<<<<",
           font=font("DejaVuSansMono.ttf", 52), fill=(20, 20, 20))
    mask = Image.new("L", (CW, CH), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, CW - 1, CH - 1], radius=round(3.18 * PX_PER_MM), fill=255)
    img.putalpha(mask)
    return img


def table():
    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    grain = np.sin(x / 38 + 3 * np.sin(y / 170)) * 0.5 + 0.5
    noise = rng.normal(0, 1, (H, W)).astype(np.float32)
    t = np.clip(grain * 0.8 + noise * 0.06, 0, 1)
    dark, light = np.array([84, 52, 30]), np.array([140, 94, 58])
    rgb = dark * (1 - t[..., None]) + light * t[..., None]
    return Image.fromarray(rgb.astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))


def rot(ax, deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    if ax == "x":
        return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
    if ax == "y":
        return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def project():
    """Esquinas de la tarjeta en la foto: cámara estenopeica, punto principal en el centro."""
    f = 26 / 43.27 * math.hypot(W, H)          # 26 mm equivalentes → píxeles
    R = rot("z", -7) @ rot("x", 30) @ rot("y", -14)
    t = np.array([4.0, 6.0, 118.0])             # mm
    w, h = CARD_MM
    pts = []
    for X, Y in [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]:
        p = R @ np.array([X, Y, 0.0]) + t
        pts.append((f * p[0] / p[2] + W / 2, f * p[1] / p[2] + H / 2))
    return pts


def homography(src, dst):
    """H tal que dst ~ H · src (4 pares de puntos)."""
    A, b = [], []
    for (x, y), (u, v) in zip(src, dst):
        A.append([x, y, 1, 0, 0, 0, -u * x, -u * y]); b.append(u)
        A.append([0, 0, 0, x, y, 1, -v * x, -v * y]); b.append(v)
    return np.append(np.linalg.solve(np.array(A, float), np.array(b, float)), 1).reshape(3, 3)


def main():
    corners = project()
    src = [(0, 0), (CW, 0), (CW, CH), (0, CH)]
    Hinv = homography(corners, src)             # PIL pide el mapeo foto → tarjeta
    coeffs = (Hinv / Hinv[2, 2]).flatten()[:8]
    flat = card()
    warped = flat.transform((W, H), Image.Transform.PERSPECTIVE, tuple(coeffs), Image.Resampling.BICUBIC)
    photo = table().convert("RGBA")
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    shadow.putalpha(warped.getchannel("A").point(lambda a: a * 0.55))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    photo.alpha_composite(shadow, (14, 22))
    photo.alpha_composite(warped)
    photo.convert("RGB").save(OUT, quality=90)
    print("Esquinas reales (px):", [(round(x), round(y)) for x, y in corners])
    print("Proporción real: %.4f" % (CARD_MM[0] / CARD_MM[1]))


if __name__ == "__main__":
    main()
