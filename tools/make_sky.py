#!/usr/bin/env python3
"""Paints assets/textures/sky/space_panorama.jpg (4096x2048, equirectangular).
Everything is computed from 3D directions, so it wraps without seams or pinched poles.
Run from the project root:  python3 tools/make_sky.py"""
import numpy as np
from PIL import Image

W, H = 4096, 2048
rng = np.random.default_rng(11)
# the same galactic plane the previous picture used, tilted across the sky
POLE = np.array([0.32, 0.88, -0.35]); POLE /= np.linalg.norm(POLE)
CORE = np.cross(POLE, [0.0, 0.0, 1.0]); CORE /= np.linalg.norm(CORE)


def hash3(x, y, z, seed):
    h = (x * 374761393 + y * 668265263 + z * 1440662683 + seed * 1274126177) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1103515245) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFFFF).astype(np.float32) / float(0xFFFFFF)


def noise(p, seed):
    i = np.floor(p).astype(np.int64)
    f = (p - i).astype(np.float32)
    f = f * f * (3 - 2 * f)
    x, y, z = i[..., 0], i[..., 1], i[..., 2]
    fx, fy, fz = f[..., 0], f[..., 1], f[..., 2]
    def at(a, b, c): return hash3(x + a, y + b, z + c, seed)
    lo = (at(0, 0, 0) * (1 - fx) + at(1, 0, 0) * fx) * (1 - fy) + (at(0, 1, 0) * (1 - fx) + at(1, 1, 0) * fx) * fy
    hi = (at(0, 0, 1) * (1 - fx) + at(1, 0, 1) * fx) * (1 - fy) + (at(0, 1, 1) * (1 - fx) + at(1, 1, 1) * fx) * fy
    return lo * (1 - fz) + hi * fz


def fbm(p, seed, octaves):
    total, amp, norm = 0.0, 0.5, 0.0
    for o in range(octaves):
        total = total + amp * noise(p * (2.03 ** o), seed + o)
        norm += amp
        amp *= 0.55
    return total / norm


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def diffuse(y0, y1):
    """Galaxy glow, dust and nebulae for a strip of rows."""
    theta = (np.arange(y0, y1) + 0.5) / H * np.pi
    phi = ((np.arange(W) + 0.5) / W - 0.5) * 2 * np.pi
    st = np.sin(theta)[:, None]
    d = np.stack([st * np.sin(phi)[None, :], np.repeat(np.cos(theta)[:, None], W, 1), -st * np.cos(phi)[None, :]], -1)
    warp = np.stack([fbm(d * 3.1, s, 4) for s in (1, 7, 13)], -1) - 0.5
    lat = d @ POLE + warp @ POLE * 0.22          # wavy edges instead of a ruled band
    toward = np.clip(d @ CORE, -1, 1)
    bulge = np.exp(-(1 - toward) * 3.2)
    width = 0.125 + 0.15 * bulge
    band = np.exp(-(lat / width) ** 2)
    wide = np.exp(-(lat / (width * 2.8)) ** 2)
    q = d + warp * 0.24
    clouds = fbm(q * 13.0, 21, 7)
    grain = fbm(q * 90.0, 31, 3)
    star_clouds = smooth(0.38, 0.72, clouds) * (0.55 + 0.9 * grain)
    glow = band * (0.14 + 0.62 * star_clouds) * (0.50 + 0.62 * bulge) + wide * 0.050
    warm = np.array([1.00, 0.84, 0.62]); cool = np.array([0.62, 0.72, 1.00])
    tint = cool + (warm - cool) * np.clip(bulge * 1.4 + (fbm(q * 4.0, 41, 3) - 0.5), 0, 1)[..., None]
    col = glow[..., None] * tint
    # dark dust lanes: thin ridges hugging the middle of the band
    ridge = 1 - np.abs(fbm(q * 13.0, 51, 6) - 0.5) * 2
    lanes = smooth(0.74, 1.0, ridge) * np.exp(-(lat / (width * 0.6)) ** 2)
    blots = smooth(0.54, 0.70, fbm(q * 22.0, 61, 5)) * np.exp(-(lat / (width * 0.8)) ** 2)
    dust = np.clip(lanes * 0.95 + blots * 0.80, 0, 0.90)
    col *= 1 - dust[..., None] * np.array([0.82, 0.90, 0.98])
    # pink and teal gas clouds along the plane, and two faint ones far from it
    gas = smooth(0.62, 0.80, fbm(q * 7.0, 71, 6)) * np.exp(-(lat / 0.14) ** 2) * (0.4 + fbm(q * 40.0, 81, 3))
    col += gas[..., None] * np.array([0.20, 0.045, 0.085])
    teal = smooth(0.64, 0.82, fbm(q * 6.0, 91, 6)) * np.exp(-(lat / 0.2) ** 2)
    col += teal[..., None] * np.array([0.02, 0.09, 0.12])
    for centre, hue, seed in (((-0.6, -0.45, 0.66), (0.085, 0.035, 0.13), 101), ((0.75, -0.2, 0.62), (0.03, 0.07, 0.11), 111)):
        c = np.array(centre) / np.linalg.norm(centre)
        patch = np.exp(-(1 - d @ c) * 28) * smooth(0.42, 0.75, fbm(q * 11.0, seed, 6))
        col += patch[..., None] * np.array(hue) * 1.3
    # a very faint unevenness so the empty sky is never flat black
    col += (fbm(d * 2.0, 121, 5) ** 2)[..., None] * np.array([0.010, 0.012, 0.022])
    return col.astype(np.float32), dust.astype(np.float32)


img = np.zeros((H, W, 3), np.float32)
dust = np.zeros((H, W), np.float32)
for y in range(0, H, 128):
    img[y:y + 128], dust[y:y + 128] = diffuse(y, y + 128)


def star_colours(n):
    palette = np.array([[0.66, 0.76, 1.0], [0.84, 0.89, 1.0], [1.0, 0.99, 0.97], [1.0, 0.93, 0.78], [1.0, 0.80, 0.58], [1.0, 0.66, 0.48]])
    return palette[rng.choice(6, n, p=[0.12, 0.2, 0.32, 0.2, 0.11, 0.05])]


def splat(dirs, bright, colours, sigma, dimmed_by_dust):
    theta = np.arccos(np.clip(dirs[:, 1], -1, 1))
    x = (np.arctan2(dirs[:, 0], -dirs[:, 2]) / (2 * np.pi) + 0.5) * W
    y = theta / np.pi * H
    if dimmed_by_dust:
        bright = bright * (1 - 0.85 * dust[y.astype(int) % H, x.astype(int) % W])
    stretch = 1.0 / np.maximum(np.sin(theta), 0.06)   # keeps stars round near the poles
    reach = max(int(np.ceil(sigma * 2.6)), 1)
    for dy in range(-reach, reach + 1):
        for k in range(-reach, reach + 1):
            ox = np.round(k * stretch) if sigma > 0.7 else np.full(len(x), k)
            px = np.floor(x) + ox
            py = np.floor(y) + dy
            w = np.exp(-(((px + 0.5 - x) / stretch) ** 2 + (py + 0.5 - y) ** 2) / (2 * sigma ** 2))
            keep = (py >= 0) & (py < H)
            np.add.at(img, (py[keep].astype(int), px[keep].astype(int) % W), (colours * (bright * w)[:, None])[keep].astype(np.float32))


def sphere(n):
    v = rng.normal(size=(n, 3))
    return v / np.linalg.norm(v, axis=1)[:, None]


def near_plane(n, spread):
    v = sphere(n)
    v -= np.outer(v @ POLE, POLE)
    v /= np.linalg.norm(v, axis=1)[:, None]
    toward = rng.random(n) < 0.35                       # crowd towards the core
    v[toward] = CORE + rng.normal(0, 0.45, (toward.sum(), 3))
    v -= np.outer(v @ POLE, POLE)
    v /= np.linalg.norm(v, axis=1)[:, None]
    v += np.outer(rng.normal(0, spread, n), POLE)
    return v / np.linalg.norm(v, axis=1)[:, None]


def brightness(n, lo, hi, slope):
    return np.minimum(lo * rng.random(n) ** (-1.0 / slope), hi)


# the whole sky: a dust of faint stars, fewer middling ones, a handful of bright ones
for count, lo, hi, slope, sigma in ((125000, 0.07, 0.45, 2.2, 0.55), (22000, 0.20, 0.9, 1.9, 0.62), (2200, 0.45, 1.5, 1.6, 0.85), (220, 0.9, 2.2, 1.4, 1.15)):
    splat(sphere(count), brightness(count, lo, hi, slope), star_colours(count), sigma, False)
# the galaxy itself
for count, spread, lo, hi, sigma in ((380000, 0.085, 0.045, 0.32, 0.5), (90000, 0.19, 0.09, 0.55, 0.58), (2500, 0.11, 0.35, 1.3, 0.85)):
    splat(near_plane(count, spread), brightness(count, lo, hi, 2.0), star_colours(count), sigma, True)
# a soft halo round the very brightest
glints = sphere(70)
splat(glints, np.full(70, 0.10), star_colours(70), 3.2, False)

img = 1.0 - np.exp(-img * 1.45)                          # filmic shoulder, no hard clipping
img += (rng.random((H, W, 1)) - 0.5).astype(np.float32) / 255.0
Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).save("assets/textures/sky/space_panorama.jpg", quality=93, subsampling=0)
