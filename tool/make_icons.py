"""Makes the launcher icons, the icon shown in the app and the Android TV banner from tool/icon.

Needs Pillow and numpy. Run from the project folder:  python tool/make_icons.py
"""

from pathlib import Path
from shutil import copyfile

import numpy as np
from PIL import Image, ImageDraw

SOURCE = Path('tool/icon')
RES = Path('android/app/src/main/res')
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}

# An adaptive icon is 108 dp, of which launchers show a shape within the middle 72 dp and
# always at least the middle circle of 66 dp.
CANVAS = 108
# Of the circle around the logo, whose corners are rounded.
LOGO = 52
# Before Android 8: 48 dp, the plate leaving room for its edge.
LEGACY = 48
LEGACY_PLATE = 44
# The radius of a plate's corners, of its side.
CORNER = 0.23


def cut_out(image: Image.Image) -> tuple[Image.Image, tuple[int, int, int]]:
    """The logo without its background, which is one colour, and that colour."""
    pixels = np.asarray(image.convert('RGB')).astype(float)
    background = np.median(pixels[20:200, 20:-20].reshape(-1, 3), axis=0)
    distance = np.abs(pixels - background).max(axis=2)
    # The logo is much brighter everywhere; only its smoothed edge is in between.
    alpha = np.clip((distance - 12) / 100, 0, 1)
    # Such a pixel is a mix of both: take the background out again.
    a = np.maximum(alpha, 1e-3)[..., None]
    logo = np.where(alpha[..., None] > 0, (pixels - background * (1 - a)) / a, 0)
    rgba = np.dstack([np.clip(logo, 0, 255), alpha * 255]).round().astype(np.uint8)
    return Image.fromarray(rgba, 'RGBA'), tuple(int(round(c)) for c in background)


def enclosing_circle(logo: Image.Image) -> tuple[float, float, float]:
    """Centre and radius of the smallest circle around the logo (Badoiu-Clarkson)."""
    inside = np.asarray(logo)[..., 3] > 128
    # The ends of every row are enough.
    rows = np.nonzero(inside.any(axis=1))[0]
    ends = [inside[rows].argmax(axis=1), inside.shape[1] - 1 - inside[rows, ::-1].argmax(axis=1)]
    points = np.column_stack([np.concatenate(ends), np.concatenate([rows, rows])]).astype(float)
    centre = points.mean(axis=0)
    for i in range(1, 2000):
        centre += (points[np.argmax(((points - centre) ** 2).sum(axis=1))] - centre) / (i + 1)
    return centre[0], centre[1], np.sqrt(((points - centre) ** 2).sum(axis=1)).max()


def place(logo: Image.Image, canvas: int, diameter: float) -> Image.Image:
    """The logo on a transparent square of [canvas] px, its circle being [diameter] px."""
    x, y, radius = enclosing_circle(logo)
    left, top, right, bottom = logo.getbbox()
    # Between the middle of the circle and that of the box: a triangle centred by either
    # looks shifted.
    x = (x + (left + right) / 2) / 2
    y = (y + (top + bottom) / 2) / 2
    half = canvas * radius / diameter
    box = [round(x - half), round(y - half), round(x + half), round(y + half)]
    size = box[2] - box[0]
    square = Image.new('RGBA', (size, size))
    square.paste(logo, (-box[0], -box[1]))
    # Premultiplied, so the transparent pixels don't darken the edge.
    return square.convert('RGBa').resize((canvas, canvas), Image.LANCZOS).convert('RGBA')


def plate(logo: Image.Image, background: tuple[int, int, int], size: int, part: float) -> Image.Image:
    """The logo on a rounded square taking up [part] of [size] px."""
    big = size * 8
    margin = big * (1 - part) / 2
    mask = Image.new('L', (big, big))
    ImageDraw.Draw(mask).rounded_rectangle(
        (margin, margin, big - margin - 1, big - margin - 1), big * part * CORNER, fill=255)
    image = Image.new('RGBA', (size, size), (*background, 255))
    image.alpha_composite(place(logo, size, size * part * LOGO / 72))
    image.putalpha(mask.resize((size, size), Image.LANCZOS))
    return image


def save(image: Image.Image, folder: str, name: str) -> None:
    path = RES / folder / name
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, optimize=True)


def main() -> None:
    logo, background = cut_out(Image.open(SOURCE / 'icon.png'))
    for density, scale in DENSITIES.items():
        foreground = place(logo, round(CANVAS * scale), LOGO * scale)
        save(foreground, f'mipmap-{density}', 'ic_launcher_foreground.png')

        # Android 13 "themed icons": only the shape, the system gives it a colour.
        shape = Image.new('RGBA', foreground.size, (255, 255, 255, 0))
        shape.putalpha(foreground.getchannel('A'))
        save(shape, f'mipmap-{density}', 'ic_launcher_monochrome.png')

        save(plate(logo, background, round(LEGACY * scale), LEGACY_PLATE / LEGACY),
             f'mipmap-{density}', 'ic_launcher.png')

    plate(logo, background, 288, 1).save('assets/images/app-icon-all.png', optimize=True)

    colour = '#%02X%02X%02X' % background
    (RES / 'values' / 'ic_launcher_background.xml').write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<!-- Made by tool/make_icons.py -->\n<resources>\n'
        f'    <color name="ic_launcher_background">{colour}</color>\n</resources>\n')

    # 160 x 90 dp, as Android TV wants it.
    for density, size in {'xhdpi': '320x180', 'xxxhdpi': '640x360'}.items():
        folder = RES / f'drawable-{density}'
        folder.mkdir(exist_ok=True)
        copyfile(SOURCE / f'banner_{size}.png', folder / 'banner.png')


if __name__ == '__main__':
    main()
