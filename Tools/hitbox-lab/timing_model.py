"""How much timing each obstacle gives, worked out from the source alone.

A model of one jump or slide against one obstacle, built only from the numbers
`hitbox_source` reads: the jump arc, the pose each moment of the arc is drawn
in, that pose's hit outline (`HitShapes.jump`, or its box lift where there is
none), and the obstacle's outline or solid at the height the game would solve
for it. The arc is stepped the way Box2D steps it at the lab's 60 Hz, but hits
are looked for between frames as well as at them, so its window edges sit up to
a frame's travel from what the Hitbox Lab measures on a simulator, most within
2pt; what it is for is noticing when a change to the source moves them.

Distances are the obstacle's centre ahead of Benny's centre at the moment he
jumps or slides, in points, as the lab uses them.

Standard library only.
"""
import math
from dataclasses import dataclass

DT = 1 / 2000          # seconds between samples inside an overlap
# How often GameScene.clearanceWindow looks at a jump: a millisecond, fine
# enough that sampling costs well under a point of window.
GAME_STEP = 1 / 1000
# How far the drawing runs behind the physics (Layout.poseLag) and the step
# Box2D flies the jump in (Layout.physicsStep) are the game's own constants,
# read from the source like the rest; see their notes in GameLayout.swift.
# Stepping the arc took the model's far window edges from 4 to 8pt beyond the
# lab's to within 2 (Dec 2026 sweeps of the outlines).


class Convex:
    """A convex outline, counter-clockwise, as `HitTest` takes them: points
    plus its own extent along each of its sides' outward normals, so a moved
    copy can be tested with a few additions."""

    def __init__(self, points):
        self.points = [tuple(p) for p in points]
        xs = [p[0] for p in self.points]
        ys = [p[1] for p in self.points]
        self.left, self.right, self.bottom, self.top = min(xs), max(xs), min(ys), max(ys)
        self.normals = []
        n = len(self.points)
        for i in range(n):
            (ax, ay), (bx, by) = self.points[i], self.points[(i + 1) % n]
            length = math.hypot(bx - ax, by - ay)
            if length > 0:
                self.normals.append(((by - ay) / length, -(bx - ax) / length))
        self._axes = {}

    @classmethod
    def box(cls, left, bottom, right, top):
        return cls([(left, bottom), (right, bottom), (right, top), (left, top)])

    def extent(self, nx, ny):
        d = [x * nx + y * ny for x, y in self.points]
        return min(d), max(d)

    def axes_with(self, other):
        """Every separating axis to try against `other`, with both extents.
        Cached by identity, holding `other` so its id can't be reused."""
        held = self._axes.get(id(other))
        if held is None or held[0] is not other:
            held = (other, [(nx, ny) + self.extent(nx, ny) + other.extent(nx, ny)
                            for nx, ny in self.normals + other.normals])
            self._axes[id(other)] = held
        return held[1]


def convex_overlap(a, ax, ay, b, bx, by):
    """Whether `a` moved by (ax, ay) overlaps `b` moved by (bx, by). Touching
    does not count, as in HitTest.overlaps."""
    if a.right + ax <= b.left + bx or b.right + bx <= a.left + ax:
        return False
    if a.top + ay <= b.bottom + by or b.top + by <= a.bottom + ay:
        return False
    dx, dy = bx - ax, by - ay
    for nx, ny, alo, ahi, blo, bhi in a.axes_with(b):
        shift = dx * nx + dy * ny
        if bhi + shift <= alo or ahi <= blo + shift:
            return False
    return True


def convex_disc_overlap(a, ax, ay, cx, cy, radius):
    """Whether `a` moved by (ax, ay) overlaps a disc."""
    px, py = cx - ax, cy - ay
    pts = a.points
    inside, nearest = True, math.inf
    for i in range(len(pts)):
        (x0, y0), (x1, y1) = pts[i], pts[(i + 1) % len(pts)]
        ex, ey = x1 - x0, y1 - y0
        if ex * (py - y0) - ey * (px - x0) < 0:
            inside = False
        length2 = ex * ex + ey * ey
        t = min(max(((px - x0) * ex + (py - y0) * ey) / length2, 0.0), 1.0) if length2 else 0.0
        nearest = min(nearest, math.hypot(px - (x0 + t * ex), py - (y0 + t * ey)))
    return inside or nearest < radius


def crown(cx, cy, radius, foot, sides=48):
    """A disc's outline above `foot`, counter-clockwise round the arc from where
    it leaves the foot to where it comes back: ObstacleArt.Piece.crown."""
    lift = max(-1.0, min(1.0, (foot - cy) / radius))
    start = math.asin(lift)
    end = math.pi - start
    return [(cx + radius * math.cos(start + (end - start) * i / sides),
             cy + radius * math.sin(start + (end - start) * i / sides)) for i in range(sides + 1)]


def lengthened(points, a, b, extra):
    """`points` drawn `extra` longer through the band a..b:
    ObstacleArt.Piece.lengthened. Callers take the hull."""
    if b <= a or not points:
        return list(points)
    scale = (b - a + extra) / (b - a)

    def moved(x):
        if x <= a:
            return x - extra / 2
        if x >= b:
            return x + extra / 2
        return a - extra / 2 + (x - a) * scale

    out = []
    for i, p in enumerate(points):
        q = points[(i + 1) % len(points)]
        out.append(p)
        cuts = []
        for c in (a, b):
            if (p[0] - c) * (q[0] - c) < 0:
                t = (c - p[0]) / (q[0] - p[0])
                cuts.append((t, (c, p[1] + t * (q[1] - p[1]))))
        out += [pt for _, pt in sorted(cuts)]
    return [(moved(x), y) for x, y in out]


def hull(points):
    """The convex outline round `points`, counter-clockwise, as HitTest.hull."""
    pts = sorted(points)
    if len(pts) <= 2:
        return pts

    def turn(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and turn(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and turn(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def difference(a, b):
    """HitTest.difference: the outline of every p - q, p in `a` and q in `b`."""
    return hull([(px - qx, py - qy) for px, py in a for qx, qy in b])


def chord(poly, y):
    """HitTest.chord: where the line at height `y` crosses `poly`, or None."""
    lo, hi = math.inf, -math.inf
    n = len(poly)
    for i in range(n):
        (px, py), (qx, qy) = poly[i], poly[(i + 1) % n]
        if min(py, qy) <= y <= max(py, qy):
            if py == qy:
                lo, hi = min(lo, px, qx), max(hi, px, qx)
            else:
                x = px + (y - py) * (qx - px) / (qy - py)
                lo, hi = min(lo, x), max(hi, x)
    return (lo, hi) if lo <= hi else None


def chord_grown(poly, radius, y):
    """HitTest.chord(of:grownBy:at:): the same for `poly` grown by `radius`."""
    lo, hi = math.inf, -math.inf
    n = len(poly)
    for i in range(n):
        (px, py), (qx, qy) = poly[i], poly[(i + 1) % n]
        dy = y - py
        if abs(dy) <= radius:
            half = math.sqrt(radius * radius - dy * dy)
            lo, hi = min(lo, px - half), max(hi, px + half)
        ex, ey = qx - px, qy - py
        length = math.sqrt(ex * ex + ey * ey)
        if length <= 0:
            continue
        nx, ny = ey / length * radius, -ex / length * radius
        ax, ay, bx, by = px + nx, py + ny, qx + nx, qy + ny
        if min(ay, by) <= y <= max(ay, by):
            if ay == by:
                lo, hi = min(lo, ax, bx), max(hi, ax, bx)
            else:
                x = ax + (y - ay) * (bx - ax) / (by - ay)
                lo, hi = min(lo, x), max(hi, x)
    return (lo, hi) if lo <= hi else None


@dataclass
class Window:
    lo: float          # nearest lead that clears
    hi: float          # furthest lead that clears
    speed: float

    @property
    def width(self):
        return self.hi - self.lo

    @property
    def ms(self):
        return 1000 * self.width / self.speed


class Model:
    def __init__(self, world):
        self.w = world
        c = world.const
        self.g = world.gravity
        self.v = world.launch
        self.air = world.airtime
        dog_w, dog_h = world.dog_size
        self.dog_w, self.dog_h = dog_w, dog_h
        give = c('DogArt.forgivenessFraction')

        def box(width_f, height_f, offset_f):
            width = dog_w * (width_f - give)
            centre = dog_w * (offset_f - give / 2)
            return centre - width / 2, centre + width / 2, dog_h * height_f
        # Standing and ducked boxes, as makeDogPhysics builds them: x span
        # relative to Benny's centre, and the top above the paw line.
        self.stand = box(c('DogArt.bodyWidthFraction'), c('DogArt.bodyHeightFraction'),
                         c('DogArt.bodyOffsetXFraction'))
        self.duck = box(c('DogArt.slideWidthFraction'), c('DogArt.slideHeightFraction'),
                        c('DogArt.slideOffsetXFraction'))
        self.lifts = c('DogArt.jumpLifts')
        self.lag = c('Layout.poseLag')
        self.step = c('Layout.physicsStep')
        # What a hit is judged against, per jump frame: against a jump prop the
        # fitted outline where HitShapes has one, the lifted box where it
        # doesn't; against a duck piece's plain box, always the lifted box; and
        # on the ground, running, the standing box. Relative to Benny's centre
        # and paw line.
        left, right, top = self.stand
        self.ground_shape = Convex.box(left, 0.0, right, top)
        outlines = world.consts.get('HitShapes.jump') or []
        self.pose_boxes = [Convex.box(left, lift * dog_h, right, top) for lift in self.lifts]
        self.pose_shapes = []
        for i, lifted in enumerate(self.pose_boxes):
            if i < len(outlines):
                flat = outlines[i]
                self.pose_shapes.append(Convex([(flat[k] * dog_w, flat[k + 1] * dog_h)
                                                for k in range(0, len(flat), 2)]))
            else:
                self.pose_shapes.append(lifted)
        weights = list(world.jump_weights)
        n = world.jump_frames
        shares = [weights[i] if i < len(weights) else 1 / n for i in range(n)]
        whole = sum(shares)
        self.frame_starts = [0.0]
        for s in shares:
            self.frame_starts.append(self.frame_starts[-1] + self.air * s / whole)

    # --- The jump ------------------------------------------------------------------

    def paw(self, t):
        """Height of his paw line t seconds into a jump, as Box2D steps it."""
        return max(0.0, self.v * t - 0.5 * self.g * t * (t + self.step))

    def frame(self, t):
        for i in range(len(self.frame_starts) - 1):
            if t < self.frame_starts[i + 1]:
                return i
        return len(self.frame_starts) - 2

    def lift(self, t):
        if t <= 0 or t >= self.air:
            return 0.0
        f = self.frame(max(0.0, t - self.lag))
        return self.lifts[f] if f < len(self.lifts) else 0.0

    def shape(self, t, plain=False):
        """What Benny is judged by at time t, relative to his centre and paw
        line: against a plain box (`plain`), his box whatever the pose."""
        if t <= 0 or t >= self.air:
            return self.ground_shape
        f = self.frame(max(0.0, t - self.lag))
        poses = self.pose_boxes if plain else self.pose_shapes
        return poses[f] if f < len(poses) else self.ground_shape

    # --- Obstacles -----------------------------------------------------------------

    def solve_height(self, piece, speed):
        """solvedHeight(_:at:): the height-only bisection, at the drawing's own
        aspect, against the same window (`game_window`)."""
        clearance = self.w.const('ObstacleArt.clearance')

        def slack(h):
            window = self.game_window(piece, h, speed)
            if window == 'clear':
                return math.inf
            if window == 'impossible':
                return -1.0
            return (window[1] - window[0]) / speed

        low, high = piece.low, piece.high
        if not slack(low) > clearance:
            return low, slack(low)
        if not slack(high) < clearance:
            return high, slack(high)
        for _ in range(24):
            mid = (low + high) / 2
            if slack(mid) > clearance:
                low = mid
            else:
                high = mid
        return low, slack(low)

    def solve_size(self, piece, speed):
        """solvedSize(_:at:) without the jitter: (height, stretch, slack,
        clamped). At a faster tier than the opening one the height goes only
        ObstacleArt.heightShare of the way to the height-only answer, and a
        second bisection finds the stretch — how many times its own aspect the
        drawing is drawn long — that makes up the rest."""
        tiers = self.w.const('ObstacleArt.sizeTiers')
        clearance = self.w.const('ObstacleArt.clearance')
        full, full_slack = self.solve_height(piece, speed)

        def held(h):
            return h <= piece.low + 1e-6 or h >= piece.high - 1e-6

        if speed <= tiers[0] or not piece.band or held(full):
            return full, 1.0, full_slack, held(full)
        opening, _ = self.solve_height(piece, tiers[0])
        if held(opening):
            return full, 1.0, full_slack, False
        height = opening + self.w.const('ObstacleArt.heightShare') * (full - opening)

        def slack(stretch):
            window = self.game_window(piece, height, speed, stretch)
            if window == 'clear':
                return math.inf
            if window == 'impossible':
                return -1.0
            return (window[1] - window[0]) / speed

        low, high = 1.0, self.w.const('ObstacleArt.maxStretch')
        if not slack(high) < clearance:
            return height, high, slack(high), True
        for _ in range(24):
            mid = (low + high) / 2
            if slack(mid) > clearance:
                low = mid
            else:
                high = mid
        return height, low, slack(low), False

    def game_window(self, piece, height, speed, stretch=1.0):
        """GameScene.clearanceWindow, step for step: the leads, as the
        obstacle's distance ahead when he jumps, that clear it — (near, far) —
        or 'clear' or 'impossible'.

        Each millisecond of the flight, the obstacle overlaps him over one
        stretch of ground: where the line at his height crosses the difference
        of the two shapes. That rules out a stretch of leads, and the window is
        the widest gap those stretches leave. `jump_window` finds the same edges
        a different way — bisecting on the lead, half a millisecond at a time —
        and the tests hold the two together."""
        solid = self.hit_solid(piece, height, stretch)
        plain = solid[0] == 'plain'
        if solid[0] in ('poly', 'plain'):
            its = solid[1].points

            def sweep(shape):
                gaps = difference(shape.points, its)
                return lambda y: chord(gaps, -y)
        else:
            _, cx, cy, radius = solid

            def sweep(shape):
                gaps = [(x - cx, y - cy) for x, y in shape.points]
                return lambda y: chord_grown(gaps, radius, -y)

        standing = sweep(self.ground_shape)
        poses = [sweep(shape) for shape in (self.pose_boxes if plain else self.pose_shapes)]
        starts = self.frame_starts
        ruled = []
        hit = standing(0.0)
        if hit:
            ruled.append(hit)
        pose, t = 0, GAME_STEP
        while t < self.air:
            shown = t - self.lag
            while pose < len(poses) - 1 and shown >= starts[pose + 1]:
                pose += 1
            paws = max(0.0, self.v * t - self.g * t * (t + self.step) / 2)
            hit = (poses[pose] if poses else standing)(paws)
            if hit:
                ruled.append((hit[0] + speed * t, hit[1] + speed * t))
            t += GAME_STEP
        hit = standing(0.0)
        if hit:
            ruled.append((hit[0] + speed * self.air, math.inf))
        if not ruled:
            return 'clear'
        ruled.sort(key=lambda r: r[0])
        reach, widest = ruled[0][1], None
        for lo, hi in ruled[1:]:
            if lo > reach and lo - reach > (widest[1] - widest[0] if widest else 0):
                widest = (reach, lo)
            reach = max(reach, hi)
        return widest if widest else 'impossible'

    def solid(self, piece, height):
        """The solid relative to the obstacle's centre and Benny's paw line."""
        width = height * piece.aspect
        cx = width * piece.offset_x
        under = piece.sink - self.w.const('Layout.dogPlantDepth')
        s = piece.solid
        if piece.shape == 'box':
            half = width * s['width'] / 2
            return ('box', cx - half, cx + half, height * s['base'] - under,
                    height * (s['base'] + s['height']) - under)
        return ('disc', cx, height * s['centre'] - under, height * s['radius'])

    def hit_solid(self, piece, height, stretch=1.0):
        """What a hit is judged against: the fitted outline where the piece has
        one (`ObstacleArt.Piece.outline`), otherwise its solid — drawn `stretch`
        times its own aspect long through its band, a disc so drawn becoming an
        outline round its crown (`ObstacleArt.Piece.outlinePoints`). Relative to
        the obstacle's centre and Benny's paw line. A box with no outline is
        'plain': the duck pieces', which the game holds Benny's box to rather
        than his drawing (`GameScene.obstacleUnderDog`)."""
        points = piece.outline_points()
        width = height * piece.aspect
        under = piece.sink - self.w.const('Layout.dogPlantDepth')
        extra = (stretch - 1) * width if piece.band else 0.0
        if extra <= 0.01:
            extra = 0.0
        if points:
            outline = [(x * width, y * height - under) for x, y in points]
        elif extra and piece.shape == 'disc':
            s = piece.solid
            outline = crown(width * piece.offset_x, height * s['centre'] - under, height * s['radius'], -under)
        else:
            solid = self.solid(piece, height)
            if solid[0] == 'box':
                return ('plain', Convex.box(solid[1], solid[3], solid[2], solid[4]))
            return solid
        if extra:
            outline = hull(lengthened(outline, piece.band[0] * width, piece.band[1] * width, extra))
        return ('poly', Convex(outline))

    @staticmethod
    def _hits(solid, ox, shape, y):
        """Benny's `shape` raised to paw height `y`, against `solid` moved `ox` ahead."""
        if solid[0] in ('poly', 'plain'):
            return convex_overlap(shape, 0.0, y, solid[1], ox, 0.0)
        _, cx, cy, rad = solid
        return convex_disc_overlap(shape, 0.0, y, cx + ox, cy, rad)

    @staticmethod
    def _overlaps(solid, ox, left, right, floor, top):
        if solid[0] == 'box':
            _, lo, hi, bottom, top_ = solid
            return lo + ox < right and hi + ox > left and bottom < top and top_ > floor
        _, cx, cy, rad = solid
        cx += ox
        nx = min(max(cx, left), right)
        ny = min(max(cy, floor), top)
        return (nx - cx) ** 2 + (ny - cy) ** 2 < rad * rad

    @staticmethod
    def _x_extent(solid):
        if solid[0] == 'box':
            return solid[1], solid[2]
        if solid[0] in ('poly', 'plain'):
            return solid[1].left, solid[1].right
        return solid[1] - solid[3], solid[1] + solid[3]

    def jump_hits(self, solid, speed, d):
        left, right, _ = self.stand
        lo, hi = self._x_extent(solid)
        # When the solid and the box can overlap sideways at all. Every outline
        # sits inside its box, so the box's reach bounds them all.
        t0 = max(0.0, (lo + d - right) / speed)
        t1 = (hi + d - left) / speed
        if t1 < 0:
            return False
        plain = solid[0] == 'plain'
        t = t0
        while t <= t1:
            if self._hits(solid, d - speed * t, self.shape(t, plain), self.paw(t)):
                return True
            t += DT
        return self._hits(solid, d - speed * t1, self.shape(t1, plain), self.paw(t1))

    def _edges(self, hits, start, stop, step):
        """Bisect the clear stretch around the first clear lead in [start, stop]."""
        d = start
        while d <= stop and hits(d):
            d += step
        if d > stop:
            return None
        seed = d

        def bisect(clear, hit):
            for _ in range(40):
                mid = (clear + hit) / 2
                if hits(mid):
                    hit = mid
                else:
                    clear = mid
            return clear
        lo = bisect(seed, seed - step) if seed > start else seed
        hi = seed + step
        while hi <= stop + 600 and not hits(hi):
            hi += step
        hi = bisect(hi - step, hi)
        return lo, hi

    def jump_window(self, piece, speed, height=None, stretch=1.0):
        if height is None:
            height, stretch, _, _ = self.solve_size(piece, speed)
        solid = self.hit_solid(piece, height, stretch)
        edges = self._edges(lambda d: self.jump_hits(solid, speed, d), -50, 600, 1.0)
        return None if edges is None else Window(edges[0], edges[1], speed)

    def slide_window(self, piece, speed):
        """A slide fired with the obstacle d ahead: ducked for slideDistance of
        ground, standing either side. Returns the window, or None if even the
        ducked box can't pass under."""
        height = piece.low
        solid = self.solid(piece, height)
        duration = self.w.const('Layout.slideDistance') / speed
        dl, dr, dtop = self.duck
        sl, sr, stop = self.stand
        if self._overlaps(solid, 0, dl, dr, 0, dtop) and solid[0] == 'box' and solid[3] < dtop:
            return None
        lo, hi = self._x_extent(solid)
        # Standing must not touch it before the slide, nor after it ends.
        earliest = sr - lo           # nearest lead: not yet under the standing box
        latest = sl - hi + speed * duration
        return Window(earliest, latest, speed)

    # --- Cliffs and spacing -----------------------------------------------------------

    def cliff_slack(self, speed):
        c = self.w.const
        gap = min(c('Cliff.maxGapWidth'), speed * (self.air - c('Cliff.clearance')))
        return gap, self.air - gap / speed

    def speeds(self, step=10.0):
        """Every speed a run passes through, opening to top, at this step."""
        c = self.w.const
        s, out = c('Layout.openingSpeed'), []
        while s < c('Layout.topSpeed'):
            out.append(s)
            s += step
        out.append(c('Layout.topSpeed'))
        return out


def tier_for(world, speed):
    tiers = world.const('ObstacleArt.sizeTiers')
    below = [t for t in tiers if t <= speed + 1e-9]
    return below[-1] if below else tiers[0]


def report(world):
    """Every number the gate judges, as one dict."""
    from hitbox_source import JUMP_PIECES, DUCK_PIECES
    m = Model(world)
    c = world.const
    out = {'airtime': round(m.air, 4), 'launch': round(m.v, 2), 'jumps': {}, 'slides': {}, 'cliffs': {}}
    for name in JUMP_PIECES:
        piece = world.pieces[name]
        for tier in c('ObstacleArt.sizeTiers'):
            height, stretch, slack, _ = m.solve_size(piece, tier)
            w = m.jump_window(piece, tier, height, stretch)
            key = f'{name}@{round(tier)}'
            row = {'height': round(height, 2), 'length': round(height * piece.aspect * stretch, 2),
                   'stretch': round(stretch, 4), 'solverSlackMs': round(slack * 1000, 1),
                   'clampedLow': height <= piece.low + 1e-6, 'clampedHigh': height >= piece.high - 1e-6,
                   'clampedStretch': stretch >= c('ObstacleArt.maxStretch') - 1e-6}
            if w:
                row.update(lo=round(w.lo, 2), hi=round(w.hi, 2), ms=round(w.ms, 1))
            else:
                row.update(lo=None, hi=None, ms=0.0)
            # Solved at the tier's own speed, which is also its hardest: the same
            # prop only gets easier as the run speeds up to the next tier.
            out['jumps'][key] = row
    for name in DUCK_PIECES:
        piece = world.pieces[name]
        for speed in (c('Layout.openingSpeed'), c('Layout.topSpeed')):
            w = m.slide_window(piece, speed)
            out['slides'][f'{name}@{round(speed)}'] = (
                {'lo': round(w.lo, 2), 'hi': round(w.hi, 2), 'ms': round(w.ms, 1)} if w else None)
        solid = m.solid(piece, piece.low)
        out['slides'][f'{name}:underside'] = round(solid[3], 2) if solid[0] == 'box' else None
    out['duckedTop'] = round(m.duck[2], 2)
    out['standingTop'] = round(m.stand[2], 2)
    worst = min((m.cliff_slack(s) for s in m.speeds()), key=lambda gs: gs[1])
    out['cliffs'] = {'tightestSlackMs': round(worst[1] * 1000, 1), 'gapThere': round(worst[0], 1)}
    if world.interval:
        out['spawnFloorVsAirtimeMs'] = round((world.interval['floor'] - m.air) * 1000, 1)
    return out


if __name__ == '__main__':
    import json
    import os
    import sys
    from hitbox_source import load_world
    here = os.path.dirname(os.path.abspath(__file__))
    print(json.dumps(report(load_world(sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, '..', '..'))), indent=1))
