#!/usr/bin/env python3
"""
Builds two shared-VRAM 2K (2048x2048) CC0-composited Aerospace Connector & Heat Shield PBR Texture Sets
in assets/textures/capsules/ using cached CC0 ambientCG scans (`Metal009`, `Metal028`, `Fabric004`):

  1. T_Conn_Hazard_2K_{Albedo,Normal,ORM}.png:
     Pyrotechnic stage/capsule separator band with brushed gunmetal borders, crisp 45-degree
     industrial aerospace yellow/charcoal separation chevrons, recessed panel joints, micro-rivets,
     and subtle bare-metal edge wear.

  2. T_HeatShield_PICA_2K_{Albedo,Normal,ORM}.png:
     Polar-mapped NASA Orion AVCOAT / SpaceX PICA-X ablative reentry heat shield with staggered
     concentric curved thermal tiles, recessed phenolic-resin mortar seams, radial scorch patina,
     and woven carbon-phenolic micro-grain.
"""

import os
import math
import numpy as np
from PIL import Image

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
CACHE_DIR = os.path.join(SCRIPT_DIR, "cc0_cache")
OUT_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
os.makedirs(OUT_DIR, exist_ok=True)

RES = 2048


def load_cc0_map(folder: str, suffix_keys: list[str], mode: str = "RGB") -> np.ndarray | None:
    if not os.path.isdir(folder):
        return None
    for key in suffix_keys:
        for fn in os.listdir(folder):
            low = fn.lower()
            if key.lower() in low and (low.endswith(".png") or low.endswith(".jpg")):
                im = Image.open(os.path.join(folder, fn)).convert(mode)
                if im.size != (RES, RES):
                    im = im.resize((RES, RES), resample=Image.BICUBIC)
                return np.asarray(im, dtype=np.float32) / 255.0
    return None


def height_to_normal(height: np.ndarray, strength: float = 4.0) -> np.ndarray:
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
    arr = np.clip(rgb01 * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(arr, mode="RGB").save(path, optimize=True)
    print(f"  wrote {path} ({os.path.getsize(path) / 1024:.0f} KB)")


def build_pyro_hazard_2k() -> None:
    print("Building T_Conn_Hazard_2K...")
    m09_dir = os.path.join(CACHE_DIR, "Metal009")
    m28_dir = os.path.join(CACHE_DIR, "Metal028")
    m_nrm = load_cc0_map(m09_dir, ["NormalGL", "Normal"], "RGB")
    m_rgh = load_cc0_map(m28_dir, ["Roughness"], "L")
    if m_rgh is None:
        m_rgh = load_cc0_map(m09_dir, ["Roughness"], "L")
    if m_nrm is None:
        m_nrm = np.dstack([np.full((RES, RES), 0.5, np.float32), np.full((RES, RES), 0.5, np.float32), np.ones((RES, RES), np.float32)])
    if m_rgh is None:
        m_rgh = np.full((RES, RES), 0.42, np.float32)

    u = np.linspace(0.0, 1.0, RES, endpoint=False, dtype=np.float32)[None, :]
    v = np.linspace(0.0, 1.0, RES, endpoint=False, dtype=np.float32)[:, None]

    # Band layout: top & bottom brushed titanium trim, central pyrotechnic yellow/charcoal diagonal chevrons
    in_chevron = (v >= 0.22) & (v <= 0.78)
    in_trim = ~in_chevron

    # 16 crisp 45-degree alternating hazard chevrons around the circumference
    diag = (u * 16.0 + v * 2.15) % 1.0
    is_yellow = in_chevron & (diag < 0.52)
    is_charcoal = in_chevron & (~is_yellow)

    # Subtle edge-wear scratches along the horizontal band boundaries using high-frequency metal roughness
    edge_dist = np.minimum(np.abs(v - 0.22), np.abs(v - 0.78))
    wear_mask = (edge_dist < 0.022) & (m_rgh < 0.36)

    # Panel seams every 1/8 around circumference + horizontal groove right at 0.22 and 0.78 + mid separation line at 0.50
    h_seam = np.zeros((RES, RES), dtype=np.float32)
    for sv in (0.22, 0.50, 0.78):
        dist = np.abs(v - sv)
        w = 0.0045 if sv != 0.50 else 0.0065
        h_seam = np.maximum(h_seam, np.clip(1.0 - dist / w, 0.0, 1.0))

    v_seam = np.zeros((RES, RES), dtype=np.float32)
    for k in range(8):
        su = k / 8.0
        du = np.minimum(np.abs(u - su), 1.0 - np.abs(u - su))
        v_seam = np.maximum(v_seam, np.clip(1.0 - du / 0.0020, 0.0, 1.0))

    groove = np.clip(np.maximum(h_seam, v_seam * 0.85), 0.0, 1.0)

    # Micro-rivet rows along upper & lower titanium borders (V = 0.11 and V = 0.89)
    rivets = np.zeros((RES, RES), dtype=np.float32)
    n_riv = 64
    u_riv = ((u * n_riv) % 1.0) - 0.5
    for rv in (0.11, 0.89):
        dv = (v - rv) * (n_riv * 0.25)
        r2 = u_riv * u_riv + dv * dv
        rivets = np.maximum(rivets, np.clip(1.0 - r2 / (0.16 * 0.16), 0.0, 1.0))

    # Build Albedo
    albedo = np.zeros((RES, RES, 3), dtype=np.float32)
    # Brushed dark titanium trim
    trim_col = np.array([0.22, 0.24, 0.27], dtype=np.float32) * (0.86 + 0.28 * (1.0 - m_rgh[:, :, None]))
    # Aerospace safety amber-yellow (high readability, realistic weathered paint)
    yel_col = np.array([0.86, 0.62, 0.09], dtype=np.float32) * (0.90 + 0.18 * (1.0 - m_rgh[:, :, None]))
    # Matte charcoal thermal paint
    blk_col = np.array([0.075, 0.082, 0.095], dtype=np.float32) * (0.88 + 0.22 * (1.0 - m_rgh[:, :, None]))
    # Bare bright metal scratches
    scratch_col = np.array([0.64, 0.67, 0.72], dtype=np.float32)

    albedo = np.where(in_trim[:, :, None], trim_col, albedo)
    albedo = np.where(is_yellow[:, :, None], yel_col, albedo)
    albedo = np.where(is_charcoal[:, :, None], blk_col, albedo)
    albedo = np.where(wear_mask[:, :, None], scratch_col, albedo)
    # Darken recessed grooves & subtle rivet rim shading
    albedo *= (1.0 - 0.58 * groove[:, :, None])
    albedo = np.clip(albedo + 0.08 * rivets[:, :, None], 0.0, 1.0)

    # Height -> Normal + CC0 detail normal
    height = 0.5 - 0.42 * groove + 0.20 * rivets
    n_struct = height_to_normal(height, strength=5.2)
    n_final = blend_normals_rnm(n_struct, m_nrm, detail_weight=0.38)

    # ORM: R=AO, G=Roughness, B=Metallic
    ao = np.clip(1.0 - 0.55 * groove - 0.12 * rivets, 0.35, 1.0)
    rough = np.where(in_trim, 0.34 + 0.22 * m_rgh, np.where(is_yellow, 0.32 + 0.18 * m_rgh, 0.58 + 0.20 * m_rgh))
    rough = np.where(wear_mask, 0.22, rough)
    rough = np.clip(rough + 0.25 * groove, 0.15, 0.92)
    metal = np.where(in_trim | wear_mask, 0.88, 0.08).astype(np.float32)
    metal = np.where(rivets > 0.35, 0.92, metal)
    orm = np.stack([ao, rough, metal], axis=-1)

    save_rgb("T_Conn_Hazard_2K_Albedo.png", albedo)
    save_rgb("T_Conn_Hazard_2K_Normal.png", n_final)
    save_rgb("T_Conn_Hazard_2K_ORM.png", orm)


def build_heatshield_pica_2k() -> None:
    print("Building T_HeatShield_PICA_2K...")
    fab_dir = os.path.join(CACHE_DIR, "Fabric004")
    m28_dir = os.path.join(CACHE_DIR, "Metal028")
    f_nrm = load_cc0_map(fab_dir, ["NormalGL", "Normal"], "RGB")
    f_rgh = load_cc0_map(fab_dir, ["Roughness"], "L")
    m_rgh = load_cc0_map(m28_dir, ["Roughness"], "L")
    if f_nrm is None:
        f_nrm = np.dstack([np.full((RES, RES), 0.5, np.float32), np.full((RES, RES), 0.5, np.float32), np.ones((RES, RES), np.float32)])
    if f_rgh is None:
        f_rgh = np.full((RES, RES), 0.78, np.float32)
    if m_rgh is None:
        m_rgh = np.full((RES, RES), 0.65, np.float32)

    # Polar coordinates centered at (0.5, 0.5), active disc radius r <= 0.50
    lin = np.linspace(-0.5, 0.5, RES, dtype=np.float32)
    gx, gy = np.meshgrid(lin, lin)
    r = np.sqrt(gx * gx + gy * gy)
    ang = np.arctan2(gy, gx)  # [-pi, pi]
    ang01 = (ang + math.pi) / (2.0 * math.pi)  # [0, 1)

    # Concentric AVCOAT / PICA-X thermal tile rings with staggered radial seams!
    ring_radii = [0.09, 0.175, 0.260, 0.345, 0.425, 0.495]
    ring_counts = [8, 14, 20, 28, 36, 44]

    seam = np.zeros((RES, RES), dtype=np.float32)
    tile_tone = np.zeros((RES, RES), dtype=np.float32)

    # Concentric ring mortar seams
    for rr in ring_radii:
        d = np.abs(r - rr)
        seam = np.maximum(seam, np.clip(1.0 - d / 0.0028, 0.0, 1.0))

    # Staggered radial seams per ring + subtle per-tile tonal variation (authentic hand-laid AVCOAT blocks!)
    r_prev = 0.0
    for idx, (r_next, n_tiles) in enumerate(zip(ring_radii, ring_counts)):
        in_ring = (r >= r_prev) & (r < r_next)
        phase = 0.5 * (idx % 2) / n_tiles
        a_shift = (ang01 + phase) % 1.0
        tile_idx = np.floor(a_shift * n_tiles)
        # Distance to nearest radial tile edge in arc-length units
        frac = (a_shift * n_tiles) % 1.0
        edge_a = np.minimum(frac, 1.0 - frac)
        arc_dist = edge_a * (2.0 * math.pi * np.maximum(r, 0.02)) / n_tiles
        r_seam = np.clip(1.0 - arc_dist / 0.0026, 0.0, 1.0)
        seam = np.where(in_ring, np.maximum(seam, r_seam), seam)

        # Deterministic per-tile subtle hue/value variation
        hval = np.sin(tile_idx * 12.9898 + idx * 78.233) * 43758.5453
        h01 = hval - np.floor(hval)
        tile_tone = np.where(in_ring, h01, tile_tone)
        r_prev = r_next

    # Outer compression ring subtle variation for r >= 0.495
    tile_tone = np.where(r >= 0.495, 0.5, tile_tone)

    # Authentic reentry plasma scorch patina: deeper scorched charcoal-brown core, warm phenolic-copper outer ring, radial plasma streaks
    r_norm = np.clip(r / 0.50, 0.0, 1.0)
    streaks = 0.5 + 0.5 * np.sin(ang * 24.0 + m_rgh * 5.0) * np.sin(ang * 9.0 - r_norm * 4.0)
    center_col = np.array([0.16, 0.115, 0.088], dtype=np.float32)  # Deep charred phenolic carbon
    mid_col = np.array([0.27, 0.185, 0.125], dtype=np.float32)     # Warm toasted AVCOAT brown
    rim_col = np.array([0.20, 0.155, 0.120], dtype=np.float32)     # Scorched shoulder ring

    w_mid = np.clip(np.sin(r_norm * math.pi), 0.0, 1.0)[:, :, None]
    base_col = center_col * (1.0 - r_norm[:, :, None]) + rim_col * r_norm[:, :, None]
    base_col = base_col * (1.0 - 0.55 * w_mid) + mid_col * (0.55 * w_mid)

    # Apply per-tile variation + radial scorch streaks + micro-grain
    albedo = base_col * (0.86 + 0.24 * tile_tone[:, :, None])
    albedo *= (0.90 + 0.18 * streaks[:, :, None])
    albedo *= (0.88 + 0.22 * (1.0 - m_rgh[:, :, None]))
    # Dark phenolic mortar seams
    mortar_col = np.array([0.045, 0.038, 0.034], dtype=np.float32)
    albedo = albedo * (1.0 - seam[:, :, None]) + mortar_col * seam[:, :, None]
    albedo = np.clip(albedo, 0.0, 1.0)

    # Height -> Normal blended with woven Fabric004 micro-grain
    height = 0.55 - 0.45 * seam + 0.05 * tile_tone
    n_struct = height_to_normal(height, strength=5.8)
    n_final = blend_normals_rnm(n_struct, f_nrm, detail_weight=0.55)

    # ORM: matte charred ablator with strong seam AO and slight glossy vitrified outer sheen
    ao = np.clip(1.0 - 0.68 * seam, 0.25, 1.0)
    rough = np.clip(0.68 + 0.20 * f_rgh - 0.08 * streaks + 0.15 * seam, 0.52, 0.96)
    metal = np.clip(0.06 + 0.05 * (1.0 - r_norm) * (1.0 - seam), 0.02, 0.14).astype(np.float32)
    orm = np.stack([ao, rough, metal], axis=-1)

    save_rgb("T_HeatShield_PICA_2K_Albedo.png", albedo)
    save_rgb("T_HeatShield_PICA_2K_Normal.png", n_final)
    save_rgb("T_HeatShield_PICA_2K_ORM.png", orm)


if __name__ == "__main__":
    build_pyro_hazard_2k()
    build_heatshield_pica_2k()
    print("Done generating 2K Connector & Heat Shield PBR texture sets!")
