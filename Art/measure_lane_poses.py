#!/usr/bin/env python3
"""Measure where the rocket's porthole sits in the poses phase two pitches
through on a lane change, and print the numbers for `GameScene.LaneArt`.

    python3 Art/measure_lane_poses.py

The lane poses are borrowed from the launch: three of the climb sheet's poses
nosing up and three of the dive sheet's nosing down, all cut by
`Art/CutLaunch.swift` from the one flight sheet at one scale. CutLaunch centres
every pose on its canvas by its outline, which is right for the launch clip
and wrong for this: swapped in place, poses centred that way move the rocket
about. So each is hung from its porthole instead. The porthole is the same
object in every drawing, it is easy to find (the largest dark blue disc on the
canvas), and it sits about where a rocket that pitched would turn.

What gets printed for each pose is the anchor that puts its porthole exactly
where the serious pose's is, given that the serious pose hangs from
`AngerArt.nose` at `AngerArt.widthInFlyFrames` of the flight canvas, and the
pose's width against the flight canvas (the dive canvas is a few pixels wider
than the climb one, at the same scale).

Rerun it after recutting the flight sheet or the serious pose. Standard
library only.
"""
import math
import os
import struct
import sys
import zlib
from collections import deque

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..',
                    'BennysGreatEscape', 'Assets.xcassets', 'phase_two', 'cutscene')

# (name in the game, the PNG, degrees the game turns it, nose up positive).
# Nearly level, then shallow, then steep, in each direction: the order
# `LaneArt` keeps them in. The climb's nearly level pose is drawn about 4°
# up; the dive's is drawn dead level, so the game turns it 5° nose down to
# make the same halfway step.
POSES = {
    'up': [('launch_fly_5', 'launch/launch_fly.spriteatlas/launch_fly_5.imageset/launch_fly_5.png', 0),
           ('launch_fly_4', 'launch/launch_fly.spriteatlas/launch_fly_4.imageset/launch_fly_4.png', 0),
           ('launch_fly_3', 'launch/launch_fly.spriteatlas/launch_fly_3.imageset/launch_fly_3.png', 0)],
    'down': [('launch_dive_4', 'launch/launch_dive_4.imageset/launch_dive_4.png', -5),
             ('launch_dive_3', 'launch/launch_dive_3.imageset/launch_dive_3.png', 0),
             ('launch_dive_2', 'launch/launch_dive_2.imageset/launch_dive_2.png', 0)],
}
FLY_CANVAS = 'launch/launch_fly.spriteatlas/launch_fly_5.imageset/launch_fly_5.png'
SERIOUS = 'standoff/benny_serious.imageset/benny_serious.png'

# Mirrors of what GameArt says, so the anchors agree with how the game hangs
# the serious pose. If either changes there, change it here and rerun.
ANGER_NOSE_PX = (608.0, 321.0)      # AngerArt.nose, in pixels from the top left
ANGER_WIDTH_IN_FLY_FRAMES = 1.0050  # AngerArt.widthInFlyFrames


def read_rgba(path):
    """(width, height, pixels): an 8-bit RGBA, non-interlaced PNG, as rows of
    (r, g, b, a) tuples, top row first."""
    with open(path, 'rb') as fh:
        data = fh.read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        sys.exit(f'{path} is not a PNG')
    pos, chunks, width, height = 8, [], 0, 0
    while pos < len(data):
        n, kind = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if kind == b'IHDR':
            width, height, depth, colour, _, _, interlace = struct.unpack('>IIBBBBB', body)
            if (depth, colour, interlace) != (8, 6, 0):
                sys.exit(f'{path}: expected 8-bit RGBA without interlacing')
        elif kind == b'IDAT':
            chunks.append(body)
        elif kind == b'IEND':
            break
        pos += 12 + n
    raw = zlib.decompress(b''.join(chunks))
    stride = width * 4
    prev = bytearray(stride)
    rows = []
    for y in range(height):
        kind = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            left = line[i - 4] if i >= 4 else 0
            up = prev[i]
            if kind == 1:
                line[i] = (line[i] + left) & 0xFF
            elif kind == 2:
                line[i] = (line[i] + up) & 0xFF
            elif kind == 3:
                line[i] = (line[i] + ((left + up) >> 1)) & 0xFF
            elif kind == 4:
                upleft = prev[i - 4] if i >= 4 else 0
                p = left + up - upleft
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - upleft)
                line[i] = (line[i] + (left if pa <= pb and pa <= pc else up if pb <= pc else upleft)) & 0xFF
        rows.append([tuple(line[x * 4:x * 4 + 4]) for x in range(width)])
        prev = line
    return width, height, rows


def porthole(path):
    """(width, height, cx, cy, diameter) in pixels, y down: the centre of the
    largest dark blue blob, which on every rocket in these sheets is the
    porthole's glass."""
    width, height, rows = read_rgba(path)

    def glass(p):
        r, g, b, a = p
        return a > 200 and b > r + 25 and b > g and r < 110 and b < 170 and r + g + b < 330

    seen = [[False] * width for _ in range(height)]
    best = []
    for y in range(height):
        for x in range(width):
            if seen[y][x] or not glass(rows[y][x]):
                continue
            blob, queue = [], deque([(x, y)])
            seen[y][x] = True
            while queue:
                px, py = queue.popleft()
                blob.append((px, py))
                for nx, ny in ((px + 1, py), (px - 1, py), (px, py + 1), (px, py - 1)):
                    if 0 <= nx < width and 0 <= ny < height and not seen[ny][nx] and glass(rows[ny][nx]):
                        seen[ny][nx] = True
                        queue.append((nx, ny))
            if len(blob) > len(best):
                best = blob
    if not best:
        sys.exit(f'{path}: no porthole found')
    xs = [p[0] for p in best]
    ys = [p[1] for p in best]
    return width, height, sum(xs) / len(xs), sum(ys) / len(ys), max(xs) - min(xs) + 1


def main():
    fly_w, _, _, _, fly_d = porthole(os.path.join(ROOT, FLY_CANVAS))
    ser_w, ser_h, ser_x, ser_y, ser_d = porthole(os.path.join(ROOT, SERIOUS))

    # The serious pose's porthole, from its nose, in flight-canvas pixels with y
    # up: that is where every lane pose's porthole has to land.
    to_fly = ANGER_WIDTH_IN_FLY_FRAMES * fly_w / ser_w
    target_x = (ser_x - ANGER_NOSE_PX[0]) * to_fly
    target_y = (ANGER_NOSE_PX[1] - ser_y) * to_fly
    print(f'serious porthole {ser_d}px across, {ser_d * to_fly:.1f} in flight pixels;'
          f' the flight canvas porthole is {fly_d}px')

    lines = []
    for direction, poses in POSES.items():
        for name, rel, tilt in poses:
            w, h, cx, cy, d = porthole(os.path.join(ROOT, rel))
            # SpriteKit turns a sprite about its anchor, so a pose the game
            # turns needs the anchor that lands its porthole on the target
            # after the turn: the target's offset, turned back the other way.
            t = math.radians(tilt)
            off_x = target_x * math.cos(t) + target_y * math.sin(t)
            off_y = -target_x * math.sin(t) + target_y * math.cos(t)
            ax = (cx - off_x) / w
            ay = ((h - cy) - off_y) / h
            print(f'  {name}: {w}x{h}, porthole at ({cx:.1f}, {cy:.1f}), {d}px across')
            lines.append((direction, name, ax, ay, w / fly_w, tilt))

    print('\npaste into LaneArt:\n')
    for direction in POSES:
        print(f'        static let {direction}: [Pose] = complete([')
        for d, name, ax, ay, width, tilt in lines:
            if d == direction:
                # The climb poses are already loaded as `LaunchArt.flyFrames`;
                # the dive ones are plain image sets, loaded by name.
                source = (f'fly({name.rsplit("_", 1)[1]})' if name.startswith('launch_fly_')
                          else f'load("{name}")')
                turned = f', tilt: {tilt}' if tilt else ''
                print(f'            pose({source}, anchor: CGPoint(x: {ax:.4f}, y: {ay:.4f}),'
                      f' widthInFlyFrames: {width:.4f}{turned}),')
        print('        ])')


if __name__ == '__main__':
    main()
