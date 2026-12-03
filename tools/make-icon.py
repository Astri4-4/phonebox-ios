#!/usr/bin/env python3
"""Draws the 1024 px iOS app icon (opaque, full bleed: iOS rounds the corners itself).

Same artwork as upstream's tools/make-macos-icon.swift: the Android launcher icon's monitor, bars and dot, its
72-unit safe zone (18..90) mapped onto 100..924. Pure standard library, so it runs anywhere:

    python3 tools/make-icon.py [out.png]
"""
import struct
import sys
import zlib

SIZE = 1024
SS = 3  # supersampling per axis


def rgb(v):
    return ((v >> 16) & 255, (v >> 8) & 255, v & 255)


BG, FG = rgb(0x0F1318), rgb(0xE8ECF1)


def to_canvas(u):
    return 100 + (u - 18) * 824 / 72


def rrect(x, y, w, h, r):
    x0, y0, x1, y1 = to_canvas(x), to_canvas(y), to_canvas(x + w), to_canvas(y + h)
    r = r * 824 / 72

    def inside(px, py):
        if not (x0 <= px <= x1 and y0 <= py <= y1):
            return False
        cx = min(max(px, x0 + r), x1 - r)
        cy = min(max(py, y0 + r), y1 - r)
        return (px - cx) ** 2 + (py - cy) ** 2 <= r * r
    return inside


def rect(x, y, w, h):
    return rrect(x, y, w, h, 0)


def circle(x, y, d):
    cx, cy, r = to_canvas(x + d / 2), to_canvas(y + d / 2), d / 2 * 824 / 72
    return lambda px, py: (px - cx) ** 2 + (py - cy) ** 2 <= r * r


outer, inner = rrect(28.5, 34.5, 51, 35, 6.5), rrect(31.5, 37.5, 45, 29, 3.5)  # the 3-unit stroke of (30,36,48,32,r5)
shapes = [  # painted in order, last wins
    (lambda px, py: outer(px, py) and not inner(px, py), FG),
    (rect(38, 55, 5, 6), rgb(0x2DD4BF)),
    (rect(46, 48, 5, 13), rgb(0x76B900)),
    (rect(54, 52, 5, 9), rgb(0xA78BFA)),
    (circle(64, 43, 8), rgb(0xF59E0B)),
    (rect(51, 68, 6, 5), FG),
    (rect(43, 73, 22, 3), FG),
]


def color_at(px, py):
    c = BG
    for test, col in shapes:
        if test(px, py):
            c = col
    return c


rows = []
for y in range(SIZE):
    row = bytearray(b"\x00")
    for x in range(SIZE):
        # only the artwork's box needs supersampling; the rest is plain background
        if not (200 < x < 830 and 270 < y < 790):
            row += bytes(BG)
            continue
        acc = [0, 0, 0]
        for sy in range(SS):
            for sx in range(SS):
                c = color_at(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS)
                acc[0] += c[0]; acc[1] += c[1]; acc[2] += c[2]
        row += bytes(v // (SS * SS) for v in acc)
    rows.append(bytes(row))


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)) \
    + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
out = sys.argv[1] if len(sys.argv) > 1 else "PhoneBox/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
with open(out, "wb") as f:
    f.write(png)
print("wrote", out)
