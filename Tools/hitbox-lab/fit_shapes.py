#!/usr/bin/env python3
"""Measure the outlines that decide a hit, straight from the art, and write them
into BennysGreatEscape/HitShapes.swift.

    python3 Tools/hitbox-lab/fit_shapes.py           # rewrite HitShapes.swift
    python3 Tools/hitbox-lab/fit_shapes.py --check   # fail if it no longer matches

Every outline starts from the box the game already gives that drawing: Benny's
body box with the pose's floor lift (see `DogArt.jumpLifts`), or a prop's solid.
So everything those boxes leave out on purpose stays out: his tail, the leading
8% given away at the front, the log's branch. Inside the box, the drawn pixels'
convex hull is found and the box is cut down along it: up to four straight cuts,
each the one that takes away the most empty air. Every cut runs along the
outside of the drawing, so an outline never loses a drawn pixel and never
reaches past its box. It can only take away hits in empty air, never add one.
Four cuts keep an outline to eight corners, the most a Box2D polygon may have.

Props are only cut on top. Their bottom is sunk in the turf, where Benny never
reaches, and a cut there would only make the numbers harder to read.

Rerun this after repainting a jump pose or a jump prop, or after changing any
box constant; the Linux gate fails until you do.

Standard library only.
"""
import argparse
import math
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from hitbox_source import APP, SourceError, imagesets, load_world  # noqa: E402

OUTPUT = 'HitShapes.swift'
ALPHA = 128           # a pixel at least half covered counts as drawn
CUTS = 4              # box (4 corners) + 4 cuts = at most 8 corners
MIN_CUT = 4.0         # px²: anything smaller isn't worth a corner
JUMP_PROPS = ['hedge', 'log', 'logStack', 'stump']   # the bush is already a disc

# Benny on the rocket in phase two: the serious pose, the one the lanes are
# played on (`AngerArt.serious`). Fitted in two pieces, the rocket and Benny
# riding it, so the air under his chin and over the rocket's tail stays out of
# both. The boxes leave out the flame and the speed lines behind it, his tail,
# and the tips of the fins. Pixels of that canvas, y down, as they read off the
# drawing: (left, top, right, bottom).
FLIER_IMAGE = 'benny_serious'
FLIER_BOXES = [
    ('rocket', (228, 232, 662, 402)),
    ('rider', (262, 36, 628, 250)),
]


# --- Reading the art ----------------------------------------------------------

def read_alpha(path):
    """(width, height, rows): the alpha of an 8-bit RGBA, non-interlaced PNG.

    Only the alpha bytes are unfiltered. PNG filters work channel by channel,
    each byte against the same channel of its neighbours, so alpha can be
    recovered on its own at a quarter of the work.
    """
    with open(path, 'rb') as fh:
        data = fh.read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise SourceError(f'{path} is not a PNG')
    pos, chunks, width, height = 8, [], 0, 0
    while pos < len(data):
        n, kind = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if kind == b'IHDR':
            width, height, depth, colour, _, _, interlace = struct.unpack('>IIBBBBB', body)
            if (depth, colour, interlace) != (8, 6, 0):
                raise SourceError(f'{path}: expected 8-bit RGBA without interlacing')
        elif kind == b'IDAT':
            chunks.append(body)
        elif kind == b'IEND':
            break
        pos += 12 + n
    raw = zlib.decompress(b''.join(chunks))
    stride = width * 4 + 1
    prev = [0] * width
    rows = []
    for y in range(height):
        kind = raw[y * stride]
        line = raw[y * stride + 1 + 3:(y + 1) * stride:4]   # the filtered alpha bytes
        out = [0] * width
        left = 0
        for x in range(width):
            v = line[x]
            up = prev[x]
            if kind == 1:
                v += left
            elif kind == 2:
                v += up
            elif kind == 3:
                v += (left + up) >> 1
            elif kind == 4:
                upleft = prev[x - 1] if x else 0
                p = left + up - upleft
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - upleft)
                v += left if pa <= pb and pa <= pc else (up if pb <= pc else upleft)
            left = v & 0xFF
            out[x] = left
        rows.append(out)
        prev = out
    return width, height, rows


def image_path(root, name):
    folder = imagesets(root).get(name)
    pngs = sorted(f for f in os.listdir(folder) if f.endswith('.png')) if folder else []
    if not pngs:
        raise SourceError(f'no PNG for image {name}')
    return os.path.join(folder, pngs[0])


# --- Geometry (pixels, y up from the canvas's bottom edge) ----------------------

def cross(o, a, b):
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def convex_hull(points):
    """Counter-clockwise, no repeated or collinear points (Andrew's monotone chain)."""
    pts = sorted(set(points))
    if len(pts) < 3:
        return pts
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def area(poly):
    return 0.5 * sum(poly[i][0] * poly[i - 1][1] - poly[i - 1][0] * poly[i][1]
                     for i in range(len(poly))) * -1


def clip(poly, a, b):
    """The part of convex `poly` on the left of the line a→b."""
    def side(p):
        return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
    out = []
    for i in range(len(poly)):
        p, q = poly[i], poly[(i + 1) % len(poly)]
        sp, sq = side(p), side(q)
        if sp >= 0:
            out.append(p)
        if (sp >= 0) != (sq >= 0):
            t = sp / (sp - sq)
            out.append((p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])))
    tidy = []
    for p in out:
        if not tidy or abs(p[0] - tidy[-1][0]) + abs(p[1] - tidy[-1][1]) > 1e-9:
            tidy.append(p)
    if len(tidy) > 1 and abs(tidy[0][0] - tidy[-1][0]) + abs(tidy[0][1] - tidy[-1][1]) < 1e-9:
        tidy.pop()
    return tidy


def drawn_hull(alpha, height, box):
    """Hull of every drawn pixel inside `box`, each pixel clipped to the box.

    A column's lowest and highest drawn pixel are all the hull can use, so only
    those two are kept.
    """
    x0, y0, x1, y1 = box
    first_row = max(0, math.floor(height - y1))
    last_row = min(height - 1, math.ceil(height - y0) - 1)
    points = []
    for c in range(max(0, math.floor(x0)), min(len(alpha[0]), math.ceil(x1))):
        hits = [r for r in range(first_row, last_row + 1) if alpha[r][c] >= ALPHA]
        if not hits:
            continue
        xa, xb = max(c, x0), min(c + 1, x1)
        top = min(height - hits[0], y1)
        bottom = max(height - hits[-1] - 1, y0)
        points += [(xa, top), (xb, top), (xa, bottom), (xb, bottom)]
    if len(points) < 3:
        raise SourceError('nothing drawn inside the box')
    return convex_hull(points)


def cut_down(box, hull, top_only):
    x0, y0, x1, y1 = box
    poly = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    for _ in range(CUTS):
        best, kept = MIN_CUT, None
        for i in range(len(hull)):
            a, b = hull[i], hull[(i + 1) % len(hull)]
            # Counter-clockwise, a side running leftwards faces up.
            if top_only and not (a[0] - b[0]) > 0.15 * math.hypot(b[0] - a[0], b[1] - a[1]):
                continue
            q = clip(poly, a, b)
            if area(poly) - area(q) > best:
                best, kept = area(poly) - area(q), q
        if kept is None:
            break
        poly = kept
    # Start from the lowest corner, then the leftmost of those, for a stable file.
    start = min(range(len(poly)), key=lambda i: (round(poly[i][1], 6), round(poly[i][0], 6)))
    return poly[start:] + poly[:start]


# --- The outlines -----------------------------------------------------------------

def fit(root):
    """{'jump': [(points, removed fraction), ...], prop name: (points, removed)}.

    Points are fractions, as `HitShapes` stores them.
    """
    world = load_world(root, shapes=False)
    c = world.const
    give = c('DogArt.forgivenessFraction')
    wf, hf, off = c('DogArt.bodyWidthFraction'), c('DogArt.bodyHeightFraction'), c('DogArt.bodyOffsetXFraction')
    ground = c('DogArt.groundLineFraction')
    out = {'jump': []}
    for i, lift in enumerate(c('DogArt.jumpLifts')):
        w, h, alpha = read_alpha(image_path(root, f'benny_jump_{i}'))
        # makeDogPhysics' box in pixels, y up from the canvas's bottom edge,
        # which sits groundLineFraction below the paw line.
        box = ((off - wf / 2) * w + w / 2, (lift + ground) * h,
               (off + wf / 2 - give) * w + w / 2, (hf + ground) * h)
        poly = cut_down(box, drawn_hull(alpha, h, box), top_only=False)
        removed = 1 - area(poly) / ((box[2] - box[0]) * (box[3] - box[1]))
        out['jump'].append(([((x - w / 2) / w, y / h - ground) for x, y in poly], removed))
    for name in JUMP_PROPS:
        piece = world.pieces[name]
        if piece.shape != 'box':
            raise SourceError(f'ObstacleArt.{name} is no longer a box')
        w, h, alpha = read_alpha(image_path(root, piece.image))
        s = piece.solid
        box = ((piece.offset_x - s['width'] / 2) * w + w / 2, s['base'] * h,
               (piece.offset_x + s['width'] / 2) * w + w / 2, (s['base'] + s['height']) * h)
        poly = cut_down(box, drawn_hull(alpha, h, box), top_only=True)
        removed = 1 - area(poly) / ((box[2] - box[0]) * (box[3] - box[1]))
        out[name] = ([((x - w / 2) / w, y / h) for x, y in poly], removed)
    w, h, alpha = read_alpha(image_path(root, FLIER_IMAGE))
    out['flier'] = []
    for name, (left, top, right, bottom) in FLIER_BOXES:
        box = (left, h - bottom, right, h - top)
        poly = cut_down(box, drawn_hull(alpha, h, box), top_only=False)
        removed = 1 - area(poly) / ((box[2] - box[0]) * (box[3] - box[1]))
        out['flier'].append((name, [(x / w, y / h) for x, y in poly], removed))
    return out


def number(v):
    v = round(v, 4) + 0.0          # no "-0.0000"
    return f'{v:.4f}'


def flat(points):
    return ', '.join(f'{number(x)}, {number(y)}' for x, y in points)


def swift(shapes):
    lines = [
        '//',
        '//  HitShapes.swift',
        "//  Benny's Great Escape",
        '//',
        '//  GENERATED by Tools/hitbox-lab/fit_shapes.py from the art and the box',
        '//  constants. Do not edit by hand: rerun the script after repainting a jump',
        '//  pose or a jump prop, or changing a box. The Linux gate checks it is current.',
        '//',
        '',
        'import CoreGraphics',
        '',
        'extension GameScene {',
        '',
        '    /// The outlines that decide a hit: each collision box the game already',
        '    /// had, cut down to the drawing inside it.',
        '    ///',
        '    /// A box\'s corners were often empty air. A landing pose tucks the hind',
        '    /// legs under him and a stump\'s top is an ellipse, so two such corners',
        '    /// could meet with the drawings a visible 15pt apart and still end the',
        '    /// run. Each outline is the box with up to four straight cuts along the',
        '    /// drawing\'s convex hull: it never loses a drawn pixel and never reaches',
        '    /// past its box, so it only ever takes away hits in empty air.',
        '    ///',
        '    /// Flat x, y lists, counter-clockwise, so `hitbox_source.py` can read them',
        '    /// as well as the game.',
        '    enum HitShapes {',
        '',
        '        /// One per jump pose, `jump_0` first: fractions of `Layout.dogSize`,',
        '        /// x forward from Benny\'s centre and y up from his paw line. Cut from',
        '        /// his body box with that pose\'s floor lift and the forgiveness taken',
        '        /// off the front, as `makeDogPhysics` builds it.',
        '        static let jump: [[CGFloat]] = [',
    ]
    for i, (points, removed) in enumerate(shapes['jump']):
        lines.append(f'            [{flat(points)}],')
        lines.append(f'            // jump_{i}: {len(points)} corners, {removed * 100:.0f}% of the box was empty air')
    lines += [
        '        ]',
        '',
        '        // Jump props: fractions of the drawing\'s own size, x from its centre',
        '        // and y up from its foot. Cut on top only; the bottom is in the turf.',
    ]
    for name in JUMP_PROPS:
        points, removed = shapes[name]
        lines.append(f'        // {name}: {len(points)} corners, {removed * 100:.0f}% of the solid was empty air')
        lines.append(f'        static let {name}: [CGFloat] = [{flat(points)}]')
    lines += [
        '',
        '        /// Benny on the rocket in phase two, the serious pose: fractions of its',
        '        /// canvas, x from the left edge and y up from the bottom. Two pieces,',
        '        /// the rocket and the rider, fitted apart so the air between them stays',
        '        /// out. The flame, the speed lines, his tail and the fin tips are left',
        '        /// out of the boxes they were cut from.',
        '        static let flier: [[CGFloat]] = [',
    ]
    for name, points, removed in shapes['flier']:
        lines.append(f'            [{flat(points)}],')
        lines.append(f'            // {name}: {len(points)} corners, {removed * 100:.0f}% of the box was empty air')
    lines += ['        ]', '    }', '}', '']
    return '\n'.join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--check', action='store_true', help='fail if HitShapes.swift is out of date')
    ap.add_argument('--root', default=os.path.join(HERE, '..', '..'))
    args = ap.parse_args()
    root = os.path.abspath(args.root)
    text = swift(fit(root))
    path = os.path.join(root, APP, OUTPUT)
    if args.check:
        current = open(path).read() if os.path.exists(path) else ''
        if current != text:
            print(f'{APP}/{OUTPUT} is out of date: run python3 Tools/hitbox-lab/fit_shapes.py')
            return 1
        print(f'{APP}/{OUTPUT} matches the art')
        return 0
    with open(path, 'w') as fh:
        fh.write(text)
    print(f'wrote {APP}/{OUTPUT}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
