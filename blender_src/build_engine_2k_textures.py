#!/usr/bin/env python3
"""
Builds shared-VRAM 2K (2048x2048) CC0-composited Aerospace Rocket Engine PBR Texture Sets
in assets/textures/capsules/ using cached CC0 ambientCG scanned metals (`Metal009` & `Metal051A`):

  1. T_Eng_NozzleBell_2K_{Albedo,Normal,ORM}.png:
     Heat-tinted regenerative-cooled Inconel / Niobium engine bell with dense longitudinal
     cooling-channel micro-ribs, machined circumferential weld seams, subtle straw-gold ->
     cobalt-violet -> soot-charcoal thermal oxidation bands, and brushed metallic sheen.

  2. T_Eng_CopperCoil_2K_{Albedo,Normal,ORM}.png:
     Brazed aerospace copper-nickel / Monel combustion chamber & turbopump jacket with
     tight helical/circumferential cooling channel grooves and warm metallic luster.
"""

import os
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
    u8 = np.clip(rgb01 * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(path, format="PNG", compress_level=5)
    print(f"[2K ENG PBR] Saved {name} ({os.path.getsize(path) / 1024:.0f} KB)")


def build_engine_textures():
    m09_rough = load_cc0_map(os.path.join(CACHE_DIR, "Metal009"), ["_Roughness"], mode="L")
    m09_norm = load_cc0_map(os.path.join(CACHE_DIR, "Metal009"), ["_NormalGL"], mode="RGB")
    m51_rough = load_cc0_map(os.path.join(CACHE_DIR, "Metal051A"), ["_Roughness"], mode="L")
    m51_norm = load_cc0_map(os.path.join(CACHE_DIR, "Metal051A"), ["_NormalGL"], mode="RGB")

    r09_var = ((m09_rough - np.mean(m09_rough)) / (np.std(m09_rough) + 1e-5)) if m09_rough is not None else np.zeros((RES, RES), np.float32)
    r51_var = ((m51_rough - np.mean(m51_rough)) / (np.std(m51_rough) + 1e-5)) if m51_rough is not None else np.zeros((RES, RES), np.float32)

    # -----------------------------------------------------------------------
    # 1. Heat-Tinted Regenerative Inconel Nozzle Bell (T_Eng_NozzleBell_2K)
    # -----------------------------------------------------------------------
    u_ang = np.linspace(0.0, 128.0 * 2.0 * np.pi, RES, endpoint=False, dtype=np.float32)  # 128 regenerative cooling channels!
    v_lin = np.linspace(0.0, 1.0, RES, dtype=np.float32)[:, None]

    # Rounded vertical regenerative cooling tubes (sharp valleys between brazed alloy tubes!)
    tubes = np.broadcast_to(np.power(np.abs(np.cos(u_ang * 0.5)), 0.55)[None, :], (RES, RES))
    height = (0.40 + 0.42 * tubes).copy()
    ao = np.clip(0.58 + 0.42 * tubes, 0.45, 1.0).copy()

    # Subtle machined horizontal brazing rings along the bell height
    for vy in (0.18, 0.42, 0.68, 0.88):
        y0 = int(vy * RES)
        for dy in range(-12, 13):
            yy = (y0 + dy) % RES
            w = 1.0 - abs(dy) / 13.0
            height[yy, :] = height[yy, :] * (1.0 - 0.65 * w) + 0.88 * (0.65 * w)
            ao[yy, :] = np.minimum(ao[yy, :], 1.0 - 0.25 * (1.0 - abs(dy - 9) / 4.0) if abs(dy) > 7 else 1.0)

    # Thermal oxidation heat-tint gradient: dark gunmetal -> straw bronze -> subtle tempered steel-blue -> charred skirt!
    c_top = np.array([0.34, 0.35, 0.38], dtype=np.float32)    # Brushed Inconel upper throat
    c_straw = np.array([0.44, 0.36, 0.27], dtype=np.float32)  # Tempered straw-bronze heat band
    c_blue = np.array([0.26, 0.29, 0.36], dtype=np.float32)   # Heat-blued superalloy zone
    c_soot = np.array([0.16, 0.16, 0.18], dtype=np.float32)   # Carbon-kissed exit rim

    alb = np.zeros((RES, RES, 3), dtype=np.float32)
    w1 = np.clip(v_lin / 0.35, 0.0, 1.0)
    w2 = np.clip((v_lin - 0.35) / 0.35, 0.0, 1.0)
    w3 = np.clip((v_lin - 0.70) / 0.30, 0.0, 1.0)
    grad = c_top * (1.0 - w1) + c_straw * w1
    grad = grad * (1.0 - w2) + c_blue * w2
    grad = grad * (1.0 - w3) + c_soot * w3
    alb[:, :, :] = grad * (0.82 + 0.18 * tubes[:, :, None]) + np.clip(r09_var[:, :, None] * 0.025, -0.05, 0.05)

    rough = np.clip(0.27 + 0.14 * (1.0 - tubes) + 0.10 * w3 + r09_var * 0.045, 0.16, 0.56)
    metal = np.clip(0.94 - 0.12 * w3 - 0.08 * (1.0 - tubes), 0.72, 0.98)

    n_rib = height_to_normal(height, strength=5.0)
    n_final = blend_normals_rnm(n_rib, m09_norm, detail_weight=0.35) if m09_norm is not None else n_rib

    save_rgb("T_Eng_NozzleBell_2K_Albedo.png", np.clip(alb, 0.0, 1.0))
    save_rgb("T_Eng_NozzleBell_2K_Normal.png", n_final)
    save_rgb("T_Eng_NozzleBell_2K_ORM.png", np.stack([ao, rough, metal], axis=-1))

    # -----------------------------------------------------------------------
    # 2. Brazed Copper-Nickel Regenerative Jacket (T_Eng_CopperCoil_2K)
    # -----------------------------------------------------------------------
    v_coil = np.linspace(0.0, 96.0 * 2.0 * np.pi, RES, endpoint=False, dtype=np.float32)[:, None]
    coils = np.broadcast_to(np.power(np.abs(np.cos(v_coil * 0.5)), 0.55), (RES, RES))
    h_cu = (0.42 + 0.40 * coils).copy()
    ao_cu = np.clip(0.62 + 0.38 * coils, 0.48, 1.0).copy()
    alb_cu = np.broadcast_to(np.array([0.82, 0.46, 0.25], dtype=np.float32), (RES, RES, 3)).copy()
    alb_cu *= (0.80 + 0.20 * coils[:, :, None])
    alb_cu += np.clip(r51_var[:, :, None] * 0.030, -0.06, 0.06)
    rough_cu = np.clip(0.24 + 0.14 * (1.0 - coils) + r51_var * 0.04, 0.15, 0.46)
    metal_cu = np.full((RES, RES), 0.96, dtype=np.float32)

    n_cu = height_to_normal(h_cu, strength=4.2)
    n_cu_final = blend_normals_rnm(n_cu, m51_norm, detail_weight=0.30) if m51_norm is not None else n_cu

    save_rgb("T_Eng_CopperCoil_2K_Albedo.png", np.clip(alb_cu, 0.0, 1.0))
    save_rgb("T_Eng_CopperCoil_2K_Normal.png", n_cu_final)
    save_rgb("T_Eng_CopperCoil_2K_ORM.png", np.stack([ao_cu, rough_cu, metal_cu], axis=-1))


if __name__ == "__main__":
    build_engine_textures()
