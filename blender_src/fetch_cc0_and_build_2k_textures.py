#!/usr/bin/env python3
"""
Downloads 100% Free CC0 Real-World Photographic HDRI & 3D-Scanned PBR Materials:
  1. Poly Haven CC0 2K HDRI: `aircraft_workshop_01` -> assets/textures/hdri/aircraft_workshop_01_2k.hdr
  2. ambientCG CC0 2K Scanned PBR Sets (cached in blender_src/cc0_cache/):
     - Foil002     (Real 3D-scanned crinkled gold space foil)
     - Metal051A   (Real 3D-scanned brushed aerospace aluminum)
     - Metal009    (Real 3D-scanned brushed scratched steel)
     - Metal028    (Real 3D-scanned coated sheet metal micro-roughness & normal)
     - Fabric004   (Real 3D-scanned dark woven carbon composite)

Then composites these real scanned micro-surfaces with aerospace panel seams, countersunk rivets,
dark KSP2 thermal tile grout, and technical markings into 5 glossy/metallic 2K (2048x2048) PBR sets
in assets/textures/capsules/:
  - T_Cap_HullWhite_2K_{Albedo,Normal,ORM}.png
  - T_Cap_Titanium_2K_{Albedo,Normal,ORM}.png
  - T_Cap_DarkTPS_2K_{Albedo,Normal,ORM}.png
  - T_Cap_GoldMLI_2K_{Albedo,Normal,ORM}.png
  - T_Cap_DarkComposite_2K_{Albedo,Normal,ORM}.png
"""

import os
import io
import json
import math
import zipfile
import urllib.request
import numpy as np
from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
CACHE_DIR = os.path.join(SCRIPT_DIR, "cc0_cache")
HDRI_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "hdri")
OUT_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
CREDITS_PATH = os.path.join(PROJECT_DIR, "ASSET_CREDITS.md")

os.makedirs(CACHE_DIR, exist_ok=True)
os.makedirs(HDRI_DIR, exist_ok=True)
os.makedirs(OUT_DIR, exist_ok=True)

RES = 2048
UA = {"User-Agent": "SkywardAerospaceSimulator/1.0 (CC0 Asset Pipeline)"}


def http_get(url: str, timeout: int = 45) -> bytes:
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def fetch_polyhaven_hdri(asset_id: str = "aircraft_workshop_01") -> str:
    out_hdr = os.path.join(HDRI_DIR, f"{asset_id}_2k.hdr")
    if os.path.exists(out_hdr) and os.path.getsize(out_hdr) > 500_000:
        print(f"[CC0 HDRI] Cached: {out_hdr} ({os.path.getsize(out_hdr)/1024:.0f} KB)")
        return out_hdr
    print(f"[CC0 HDRI] Querying Poly Haven API for {asset_id}...")
    meta = json.loads(http_get(f"https://api.polyhaven.com/files/{asset_id}").decode("utf-8"))
    hdr_url = meta["hdri"]["2k"]["hdr"]["url"]
    print(f"[CC0 HDRI] Downloading {hdr_url} ...")
    raw = http_get(hdr_url, timeout=90)
    with open(out_hdr, "wb") as f:
        f.write(raw)
    print(f"[CC0 HDRI] Saved {out_hdr} ({len(raw)/1024:.0f} KB)")
    return out_hdr


def fetch_ambientcg_material(asset_id: str) -> str:
    extract_dir = os.path.join(CACHE_DIR, asset_id)
    if os.path.isdir(extract_dir) and any(fn.endswith(".png") or fn.endswith(".jpg") for fn in os.listdir(extract_dir)):
        print(f"[CC0 MAT] Cached: {asset_id}")
        return extract_dir
    os.makedirs(extract_dir, exist_ok=True)
    api_url = f"https://ambientcg.com/api/v2/full_json?id={asset_id}&include=downloadData"
    print(f"[CC0 MAT] Querying ambientCG for {asset_id}...")
    data = json.loads(http_get(api_url).decode("utf-8"))
    assets = data.get("foundAssets", [])
    if not assets:
        raise RuntimeError(f"ambientCG asset not found: {asset_id}")
    dl_url = None
    best_pref = ["2K-PNG", "2K-JPG", "1K-PNG", "1K-JPG"]
    downloads = assets[0].get("downloadFolders", {}).get("default", {}).get("downloadFiletypeCategories", {})
    all_dls = []
    for cat in downloads.values():
        for d in cat.get("downloads", []):
            all_dls.append(d)
    for pref in best_pref:
        for d in all_dls:
            if d.get("attribute") == pref:
                dl_url = d.get("downloadLink")
                break
        if dl_url:
            break
    if not dl_url and all_dls:
        dl_url = all_dls[0].get("downloadLink")
    print(f"[CC0 MAT] Downloading {asset_id} from {dl_url} ...")
    zbytes = http_get(dl_url, timeout=120)
    with zipfile.ZipFile(io.BytesIO(zbytes)) as zf:
        zf.extractall(extract_dir)
    print(f"[CC0 MAT] Extracted {asset_id} -> {len(os.listdir(extract_dir))} files")
    return extract_dir


def load_cc0_map(folder: str, suffix_keys: list[str], mode: str = "RGB") -> np.ndarray | None:
    files = os.listdir(folder)
    for key in suffix_keys:
        for fn in files:
            low = fn.lower()
            if key.lower() in low and (low.endswith(".png") or low.endswith(".jpg")):
                im = Image.open(os.path.join(folder, fn)).convert(mode)
                if im.size != (RES, RES):
                    im = im.resize((RES, RES), resample=Image.BICUBIC)
                arr = np.asarray(im, dtype=np.float32) / 255.0
                return arr
    return None


def _load_font(size: int):
    for p in [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    ]:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size=size)
            except OSError:
                pass
    return ImageFont.load_default()


def height_to_normal(height: np.ndarray, strength: float = 3.0) -> np.ndarray:
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    nx = -dx * strength
    ny = dy * strength
    nz = np.ones_like(height, dtype=np.float32)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    return np.clip(np.stack([nx * inv * 0.5 + 0.5, ny * inv * 0.5 + 0.5, nz * inv * 0.5 + 0.5], axis=-1), 0.0, 1.0)


def blend_normals_rnm(n_base: np.ndarray, n_detail: np.ndarray, detail_weight: float = 1.0) -> np.ndarray:
    """Reoriented Normal Mapping (RNM) blend of two [0..1] OpenGL tangent-space normal maps."""
    b = n_base * 2.0 - 1.0
    d = (n_detail * 2.0 - 1.0) * np.array([detail_weight, detail_weight, 1.0], dtype=np.float32)
    d[:, :, 2] = np.sqrt(np.maximum(1.0 - np.clip(d[:, :, 0]**2 + d[:, :, 1]**2, 0.0, 0.98), 0.02))
    t = b + np.array([0.0, 0.0, 1.0], dtype=np.float32)
    u = d * np.array([-1.0, -1.0, 1.0], dtype=np.float32)
    r = t * (np.sum(t * u, axis=-1, keepdims=True) / np.maximum(t[:, :, 2:3], 1e-4)) - u
    r /= np.sqrt(np.sum(r * r, axis=-1, keepdims=True) + 1e-8)
    return np.clip(r * 0.5 + 0.5, 0.0, 1.0)


def save_rgb(name: str, rgb01: np.ndarray) -> None:
    path = os.path.join(OUT_DIR, name)
    u8 = np.clip(rgb01 * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(path, format="PNG", compress_level=5)
    print(f"[2K PBR] Saved {name} ({os.path.getsize(path)/1024:.0f} KB)")


def save_orm(name: str, ao: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> None:
    save_rgb(name, np.stack([np.clip(ao, 0.0, 1.0), np.clip(rough, 0.04, 1.0), np.clip(metal, 0.0, 1.0)], axis=-1))


def stamp_rivets(height: np.ndarray, ao: np.ndarray, metal: np.ndarray,
                 albedo: np.ndarray, rough: np.ndarray, xs, ys, radius: int = 3, painted: bool = True):
    h, w = height.shape
    yy, xx = np.ogrid[-radius - 1:radius + 2, -radius - 1:radius + 2]
    dist = np.sqrt(xx * xx + yy * yy)
    ring = (dist >= radius - 0.6) & (dist <= radius + 0.9)
    pin = dist < radius - 0.5
    kh, kw = dist.shape
    for cy, cx in zip(ys, xs):
        y0 = (cy - radius - 1) % h
        x0 = (cx - radius - 1) % w
        if y0 + kh <= h and x0 + kw <= w:
            height[y0:y0 + kh, x0:x0 + kw][ring] -= 0.20
            height[y0:y0 + kh, x0:x0 + kw][pin] += 0.16
            ao[y0:y0 + kh, x0:x0 + kw][ring] = np.minimum(ao[y0:y0 + kh, x0:x0 + kw][ring], 0.64)
            if painted:
                metal[y0:y0 + kh, x0:x0 + kw][pin] = 0.88
                rough[y0:y0 + kh, x0:x0 + kw][pin] = 0.18
                albedo[y0:y0 + kh, x0:x0 + kw][pin] = np.array([0.66, 0.69, 0.73], dtype=np.float32)
            else:
                albedo[y0:y0 + kh, x0:x0 + kw][ring] *= 0.82
                rough[y0:y0 + kh, x0:x0 + kw][pin] = 0.15


def build_all_2k_sets(dirs: dict):
    # Load real scanned CC0 maps
    m28_rough = load_cc0_map(dirs["Metal028"], ["_Roughness"], mode="L")
    m28_norm = load_cc0_map(dirs["Metal028"], ["_NormalGL"], mode="RGB")

    m51_col = load_cc0_map(dirs["Metal051A"], ["_Color"], mode="RGB")
    m51_rough = load_cc0_map(dirs["Metal051A"], ["_Roughness"], mode="L")
    m51_norm = load_cc0_map(dirs["Metal051A"], ["_NormalGL"], mode="RGB")

    m09_col = load_cc0_map(dirs["Metal009"], ["_Color"], mode="RGB")
    m09_rough = load_cc0_map(dirs["Metal009"], ["_Roughness"], mode="L")
    m09_norm = load_cc0_map(dirs["Metal009"], ["_NormalGL"], mode="RGB")

    foil_col = load_cc0_map(dirs["Foil002"], ["_Color"], mode="RGB")
    foil_rough = load_cc0_map(dirs["Foil002"], ["_Roughness"], mode="L")
    foil_norm = load_cc0_map(dirs["Foil002"], ["_NormalGL"], mode="RGB")
    foil_ao = load_cc0_map(dirs["Foil002"], ["_AmbientOcclusion"], mode="L")

    fab_col = load_cc0_map(dirs["Fabric004"], ["_Color"], mode="RGB")
    fab_rough = load_cc0_map(dirs["Fabric004"], ["_Roughness"], mode="L")
    fab_norm = load_cc0_map(dirs["Fabric004"], ["_NormalGL"], mode="RGB")

    # -----------------------------------------------------------------------
    # 1. Glossy/Satin Off-White Aerospace Ceramic Hull (T_Cap_HullWhite_2K)
    # -----------------------------------------------------------------------
    # Real scanned powder-coat roughness variation normalized into crisp gloss/satin [0.16..0.30]!
    coat_var = (m28_rough - np.mean(m28_rough)) / (np.std(m28_rough) + 1e-5)
    brush_var = (m09_rough - np.mean(m09_rough)) / (np.std(m09_rough) + 1e-5)

    alb = np.full((RES, RES, 3), np.array([0.865, 0.875, 0.888], dtype=np.float32))
    alb += np.clip(coat_var[:, :, None] * 0.012 + brush_var[:, :, None] * 0.008, -0.035, 0.035)

    height = np.full((RES, RES), 0.55, dtype=np.float32)
    ao = np.ones((RES, RES), dtype=np.float32)
    # Glossy ceramic spacecraft lacquer (reflects hangar LED light bars like real-life enamel!)
    rough = np.clip(0.21 + coat_var * 0.042 + brush_var * 0.025, 0.14, 0.34)
    metal = np.zeros((RES, RES), dtype=np.float32)

    rng = np.random.default_rng(109)
    n_rows, n_cols = 4, 4
    ph, pw = RES // n_rows, RES // n_cols
    for r in range(n_rows):
        ox = (pw // 2) if (r % 2 == 1) else 0
        y0 = r * ph
        for c in range(n_cols):
            x0 = (c * pw + ox) % RES
            xs = (np.arange(pw) + x0) % RES
            ys = np.arange(y0, y0 + ph)
            alb[np.ix_(ys, xs)] += rng.uniform(-0.020, 0.018)
            rough[np.ix_(ys, xs)] += rng.uniform(-0.022, 0.026)
            for dx in range(-3, 4):
                xx = (x0 + dx) % RES
                ws = 1.0 - abs(dx) / 4.0
                height[ys, xx] -= 0.30 * ws
                ao[ys, xx] = np.minimum(ao[ys, xx], 1.0 - 0.50 * ws)
                alb[ys, xx] *= (1.0 - 0.32 * ws)
                rough[ys, xx] = np.maximum(rough[ys, xx], 0.52 * ws)
        for dy in range(-3, 4):
            yy = (y0 + dy) % RES
            ws = 1.0 - abs(dy) / 4.0
            height[yy, :] -= 0.32 * ws
            ao[yy, :] = np.minimum(ao[yy, :], 1.0 - 0.52 * ws)
            alb[yy, :] *= (1.0 - 0.34 * ws)
            rough[yy, :] = np.maximum(rough[yy, :], 0.54 * ws)

        # Countersunk aerospace rivets
        rx, ry = [], []
        for x in range(28, RES, 52):
            ry.extend([(y0 + 20) % RES, (y0 - 20) % RES])
            rx.extend([x, x])
        stamp_rivets(height, ao, metal, alb, rough, rx, ry, radius=3, painted=True)

        vx, vy = [], []
        for c in range(n_cols):
            xv = (c * pw + ox) % RES
            for y in range(y0 + 30, y0 + ph - 22, 52):
                vx.extend([(xv + 20) % RES, (xv - 20) % RES])
                vy.extend([y, y])
        stamp_rivets(height, ao, metal, alb, rough, vx, vy, radius=3, painted=True)

    # Flush inspection hatches strictly inside panel boundaries
    hatches = [
        (165, 185, 180, 140),
        (930, 690, 200, 155),
        (680, 1200, 175, 180),
        (1460, 1705, 190, 130),
    ]
    for hx, hy, hw, hh in hatches:
        alb[hy:hy + hh, hx:hx + hw] -= 0.022
        rough[hy:hy + hh, hx:hx + hw] += 0.03
        for t in range(3):
            height[hy + t, hx:hx + hw] -= 0.26
            height[hy + hh - 1 - t, hx:hx + hw] -= 0.26
            height[hy:hy + hh, hx + t] -= 0.26
            height[hy:hy + hh, hx + hw - 1 - t] -= 0.26
            ao[hy + t, hx:hx + hw] = 0.55
            ao[hy + hh - 1 - t, hx:hx + hw] = 0.55
            ao[hy:hy + hh, hx + t] = 0.55
            ao[hy:hy + hh, hx + hw - 1 - t] = 0.55
            alb[hy + t, hx:hx + hw] *= 0.66
            alb[hy + hh - 1 - t, hx:hx + hw] *= 0.66
            alb[hy:hy + hh, hx + t] *= 0.66
            alb[hy:hy + hh, hx + hw - 1 - t] *= 0.66
        stamp_rivets(height, ao, metal, alb, rough,
                     [hx + 14, hx + hw - 14, hx + 14, hx + hw - 14],
                     [hy + 14, hy + 14, hy + hh - 14, hy + hh - 14], radius=4, painted=True)

    # Crisp aerospace markings
    alb_img = Image.fromarray(np.clip(alb * 255.0, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(alb_img)
    f_sm = _load_font(20)
    f_md = _load_font(26)
    ink = (48, 54, 62)
    warn_amber = (212, 136, 22)
    warn_red = (176, 42, 32)
    draw.text((168, 150), "ACCESS PANEL", fill=ink, font=f_sm)
    draw.text((936, 656), "AVIONICS A-2", fill=ink, font=f_sm)
    draw.text((688, 1166), "SKYWARD", fill=ink, font=f_md)
    draw.text((1466, 1670), "NO STEP", fill=warn_red, font=f_sm)
    draw.text((112, 740), "RCS", fill=ink, font=f_sm)
    draw.text((1205, 210), "RESCUE", fill=warn_red, font=f_sm)
    draw.rectangle([1205, 242, 1303, 258], fill=warn_amber)
    for k in range(0, 96, 20):
        draw.polygon([(1205 + k, 242), (1215 + k, 242), (1207 + k, 258), (1197 + k, 258)], fill=(34, 38, 44))
    for cx, cy in [(420, 380), (900, 920), (1440, 1420), (420, 1420)]:
        draw.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], outline=ink, width=2)
        draw.line([cx - 20, cy, cx + 20, cy], fill=ink, width=2)
        draw.line([cx, cy - 20, cx, cy + 20], fill=ink, width=2)
    alb = np.asarray(alb_img, dtype=np.float32) / 255.0

    n_seams = height_to_normal(height, strength=4.8)
    n_hull = blend_normals_rnm(n_seams, m28_norm, detail_weight=0.38)
    save_rgb("T_Cap_HullWhite_2K_Albedo.png", alb)
    save_rgb("T_Cap_HullWhite_2K_Normal.png", n_hull)
    save_orm("T_Cap_HullWhite_2K_ORM.png", ao, rough, metal)

    # -----------------------------------------------------------------------
    # 2. Real Scanned Brushed Aerospace Titanium / Aluminum (T_Cap_Titanium_2K)
    # -----------------------------------------------------------------------
    ti_alb = np.clip(m51_col * 0.62 + m09_col * 0.38, 0.58, 0.92)
    # Keep true metallic F0 reflectance bright so reflections POP like real brushed titanium!
    ti_alb = ti_alb * 0.65 + np.array([0.26, 0.275, 0.295], dtype=np.float32)
    ti_rough = np.clip(0.18 + (m51_rough - np.mean(m51_rough)) * 0.45 + (m09_rough - np.mean(m09_rough)) * 0.30, 0.12, 0.32)
    ti_h = np.full((RES, RES), 0.55, dtype=np.float32)
    ti_ao = np.ones((RES, RES), dtype=np.float32)
    ti_metal = np.full((RES, RES), 0.98, dtype=np.float32)

    step = RES // 4
    for k in range(0, RES, step):
        for d in range(-2, 3):
            ws = 1.0 - abs(d) / 3.0
            iy = (k + d) % RES
            ti_h[iy, :] -= 0.24 * ws
            ti_h[:, iy] -= 0.24 * ws
            ti_ao[iy, :] = np.minimum(ti_ao[iy, :], 1.0 - 0.42 * ws)
            ti_ao[:, iy] = np.minimum(ti_ao[:, iy], 1.0 - 0.42 * ws)
            ti_alb[iy, :] *= (1.0 - 0.20 * ws)
            ti_alb[:, iy] *= (1.0 - 0.20 * ws)
            ti_rough[iy, :] = np.maximum(ti_rough[iy, :], 0.44 * ws)
            ti_rough[:, iy] = np.maximum(ti_rough[:, iy], 0.44 * ws)
        xs = list(range(32, RES, 64))
        stamp_rivets(ti_h, ti_ao, ti_metal, ti_alb, ti_rough, xs, [(k + 20) % RES] * len(xs), radius=4, painted=False)

    n_ti_scan = blend_normals_rnm(m51_norm, m09_norm, detail_weight=0.55)
    n_ti = blend_normals_rnm(height_to_normal(ti_h, strength=4.6), n_ti_scan, detail_weight=0.70)
    save_rgb("T_Cap_Titanium_2K_Albedo.png", ti_alb)
    save_rgb("T_Cap_Titanium_2K_Normal.png", n_ti)
    save_orm("T_Cap_Titanium_2K_ORM.png", ti_ao, ti_rough, ti_metal)

    # -----------------------------------------------------------------------
    # 3. KSP2 Deep Charcoal Thermal Protection Tiles & Ablator (T_Cap_DarkTPS_2K)
    # -----------------------------------------------------------------------
    tps_alb = np.full((RES, RES, 3), np.array([0.135, 0.145, 0.162], dtype=np.float32))
    tps_h = np.full((RES, RES), 0.65, dtype=np.float32)
    tps_ao = np.ones((RES, RES), dtype=np.float32)
    # Satin-matte glazed silica ceramic tiles (real Space Shuttle / Dragon HRSI tiles have a subtle glazed sheen!)
    tps_rough = np.clip(0.50 + coat_var * 0.08 + brush_var * 0.05, 0.36, 0.72)
    tps_metal = np.full((RES, RES), 0.06, dtype=np.float32)

    rng_t = np.random.default_rng(305)
    rows, cols = 16, 8
    th, tw = RES // rows, RES // cols
    for r in range(rows):
        y0 = r * th
        ox = (tw // 2) if (r % 2 == 1) else 0
        for c in range(cols):
            x0 = (c * tw + ox) % RES
            xs = (np.arange(tw) + x0) % RES
            ys = np.arange(y0, y0 + th)
            v = rng_t.uniform(-0.022, 0.026)
            warm = rng_t.uniform(0.0, 0.016)
            tps_alb[np.ix_(ys, xs)] += np.array([v + warm, v + warm * 0.6, v], dtype=np.float32)
            tps_h[np.ix_(ys, xs)] += rng_t.uniform(-0.04, 0.04)
            tps_rough[np.ix_(ys, xs)] += rng_t.uniform(-0.05, 0.06)
            for d in range(-3, 4):
                xx = (x0 + d) % RES
                wg = 1.0 - abs(d) / 4.0
                tps_h[ys, xx] -= 0.45 * wg
                tps_ao[ys, xx] = np.minimum(tps_ao[ys, xx], 1.0 - 0.62 * wg)
                tps_alb[ys, xx] *= (1.0 - 0.46 * wg)
                tps_rough[ys, xx] = np.maximum(tps_rough[ys, xx], 0.85 * wg)
        for d in range(-3, 4):
            yy = (y0 + d) % RES
            wg = 1.0 - abs(d) / 4.0
            tps_h[yy, :] -= 0.45 * wg
            tps_ao[yy, :] = np.minimum(tps_ao[yy, :], 1.0 - 0.62 * wg)
            tps_alb[yy, :] *= (1.0 - 0.46 * wg)
            tps_rough[yy, :] = np.maximum(tps_rough[yy, :], 0.85 * wg)

    n_tps = blend_normals_rnm(height_to_normal(tps_h, strength=5.4), m28_norm, detail_weight=0.55)
    save_rgb("T_Cap_DarkTPS_2K_Albedo.png", np.clip(tps_alb, 0.04, 0.30))
    save_rgb("T_Cap_DarkTPS_2K_Normal.png", n_tps)
    save_orm("T_Cap_DarkTPS_2K_ORM.png", tps_ao, tps_rough, tps_metal)

    # -----------------------------------------------------------------------
    # 4. Real 3D-Scanned Crinkled Gold Kapton MLI Foil (T_Cap_GoldMLI_2K)
    # -----------------------------------------------------------------------
    # Foil002 is real scanned gold foil! Enrich warm Kapton gold F0 & add Kapton tape seams
    g_alb = np.clip(foil_col * np.array([1.06, 0.94, 0.62], dtype=np.float32), 0.25, 0.98)
    g_ao = foil_ao if foil_ao is not None else np.ones((RES, RES), dtype=np.float32)
    g_rough = np.clip(foil_rough * 0.72 + 0.06, 0.10, 0.32)
    g_metal = np.full((RES, RES), 0.98, dtype=np.float32)
    g_norm = foil_norm.copy()
    for ty in [RES // 2, RES - 16]:
        g_alb[ty - 12:ty + 12, :] = np.array([0.82, 0.48, 0.12], dtype=np.float32)
        g_rough[ty - 12:ty + 12, :] = 0.24
        g_metal[ty - 12:ty + 12, :] = 0.25
    save_rgb("T_Cap_GoldMLI_2K_Albedo.png", g_alb)
    save_rgb("T_Cap_GoldMLI_2K_Normal.png", g_norm)
    save_orm("T_Cap_GoldMLI_2K_ORM.png", g_ao, g_rough, g_metal)

    # -----------------------------------------------------------------------
    # 5. Real Scanned Dark Carbon Composite & Trim (T_Cap_DarkComposite_2K)
    # -----------------------------------------------------------------------
    c_alb = np.clip(fab_col * 0.85 + np.array([0.08, 0.09, 0.11], dtype=np.float32), 0.08, 0.36)
    c_rough = np.clip(0.24 + (fab_rough - np.mean(fab_rough)) * 0.45, 0.16, 0.42)
    c_h = np.full((RES, RES), 0.50, dtype=np.float32)
    c_ao = np.ones((RES, RES), dtype=np.float32)
    c_metal = np.full((RES, RES), 0.28, dtype=np.float32)
    for k in range(0, RES, RES // 4):
        for d in range(-2, 3):
            ws = 1.0 - abs(d) / 3.0
            iy = (k + d) % RES
            c_h[iy, :] -= 0.22 * ws
            c_h[:, iy] -= 0.22 * ws
            c_ao[iy, :] = np.minimum(c_ao[iy, :], 1.0 - 0.38 * ws)
            c_ao[:, iy] = np.minimum(c_ao[:, iy], 1.0 - 0.38 * ws)
        xs = list(range(32, RES, 64))
        stamp_rivets(c_h, c_ao, c_metal, c_alb, c_rough, xs, [(k + 18) % RES] * len(xs), radius=3, painted=False)
    n_comp = blend_normals_rnm(height_to_normal(c_h, strength=3.8), fab_norm, detail_weight=0.85)
    save_rgb("T_Cap_DarkComposite_2K_Albedo.png", c_alb)
    save_rgb("T_Cap_DarkComposite_2K_Normal.png", n_comp)
    save_orm("T_Cap_DarkComposite_2K_ORM.png", c_ao, c_rough, c_metal)


def write_credits():
    txt = """# CC0 Public Domain Asset Credits

The following real-world photographic HDRI and 3D-scanned PBR material sources are licensed under **CC0 1.0 Universal (Public Domain)**:

- **`aircraft_workshop_01` (2K HDRI)** — Author: Oliksiy Yakovlyev via [Poly Haven](https://polyhaven.com/a/aircraft_workshop_01) (CC0). Used for VAB indoor 32-bit HDR specular reflections and Blender lookdev studio lighting.
- **`Foil002` (2K PBR Material)** — Author: Lennart Demes via [ambientCG](https://ambientcg.com/view?id=Foil002) (CC0). Used for crinkled gold Kapton multi-layer thermal insulation blankets.
- **`Metal051A` & `Metal009` (2K PBR Materials)** — Author: Lennart Demes via [ambientCG](https://ambientcg.com/view?id=Metal051A) (CC0). Used for brushed aerospace aluminum & titanium structural collars.
- **`Metal028` (2K PBR Material)** — Author: Lennart Demes via [ambientCG](https://ambientcg.com/view?id=Metal028) (CC0). Used for coated aerospace ceramic hull micro-roughness & normal coat breakup.
- **`Fabric004` (2K PBR Material)** — Author: Lennart Demes via [ambientCG](https://ambientcg.com/view?id=Fabric004) (CC0). Used for dark aerospace carbon composite trim.
"""
    with open(CREDITS_PATH, "w", encoding="utf-8") as f:
        f.write(txt)
    print(f"[CREDITS] Wrote {CREDITS_PATH}")


def main():
    fetch_polyhaven_hdri("aircraft_workshop_01")
    dirs = {}
    for aid in ["Foil002", "Metal051A", "Metal009", "Metal028", "Fabric004"]:
        dirs[aid] = fetch_ambientcg_material(aid)
    build_all_2k_sets(dirs)
    write_credits()
    print("ALL_CC0_AND_2K_TEXTURES_READY")


if __name__ == "__main__":
    main()
