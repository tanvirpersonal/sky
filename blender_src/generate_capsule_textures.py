#!/usr/bin/env python3
"""
Generates 5 seamless 2K (2048x2048) PBR aerospace texture sets for all Skyward Command Pods:
  - T_Cap_HullWhite_2K_{Albedo,Normal,ORM}.png
  - T_Cap_Titanium_2K_{Albedo,Normal,ORM}.png
  - T_Cap_DarkTPS_2K_{Albedo,Normal,ORM}.png
  - T_Cap_GoldMLI_2K_{Albedo,Normal,ORM}.png
  - T_Cap_DarkComposite_2K_{Albedo,Normal,ORM}.png

Channel packing follows glTF 2.0 / Godot 4.8 standard:
  - Albedo: sRGB PNG (zero baked lighting)
  - Normal: OpenGL tangent-space (Y+ up) PNG (Non-Color)
  - ORM:    R = Ambient Occlusion, G = Roughness, B = Metallic (Non-Color)
"""

import os
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
os.makedirs(OUT_DIR, exist_ok=True)

RES = 2048


def _load_font(size: int):
    candidates = [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size=size)
            except OSError:
                pass
    return ImageFont.load_default()


def tileable_noise(res: int, seed: int, octaves=None) -> np.ndarray:
    """Fast periodic multi-octave value noise via bilinear upsampling + wrap."""
    rng = np.random.default_rng(seed)
    if octaves is None:
        octaves = [(8, 0.40), (16, 0.25), (32, 0.18), (64, 0.10), (128, 0.05), (256, 0.02)]
    acc = np.zeros((res, res), dtype=np.float32)
    tot = 0.0
    for freq, amp in octaves:
        grid = rng.random((freq, freq), dtype=np.float32)
        # Tileable upsample using PIL with wrap pad
        pad = np.pad(grid, 1, mode="wrap")
        up_full = Image.fromarray((pad * 255.0).astype(np.float32), mode="F").resize(
            (res + int(2 * res / freq), res + int(2 * res / freq)),
            resample=Image.BICUBIC,
        )
        arr = np.asarray(up_full, dtype=np.float32)
        off = int(res / freq)
        crop = arr[off:off + res, off:off + res] / 255.0
        if crop.shape != (res, res):
            crop = np.asarray(
                Image.fromarray(crop, mode="F").resize((res, res), resample=Image.BILINEAR),
                dtype=np.float32,
            )
        acc += crop * amp
        tot += amp
    acc /= max(tot, 1e-6)
    return np.clip(acc, 0.0, 1.0)


def directional_brush(res: int, seed: int, horiz: bool = True) -> np.ndarray:
    """Creates fine tileable brushed-metal streaks."""
    rng = np.random.default_rng(seed)
    if horiz:
        raw = rng.normal(0.0, 1.0, (res, res // 16)).astype(np.float32)
        img = Image.fromarray(raw, mode="F").resize((res, res), resample=Image.BILINEAR)
        arr = np.asarray(img, dtype=np.float32)
        # Second finer band
        raw2 = rng.normal(0.0, 1.0, (res, res // 64)).astype(np.float32)
        arr2 = np.asarray(Image.fromarray(raw2, mode="F").resize((res, res), resample=Image.BILINEAR), dtype=np.float32)
        out = arr * 0.55 + arr2 * 0.45
    else:
        raw = rng.normal(0.0, 1.0, (res // 16, res)).astype(np.float32)
        arr = np.asarray(Image.fromarray(raw, mode="F").resize((res, res), resample=Image.BILINEAR), dtype=np.float32)
        out = arr
    out = out / (np.std(out) + 1e-6) * 0.16 + 0.5
    return np.clip(out, 0.0, 1.0)


def periodic_voronoi_crinkle(res: int, seed: int, n_pts: int) -> tuple[np.ndarray, np.ndarray]:
    """Fast tiled cell facets for realistic crinkled Kapton gold MLI foil."""
    rng = np.random.default_rng(seed)
    # Build on 512 then upsample with sharp facet edges for fast speed & crisp creases
    work = 512
    pts = rng.random((n_pts, 2), dtype=np.float32)
    yy, xx = np.mgrid[0:work, 0:work].astype(np.float32) / work

    d1 = np.full((work, work), 1e9, dtype=np.float32)
    d2 = np.full((work, work), 1e9, dtype=np.float32)
    f_id = np.zeros((work, work), dtype=np.int32)

    for i in range(n_pts):
        dx = np.abs(xx - pts[i, 0])
        dx = np.minimum(dx, 1.0 - dx)
        dy = np.abs(yy - pts[i, 1])
        dy = np.minimum(dy, 1.0 - dy)
        dist = np.sqrt(dx * dx + dy * dy)
        m1 = dist < d1
        m2 = (~m1) & (dist < d2)
        d2 = np.where(m1, d1, np.where(m2, dist, d2))
        d1 = np.where(m1, dist, d1)
        f_id = np.where(m1, i, f_id)

    # Facet tilt per Voronoi cell gives true faceted crinkle sheet look
    slopes_x = rng.uniform(-1.0, 1.0, n_pts).astype(np.float32)
    slopes_y = rng.uniform(-1.0, 1.0, n_pts).astype(np.float32)
    edge = np.clip((d2 - d1) * 18.0, 0.0, 1.0)
    # Faceted sheet height
    dx_c = xx - pts[f_id, 0]
    dx_c = dx_c - np.round(dx_c)
    dy_c = yy - pts[f_id, 1]
    dy_c = dy_c - np.round(dy_c)
    plane = (dx_c * slopes_x[f_id] + dy_c * slopes_y[f_id]) * 4.5 + 0.5
    h_work = np.clip(0.5 + (plane - 0.5) * 0.72 + (edge - 0.5) * 0.45, 0.0, 1.0)
    e_work = edge

    h = np.asarray(Image.fromarray(h_work, mode="F").resize((res, res), resample=Image.BICUBIC), dtype=np.float32)
    e = np.asarray(Image.fromarray(e_work, mode="F").resize((res, res), resample=Image.BICUBIC), dtype=np.float32)
    return np.clip(h, 0.0, 1.0), np.clip(e, 0.0, 1.0)


def height_to_normal(height: np.ndarray, strength: float = 3.0) -> np.ndarray:
    """Tileable OpenGL (Y+ up) tangent-space normal map from [0..1] heightfield."""
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    nx = -dx * strength
    ny = dy * strength  # OpenGL Y+ (top of image is +V, so negative row step is +Y)
    nz = np.ones_like(height, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([
        nx * inv_len * 0.5 + 0.5,
        ny * inv_len * 0.5 + 0.5,
        nz * inv_len * 0.5 + 0.5,
    ], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def save_rgb(name: str, rgb01: np.ndarray) -> None:
    path = os.path.join(OUT_DIR, name)
    u8 = np.clip(rgb01 * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(path, format="PNG", compress_level=5)
    sz_kb = os.path.getsize(path) / 1024.0
    print(f"[TEX 2K] {name} ({u8.shape[1]}x{u8.shape[0]}, {sz_kb:.0f} KB)")


def save_orm(name: str, ao: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> None:
    orm = np.stack([ao, rough, metal], axis=-1)
    save_rgb(name, orm)


def stamp_rivet_line(height: np.ndarray, ao: np.ndarray, metal: np.ndarray,
                     albedo: np.ndarray, rough: np.ndarray,
                     xs, ys, radius: int = 3, is_painted: bool = True):
    """Stamps crisp countersunk rivets with subtle metallic dots and recessed rings."""
    h, w = height.shape
    yy, xx = np.ogrid[-radius - 1:radius + 2, -radius - 1:radius + 2]
    dist = np.sqrt(xx * xx + yy * yy)
    ring_mask = (dist >= radius - 0.6) & (dist <= radius + 0.9)
    pin_mask = dist < radius - 0.5
    kh, kw = dist.shape

    for cy, cx in zip(ys, xs):
        y0 = (cy - radius - 1) % h
        x0 = (cx - radius - 1) % w
        # Safe fast interior stamp when away from borders
        if y0 + kh <= h and x0 + kw <= w:
            height[y0:y0 + kh, x0:x0 + kw][ring_mask] -= 0.16
            height[y0:y0 + kh, x0:x0 + kw][pin_mask] += 0.14
            ao[y0:y0 + kh, x0:x0 + kw][ring_mask] = np.minimum(ao[y0:y0 + kh, x0:x0 + kw][ring_mask], 0.72)
            if is_painted:
                metal[y0:y0 + kh, x0:x0 + kw][pin_mask] = 0.78
                rough[y0:y0 + kh, x0:x0 + kw][pin_mask] = 0.30
                albedo[y0:y0 + kh, x0:x0 + kw][pin_mask] = albedo[y0:y0 + kh, x0:x0 + kw][pin_mask] * 0.80 + np.array([0.14, 0.15, 0.16], dtype=np.float32)
            else:
                albedo[y0:y0 + kh, x0:x0 + kw][ring_mask] *= 0.84
                rough[y0:y0 + kh, x0:x0 + kw][pin_mask] = 0.22


# ---------------------------------------------------------------------------
# 1. Off-White Aerospace Ceramic Hull Paint (T_Cap_HullWhite_2K)
# ---------------------------------------------------------------------------
def build_hull_white():
    n_macro = tileable_noise(RES, 101, [(4, 0.45), (8, 0.30), (16, 0.15), (32, 0.10)])
    n_micro = tileable_noise(RES, 102, [(64, 0.45), (128, 0.35), (256, 0.20)])
    n_streak = directional_brush(RES, 103, horiz=False)

    # Off-white ceramic aerospace paint (~sRGB 214,217,220 -> 0.84, 0.85, 0.86)
    base_col = np.array([0.845, 0.855, 0.865], dtype=np.float32)
    alb = base_col[None, None, :] + (n_macro[:, :, None] - 0.5) * np.array([0.045, 0.045, 0.042], dtype=np.float32)
    alb += (n_micro[:, :, None] - 0.5) * 0.024
    # Subtle vertical weathering/thermal wash
    alb -= np.clip(n_streak[:, :, None] - 0.58, 0.0, 0.4) * np.array([0.07, 0.065, 0.055], dtype=np.float32)

    height = np.full((RES, RES), 0.55, dtype=np.float32) + (n_micro - 0.5) * 0.04 + (n_macro - 0.5) * 0.03
    ao = np.ones((RES, RES), dtype=np.float32)
    rough = 0.44 + (n_macro - 0.5) * 0.14 + (n_micro - 0.5) * 0.08
    metal = np.zeros((RES, RES), dtype=np.float32)

    # Major panel grid (4x4 with subtle tonal shift per panel)
    rng = np.random.default_rng(109)
    n_rows, n_cols = 4, 4
    ph, pw = RES // n_rows, RES // n_cols
    for r in range(n_rows):
        offset_x = (pw // 2) if (r % 2 == 1) else 0
        for c in range(n_cols + 1):
            x0 = (c * pw + offset_x) % RES
            y0 = r * ph
            tint = rng.uniform(-0.026, 0.022)
            r_shift = rng.uniform(-0.035, 0.040)
            xs = (np.arange(pw) + x0) % RES
            ys = np.arange(y0, y0 + ph)
            alb[np.ix_(ys, xs)] += tint
            rough[np.ix_(ys, xs)] += r_shift
            # Vertical seam
            for dx in range(-2, 3):
                xx = (x0 + dx) % RES
                w_seam = 1.0 - abs(dx) / 3.0
                height[ys, xx] -= 0.24 * w_seam
                ao[ys, xx] = np.minimum(ao[ys, xx], 1.0 - 0.40 * w_seam)
                alb[ys, xx] *= (1.0 - 0.22 * w_seam)
                rough[ys, xx] = np.maximum(rough[ys, xx], 0.62)
        # Horizontal seam
        y_seam = r * ph
        for dy in range(-2, 3):
            yy = (y_seam + dy) % RES
            w_seam = 1.0 - abs(dy) / 3.0
            height[yy, :] -= 0.25 * w_seam
            ao[yy, :] = np.minimum(ao[yy, :], 1.0 - 0.42 * w_seam)
            alb[yy, :] *= (1.0 - 0.24 * w_seam)
            rough[yy, :] = np.maximum(rough[yy, :], 0.64)

        # Rivet lines parallel to horizontal seams
        ry_list = []
        rx_list = []
        for x in range(24, RES, 48):
            ry_list.extend([(y_seam + 18) % RES, (y_seam - 18) % RES])
            rx_list.extend([x, x])
        stamp_rivet_line(height, ao, metal, alb, rough, rx_list, ry_list, radius=3, is_painted=True)

        # Rivet lines parallel to vertical seams
        vx_list = []
        vy_list = []
        for c in range(n_cols):
            xv = (c * pw + offset_x) % RES
            for y in range(y0 + 28, y0 + ph - 20, 48):
                vx_list.extend([(xv + 18) % RES, (xv - 18) % RES])
                vy_list.extend([y, y])
        stamp_rivet_line(height, ao, metal, alb, rough, vx_list, vy_list, radius=3, is_painted=True)

    # Secondary service/inspection hatches centered cleanly inside panels (never crossing seams!)
    # Row 0 (y 0..512, seams at x=0,512,1024,1536)
    # Row 1 (y 512..1024, seams at x=256,768,1280,1792)
    # Row 2 (y 1024..1536, seams at x=0,512,1024,1536)
    # Row 3 (y 1536..2048, seams at x=256,768,1280,1792)
    hatches = [
        (165, 185, 180, 140),   # inside row 0, col 0 (x 0..512)
        (930, 690, 200, 155),   # inside row 1, col 1 (x 768..1280)
        (680, 1200, 175, 180),  # inside row 2, col 1 (x 512..1024)
        (1460, 1705, 190, 130), # inside row 3, col 2 (x 1280..1792)
    ]
    for hx, hy, hw, hh in hatches:
        alb[hy:hy + hh, hx:hx + hw] -= 0.018
        for t in range(3):
            height[hy + t, hx:hx + hw] -= 0.22
            height[hy + hh - 1 - t, hx:hx + hw] -= 0.22
            height[hy:hy + hh, hx + t] -= 0.22
            height[hy:hy + hh, hx + hw - 1 - t] -= 0.22
            ao[hy + t, hx:hx + hw] = 0.60
            ao[hy + hh - 1 - t, hx:hx + hw] = 0.60
            ao[hy:hy + hh, hx + t] = 0.60
            ao[hy:hy + hh, hx + hw - 1 - t] = 0.60
            alb[hy + t, hx:hx + hw] *= 0.72
            alb[hy + hh - 1 - t, hx:hx + hw] *= 0.72
            alb[hy:hy + hh, hx + t] *= 0.72
            alb[hy:hy + hh, hx + hw - 1 - t] *= 0.72
        # Corner fasteners
        cf_x = [hx + 12, hx + hw - 12, hx + 12, hx + hw - 12]
        cf_y = [hy + 12, hy + 12, hy + hh - 12, hy + hh - 12]
        stamp_rivet_line(height, ao, metal, alb, rough, cf_x, cf_y, radius=4, is_painted=True)

    # Subtle grime accumulation near horizontal seams
    yy_idx = np.arange(RES)
    dist_h = np.minimum(yy_idx % ph, ph - (yy_idx % ph)).astype(np.float32)
    grime = np.exp(-dist_h / 26.0)[:, None] * (0.45 + 0.55 * n_macro)
    alb -= grime[:, :, None] * np.array([0.08, 0.075, 0.068], dtype=np.float32)
    rough += grime * 0.14

    # Subtle aerospace technical markings (clean, original Skyward identity)
    alb_img = Image.fromarray(np.clip(alb * 255.0, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(alb_img)
    f_sm = _load_font(20)
    f_md = _load_font(26)
    ink = (52, 58, 66)
    warn_amber = (206, 134, 24)
    warn_red = (168, 44, 34)

    # Original decals & alignment crosses (strictly inside individual panels!)
    draw.text((168, 150), "ACCESS PANEL", fill=ink, font=f_sm)
    draw.text((936, 656), "AVIONICS A-2", fill=ink, font=f_sm)
    draw.text((688, 1166), "SKYWARD", fill=ink, font=f_md)
    draw.text((1466, 1670), "NO STEP", fill=warn_red, font=f_sm)
    draw.text((112, 740), "RCS", fill=ink, font=f_sm)
    draw.text((1205, 210), "RESCUE", fill=warn_red, font=f_sm)

    # Small amber/black rescue arrow & hazard bar
    draw.rectangle([1205, 242, 1303, 258], fill=warn_amber)
    for k in range(0, 96, 20):
        draw.polygon([(1205 + k, 242), (1215 + k, 242), (1207 + k, 258), (1197 + k, 258)], fill=(38, 42, 48))

    # Alignment target crosshairs
    for cx, cy in [(420, 380), (900, 920), (1440, 1420), (420, 1420)]:
        draw.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], outline=ink, width=2)
        draw.line([cx - 20, cy, cx + 20, cy], fill=ink, width=2)
        draw.line([cx, cy - 20, cx, cy + 20], fill=ink, width=2)

    alb = np.asarray(alb_img, dtype=np.float32) / 255.0

    nrm = height_to_normal(height, strength=4.2)
    rough = np.clip(rough, 0.28, 0.68)
    ao = np.clip(ao, 0.52, 1.0)
    metal = np.clip(metal, 0.0, 0.90)

    save_rgb("T_Cap_HullWhite_2K_Albedo.png", alb)
    save_rgb("T_Cap_HullWhite_2K_Normal.png", nrm)
    save_orm("T_Cap_HullWhite_2K_ORM.png", ao, rough, metal)


# ---------------------------------------------------------------------------
# 2. Brushed Aerospace Titanium / Aluminum (T_Cap_Titanium_2K)
# ---------------------------------------------------------------------------
def build_titanium():
    brush_h = directional_brush(RES, 201, horiz=True)
    n_macro = tileable_noise(RES, 202, [(4, 0.5), (8, 0.3), (16, 0.2)])
    n_micro = tileable_noise(RES, 203, [(64, 0.5), (128, 0.3), (256, 0.2)])

    # Measured aerospace brushed titanium F0 reflectance (~sRGB 176,182,190)
    base_col = np.array([0.70, 0.725, 0.755], dtype=np.float32)
    alb = base_col[None, None, :] + (brush_h[:, :, None] - 0.5) * 0.09 + (n_macro[:, :, None] - 0.5) * 0.06
    height = 0.55 + (brush_h - 0.5) * 0.14 + (n_micro - 0.5) * 0.05
    ao = np.ones((RES, RES), dtype=np.float32)
    rough = 0.31 + (n_macro - 0.5) * 0.12 + (brush_h - 0.5) * 0.10
    metal = np.full((RES, RES), 0.94, dtype=np.float32)

    # Lathe machining bands
    yy = np.linspace(0, 2 * math.pi * 16, RES, endpoint=False)[:, None]
    lathe = np.sin(yy) * 0.02 + np.sin(yy * 3.0) * 0.01
    height += lathe
    alb += lathe[:, :, None] * 0.6

    # Clean titanium plate seams
    step = RES // 4
    for k in range(0, RES, step):
        for d in range(-2, 3):
            w_s = 1.0 - abs(d) / 3.0
            iy = (k + d) % RES
            height[iy, :] -= 0.22 * w_s
            height[:, iy] -= 0.22 * w_s
            ao[iy, :] = np.minimum(ao[iy, :], 1.0 - 0.38 * w_s)
            ao[:, iy] = np.minimum(ao[:, iy], 1.0 - 0.38 * w_s)
            alb[iy, :] *= (1.0 - 0.16 * w_s)
            alb[:, iy] *= (1.0 - 0.16 * w_s)
            metal[iy, :] *= (1.0 - 0.25 * w_s)
            metal[:, iy] *= (1.0 - 0.25 * w_s)
            rough[iy, :] = np.maximum(rough[iy, :], 0.50)
            rough[:, iy] = np.maximum(rough[:, iy], 0.50)

        xs = list(range(32, RES, 64))
        ys_h = [(k + 20) % RES] * len(xs)
        stamp_rivet_line(height, ao, metal, alb, rough, xs, ys_h, radius=4, is_painted=False)
        ys_v = list(range(32, RES, 64))
        xs_v = [(k + 20) % RES] * len(ys_v)
        stamp_rivet_line(height, ao, metal, alb, rough, xs_v, ys_v, radius=4, is_painted=False)

    nrm = height_to_normal(height, strength=4.5)
    rough = np.clip(rough, 0.22, 0.52)
    ao = np.clip(ao, 0.55, 1.0)
    metal = np.clip(metal, 0.55, 0.96)

    save_rgb("T_Cap_Titanium_2K_Albedo.png", alb)
    save_rgb("T_Cap_Titanium_2K_Normal.png", nrm)
    save_orm("T_Cap_Titanium_2K_ORM.png", ao, rough, metal)


# ---------------------------------------------------------------------------
# 3. Dark TPS Thermal Tiles & Ablative Heat Shield (T_Cap_DarkTPS_2K)
# ---------------------------------------------------------------------------
def build_dark_tps():
    n_macro = tileable_noise(RES, 301, [(4, 0.45), (8, 0.30), (16, 0.15), (32, 0.10)])
    n_fine = tileable_noise(RES, 302, [(64, 0.4), (128, 0.35), (256, 0.25)])

    # Dark thermal protection tiles (sRGB ~44, 47, 52 with subtle tile-to-tile shift & char warmth)
    alb = np.zeros((RES, RES, 3), dtype=np.float32)
    alb[:, :, 0] = 0.175
    alb[:, :, 1] = 0.184
    alb[:, :, 2] = 0.202

    height = np.full((RES, RES), 0.65, dtype=np.float32) + (n_fine - 0.5) * 0.08
    ao = np.ones((RES, RES), dtype=np.float32)
    rough = 0.76 + (n_macro - 0.5) * 0.12 + (n_fine - 0.5) * 0.08
    metal = np.full((RES, RES), 0.04, dtype=np.float32)

    # Interlocking brick-pattern TPS thermal tiles (16 rows x 8 cols)
    rng = np.random.default_rng(305)
    rows, cols = 16, 8
    th, tw = RES // rows, RES // cols
    for r in range(rows):
        y0 = r * th
        ox = (tw // 2) if (r % 2 == 1) else 0
        for c in range(cols):
            x0 = (c * tw + ox) % RES
            xs = (np.arange(tw) + x0) % RES
            ys = np.arange(y0, y0 + th)
            # Subtle tile-to-tile variation & warm reentry char
            v = rng.uniform(-0.028, 0.028)
            warm = rng.uniform(0.0, 0.020)
            alb[np.ix_(ys, xs)] += np.array([v + warm, v + warm * 0.55, v], dtype=np.float32)
            height[np.ix_(ys, xs)] += rng.uniform(-0.04, 0.04)
            rough[np.ix_(ys, xs)] += rng.uniform(-0.06, 0.06)

            # Grout gap vertical
            for d in range(-3, 4):
                xx = (x0 + d) % RES
                w_g = 1.0 - abs(d) / 4.0
                height[ys, xx] -= 0.42 * w_g
                ao[ys, xx] = np.minimum(ao[ys, xx], 1.0 - 0.58 * w_g)
                alb[ys, xx] *= (1.0 - 0.42 * w_g)
                rough[ys, xx] = np.maximum(rough[ys, xx], 0.90)

        # Grout gap horizontal
        for d in range(-3, 4):
            yy = (y0 + d) % RES
            w_g = 1.0 - abs(d) / 4.0
            height[yy, :] -= 0.42 * w_g
            ao[yy, :] = np.minimum(ao[yy, :], 1.0 - 0.58 * w_g)
            alb[yy, :] *= (1.0 - 0.42 * w_g)
            rough[yy, :] = np.maximum(rough[yy, :], 0.90)

    # Subtle reentry soot / char variation
    alb += (n_macro[:, :, None] - 0.5) * np.array([0.055, 0.042, 0.032], dtype=np.float32)
    alb = np.clip(alb, 0.05, 0.36)

    nrm = height_to_normal(height, strength=5.0)
    rough = np.clip(rough, 0.66, 0.92)
    ao = np.clip(ao, 0.36, 1.0)

    save_rgb("T_Cap_DarkTPS_2K_Albedo.png", alb)
    save_rgb("T_Cap_DarkTPS_2K_Normal.png", nrm)
    save_orm("T_Cap_DarkTPS_2K_ORM.png", ao, rough, metal)


# ---------------------------------------------------------------------------
# 4. Crinkled Gold Kapton MLI Foil (T_Cap_GoldMLI_2K)
# ---------------------------------------------------------------------------
def build_gold_mli():
    h1, e1 = periodic_voronoi_crinkle(RES, seed=401, n_pts=88)
    h2, e2 = periodic_voronoi_crinkle(RES, seed=402, n_pts=180)
    n_micro = tileable_noise(RES, 403, [(64, 0.5), (128, 0.3), (256, 0.2)])

    height = np.clip(h1 * 0.62 + h2 * 0.30 + n_micro * 0.08, 0.0, 1.0)
    edge = np.minimum(e1, e2 * 1.1)

    # Gold Kapton foil albedo (measured gold F0 tint, warm specular amber in creases)
    alb = np.zeros((RES, RES, 3), dtype=np.float32)
    alb[:, :, 0] = 0.91 - (1.0 - edge) * 0.10 + (n_micro - 0.5) * 0.04
    alb[:, :, 1] = 0.72 - (1.0 - edge) * 0.14 + (n_micro - 0.5) * 0.04
    alb[:, :, 2] = 0.30 - (1.0 - edge) * 0.08 + (n_micro - 0.5) * 0.03

    ao = np.clip(0.68 + edge * 0.32, 0.65, 1.0)
    rough = np.clip(0.24 + (1.0 - edge) * 0.16 + (n_micro - 0.5) * 0.06, 0.20, 0.44)
    metal = np.full((RES, RES), 0.95, dtype=np.float32)

    # Amber Kapton seam tape strips holding blankets together
    for ty in [RES // 2, RES - 18]:
        alb[ty - 14:ty + 14, :] = np.array([0.78, 0.50, 0.14], dtype=np.float32)
        rough[ty - 14:ty + 14, :] = 0.36
        metal[ty - 14:ty + 14, :] = 0.18
        height[ty - 14:ty + 14, :] = 0.60
    for tx in [RES // 2]:
        alb[:, tx - 14:tx + 14] = np.array([0.78, 0.50, 0.14], dtype=np.float32)
        rough[:, tx - 14:tx + 14] = 0.36
        metal[:, tx - 14:tx + 14] = 0.18
        height[:, tx - 14:tx + 14] = 0.60

    nrm = height_to_normal(height, strength=7.5)
    save_rgb("T_Cap_GoldMLI_2K_Albedo.png", alb)
    save_rgb("T_Cap_GoldMLI_2K_Normal.png", nrm)
    save_orm("T_Cap_GoldMLI_2K_ORM.png", ao, rough, metal)


# ---------------------------------------------------------------------------
# 5. Dark Carbon Composite / Structural Trim (T_Cap_DarkComposite_2K)
# ---------------------------------------------------------------------------
def build_dark_composite():
    yy, xx = np.mgrid[0:RES, 0:RES].astype(np.float32)
    # Tight 2x2 diagonal carbon twill weave
    cell = 8.0
    u = np.floor(xx / cell).astype(np.int32)
    v = np.floor(yy / cell).astype(np.int32)
    phase = (u + v) % 4
    is_warp = phase < 2
    fu = (xx % cell) / cell
    fv = (yy % cell) / cell
    strand_w = np.sin(fu * math.pi) * (0.7 + 0.3 * np.sin(fv * math.pi))
    strand_f = np.sin(fv * math.pi) * (0.7 + 0.3 * np.sin(fu * math.pi))
    weave = np.where(is_warp, strand_w, strand_f).astype(np.float32)

    n_macro = tileable_noise(RES, 501, [(4, 0.5), (8, 0.3), (16, 0.2)])
    base = np.array([0.225, 0.248, 0.278], dtype=np.float32)
    alb = base[None, None, :] + (weave[:, :, None] - 0.5) * 0.055 + (n_macro[:, :, None] - 0.5) * 0.035
    height = 0.45 + weave * 0.22 + (n_macro - 0.5) * 0.04
    ao = np.clip(0.82 + weave * 0.18, 0.72, 1.0)
    rough = np.clip(0.42 + (1.0 - weave) * 0.12 + (n_macro - 0.5) * 0.08, 0.34, 0.58)
    metal = np.clip(0.28 + weave * 0.08, 0.20, 0.42)

    # Panel seams & fasteners
    step = RES // 4
    for k in range(0, RES, step):
        for d in range(-2, 3):
            w_s = 1.0 - abs(d) / 3.0
            iy = (k + d) % RES
            height[iy, :] -= 0.20 * w_s
            height[:, iy] -= 0.20 * w_s
            ao[iy, :] = np.minimum(ao[iy, :], 1.0 - 0.35 * w_s)
            ao[:, iy] = np.minimum(ao[:, iy], 1.0 - 0.35 * w_s)
            alb[iy, :] *= (1.0 - 0.25 * w_s)
            alb[:, iy] *= (1.0 - 0.25 * w_s)
        xs = list(range(32, RES, 64))
        stamp_rivet_line(height, ao, metal, alb, rough, xs, [(k + 18) % RES] * len(xs), radius=3, is_painted=False)

    nrm = height_to_normal(height, strength=3.6)
    save_rgb("T_Cap_DarkComposite_2K_Albedo.png", alb)
    save_rgb("T_Cap_DarkComposite_2K_Normal.png", nrm)
    save_orm("T_Cap_DarkComposite_2K_ORM.png", ao, rough, metal)


def main():
    print(f"Generating 2K ({RES}x{RES}) capsule PBR texture sets -> {OUT_DIR}")
    build_hull_white()
    build_titanium()
    build_dark_tps()
    build_gold_mli()
    build_dark_composite()
    print("Done! All 5 2K PBR texture sets generated.")


if __name__ == "__main__":
    main()
