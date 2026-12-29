#!/usr/bin/env python3
"""
Builds shared-VRAM 2K (2048x2048) CC0-composited Aerospace Cryogenic SOFI Spray-Foam PBR Maps
(`T_Tank_CryoFoam_2K_{Albedo,Normal,ORM}.png`) in assets/textures/capsules/ using our cached
CC0 ambientCG scanned micro-surfaces (`Metal028` & `Fabric004`).

Design Language: NASA SLS / Space Shuttle External Tank / KSP2 Heavy Cryo Tank —
multi-tone burnt-amber/ochre polyurethane spray-on foam insulation with horizontal weld-land
grooves, subtle vertical machined stringer bands, tactile orange-peel micro-foam bump, subtle
frost/scuff roughness modulation (zero plastic gloss!), and clean aerospace seam rivets.
"""

import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
CACHE_DIR = os.path.join(SCRIPT_DIR, "cc0_cache")
OUT_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
os.makedirs(OUT_DIR, exist_ok=True)

RES = 2048


def load_cc0_map(folder: str, suffix_keys: list[str], mode: str = "RGB") -> np.ndarray | None:
    if not os.path.isdir(folder):
        return None
    files = os.listdir(folder)
    for key in suffix_keys:
        for fn in files:
            low = fn.lower()
            if key.lower() in low and (low.endswith(".png") or low.endswith(".jpg")):
                im = Image.open(os.path.join(folder, fn)).convert(mode)
                if im.size != (RES, RES):
                    im = im.resize((RES, RES), resample=Image.BICUBIC)
                return np.asarray(im, dtype=np.float32) / 255.0
    return None


def tileable_fbm(res: int, octaves: list[tuple[int, float]], seed: int = 42) -> np.ndarray:
    """Fast, strictly tileable multi-octave value noise via bicubic upsampling."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((res, res), dtype=np.float32)
    w_sum = 0.0
    for grid, weight in octaves:
        base = rng.uniform(0.0, 1.0, (grid, grid)).astype(np.float32)
        # Pad wrap-around before resize for seamless tiling
        pad = 2
        padded = np.pad(base, ((pad, pad), (pad, pad)), mode="wrap")
        im = Image.fromarray((padded * 255.0).astype(np.uint8), mode="L")
        up_size = int(round(res * (grid + 2 * pad) / grid))
        up = np.asarray(im.resize((up_size, up_size), resample=Image.BICUBIC), dtype=np.float32) / 255.0
        off = int(round(res * pad / grid))
        crop = up[off:off + res, off:off + res]
        if crop.shape != (res, res):
            crop = np.asarray(Image.fromarray((crop * 255).astype(np.uint8)).resize((res, res), Image.BICUBIC), dtype=np.float32) / 255.0
        acc += crop * weight
        w_sum += weight
    out = acc / max(w_sum, 1e-6)
    return (out - np.mean(out)) / (np.std(out) + 1e-5)


def height_to_normal(height: np.ndarray, strength: float = 3.2) -> np.ndarray:
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    nx = -dx * strength
    ny = dy * strength
    nz = np.ones_like(height, dtype=np.float32)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    return np.clip(np.stack([nx * inv * 0.5 + 0.5, ny * inv * 0.5 + 0.5, nz * inv * 0.5 + 0.5], axis=-1), 0.0, 1.0)


def blend_normals_rnm(n_base: np.ndarray, n_detail: np.ndarray, detail_weight: float = 1.0) -> np.ndarray:
    b = n_base * 2.0 - 1.0
    d = (n_detail * 2.0 - 1.0) * np.array([detail_weight, detail_weight, 1.0], dtype=np.float32)
    d[:, :, 2] = np.sqrt(np.maximum(1.0 - np.clip(d[:, :, 0] ** 2 + d[:, :, 1] ** 2, 0.0, 0.98), 0.02))
    t = b + np.array([0.0, 0.0, 1.0], dtype=np.float32)
    u = d * np.array([-1.0, -1.0, 1.0], dtype=np.float32)
    r = t * (np.sum(t * u, axis=-1, keepdims=True) / np.maximum(t[:, :, 2:3], 1e-4)) - u
    r /= np.sqrt(np.sum(r * r, axis=-1, keepdims=True) + 1e-8)
    return np.clip(r * 0.5 + 0.5, 0.0, 1.0)


def save_rgb(name: str, rgb01: np.ndarray) -> None:
    path = os.path.join(OUT_DIR, name)
    u8 = np.clip(rgb01 * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(path, format="PNG", compress_level=5)
    print(f"[2K TANK PBR] Saved {name} ({os.path.getsize(path) / 1024:.0f} KB)")


def build_cryo_foam_2k():
    m28_rough = load_cc0_map(os.path.join(CACHE_DIR, "Metal028"), ["_Roughness"], mode="L")
    fab_norm = load_cc0_map(os.path.join(CACHE_DIR, "Fabric004"), ["_NormalGL"], mode="RGB")

    # Multi-scale NASA SLS spray-on polyurethane foam mottling & fine orange-peel grain
    broad_mottle = tileable_fbm(RES, [(12, 0.50), (28, 0.30), (64, 0.20)], seed=701)
    foam_pebble = tileable_fbm(RES, [(96, 0.45), (192, 0.35), (384, 0.20)], seed=709)

    if m28_rough is not None:
        m28_var = (m28_rough - np.mean(m28_rough)) / (np.std(m28_rough) + 1e-5)
    else:
        m28_var = broad_mottle

    # Authentic multi-tone SLS burnt-amber / terracotta / ochre SOFI foam (rich, realistic, non-plastic!)
    base_col = np.array([0.74, 0.31, 0.11], dtype=np.float32)
    alb = np.broadcast_to(base_col, (RES, RES, 3)).copy()
    # Warm sunlit ochre mottling & darker cured-foam streaks
    alb[:, :, 0] += broad_mottle * 0.055 + foam_pebble * 0.022
    alb[:, :, 1] += broad_mottle * 0.036 + foam_pebble * 0.015
    alb[:, :, 2] += broad_mottle * 0.014 + foam_pebble * 0.008

    # Height, AO, Roughness (tactile matte/satin foam 0.52..0.76), Metallic (0.0 on foam!)
    height = 0.55 + broad_mottle * 0.055 + foam_pebble * 0.085
    ao = np.clip(0.95 + broad_mottle * 0.04 + foam_pebble * 0.03, 0.78, 1.0)
    rough = np.clip(0.64 + broad_mottle * 0.055 + m28_var * 0.045 - foam_pebble * 0.02, 0.46, 0.82)
    metal = np.zeros((RES, RES), dtype=np.float32)

    # Subtle vertical spray-gun / machined cryo-barrel rib bands (16 per UV wrap)
    xs_grid = np.linspace(0.0, 16.0 * 2.0 * np.pi, RES, endpoint=False, dtype=np.float32)
    rib_wave = np.sin(xs_grid)[None, :]
    height += rib_wave * 0.025
    ao *= (1.0 - 0.035 * np.maximum(-rib_wave, 0.0))

    # Horizontal barrel weld-land foam closeout bands (4 bands per UV height, darkened amber seams)
    rng = np.random.default_rng(713)
    n_bands = 4
    bh = RES // n_bands
    for bi in range(n_bands):
        y0 = bi * bh
        # Slight curing shade shift between poured foam barrel sections
        tone = rng.uniform(-0.035, 0.035)
        alb[y0:y0 + bh, :, 0] += tone
        alb[y0:y0 + bh, :, 1] += tone * 0.65
        # Darker hand-sprayed closeout band around circumferential weld seam
        for dy in range(-28, 29):
            yy = (y0 + dy) % RES
            band_w = 1.0 - abs(dy) / 29.0
            alb[yy, :, 0] *= (1.0 - 0.14 * band_w)
            alb[yy, :, 1] *= (1.0 - 0.19 * band_w)
            alb[yy, :, 2] *= (1.0 - 0.16 * band_w)
            height[yy, :] += 0.045 * np.sin(band_w * np.pi)
            rough[yy, :] = np.clip(rough[yy, :] + 0.06 * band_w, 0.45, 0.86)
        # Sharp panel groove right at weld center
        for dy in range(-3, 4):
            yy = (y0 + dy) % RES
            gw = 1.0 - abs(dy) / 4.0
            height[yy, :] -= 0.28 * gw
            ao[yy, :] = np.minimum(ao[yy, :], 1.0 - 0.48 * gw)
            alb[yy, :] *= (1.0 - 0.30 * gw)

    # Vertical thermal-expansion panel closeout seams (4 per UV width)
    for vi in range(4):
        x0 = vi * (RES // 4)
        for dx in range(-3, 4):
            xx = (x0 + dx) % RES
            gw = 1.0 - abs(dx) / 4.0
            height[:, xx] -= 0.24 * gw
            ao[:, xx] = np.minimum(ao[:, xx], 1.0 - 0.42 * gw)
            alb[:, xx] *= (1.0 - 0.26 * gw)

    # Subtle faded dark-charcoal aerospace stencil markings on the foam closeout
    pil_alb = Image.fromarray(np.clip(alb * 255.0, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(pil_alb)
    font = None
    for fp in ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"]:
        if os.path.exists(fp):
            try:
                font = ImageFont.truetype(fp, 24)
                break
            except OSError:
                pass
    for tx, ty, txt in [
        (80, 74, "LOX / LH2 CRYO-SOFI  //  DO NOT PUNCTURE"),
        (1100, 586, "STA-420 WELD LAND  //  PRESSURIZED 240 kPa"),
        (120, 1098, "CAUTION: CRYOGENIC VENT ZONE"),
        (1140, 1610, "NO STEP  //  THERMAL FOAM"),
    ]:
        draw.text((tx, ty), txt, fill=(66, 28, 12), font=font)
    alb = np.asarray(pil_alb, dtype=np.float32) / 255.0

    # Composite normal map: foam pebble + weld grooves + subtle scanned CC0 Fabric004 micro-grain
    n_foam = height_to_normal(height, strength=4.2)
    if fab_norm is not None:
        n_final = blend_normals_rnm(n_foam, fab_norm, detail_weight=0.22)
    else:
        n_final = n_foam

    save_rgb("T_Tank_CryoFoam_2K_Albedo.png", np.clip(alb, 0.0, 1.0))
    save_rgb("T_Tank_CryoFoam_2K_Normal.png", n_final)
    save_rgb("T_Tank_CryoFoam_2K_ORM.png", np.stack([np.clip(ao, 0.0, 1.0), np.clip(rough, 0.06, 1.0), metal], axis=-1))


if __name__ == "__main__":
    build_cryo_foam_2k()
