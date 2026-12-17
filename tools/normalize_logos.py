#!/usr/bin/env python3
"""Deja todos los logos de rally con el mismo estándar para la pantalla de carga (17-dic-2026, el usuario: «que todos
los carteles de rally tengan el mismo tamaño y resolución, como el de Suecia»). MARK:logo-standard

- Recorta los márgenes transparentes (o del color de fondo liso en los JPG/PNG sin transparencia).
- Lo escala con Lanczos para que el lado largo mida LONG px (los pequeños se agrandan y se les da un poco de nitidez).
- Lo guarda como PNG con transparencia: el juego no carga WebP (GBitmap) y el JPG no deja fondo transparente.

El tamaño en pantalla lo iguala LoadScreen.vue por superficie (MARK:logo-area), así que aquí basta con que la imagen
no tenga márgenes y tenga resolución de sobra.

Uso: tools/normalize_logos.py archivo_entrada [archivo_salida]   (sin salida: sobrescribe con .png al lado)
"""
import sys
from pathlib import Path
from PIL import Image, ImageChops, ImageFilter

LONG = 1600      # lado largo final
MAX_UP = 6.0     # como mucho se agranda 6 veces


def trim(im):
    rgba = im.convert("RGBA")
    a = rgba.getchannel("A")
    if a.getextrema()[0] < 250:                      # tiene transparencia: se recorta por el alfa
        box = a.point(lambda v: 255 if v > 8 else 0).getbbox()
    else:                                            # sin transparencia: por el color de la esquina, si es liso
        bg = Image.new("RGB", rgba.size, rgba.getpixel((0, 0))[:3])
        diff = ImageChops.difference(rgba.convert("RGB"), bg).convert("L").point(lambda v: 255 if v > 18 else 0)
        box = diff.getbbox()
    if box:
        pad = max(2, round(max(rgba.size) * 0.01))
        box = (max(0, box[0] - pad), max(0, box[1] - pad), min(rgba.width, box[2] + pad), min(rgba.height, box[3] + pad))
        rgba = rgba.crop(box)
    return rgba


def normalize(src, dst):
    im = trim(Image.open(src))
    k = min(MAX_UP, LONG / max(im.size))
    if abs(k - 1) > 0.02:
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        if k > 1.5:                                  # agrandado: algo de nitidez para que no quede blando
            rgb, a = im.convert("RGB"), im.getchannel("A")
            rgb = rgb.filter(ImageFilter.UnsharpMask(radius=1.6, percent=70, threshold=2))
            im = Image.merge("RGBA", (*rgb.split(), a))
    im.save(dst, "PNG")
    return im.size


if __name__ == "__main__":
    src = Path(sys.argv[1])
    dst = Path(sys.argv[2]) if len(sys.argv) > 2 else src.with_suffix(".png")
    print(dst, normalize(src, dst))
