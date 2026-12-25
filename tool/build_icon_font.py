"""Builds assets/fonts/LumenIcons.ttf: the icons Lucide does not have.

They are the RN app's own ones (src/theme/icons.ts, WelcomeScreenIcons.tsx) and the
filled star. A font, so that they are an IconData like all others: see
lib/widgets/lumen_icons.dart, whose code points are the ones below.

    pip install fonttools skia-pathops
    python tool/build_icon_font.py <flutter sdk>/bin/cache/artifacts/material_fonts/roboto-bold.ttf
"""
import sys
from pathlib import Path

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont

UNITS = 960
OUT = Path(__file__).parent.parent / 'assets' / 'fonts' / 'LumenIcons.ttf'

STAR = ('M12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 '
        '8.91 8.26z')
GITHUB = [
    'M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4',
    'M9 18c-4.51 2-5-2-7-2',
]
TELEGRAM = 'M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z'
TV = 'M48,36V6H0v30h19v3h-7.414l-3,3h30.828l-3-3H29v-3H48z M2,8h44v26H2V8z M27,39h-6v-3h6V39z'
PHONE = [
    'M 87.39767,9.92413 C 84.964188,7.4063332 81.598105,6.0065504 78.09687,6.0564 h -62.609 C 11.98668,6.0068938 8.6207066,7.4066206 6.187,9.92413 3.6691422,12.358354 2.2694004,15.725035 2.31928,19.22683 v 89.54973 c -0.049838,3.50068 1.3499804,6.86617 3.86772,9.2989 2.4331849,2.51823 5.79946,3.91809 9.30079,3.86772 h 57.72064 c -2.324542,-2.35993 -3.616461,-5.54658 -3.59158,-8.859 v 0.37546 h -54.129 C 12.613526,113.44 10.288567,111.11417 10.27,108.23984 v -89.013 c 0.01676,-2.87509 2.342757,-5.201983 5.21784,-5.21984 h 62.609 c 2.87509,0.01857 5.201227,2.34472 5.21979,5.21981 V 40.066 h 7.95062 V 19.22683 c 0.04829,-3.50186 -1.351965,-6.868162 -3.86958,-9.3027 z',
    'M 123.0772,46.57227 c -1.63718,-1.694386 -3.90212,-2.636369 -6.258,-2.60268 H 82.38123 c -4.887976,0.01391 -8.847007,3.972944 -8.86092,8.86092 v 60.25334 c 0.01401,4.88775 3.973172,8.84639 8.86092,8.85975 H 116.819 c 4.88775,-0.0136 8.84697,-3.972 8.86169,-8.85975 V 52.8307 c 0.0326,-2.355956 -0.90953,-4.620719 -2.60349,-6.25843 z m -2.7461,65.42223 c -0.0124,1.93457 -1.57753,3.49984 -3.5121,3.5125 H 82.38125 c -1.934296,-0.0132 -3.499001,-1.57819 -3.51185,-3.51249 V 52.83074 c 0.01329,-1.934045 1.577806,-3.498657 3.51185,-3.51206 H 116.819 c 1.93434,0.01279 3.49927,1.577725 3.51206,3.51206 z',
]
# The letters of the closed caption badge.
CC = ['M10 9.17a3 3 0 1 0 0 5.66', 'M17 9.17a3 3 0 1 0 0 5.66']
# Bars of nearly the same height: loudness that has been evened out. (centre, half height)
BARS = [(6, 3), (10, 4.25), (14, 4.25), (18, 3)]


def path(*sources, transform=(1, 0, 0, 1, 0, 0)):
    result = pathops.Path()
    for source in sources:
        parse_path(source, TransformPen(result.getPen(glyphSet=None), transform))
    return result


def stroke(source, width=2):
    source.stroke(width, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
    source.convertConicsToQuads(0.002)
    return source


def union(*paths):
    result = paths[0]
    for shape in paths[1:]:
        result = pathops.op(result, shape, pathops.PathOp.UNION)
    return result


def cut(shape, holes):
    return pathops.op(shape, holes, pathops.PathOp.DIFFERENCE)


def rect(x, y, width, height, r):
    w, h = width - 2 * r, height - 2 * r
    return path(f'M{x + r} {y}h{w}a{r} {r} 0 0 1 {r} {r}v{h}a{r} {r} 0 0 1 {-r} {r}'
                f'h{-w}a{r} {r} 0 0 1 {-r} {-r}v{-h}a{r} {r} 0 0 1 {r} {-r}z')


def letters(font_file, text, size, baseline):
    """The outlines of a text centred in the 24 unit box."""
    font = TTFont(font_file)
    glyphs, cmap, scale = font.getGlyphSet(), font.getBestCmap(), size / font['head'].unitsPerEm
    names = [cmap[ord(c)] for c in text]
    x = 12 - sum(glyphs[n].width for n in names) * scale / 2
    result = pathops.Path()
    for name in names:
        pen = TransformPen(result.getPen(glyphSet=None), (scale, 0, 0, -scale, x, baseline))
        glyphs[name].draw(pen)
        x += glyphs[name].width * scale
    return result


def icons(roboto):
    """In the 24 unit box of Lucide, y down."""
    outline = stroke(rect(2, 5, 20, 14, 2))
    # A filled badge is as large as the outlined one, whose line lies half outside.
    badge = rect(1, 4, 22, 16, 3)
    afr = letters(roboto, 'AFR', 8, 14.9)
    bars = union(*[rect(x - 1, 12 - half, 2, half * 2, 1) for x, half in BARS])
    return {
        'star_filled': union(path(STAR), stroke(path(STAR))),
        'closed_caption_filled': cut(badge, union(*[stroke(path(c)) for c in CC])),
        'afr': union(outline, afr),
        'afr_filled': cut(badge, afr),
        'volume_levelled': union(outline, bars),
        'volume_levelled_filled': cut(badge, bars),
        'github': union(*[stroke(path(p)) for p in GITHUB]),
        'telegram': path(TELEGRAM, transform=(11 / 12, 0, 0, 11 / 12, 1, 1)),
        'tv': path(TV, transform=(0.5, 0, 0, 0.5, 0, 0)),
        'phone': path(*PHONE, transform=(24 / 128, 0, 0, 24 / 128, 0, 0)),
    }


def glyph(shape):
    shape.simplify(fix_winding=True, clockwise=True)
    pen = TTGlyphPen(None)
    scale = UNITS / 24
    shape.draw(TransformPen(Cu2QuPen(pen, 0.5), (scale, 0, 0, -scale, 0, UNITS)))
    return pen.glyph()


def main(roboto):
    glyphs = {name: glyph(shape) for name, shape in icons(roboto).items()}
    names = ['.notdef', *glyphs]
    font = FontBuilder(UNITS, isTTF=True)
    font.setupGlyphOrder(names)
    font.setupCharacterMap({0xE000 + i: name for i, name in enumerate(glyphs)})
    font.setupGlyf({'.notdef': TTGlyphPen(None).glyph(), **glyphs})
    font.setupHorizontalMetrics({n: (UNITS, getattr(font.font['glyf'][n], 'xMin', 0)) for n in names})
    font.setupHorizontalHeader(ascent=UNITS, descent=0)
    font.setupNameTable({'familyName': 'LumenIcons', 'styleName': 'Regular'})
    font.setupOS2(sTypoAscender=UNITS, sTypoDescender=0, usWinAscent=UNITS, usWinDescent=0)
    font.setupPost()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    font.save(OUT)


main(sys.argv[1])
