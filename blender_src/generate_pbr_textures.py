"""
Generates tileable aerospace & VAB hangar PBR textures (Albedo, Roughness, OpenGL Normal)
using Blender's bundled numpy + bpy.data.images so zero external dependencies are needed.
"""
import os
import math
import numpy as np
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures")
os.makedirs(TEX_DIR, exist_ok=True)


def save_rgba_png(filename, rgb_float, alpha_float=None):
    """Save HxWx3 (or HxWx4) float [0..1] numpy array as PNG via Blender image API."""
    h, w = rgb_float.shape[:2]
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb_float, 0.0, 1.0)
    if alpha_float is not None:
        rgba[:, :, 3] = np.clip(alpha_float, 0.0, 1.0)
    # Blender image pixels are bottom-to-top
    flipped = np.flipud(rgba)
    im = bpy.data.images.new("TmpTex", width=w, height=h, alpha=True)
    im.pixels.foreach_set(flipped.ravel())
    out_path = os.path.join(TEX_DIR, filename)
    im.filepath_raw = out_path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
    print(f"[TEX] Saved {filename} ({w}x{h})")


def height_to_normal(height_map, strength=2.0):
    """Convert HxW float height map [0..1] into OpenGL tangent-space normal RGB [0..1]."""
    dy, dx = np.gradient(height_map.astype(np.float32))
    nx = -dx * strength
    ny = dy * strength  # OpenGL +Y up
    nz = np.ones_like(height_map, dtype=np.float32)
    length = np.sqrt(nx * nx + ny * ny + nz * nz)
    nx /= length
    ny /= length
    nz /= length
    rgb = np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5], axis=-1)
    return rgb


def tileable_fbm(res, seed=42, octaves=4, base_freq=4):
    """Fast tileable periodic multi-octave noise using Fourier synthesis."""
    rng = np.random.default_rng(seed)
    yy, xx = np.meshgrid(np.linspace(0, 2 * math.pi, res, endpoint=False),
                         np.linspace(0, 2 * math.pi, res, endpoint=False), indexing="ij")
    acc = np.zeros((res, res), dtype=np.float32)
    amp = 1.0
    tot_amp = 0.0
    for o in range(octaves):
        f = base_freq * (2 ** o)
        for _ in range(5):
            kx = rng.integers(1, f + 1) * rng.choice([-1, 1])
            ky = rng.integers(1, f + 1) * rng.choice([-1, 1])
            ph = rng.uniform(0, 2 * math.pi)
            acc += amp * np.cos(kx * xx + ky * yy + ph)
        tot_amp += amp * 2.5
        amp *= 0.5
    acc = (acc / max(tot_amp, 1e-4)) * 0.5 + 0.5
    return np.clip(acc, 0.0, 1.0)


def build_aero_hull():
    res = 512
    noise = tileable_fbm(res, seed=101, octaves=4, base_freq=3)
    h = np.ones((res, res), dtype=np.float32) * 0.5

    # Crisp aerospace panel seam grooves (4x4 panels)
    step = res // 4
    for k in range(0, res, step):
        h[k:k+2, :] -= 0.35
        h[:, k:k+2] -= 0.35
        # Subtle micro-rivets parallel to panel seams
        for r in range(8, res, 16):
            rr0, rr1 = max(0, (k + 6) % res), min(res, ((k + 6) % res) + 2)
            h[rr0:rr1, r:r+2] += 0.18
            cc0, cc1 = max(0, (k + 6) % res), min(res, ((k + 6) % res) + 2)
            h[r:r+2, cc0:cc1] += 0.18

    h += (noise - 0.5) * 0.06
    nrm = height_to_normal(h, strength=3.2)
    save_rgba_png("T_AeroHull_Normal.png", nrm)

    # Roughness map: break up flat plastic look! (0.24 .. 0.44 with slightly rougher seams)
    rough = 0.28 + (noise - 0.5) * 0.14 + (0.5 - np.clip(h, 0.0, 0.5)) * 0.35
    rough_rgb = np.repeat(np.clip(rough, 0.14, 0.65)[:, :, None], 3, axis=-1)
    save_rgba_png("T_AeroHull_Roughness.png", rough_rgb)


def build_gold_foil():
    """Crinkled spacecraft MLI gold thermal foil normal + roughness map."""
    res = 256
    n1 = tileable_fbm(res, seed=303, octaves=5, base_freq=6)
    n2 = tileable_fbm(res, seed=404, octaves=4, base_freq=10)
    # Sharp crinkle ridges via absfold
    crinkle = 1.0 - np.abs(n1 * 2.0 - 1.0) * 0.65 - np.abs(n2 * 2.0 - 1.0) * 0.35
    nrm = height_to_normal(crinkle, strength=5.5)
    save_rgba_png("T_GoldFoil_Normal.png", nrm)


def build_solar_cells():
    """Photovoltaic deep-sapphire solar cell grid albedo + normal."""
    res = 256
    alb = np.zeros((res, res, 3), dtype=np.float32)
    # Rich photovoltaic sapphire blue with subtle silicon wafer variation
    wafer = tileable_fbm(res, seed=505, octaves=3, base_freq=5)
    alb[:, :, 0] = 0.03 + wafer * 0.02
    alb[:, :, 1] = 0.10 + wafer * 0.05
    alb[:, :, 2] = 0.34 + wafer * 0.10

    h = np.ones((res, res), dtype=np.float32) * 0.5
    # 4x8 cell borders (dark gap) + fine silver finger busbars
    for gy in range(0, res, res // 4):
        alb[gy:gy+3, :] = [0.02, 0.03, 0.05]
        h[gy:gy+3, :] = 0.15
    for gx in range(0, res, res // 8):
        alb[:, gx:gx+3] = [0.02, 0.03, 0.05]
        h[:, gx:gx+3] = 0.15
        # Silver busbar down center of each cell column
        bx = (gx + res // 16) % res
        alb[:, bx:bx+2] = [0.72, 0.76, 0.82]
        h[:, bx:bx+2] = 0.65
    # Horizontal thin collector lines
    for fy in range(8, res, 16):
        alb[fy:fy+1, :] = alb[fy:fy+1, :] * 0.5 + np.array([0.45, 0.50, 0.58]) * 0.5

    save_rgba_png("T_SolarCell_Albedo.png", alb)
    save_rgba_png("T_SolarCell_Normal.png", height_to_normal(h, strength=3.0))


def build_hangar_concrete():
    """Industrial polished VAB concrete slab floor texture."""
    res = 512
    n1 = tileable_fbm(res, seed=707, octaves=5, base_freq=4)
    n2 = tileable_fbm(res, seed=808, octaves=3, base_freq=12)
    base = 0.30 + (n1 - 0.5) * 0.09 + (n2 - 0.5) * 0.04
    alb = np.stack([base * 0.98, base * 0.99, base * 1.02], axis=-1)

    h = n1 * 0.3 + n2 * 0.15
    # Concrete expansion joint grid (4x4 slabs)
    step = res // 4
    for k in range(0, res, step):
        alb[k:k+3, :] *= 0.58
        alb[:, k:k+3] *= 0.58
        h[k:k+3, :] -= 0.45
        h[:, k:k+3] -= 0.45

    rough = 0.52 + (0.5 - n1) * 0.24
    save_rgba_png("T_HangarFloor_Albedo.png", alb)
    save_rgba_png("T_HangarFloor_Roughness.png", np.repeat(np.clip(rough, 0.28, 0.88)[:, :, None], 3, axis=-1))
    save_rgba_png("T_HangarFloor_Normal.png", height_to_normal(h, strength=3.5))


def build_exterior_grass_and_asphalt():
    res = 256
    g1 = tileable_fbm(res, seed=901, octaves=5, base_freq=5)
    g2 = tileable_fbm(res, seed=902, octaves=4, base_freq=14)
    grass = np.zeros((res, res, 3), dtype=np.float32)
    grass[:, :, 0] = 0.17 + g1 * 0.11 + (g2 - 0.5) * 0.04
    grass[:, :, 1] = 0.36 + g1 * 0.16 + (g2 - 0.5) * 0.06
    grass[:, :, 2] = 0.11 + g1 * 0.06
    save_rgba_png("T_Grass_Albedo.png", grass)

    a1 = tileable_fbm(res, seed=955, octaves=5, base_freq=8)
    asp = 0.17 + (a1 - 0.5) * 0.07
    asphalt = np.stack([asp, asp * 1.01, asp * 1.04], axis=-1)
    save_rgba_png("T_Asphalt_Albedo.png", asphalt)


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_aero_hull()
    build_gold_foil()
    build_solar_cells()
    build_hangar_concrete()
    build_exterior_grass_and_asphalt()
    print("[TEX] All PBR textures generated successfully.")
