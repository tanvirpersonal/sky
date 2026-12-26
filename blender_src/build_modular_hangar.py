"""
Phase 3: Modular Aerospace Vehicle Assembly Hangar Asset Pipeline (Blender 5.3)
Builds 22 reusable, beveled, weighted-normal modular 3D assets organized into 7 Blender Collections:
  1. Structural  -> assets/hangar/structural/
  2. Platforms   -> assets/hangar/platforms/
  3. Cranes      -> assets/hangar/cranes/
  4. Lighting    -> assets/hangar/lighting/
  5. Doors       -> assets/hangar/doors/
  6. Floor       -> assets/hangar/floor/
  7. Props       -> assets/hangar/props/
Also generates high-res surface imperfection/brushed/tread PBR maps and saves vab_modular_hangar.blend.
"""
import math
import os
import json
import numpy as np
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures")
HANGAR_DIR = os.path.join(PROJECT_DIR, "assets", "hangar")
BLEND_OUT = os.path.join(SCRIPT_DIR, "vab_modular_hangar.blend")
MANIFEST_OUT = os.path.join(SCRIPT_DIR, "hangar_manifest.json")

for sub in ("structural", "platforms", "cranes", "lighting", "doors", "floor", "props"):
    os.makedirs(os.path.join(HANGAR_DIR, sub), exist_ok=True)
os.makedirs(TEX_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Procedural High-Res Imperfection & Industrial Detail Maps
# ---------------------------------------------------------------------------

def _save_png(filename, rgb):
    h, w = rgb.shape[:2]
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    im = bpy.data.images.new("Tmp", width=w, height=h, alpha=True)
    im.pixels.foreach_set(np.flipud(rgba).ravel())
    im.filepath_raw = os.path.join(TEX_DIR, filename)
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def _h2n(hmap, strength=2.5):
    dy, dx = np.gradient(hmap.astype(np.float32))
    nx, ny, nz = -dx * strength, dy * strength, np.ones_like(hmap, dtype=np.float32)
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx / l * 0.5 + 0.5, ny / l * 0.5 + 0.5, nz / l * 0.5 + 0.5], axis=-1)


def generate_detail_maps():
    rng = np.random.default_rng(2026)
    # 1. Brushed Aluminum directional micro-grain normal + roughness (512x512)
    res = 512
    yy, xx = np.meshgrid(np.linspace(0, 2 * math.pi, res, endpoint=False),
                         np.linspace(0, 2 * math.pi, res, endpoint=False), indexing="ij")
    grain = np.zeros((res, res), dtype=np.float32)
    for k in range(1, 36):
        ph = rng.uniform(0, 2 * math.pi)
        grain += (0.6 / (k ** 0.45)) * np.sin(k * 4 * yy + ph + 0.25 * np.sin(xx * 2))
    grain = (grain - grain.min()) / max(grain.max() - grain.min(), 1e-4)
    _save_png("T_BrushedMetal_Normal.png", _h2n(grain, 1.8))
    rough_b = np.repeat(np.clip(0.22 + grain * 0.16, 0.12, 0.55)[:, :, None], 3, axis=-1)
    _save_png("T_BrushedMetal_Roughness.png", rough_b)

    # 2. Industrial Scratches & Edge Grime Imperfection Map (512x512)
    imp = np.ones((res, res), dtype=np.float32) * 0.46
    for o in range(4):
        f = 3 * (2 ** o)
        for _ in range(4):
            kx, ky = rng.integers(1, f + 1), rng.integers(1, f + 1)
            imp += (0.09 / (2 ** o)) * np.cos(kx * xx + ky * yy + rng.uniform(0, 6.28))
    # Fine linear micro-scratches
    for _ in range(55):
        r0, c0 = rng.integers(0, res), rng.integers(0, res)
        ln = rng.integers(18, 80)
        ang = rng.uniform(0, math.pi)
        for s in range(ln):
            rr = int(r0 + s * math.sin(ang)) % res
            cc = int(c0 + s * math.cos(ang)) % res
            imp[rr, cc] = max(0.16, imp[rr, cc] - 0.22)
    imp = np.clip(imp, 0.15, 0.85)
    _save_png("T_MetalImperfection_Roughness.png", np.repeat(imp[:, :, None], 3, axis=-1))
    _save_png("T_MetalImperfection_Normal.png", _h2n(imp, 2.2))

    # 3. Industrial Diamond-Plate / Perforated Grating Normal (256x256)
    r2 = 256
    dp = np.zeros((r2, r2), dtype=np.float32)
    step = 16
    for y in range(0, r2, step):
        for x in range(0, r2, step):
            if ((x // step + y // step) % 2) == 0:
                for d in range(-4, 5):
                    dp[(y + 8 + d) % r2, (x + 6):(x + 10)] = 0.8
            else:
                for d in range(-4, 5):
                    dp[(y + 6):(y + 10), (x + 8 + d) % r2] = 0.8
    _save_png("T_Grating_Normal.png", _h2n(dp, 3.2))


# ---------------------------------------------------------------------------
# PBR Materials & Clean Modular BMesh Builder
# ---------------------------------------------------------------------------

def load_tex(filename, is_data=False):
    path = os.path.join(TEX_DIR, filename)
    if not os.path.exists(path):
        return None
    for im in bpy.data.images:
        if im.filepath_raw == path:
            return im
    im = bpy.data.images.load(path, check_existing=True)
    im.filepath_raw = path
    im.colorspace_settings.name = "Non-Color" if is_data else "sRGB"
    return im


def make_mat(name, color, metallic=0.0, roughness=0.45, emission=None, em_str=0.0,
             alpha=1.0, albedo_tex=None, rough_tex=None, normal_tex=None, nrm_str=0.4):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Metallic"].default_value = float(metallic)
    bsdf.inputs["Roughness"].default_value = float(roughness)
    if alpha < 0.999:
        bsdf.inputs["Alpha"].default_value = float(alpha)
        mat.surface_render_method = "BLENDED"
    if emission is not None and em_str > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = float(em_str)
    if albedo_tex:
        im = load_tex(albedo_tex, False)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = im
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
    if rough_tex:
        im = load_tex(rough_tex, True)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = im
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Roughness"])
    if normal_tex:
        im = load_tex(normal_tex, True)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = im
            nm = nt.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = float(nrm_str)
            nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
            nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    mat.diffuse_color = (*color[:3], float(alpha))
    return mat


def build_hangar_palette():
    return {
        "steel_struct": make_mat("MH_StructuralSteel", (0.17, 0.19, 0.22), metallic=0.88, roughness=0.42,
                                 rough_tex="T_MetalImperfection_Roughness.png", normal_tex="T_MetalImperfection_Normal.png", nrm_str=0.35),
        "steel_dark":   make_mat("MH_DarkForgedSteel", (0.10, 0.11, 0.13), metallic=0.90, roughness=0.48,
                                 rough_tex="T_MetalImperfection_Roughness.png"),
        "brushed_alu":  make_mat("MH_BrushedAluminum", (0.64, 0.67, 0.71), metallic=0.94, roughness=0.28,
                                 rough_tex="T_BrushedMetal_Roughness.png", normal_tex="T_BrushedMetal_Normal.png", nrm_str=0.40),
        "grating":      make_mat("MH_PlatformGrating", (0.19, 0.21, 0.24), metallic=0.85, roughness=0.50,
                                 normal_tex="T_Grating_Normal.png", nrm_str=0.65),
        "wall_panel":   make_mat("MH_PaintedWallSlate",(0.24, 0.27, 0.31), metallic=0.35, roughness=0.54,
                                 normal_tex="T_AeroHull_Normal.png", nrm_str=0.35),
        "safety_yellow":make_mat("MH_SafetyYellow",    (0.88, 0.62, 0.06), metallic=0.12, roughness=0.38,
                                 rough_tex="T_MetalImperfection_Roughness.png"),
        "crane_yellow": make_mat("MH_CraneYellow",     (0.86, 0.58, 0.05), metallic=0.18, roughness=0.40,
                                 rough_tex="T_MetalImperfection_Roughness.png", normal_tex="T_MetalImperfection_Normal.png", nrm_str=0.25),
        "cabinet_red":  make_mat("MH_ToolRed",         (0.68, 0.11, 0.09), metallic=0.25, roughness=0.40),
        "tank_blue":    make_mat("MH_CylinderBlue",    (0.14, 0.38, 0.66), metallic=0.30, roughness=0.36),
        "concrete":     make_mat("MH_ConcreteFloor",   (0.34, 0.35, 0.37), metallic=0.0, roughness=0.62,
                                 albedo_tex="T_HangarFloor_Albedo.png", rough_tex="T_HangarFloor_Roughness.png",
                                 normal_tex="T_HangarFloor_Normal.png", nrm_str=0.55),
        "concrete_plinth":make_mat("MH_ConcretePlinth",(0.28, 0.29, 0.30), metallic=0.0, roughness=0.80),
        "rubber_black": make_mat("MH_IndustrialRubber",(0.055, 0.058, 0.062), metallic=0.0, roughness=0.88),
        "glass_window": make_mat("MH_IndustrialGlass", (0.58, 0.74, 0.90), metallic=0.10, roughness=0.08, alpha=0.32),
        "led_neutral":  make_mat("MH_HighBayLED",      (0.98, 0.97, 0.94), metallic=0.0, roughness=0.20,
                                 emission=(0.98, 0.96, 0.90), em_str=5.5),
        "beacon_amber": make_mat("MH_WarningAmber",    (1.0, 0.55, 0.04), metallic=0.0, roughness=0.18,
                                 emission=(1.0, 0.52, 0.02), em_str=6.5),
        "screen_cyan":  make_mat("MH_DiagScreen",      (0.08, 0.45, 0.68), metallic=0.0, roughness=0.12,
                                 emission=(0.14, 0.72, 0.96), em_str=2.2),
        "grass":        make_mat("MH_SpaceportGrass",  (0.22, 0.40, 0.15), metallic=0.0, roughness=0.92,
                                 albedo_tex="T_Grass_Albedo.png"),
        "asphalt":      make_mat("MH_CrawlerAsphalt",  (0.20, 0.21, 0.23), metallic=0.0, roughness=0.85,
                                 albedo_tex="T_Asphalt_Albedo.png"),
        "dome_white":   make_mat("MH_FacilityWhite",   (0.84, 0.85, 0.87), metallic=0.08, roughness=0.44),
        "tree_foliage": make_mat("MH_TreeCanopy",      (0.15, 0.31, 0.12), metallic=0.0, roughness=0.90),
        "tree_pine":    make_mat("MH_ConiferCanopy",   (0.10, 0.24, 0.11), metallic=0.0, roughness=0.92),
        "tree_trunk":   make_mat("MH_BarkTrunk",       (0.24, 0.17, 0.11), metallic=0.0, roughness=0.94),
        "mtn_near":     make_mat("MH_MountainNear",    (0.24, 0.32, 0.40), metallic=0.0, roughness=0.96),
        "mtn_far":      make_mat("MH_MountainFar",     (0.42, 0.53, 0.66), metallic=0.0, roughness=0.98),
    }


class ModBuilder:
    def __init__(self, name, mats, uv_scale=0.35):
        self.name = name
        self.mat_list = list(mats)
        self.mat_map = {m.name: i for i, m in enumerate(self.mat_list)}
        self.bm = bmesh.new()
        self.uv_scale = uv_scale

    def _mi(self, mat):
        if mat.name not in self.mat_map:
            self.mat_map[mat.name] = len(self.mat_list)
            self.mat_list.append(mat)
        return self.mat_map[mat] if mat in self.mat_map else self.mat_map[mat.name]

    def box(self, size, center=(0, 0, 0), rot=(0, 0, 0), mat=None, bevel=0.008):
        mi = self._mi(mat) if mat else 0
        rm = Euler(rot, 'XYZ').to_matrix().to_4x4()
        xf = Matrix.Translation(Vector(center)) @ rm @ Matrix.Diagonal((*size, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=xf)
        vset = set(res["verts"])
        faces = [f for f in self.bm.faces if all(v in vset for v in f.verts)]
        for f in faces:
            f.material_index = mi
            f.smooth = False
        if bevel > 0.0:
            edges = list({e for f in faces for e in f.edges})
            bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, segments=1, affect='EDGES', clamp_overlap=True)

    def hbeam(self, height, width=0.65, depth=0.55, flange_t=0.055, web_t=0.045,
              center=(0, 0, 0), rot=(0, 0, 0), mat=None):
        """Realistic structural H-Beam / I-Beam girder along local Z (or rotated)."""
        cx, cy, cz = center
        rm = Euler(rot, 'XYZ').to_matrix()
        # Two flanges + central web
        for sx in (-1, 1):
            off = rm @ Vector((sx * (width * 0.5 - flange_t * 0.5), 0.0, 0.0))
            self.box((flange_t, depth, height), center=(cx + off.x, cy + off.y, cz + off.z), rot=rot, mat=mat, bevel=0.006)
        self.box((width - flange_t * 1.8, web_t, height), center=center, rot=rot, mat=mat, bevel=0.004)

    def cyl(self, r0, r1, z0, z1, segs=24, mat=None, offset=(0, 0, 0), rot=(0, 0, 0), cap_b=True, cap_t=True):
        self.lathe([(r0, z0), (r1, z1)], segs=segs, mat=mat, offset=offset, rot=rot, cap_b=cap_b, cap_t=cap_t)

    def lathe(self, prof, segs=32, mat=None, offset=(0, 0, 0), rot=(0, 0, 0), cap_b=True, cap_t=True, band_mats=None):
        xf = Matrix.Translation(Vector(offset)) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
        rings = []
        for r, z in prof:
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                ring.append(self.bm.verts.new(xf @ Vector((r * math.cos(a), r * math.sin(a), z))))
            rings.append(ring)
        dmi = self._mi(mat) if mat else 0
        for bi in range(len(rings) - 1):
            r0, r1 = rings[bi], rings[bi + 1]
            mi = self._mi(band_mats[bi]) if (band_mats and bi < len(band_mats) and band_mats[bi]) else dmi
            for s in range(segs):
                sn = (s + 1) % segs
                try:
                    f = self.bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
                    f.material_index = mi; f.smooth = True
                except ValueError:
                    pass
        if cap_b and prof[0][0] > 1e-4:
            cv = self.bm.verts.new(xf @ Vector((0, 0, prof[0][1])))
            for s in range(segs):
                sn = (s + 1) % segs
                f = self.bm.faces.new((cv, rings[0][sn], rings[0][s])); f.material_index = dmi
        if cap_t and prof[-1][0] > 1e-4:
            cv = self.bm.verts.new(xf @ Vector((0, 0, prof[-1][1])))
            for s in range(segs):
                sn = (s + 1) % segs
                f = self.bm.faces.new((cv, rings[-1][s], rings[-1][sn])); f.material_index = dmi

    def strut(self, p0, p1, r=0.06, segs=8, mat=None):
        v0, v1 = Vector(p0), Vector(p1)
        d = v1 - v0
        ln = d.length
        if ln < 1e-4:
            return
        mid = (v0 + v1) * 0.5
        q = Vector((0, 0, 1)).rotation_difference(d.normalized())
        self.cyl(r, r, -ln * 0.5, ln * 0.5, segs=segs, mat=mat, offset=mid, rot=q.to_euler())

    def sphere(self, r, center=(0, 0, 0), segs=14, rings=9, mat=None, scale=(1, 1, 1)):
        mi = self._mi(mat) if mat else 0
        xf = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((*scale, 1.0))
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=r, matrix=xf)
        vset = set(res["verts"])
        for f in self.bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = mi; f.smooth = True

    def finalize(self, col, weighted_normals=True):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)

        uv_l = self.bm.loops.layers.uv.verify()
        sc = self.uv_scale
        for f in self.bm.faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for lp in f.loops:
                co = lp.vert.co
                if az >= ax and az >= ay:
                    lp[uv_l].uv = (co.x * sc, co.y * sc)
                elif ax >= ay:
                    lp[uv_l].uv = (co.y * sc, co.z * sc)
                else:
                    lp[uv_l].uv = (co.x * sc, co.z * sc)

        used = sorted({f.material_index for f in self.bm.faces})
        remap = {o: n for n, o in enumerate(used)}
        for f in self.bm.faces:
            f.material_index = remap[f.material_index]
        pmats = [self.mat_list[i] for i in used]

        me = bpy.data.meshes.new(self.name + "_Mesh")
        self.bm.to_mesh(me)
        self.bm.free()
        for m in pmats:
            me.materials.append(m)

        # Mark sharp edges > 35 deg + apply Weighted Normal modifier for crisp AAA hard-surface shading!
        bm2 = bmesh.new(); bm2.from_mesh(me); bm2.edges.ensure_lookup_table()
        thr = math.radians(35.0)
        sflags = [(e.calc_face_angle(0.0) > thr if len(e.link_faces) == 2 else True) for e in bm2.edges]
        bm2.free()
        if len(me.edges) > 0:
            sa = me.attributes.get("sharp_edge") or me.attributes.new("sharp_edge", "BOOLEAN", "EDGE")
            for idx, fl in enumerate(sflags):
                if idx < len(sa.data):
                    sa.data[idx].value = fl

        ob = bpy.data.objects.new(self.name, me)
        col.objects.link(ob)
        if weighted_normals:
            wn = ob.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
            wn.mode = "FACE_AREA"
            wn.keep_sharp = True
            wn.weight = 50
        return ob


# ---------------------------------------------------------------------------
# 1. STRUCTURAL COLLECTION ASSETS
# ---------------------------------------------------------------------------

def build_steel_column(col, P):
    """28m Compound Riveted H-Beam Column (Origin Z=0 at floor, rises to Z=28m)."""
    b = ModBuilder("ModSteelColumn", [P["steel_struct"], P["steel_dark"], P["concrete_plinth"], P["safety_yellow"]])
    # Concrete base plinth + yellow impact guard
    b.box((1.05, 0.90, 1.15), center=(0, 0, 0.575), mat=P["concrete_plinth"], bevel=0.02)
    b.box((1.10, 0.94, 0.36), center=(0, 0, 0.20), mat=P["safety_yellow"], bevel=0.01)
    b.box((0.96, 0.82, 0.08), center=(0, 0, 1.19), mat=P["steel_dark"], bevel=0.008)
    # Twin laced H-beam shafts (outer & inner chord) from Z=1.2 to Z=28.0
    b.hbeam(26.8, width=0.52, depth=0.58, center=(-0.45, 0.0, 14.6), mat=P["steel_struct"])
    b.hbeam(26.8, width=0.46, depth=0.52, center=( 0.45, 0.0, 14.6), mat=P["steel_struct"])
    # Diagonal lattice lacing & horizontal gusset plates every 2.2m (NASA VAB tower look!)
    z_steps = [1.4 + i * 2.2 for i in range(12)]
    for i in range(len(z_steps) - 1):
        z0, z1 = z_steps[i], z_steps[i + 1]
        b.box((1.28, 0.54, 0.08), center=(0.0, 0.0, z0), mat=P["steel_dark"])
        if i % 2 == 0:
            b.strut((-0.42, 0, z0), (0.42, 0, z1), r=0.048, mat=P["steel_struct"])
        else:
            b.strut((0.42, 0, z0), (-0.42, 0, z1), r=0.048, mat=P["steel_struct"])
    # Crane runway corbel bracket sticking inward (+X) at Z=23.2m
    b.box((0.95, 0.56, 0.45), center=(0.92, 0.0, 23.2), mat=P["steel_dark"], bevel=0.012)
    b.strut((0.46, 0.0, 21.8), (1.28, 0.0, 23.0), r=0.07, mat=P["steel_struct"])
    b.box((0.26, 0.65, 0.18), center=(1.15, 0.0, 23.50), mat=P["brushed_alu"])
    return [b.finalize(col)]


def build_wall_truss_bay(col, P):
    """6.0m Wide Enclosed Industrial Side-Wall Bay with Ribbed Cladding Piers, Recessed Clerestory Windows & X-Bracing."""
    b = ModBuilder("ModWallTrussBay", [P["wall_panel"], P["steel_struct"], P["steel_dark"], P["glass_window"], P["safety_yellow"]], uv_scale=0.25)
    # Full-width solid ribbed lower industrial workshop wall (Z: 0..8.6m) & upper spandrel wall (Z: 20.8..28.4m)
    b.box((0.36, 6.0, 8.6), center=(-0.06, 0.0, 4.3), mat=P["wall_panel"])
    b.box((0.36, 6.0, 7.6), center=(-0.06, 0.0, 24.6), mat=P["wall_panel"])
    # Safety yellow dado stripe along lower interior wall at Z=1.15m
    b.box((0.06, 5.96, 0.16), center=(0.14, 0.0, 1.15), mat=P["safety_yellow"])
    # Solid flanking insulated wall piers (Y: -3.0..-1.55 and +1.55..+3.0) framing a 3.1m wide recessed clerestory window!
    for sy in (-2.275, 2.275):
        b.box((0.36, 1.45, 12.2), center=(-0.06, sy, 14.7), mat=P["wall_panel"])
    # Horizontal structural wind girts along lower & upper wall
    for zg in (2.4, 4.8, 7.2, 22.5, 25.5):
        b.box((0.18, 5.96, 0.16), center=(0.14, 0.0, zg), mat=P["steel_dark"])
    # Recessed tall industrial clerestory daylight window (Y: -1.55..+1.55, Z: 8.6..20.8m)
    b.box((0.08, 3.12, 12.2), center=(-0.08, 0.0, 14.7), mat=P["glass_window"], bevel=0.0)
    # Window steel mullions & transoms
    for ym in (-1.55, -0.52, 0.52, 1.55):
        b.box((0.20, 0.10, 12.2), center=(0.02, ym, 14.7), mat=P["steel_dark"])
    for zt in (8.6, 11.65, 14.7, 17.75, 20.8):
        b.box((0.24, 3.30, 0.15), center=(0.04, 0.0, zt), mat=P["steel_dark"])
    # Heavy interior X-bracing struts across 3 structural tiers
    for z0, z1 in [(0.4, 8.6), (8.6, 17.0), (17.0, 25.5)]:
        b.strut((0.18, -2.85, z0), (0.18,  2.85, z1), r=0.065, mat=P["steel_struct"])
        b.strut((0.18,  2.85, z0), (0.18, -2.85, z1), r=0.065, mat=P["steel_struct"])
    return [b.finalize(col)]


def build_roof_truss(col, P):
    """26.0m Spanning Steel Warren Roof Truss (Origin at ceiling Z=0 -> placed at Y=26.2m in Godot)."""
    b = ModBuilder("ModRoofTruss", [P["steel_struct"], P["steel_dark"], P["brushed_alu"]])
    span_half = 12.8
    # Lower horizontal chord (Z=0) & gently pitched upper chord (Z=1.6 at ends -> Z=2.6 at crown)
    b.box((span_half * 2.0, 0.42, 0.34), center=(0, 0, 0.0), mat=P["steel_struct"])
    segs = 10
    dx = (span_half * 2.0) / segs
    for i in range(segs):
        x0 = -span_half + i * dx
        x1 = x0 + dx
        xm = (x0 + x1) * 0.5
        z0 = 1.55 + (1.0 - abs(x0) / span_half) * 1.15
        z1 = 1.55 + (1.0 - abs(x1) / span_half) * 1.15
        zm = (z0 + z1) * 0.5
        b.strut((x0, 0, z0), (x1, 0, z1), r=0.14, segs=6, mat=P["steel_struct"])
        b.strut((x0, 0, 0.0), (xm, 0, zm), r=0.075, segs=6, mat=P["steel_struct"])
        b.strut((xm, 0, zm), (x1, 0, 0.0), r=0.075, segs=6, mat=P["steel_struct"])
        b.strut((x0, 0, 0.0), (x0, 0, z0), r=0.07, segs=6, mat=P["steel_dark"])
    # Central skylight ridge frame
    b.box((7.2, 0.55, 0.16), center=(0, 0, 2.75), mat=P["brushed_alu"])
    return [b.finalize(col)]


def build_rear_wall(col, P):
    """26m x 28.8m Rear Engineering Wall with Freight Blast Doors & Glass Control Gallery."""
    b = ModBuilder("ModRearWall", [P["wall_panel"], P["steel_struct"], P["steel_dark"], P["safety_yellow"], P["glass_window"], P["led_neutral"]], uv_scale=0.22)
    b.box((26.4, 0.55, 28.8), center=(0.0, 0.0, 14.4), mat=P["wall_panel"])
    # Vertical structural pilasters
    for xp in (-10.0, -5.0, 5.0, 10.0):
        b.hbeam(28.5, width=0.55, depth=0.65, center=(xp, 0.35, 14.25), rot=(0, 0, math.pi * 0.5), mat=P["steel_struct"])
    # Heavy double freight door at ground center (X: -3.2..+3.2, Z: 0..5.6)
    b.box((6.8, 0.35, 5.9), center=(0.0, 0.35, 2.95), mat=P["steel_dark"])
    for sx in (-1.58, 1.58):
        b.box((3.05, 0.25, 5.5), center=(sx, 0.48, 2.78), mat=P["wall_panel"], bevel=0.015)
    b.box((6.9, 0.42, 0.28), center=(0.0, 0.38, 5.85), mat=P["safety_yellow"])
    # Elevated Mission Engineering Observation Control Room (Z: 7.4..10.6m)
    b.box((9.6, 1.1, 3.4), center=(0.0, 0.55, 9.0), mat=P["steel_dark"])
    b.box((8.8, 0.15, 2.1), center=(0.0, 1.08, 9.15), mat=P["glass_window"], bevel=0.0)
    b.box((7.8, 0.35, 0.14), center=(0.0, 0.72, 10.05), mat=P["led_neutral"], bevel=0.0)
    for xm in (-2.2, 0.0, 2.2):
        b.box((0.12, 0.24, 2.2), center=(xm, 1.08, 9.15), mat=P["steel_struct"])
    # Roof Deck enclosure panel attached to rear wall? Separate roof deck is handled in scene.
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# 2. PLATFORMS COLLECTION ASSETS
# ---------------------------------------------------------------------------

def build_gantry_platform(col, P):
    """6.0m Modular Maintenance Mezzanine Platform with Grating, Knee-Braces & Yellow Railings."""
    b = ModBuilder("ModGantryPlatform", [P["steel_struct"], P["grating"], P["safety_yellow"], P["brushed_alu"]], uv_scale=0.5)
    # Platform spans X: 0..3.1m (inward from column), Y: -3.0..+3.0m
    b.box((3.1, 5.96, 0.12), center=(1.55, 0.0, -0.06), mat=P["grating"], bevel=0.004)
    # Edge steel fascia I-beams + brushed aluminum kickplate
    b.box((0.16, 6.0, 0.32), center=(3.08, 0.0, -0.10), mat=P["steel_struct"])
    b.box((0.05, 5.96, 0.16), center=(3.06, 0.0, 0.08), mat=P["brushed_alu"])
    # Underslung diagonal support struts back to column at X=0
    for ys in (-2.6, 0.0, 2.6):
        b.box((3.0, 0.20, 0.26), center=(1.5, ys, -0.22), mat=P["steel_struct"])
        b.strut((0.1, ys, -1.85), (2.85, ys, -0.22), r=0.065, mat=P["steel_struct"])
    # Double-bar Safety Yellow Handrail along inboard edge X=3.05
    b.box((0.06, 5.98, 0.06), center=(3.05, 0.0, 1.08), mat=P["safety_yellow"])
    b.box((0.05, 5.98, 0.05), center=(3.05, 0.0, 0.56), mat=P["safety_yellow"])
    for yp in (-2.9, -1.45, 0.0, 1.45, 2.9):
        b.box((0.065, 0.065, 1.10), center=(3.05, yp, 0.55), mat=P["safety_yellow"])
    return [b.finalize(col)]


def build_wrap_platform(col, P):
    """Curved NASA-VAB Style Semi-Circular Upper Integration Balcony (Retracted cleanly to X>4.8m)."""
    b = ModBuilder("ModWrapPlatform", [P["steel_struct"], P["grating"], P["safety_yellow"], P["brushed_alu"]], uv_scale=0.45)
    # Arc around rocket axis, shifted so local origin sits at gantry edge X=0 and curves inward!
    segs = 12
    r_in, r_out = 5.1, 7.4
    ang_span = math.radians(64.0)
    # Center of curvature at X = +8.8 so inner lip reaches X = 8.8 - 5.1 = 3.7m from gantry wall (leaves >10m clear center!)
    cx = 8.6
    for i in range(segs):
        a0 = math.pi - ang_span * 0.5 + ang_span * (i / segs)
        a1 = math.pi - ang_span * 0.5 + ang_span * ((i + 1) / segs)
        am = (a0 + a1) * 0.5
        px = cx + math.cos(am) * ((r_in + r_out) * 0.5)
        py = math.sin(am) * ((r_in + r_out) * 0.5)
        seg_w = (r_out - r_in)
        seg_l = ((r_in + r_out) * 0.5) * (ang_span / segs) * 1.06
        b.box((seg_w, seg_l, 0.14), center=(px, py, -0.07), rot=(0, 0, am), mat=P["grating"])
        # Inner curved yellow handrail
        rx0, ry0 = cx + math.cos(a0) * r_in, math.sin(a0) * r_in
        rx1, ry1 = cx + math.cos(a1) * r_in, math.sin(a1) * r_in
        b.strut((rx0, ry0, 1.06), (rx1, ry1, 1.06), r=0.032, mat=P["safety_yellow"])
        b.strut((rx0, ry0, 0.55), (rx1, ry1, 0.55), r=0.026, mat=P["safety_yellow"])
        if i % 2 == 0:
            b.box((0.06, 0.06, 1.08), center=(rx0, ry0, 0.54), mat=P["safety_yellow"])
    # Twin hydraulic telescoping extension rams anchoring to gantry column
    for sy in (-1.8, 1.8):
        b.cyl(0.11, 0.11, 0.0, 2.2, segs=12, mat=P["steel_struct"], offset=(0.0, sy, -0.22), rot=(0, math.pi * 0.5, 0))
        b.cyl(0.07, 0.07, 1.8, 3.6, segs=12, mat=P["brushed_alu"], offset=(0.0, sy, -0.22), rot=(0, math.pi * 0.5, 0))
    return [b.finalize(col)]


def build_elevator_shaft(col, P):
    """26.5m Caged Industrial Freight & Crew Elevator Tower with Yellow Cab."""
    b = ModBuilder("ModElevatorShaft", [P["steel_struct"], P["steel_dark"], P["crane_yellow"], P["brushed_alu"], P["glass_window"], P["beacon_amber"]])
    w, d, h = 2.4, 2.4, 26.2
    corners = [(-w*0.5, -d*0.5), (w*0.5, -d*0.5), (w*0.5, d*0.5), (-w*0.5, d*0.5)]
    for cx, cy in corners:
        b.box((0.18, 0.18, h), center=(cx, cy, h * 0.5), mat=P["steel_struct"])
    # Twin brushed aluminum guide rails
    for sy in (-d * 0.46, d * 0.46):
        b.box((0.10, 0.08, h - 0.5), center=(0.0, sy, h * 0.5), mat=P["brushed_alu"])
    # Lattice cage rings & X-braces every 2.6m
    for lv in range(10):
        z0, z1 = lv * 2.6, (lv + 1) * 2.6
        b.box((w + 0.06, d + 0.06, 0.10), center=(0, 0, z1), mat=P["steel_dark"])
        for ci in range(4):
            c0, c1 = corners[ci], corners[(ci + 1) % 4]
            b.strut((c0[0], c0[1], z0), (c1[0], c1[1], z1), r=0.028, mat=P["steel_struct"])
            b.strut((c1[0], c1[1], z0), (c0[0], c0[1], z1), r=0.028, mat=P["steel_struct"])
    # Yellow Industrial Elevator Cab parked at mid-height Z=10.8m
    cz = 10.8
    b.box((2.0, 2.0, 0.18), center=(0, 0, cz - 1.25), mat=P["steel_dark"])
    b.box((2.0, 2.0, 0.18), center=(0, 0, cz + 1.25), mat=P["steel_dark"])
    b.box((1.92, 1.92, 1.15), center=(0, 0, cz - 0.60), mat=P["crane_yellow"])
    b.box((1.86, 1.86, 1.10), center=(0, 0, cz + 0.58), mat=P["glass_window"], bevel=0.0)
    b.sphere(0.11, center=(0, 0, cz + 1.42), mat=P["beacon_amber"])
    # Top motor house
    b.box((2.55, 2.55, 1.2), center=(0, 0, h + 0.55), mat=P["steel_dark"])
    return [b.finalize(col)]


def build_access_stair(col, P):
    """Modular Steel Industrial Staircase Flight (Rise Z: 0..4.8m, Run Y: 0..4.6m)."""
    b = ModBuilder("ModAccessStair", [P["steel_struct"], P["grating"], P["safety_yellow"]])
    rise, run, w = 4.8, 4.6, 1.15
    # Angled stringer channels
    for sx in (-w * 0.5, w * 0.5):
        b.strut((sx, 0.0, 0.05), (sx, run, rise), r=0.065, segs=6, mat=P["steel_struct"])
        b.strut((sx, 0.0, 1.05), (sx, run, rise + 1.05), r=0.032, segs=8, mat=P["safety_yellow"])
        b.strut((sx, 0.0, 0.55), (sx, run, rise + 0.55), r=0.025, segs=8, mat=P["safety_yellow"])
        for k in (0, 5, 10, 15):
            t = k / 15.0
            b.box((0.05, 0.05, 1.05), center=(sx, run * t, rise * t + 0.52), mat=P["safety_yellow"])
    steps = 16
    for i in range(steps):
        t = (i + 0.5) / steps
        b.box((w - 0.08, 0.30, 0.045), center=(0.0, run * t, rise * t), mat=P["grating"], bevel=0.003)
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# 3. CRANES COLLECTION ASSETS
# ---------------------------------------------------------------------------

def build_bridge_crane(col, P):
    """24.8m Span 250-TON Double-Girder Overhead Bridge Crane with Cab, Trolley & Heavy Hook Block."""
    b = ModBuilder("ModBridgeCrane", [P["crane_yellow"], P["steel_dark"], P["steel_struct"], P["brushed_alu"], P["glass_window"], P["beacon_amber"]])
    span = 23.6
    # Twin massive yellow box girders
    for sy in (-0.85, 0.85):
        b.box((span, 0.52, 0.95), center=(0.0, sy, 0.48), mat=P["crane_yellow"], bevel=0.015)
        # Upper inspection rail
        b.box((span - 1.0, 0.05, 0.05), center=(0.0, sy + (0.3 if sy > 0 else -0.3), 1.55), mat=P["safety_yellow"] if "safety_yellow" in P else P["crane_yellow"])
    # Heavy End-Truck bogies with flanged steel rail wheels at X = +-11.8
    for sx in (-1, 1):
        b.box((0.85, 3.2, 0.65), center=(sx * 11.75, 0.0, 0.22), mat=P["steel_dark"], bevel=0.015)
        for wy in (-1.15, 1.15):
            b.cyl(0.24, 0.24, -0.14, 0.14, segs=18, mat=P["brushed_alu"], offset=(sx * 11.75, wy, -0.05), rot=(0, math.pi * 0.5, 0))
    # Underslung Operator Cab at X = -7.6m
    b.box((1.65, 1.45, 1.55), center=(-7.6, -1.1, -0.78), mat=P["steel_dark"])
    b.box((1.50, 1.35, 0.88), center=(-7.6, -1.12, -0.72), mat=P["glass_window"], bevel=0.0)
    b.sphere(0.11, center=(-7.6, -1.1, -1.62), mat=P["beacon_amber"])

    # Centralized Hoist Crab Trolley at X = +2.2m (slightly offset so it frames rocket cleanly!)
    tx = 2.2
    b.box((2.4, 2.2, 0.62), center=(tx, 0.0, 1.12), mat=P["steel_dark"], bevel=0.015)
    b.cyl(0.38, 0.38, -0.82, 0.82, segs=20, mat=P["steel_struct"], offset=(tx, 0.0, 1.35), rot=(math.pi * 0.5, 0, 0))
    # 4 Steel Hoist Wire Ropes descending 3.4m to Yellow-and-Black Hook Sheave Block!
    hook_z = -2.35
    for rx in (-0.32, 0.32):
        for ry in (-0.26, 0.26):
            b.strut((tx + rx, ry, 0.95), (tx + rx * 0.55, ry * 0.55, hook_z + 0.4), r=0.020, segs=6, mat=P["brushed_alu"])
    b.box((0.78, 0.52, 0.68), center=(tx, 0.0, hook_z + 0.25), mat=P["crane_yellow"], bevel=0.02)
    b.box((0.80, 0.54, 0.16), center=(tx, 0.0, hook_z + 0.25), mat=P["steel_dark"])
    # Heavy forged crane hook
    b.cyl(0.09, 0.09, -0.35, 0.0, segs=12, mat=P["steel_dark"], offset=(tx, 0.0, hook_z - 0.1))
    b.lathe([(0.16, -0.58), (0.24, -0.45), (0.14, -0.32)], segs=14, mat=P["steel_dark"], offset=(tx, 0.0, hook_z - 0.05))
    return [b.finalize(col)]


def build_cantilever_jib(col, P):
    """Wall-Mounted Articulated Yellow Jib Crane Boom (matches upper doorway cranes in Ref Image 2!)."""
    b = ModBuilder("ModCantileverJib", [P["crane_yellow"], P["steel_dark"], P["brushed_alu"]])
    # Wall hinge column mount at X=0
    b.box((0.35, 0.55, 1.85), center=(0.15, 0.0, 0.0), mat=P["steel_dark"], bevel=0.012)
    # 5.2m horizontal yellow I-beam boom extending along +X
    b.hbeam(5.2, width=0.42, depth=0.32, center=(2.75, 0.0, -0.25), rot=(0, math.pi * 0.5, 0), mat=P["crane_yellow"])
    # Diagonal steel tension stay rod from top hinge to outer boom tip
    b.strut((0.25, 0.0, 0.82), (4.85, 0.0, -0.05), r=0.036, segs=8, mat=P["brushed_alu"])
    # Chain hoist trolley + hook at X=4.2m
    b.box((0.55, 0.44, 0.34), center=(4.2, 0.0, -0.52), mat=P["steel_dark"])
    b.strut((4.2, 0.0, -0.68), (4.2, 0.0, -1.85), r=0.018, segs=6, mat=P["brushed_alu"])
    b.box((0.26, 0.18, 0.28), center=(4.2, 0.0, -1.95), mat=P["crane_yellow"])
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# 4. LIGHTING COLLECTION ASSETS
# ---------------------------------------------------------------------------

def build_highbay_luminaire(col, P):
    """Industrial Suspended Dual-Panel High-Bay LED Luminaire."""
    b = ModBuilder("ModHighBayLuminaire", [P["steel_dark"], P["brushed_alu"], P["led_neutral"]])
    b.box((1.55, 0.72, 0.14), center=(0, 0, 0.0), mat=P["steel_dark"], bevel=0.01)
    # Heatsink cooling fins on top
    for xf in np.linspace(-0.65, 0.65, 9):
        b.box((0.04, 0.66, 0.12), center=(float(xf), 0.0, 0.11), mat=P["brushed_alu"])
    # Glowing neutral-white LED diffuser panels underneath
    for sx in (-0.38, 0.38):
        b.box((0.68, 0.58, 0.03), center=(sx, 0.0, -0.075), mat=P["led_neutral"], bevel=0.0)
    # Twin suspension rods up to roof truss
    for sx in (-0.55, 0.55):
        b.strut((sx, 0, 0.08), (sx, 0, 0.85), r=0.018, segs=6, mat=P["brushed_alu"])
    return [b.finalize(col)]


def build_warning_beacon(col, P):
    """Caged Industrial Amber Safety Strobe Beacon."""
    b = ModBuilder("ModWarningBeacon", [P["steel_dark"], P["safety_yellow"], P["beacon_amber"]])
    b.cyl(0.14, 0.12, 0.0, 0.10, segs=16, mat=P["safety_yellow"])
    b.sphere(0.105, center=(0, 0, 0.16), segs=16, rings=10, mat=P["beacon_amber"], scale=(1.0, 1.0, 1.35))
    # Protective wire cage bars
    for i in range(4):
        a = i * math.pi * 0.5
        b.strut((0.13 * math.cos(a), 0.13 * math.sin(a), 0.08),
                (0.09 * math.cos(a), 0.09 * math.sin(a), 0.31), r=0.010, segs=6, mat=P["steel_dark"])
    b.cyl(0.10, 0.10, 0.30, 0.32, segs=16, mat=P["steel_dark"])
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# 5. DOORS COLLECTION ASSETS
# ---------------------------------------------------------------------------

def build_door_portal(col, P):
    """Monumental High-Bay Portal Frame (26.4m wide x 28.8m tall, clear 14.0m x 21.4m opening)."""
    b = ModBuilder("ModDoorPortal", [P["wall_panel"], P["steel_struct"], P["steel_dark"], P["safety_yellow"]], uv_scale=0.22)
    open_hw = 7.0
    outer_hw = 13.2
    open_h = 21.4
    top_h = 28.8
    wing_w = outer_hw - open_hw
    for sx in (-1, 1):
        # Flanking fixed steel bulkhead walls
        b.box((wing_w, 0.75, open_h), center=(sx * (open_hw + wing_w * 0.5), 0.0, open_h * 0.5), mat=P["wall_panel"])
        # Heavy box-girder portal jamb column
        b.box((0.68, 1.05, open_h + 0.6), center=(sx * open_hw, 0.0, (open_h + 0.6) * 0.5), mat=P["steel_dark"], bevel=0.015)
        # Yellow safety base guard on jamb
        b.box((0.74, 1.12, 2.1), center=(sx * open_hw, 0.0, 1.05), mat=P["safety_yellow"], bevel=0.01)
    # Upper Lintel Wall & Heavy Box Header Beam
    b.box((outer_hw * 2.0, 0.75, top_h - open_h), center=(0.0, 0.0, (top_h + open_h) * 0.5), mat=P["wall_panel"])
    b.box((outer_hw * 2.0, 1.25, 0.75), center=(0.0, 0.0, open_h + 0.35), mat=P["steel_dark"], bevel=0.015)
    return [b.finalize(col)]


def build_sliding_door_panel(col, P):
    """Massive 5.8m x 21.2m Ribbed Steel Industrial Sliding Hangar Door Leaf."""
    b = ModBuilder("ModSlidingDoorPanel", [P["steel_struct"], P["wall_panel"], P["steel_dark"], P["safety_yellow"], P["glass_window"]], uv_scale=0.25)
    w, h = 5.8, 21.2
    b.box((w, 0.34, h), center=(0, 0, h * 0.5), mat=P["wall_panel"])
    # Heavy perimeter steel frame + horizontal wind-girt ribs every 2.6m
    b.box((0.28, 0.44, h), center=(-w * 0.5 + 0.14, 0, h * 0.5), mat=P["steel_dark"])
    b.box((0.28, 0.44, h), center=( w * 0.5 - 0.14, 0, h * 0.5), mat=P["steel_dark"])
    for zr in np.linspace(0.3, h - 0.3, 9):
        b.box((w, 0.42, 0.18), center=(0, 0, float(zr)), mat=P["steel_struct"])
    # Narrow vertical vision slit windows
    for xw in (-1.5, 1.5):
        b.box((0.65, 0.38, 3.6), center=(xw, 0, 11.5), mat=P["glass_window"], bevel=0.0)
    b.box((w, 0.44, 0.45), center=(0, 0, 0.25), mat=P["safety_yellow"])
    return [b.finalize(col)]


def build_overhead_shutter(col, P):
    """14.0m Wide Segmented Corrugated Rolling Upper Weather Curtain (matches top doorway in Ref Image 2!)."""
    b = ModBuilder("ModOverheadShutter", [P["steel_struct"], P["brushed_alu"], P["safety_yellow"], P["steel_dark"]])
    w = 13.9
    b.cyl(0.42, 0.42, -w * 0.5, w * 0.5, segs=18, mat=P["steel_dark"], offset=(0, 0, 2.35), rot=(0, math.pi * 0.5, 0))
    # 9 horizontal ribbed slat panels hanging from Z=2.2 down to Z=0.0
    for i in range(9):
        z = 0.18 + i * 0.23
        b.box((w, 0.14, 0.21), center=(0, 0, z), mat=P["brushed_alu"] if i % 2 == 0 else P["steel_struct"], bevel=0.008)
    b.box((w, 0.20, 0.16), center=(0, 0, 0.08), mat=P["safety_yellow"])
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# 6. FLOOR COLLECTION ASSETS
# ---------------------------------------------------------------------------

def build_floor_slab(col, P):
    """Heavy-Duty Hangar Concrete Floor Deck with clean circular pit opening R=4.65m at (0,0,0)."""
    b = ModBuilder("ModFloorSlab", [P["concrete"], P["concrete_plinth"], P["safety_yellow"]], uv_scale=0.18)
    # Build annular inner floor ring from R=4.65m out to R=7.2m (64 segments -> zero overlap with turntable!)
    b.lathe([(4.65, -0.35), (4.65, 0.0), (7.20, 0.0), (7.20, -0.35)],
            segs=64, mat=P["concrete"], cap_b=False, cap_t=False)
    # Surround with 4 outer rectangular floor slabs covering X: -13.5..+13.5, Y: -18.5..+24.0
    # Left & Right wings (X: -13.5..-7.2 and +7.2..+13.5, full Y: -18.5..+24.0)
    b.box((6.3, 42.5, 0.35), center=(-10.35, 2.75, -0.175), mat=P["concrete"], bevel=0.0)
    b.box((6.3, 42.5, 0.35), center=( 10.35, 2.75, -0.175), mat=P["concrete"], bevel=0.0)
    # Front & Rear center slabs (X: -7.2..+7.2, Y: +7.2..+24.0 and -18.5..-7.2)
    b.box((14.4, 16.8, 0.35), center=(0.0,  15.6, -0.175), mat=P["concrete"], bevel=0.0)
    b.box((14.4, 11.3, 0.35), center=(0.0, -12.85,-0.175), mat=P["concrete"], bevel=0.0)
    # Corner infill wedges between R=7.2 circle and [-7.2, +7.2] square so zero tiny pinhole gaps!
    bm = b.bm
    mi_c = b._mi(P["concrete"])
    segs = 64
    for s in range(segs):
        a0 = 2.0 * math.pi * s / segs
        a1 = 2.0 * math.pi * (s + 1) / segs
        c0 = Vector((7.2 * math.cos(a0), 7.2 * math.sin(a0), 0.0))
        c1 = Vector((7.2 * math.cos(a1), 7.2 * math.sin(a1), 0.0))
        am = (a0 + a1) * 0.5
        # Project onto square boundary max(|x|,|y|) = 7.2
        ca, sa = math.cos(am), math.sin(am)
        m = max(abs(ca), abs(sa))
        sq0 = Vector((7.2 * math.cos(a0) / max(abs(math.cos(a0)), abs(math.sin(a0))),
                      7.2 * math.sin(a0) / max(abs(math.cos(a0)), abs(math.sin(a0))), 0.0))
        sq1 = Vector((7.2 * math.cos(a1) / max(abs(math.cos(a1)), abs(math.sin(a1))),
                      7.2 * math.sin(a1) / max(abs(math.cos(a1)), abs(math.sin(a1))), 0.0))
        if (sq0 - c0).length > 0.01 or (sq1 - c1).length > 0.01:
            v0, v1, v2, v3 = bm.verts.new(c0), bm.verts.new(sq0), bm.verts.new(sq1), bm.verts.new(c1)
            f = bm.faces.new((v0, v1, v2, v3))
            f.material_index = mi_c; f.smooth = False

    # Yellow Crawlerway Guide Stripes leading from turntable out through the open hangar doors (+Y)
    for sx in (-2.55, 2.55):
        b.box((0.15, 19.2, 0.008), center=(sx, 14.3, 0.004), mat=P["safety_yellow"], bevel=0.0)
    # Safety walkway border lines along side gantry zones (X = +-7.35m)
    for sx in (-7.35, 7.35):
        b.box((0.14, 34.0, 0.008), center=(sx, 0.0, 0.004), mat=P["safety_yellow"], bevel=0.0)
    return [b.finalize(col, weighted_normals=False)]


def build_integration_turntable(col, P):
    """Precision R=4.65m Rocket Integration Platform & Recessed Utility Pit at (0,0,0)."""
    b = ModBuilder("ModIntegrationTurntable", [
        P["steel_dark"], P["steel_struct"], P["brushed_alu"], P["grating"], P["safety_yellow"], P["rubber_black"]
    ], uv_scale=0.35)

    # Sunken dark-steel pit floor (Z=-0.26) & stepped outer curb collar matching R=4.65m opening!
    b.cyl(4.65, 4.65, -0.32, -0.24, segs=64, mat=P["steel_dark"])
    # Outer brushed-aluminum & hazard-yellow bezel ring (R: 4.30..4.66, Z: 0.008)
    b.lathe([(4.30, -0.24), (4.30, 0.012), (4.66, 0.012), (4.66, -0.24)], segs=64, mat=P["brushed_alu"], cap_b=False, cap_t=False)
    b.lathe([(4.42, 0.013), (4.42, 0.020), (4.58, 0.020), (4.58, 0.013)], segs=64, mat=P["safety_yellow"], cap_b=False, cap_t=False)

    # Central elevated integration deck (R: 0..3.75m, flush at Z=0.0) surrounded by recessed dark exhaust grating moat (R: 3.75..4.30)!
    b.cyl(3.75, 3.75, -0.24, 0.0, segs=64, mat=P["steel_struct"])
    b.lathe([(3.76, -0.06), (3.76, -0.03), (4.29, -0.03), (4.29, -0.06)], segs=64, mat=P["grating"], cap_b=False, cap_t=False)

    # Inner brushed-steel calibration ring (R: 2.35..2.50) + inner yellow alignment circle (R: 3.55..3.68)
    b.lathe([(2.35, 0.002), (2.35, 0.010), (2.50, 0.010), (2.50, 0.002)], segs=64, mat=P["brushed_alu"], cap_b=False, cap_t=False)
    b.lathe([(3.54, 0.002), (3.54, 0.010), (3.68, 0.010), (3.68, 0.002)], segs=64, mat=P["safety_yellow"], cap_b=False, cap_t=False)

    # Center heat-resistant rubber blast pad (R=1.15m) + subtle yellow cardinal alignment ticks
    b.cyl(1.15, 1.15, 0.001, 0.012, segs=36, mat=P["rubber_black"])
    for i in range(8):
        a = i * math.pi * 0.25
        b.box((0.85, 0.07, 0.010), center=(2.95 * math.cos(a), 2.95 * math.sin(a), 0.006), rot=(0, 0, a), mat=P["safety_yellow"], bevel=0.0)

    # 4 Low-Profile Heavy Hold-Down Clamp Pedestals at 45/135/225/315 deg (R=3.15m -> clear of twin/quad boosters!)
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        px, py = 3.18 * math.cos(a), 3.18 * math.sin(a)
        b.box((0.52, 0.38, 0.34), center=(px, py, 0.17), rot=(0, 0, a), mat=P["steel_dark"], bevel=0.015)
        b.box((0.32, 0.28, 0.12), center=(2.88 * math.cos(a), 2.88 * math.sin(a), 0.32), rot=(0, 0, a), mat=P["safety_yellow"], bevel=0.008)
    return [b.finalize(col)]


def build_trench_grate(col, P):
    """6.0m x 0.95m Heavy Floor Utility Drainage & Umbilical Trench Grate."""
    b = ModBuilder("ModTrenchGrate", [P["grating"], P["steel_dark"], P["brushed_alu"]], uv_scale=0.8)
    b.box((0.96, 5.98, 0.03), center=(0, 0, 0.005), mat=P["grating"], bevel=0.003)
    for sx in (-0.49, 0.49):
        b.box((0.06, 6.0, 0.036), center=(sx, 0, 0.008), mat=P["brushed_alu"], bevel=0.003)
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# 7. PROPS COLLECTION ASSETS (Scissor Lift, HVAC/Cables, Tool Cart, Exterior Complex!)
# ---------------------------------------------------------------------------

def build_scissor_lift(col, P):
    """Detailed Yellow Mobile Hydraulic Scissor Lift (matches floor equipment in Ref Image 2!)."""
    b = ModBuilder("ModScissorLift", [P["crane_yellow"], P["steel_dark"], P["rubber_black"], P["brushed_alu"], P["grating"]])
    # Chassis base + 4 heavy rubber wheels
    b.box((1.32, 2.45, 0.28), center=(0, 0, 0.30), mat=P["steel_dark"], bevel=0.015)
    b.box((1.24, 2.35, 0.14), center=(0, 0, 0.46), mat=P["crane_yellow"], bevel=0.01)
    for sx in (-0.64, 0.64):
        for sy in (-0.88, 0.88):
            b.cyl(0.24, 0.24, -0.10, 0.10, segs=16, mat=P["rubber_black"], offset=(sx, sy, 0.24), rot=(0, math.pi * 0.5, 0))
            b.cyl(0.12, 0.12, -0.11, 0.11, segs=12, mat=P["brushed_alu"], offset=(sx, sy, 0.24), rot=(0, math.pi * 0.5, 0))
    # 2-tier crossed pantograph scissor arms rising from Z=0.52 to Z=2.75
    for sx in (-0.48, 0.48):
        b.strut((sx, -0.95, 0.52), (sx,  0.95, 1.64), r=0.045, segs=6, mat=P["crane_yellow"])
        b.strut((sx,  0.95, 0.52), (sx, -0.95, 1.64), r=0.045, segs=6, mat=P["crane_yellow"])
        b.strut((sx, -0.95, 1.64), (sx,  0.95, 2.76), r=0.045, segs=6, mat=P["crane_yellow"])
        b.strut((sx,  0.95, 1.64), (sx, -0.95, 2.76), r=0.045, segs=6, mat=P["crane_yellow"])
    # Hydraulic ram cylinder
    b.strut((0.0, -0.55, 0.55), (0.0, 0.35, 2.15), r=0.075, segs=10, mat=P["brushed_alu"])
    # Upper railed work basket at Z=2.80m
    b.box((1.30, 2.50, 0.10), center=(0, 0, 2.80), mat=P["grating"])
    b.box((1.34, 2.54, 0.14), center=(0, 0, 2.90), mat=P["crane_yellow"])
    for sx in (-0.64, 0.64):
        b.box((0.045, 2.52, 0.045), center=(sx, 0, 3.85), mat=P["crane_yellow"])
        b.box((0.04,  2.52, 0.04),  center=(sx, 0, 3.38), mat=P["crane_yellow"])
        for sy in (-1.22, 0.0, 1.22):
            b.box((0.05, 0.05, 1.02), center=(sx, sy, 3.35), mat=P["crane_yellow"])
    for sy in (-1.23, 1.23):
        b.box((1.30, 0.045, 0.045), center=(0, sy, 3.85), mat=P["crane_yellow"])
    return [b.finalize(col)]


def build_cable_duct_run(col, P):
    """6.0m Galvanized HVAC Ventilation Duct + Parallel Electrical Cable Tray."""
    b = ModBuilder("ModCableDuctRun", [P["brushed_alu"], P["steel_dark"], P["safety_yellow"], P["tank_blue"], P["rubber_black"]])
    # Rectangular galvanized HVAC duct (0.72m x 0.48m x 6.0m along Y) with bolted end/mid flanges
    b.box((0.72, 5.96, 0.48), center=(0.0, 0.0, 0.0), mat=P["brushed_alu"], bevel=0.01)
    for yf in (-2.95, 0.0, 2.95):
        b.box((0.80, 0.08, 0.56), center=(0.0, yf, 0.0), mat=P["steel_dark"])
    # Parallel suspended ladder cable tray carrying power & data conduits
    b.box((0.46, 5.98, 0.05), center=(0.68, 0.0, -0.18), mat=P["steel_dark"])
    b.cyl(0.038, 0.038, -2.99, 2.99, segs=8, mat=P["safety_yellow"], offset=(0.58, 0.0, -0.13), rot=(math.pi * 0.5, 0, 0))
    b.cyl(0.035, 0.035, -2.99, 2.99, segs=8, mat=P["tank_blue"],     offset=(0.68, 0.0, -0.13), rot=(math.pi * 0.5, 0, 0))
    b.cyl(0.042, 0.042, -2.99, 2.99, segs=8, mat=P["rubber_black"],  offset=(0.78, 0.0, -0.13), rot=(math.pi * 0.5, 0, 0))
    return [b.finalize(col)]


def build_tool_station(col, P):
    """Aerospace Rolling Tool Chest + Telemetry Diagnostic Console + Nitrogen Bottle Skid."""
    b = ModBuilder("ModToolStation", [P["cabinet_red"], P["steel_dark"], P["brushed_alu"], P["tank_blue"], P["safety_yellow"], P["screen_cyan"]])
    # Red rolling drawer cabinet
    b.box((0.68, 1.35, 1.05), center=(0.0, -0.55, 0.60), mat=P["cabinet_red"], bevel=0.015)
    b.box((0.72, 1.38, 0.05), center=(0.0, -0.55, 1.14), mat=P["brushed_alu"])
    for zd in (0.28, 0.50, 0.72, 0.94):
        b.box((0.04, 1.18, 0.03), center=(0.35, -0.55, zd), mat=P["brushed_alu"])
    # Diagnostic computer terminal stand
    b.box((0.55, 0.68, 1.02), center=(0.0, 0.55, 0.51), mat=P["steel_dark"], bevel=0.01)
    b.box((0.08, 0.62, 0.42), center=(0.12, 0.55, 1.34), rot=(0, math.radians(-14), 0), mat=P["steel_dark"])
    b.box((0.09, 0.56, 0.36), center=(0.13, 0.55, 1.34), rot=(0, math.radians(-14), 0), mat=P["screen_cyan"], bevel=0.0)
    # Strapped high-pressure N2 / He gas bottles
    b.box((0.56, 0.58, 0.08), center=(0.0, 1.32, 0.04), mat=P["safety_yellow"])
    for dy in (1.18, 1.44):
        b.cyl(0.11, 0.11, 0.08, 1.38, segs=14, mat=P["tank_blue"], offset=(0.0, dy, 0.0))
        b.sphere(0.11, center=(0.0, dy, 1.38), segs=12, rings=8, mat=P["tank_blue"])
    return [b.finalize(col)]


def build_exterior_facility(col, P):
    """
    Outdoor Spaceport Launch Complex Vista (+Y in Blender -> -Z outside open hangar doors in Godot!).
    Includes Crawlerway tracks, Geodesic Dome (left), Skeletal Steel Launch Umbilical Tower (right),
    Coastal Meadows, Pine/Broadleaf Groves, and Layered Distant Mountain Ridges!
    """
    b = ModBuilder("ModExteriorFacility", [
        P["grass"], P["asphalt"], P["concrete_plinth"], P["safety_yellow"],
        P["dome_white"], P["steel_struct"], P["steel_dark"], P["tree_foliage"],
        P["tree_pine"], P["tree_trunk"], P["mtn_near"], P["mtn_far"]
    ], uv_scale=0.05)

    # 1. Expansive Spaceport Coastal Plain (Y: +23..+420m, X: -320..+320m)
    b.box((640.0, 400.0, 0.40), center=(0.0, 223.0, -0.22), mat=P["grass"], bevel=0.0)

    # 2. Concrete Apron & Twin Crawlerway Tracks leading out toward Launch Complex!
    b.box((28.0, 26.0, 0.10), center=(0.0, 36.0, -0.04), mat=P["concrete_plinth"], bevel=0.0)
    # Twin heavy gravel/asphalt crawlerway treads + service road curving toward distant Launch Tower!
    for sx in (-3.2, 3.2):
        b.box((3.8, 220.0, 0.10), center=(sx, 156.0, -0.02), mat=P["asphalt"], bevel=0.0)
    b.box((1.6, 220.0, 0.09), center=(0.0, 156.0, -0.03), mat=P["grass"], bevel=0.0)
    for sx in (-5.2, 5.2):
        b.box((0.20, 218.0, 0.03), center=(sx, 156.0, 0.02), mat=P["safety_yellow"], bevel=0.0)
    # Cross-connecting launch complex service apron at Y=155m
    b.box((95.0, 12.0, 0.09), center=(8.0, 152.0, -0.02), mat=P["asphalt"], bevel=0.0)

    # 3. Left Facility: White Geodesic Propellant / Environmental Dome & Low Hangar Annex (framed cleanly inside open left doorway!)
    dx_d, dy_d = -16.8, 146.0
    b.cyl(7.2, 7.4, 0.0, 2.8, segs=24, mat=P["concrete_plinth"], offset=(dx_d, dy_d, 0.0))
    b.sphere(7.0, center=(dx_d, dy_d, 2.6), segs=24, rings=14, mat=P["dome_white"], scale=(1.0, 1.0, 0.78))
    b.box((14.0, 10.0, 4.0), center=(-31.0, 156.0, 2.0), mat=P["dome_white"], bevel=0.05)

    # 4. Right Mid-Ground: Detailed Skeletal Steel Launch Umbilical Tower & Concrete Flame Pad (framed cleanly inside open right doorway!)
    lx, ly = 16.2, 162.0
    b.box((24.0, 24.0, 3.4), center=(lx, ly, 1.7), mat=P["concrete_plinth"], bevel=0.08)
    b.box((16.0, 18.0, 2.2), center=(lx, ly, 4.4), mat=P["concrete_plinth"], bevel=0.05)
    # Open-frame skeletal steel Launch Umbilical Tower rising 38m above pad!
    tw = 4.4
    t_levels = 8
    lh = 4.4
    tcorners = [(lx - tw*0.5, ly - tw*0.5), (lx + tw*0.5, ly - tw*0.5),
                (lx + tw*0.5, ly + tw*0.5), (lx - tw*0.5, ly + tw*0.5)]
    for cx, cy in tcorners:
        b.strut((cx, cy, 5.4), (cx, cy, 5.4 + t_levels * lh), r=0.22, segs=6, mat=P["steel_struct"])
    for lv in range(t_levels):
        z0 = 5.4 + lv * lh
        z1 = z0 + lh
        b.box((tw + 0.5, tw + 0.5, 0.24), center=(lx, ly, z1), mat=P["steel_dark"], bevel=0.0)
        for ci in range(4):
            c0, c1 = tcorners[ci], tcorners[(ci + 1) % 4]
            b.strut((c0[0], c0[1], z0), (c1[0], c1[1], z1), r=0.11, segs=5, mat=P["steel_struct"])
            b.strut((c1[0], c1[1], z0), (c0[0], c0[1], z1), r=0.11, segs=5, mat=P["steel_struct"])
    # Umbilical swing arms + lightning mast on distant tower
    for za in (16.0, 25.0, 33.5):
        b.box((5.2, 0.65, 0.65), center=(lx - 4.2, ly, za), mat=P["steel_struct"], bevel=0.0)
    b.strut((lx, ly, 5.4 + t_levels * lh), (lx, ly, 5.4 + t_levels * lh + 7.5), r=0.12, segs=6, mat=P["dome_white"])

    # 5. Natural Tree Groves (varied conifers & multi-crown oaks, no round lollipop spheres!)
    rng = np.random.default_rng(77)
    tree_zones = [
        (-55, -14, 52, 132, 18),
        ( 14,  58, 55, 145, 18),
        (-85,  85, 185, 255, 26),
    ]
    for xmin, xmax, ymin, ymax, count in tree_zones:
        for _ in range(count):
            tx = float(rng.uniform(xmin, xmax))
            ty = float(rng.uniform(ymin, ymax))
            if abs(tx) < 9.5:
                continue
            sc = float(rng.uniform(0.9, 1.75))
            if rng.random() < 0.45:
                # Layered conifer pine
                b.cyl(0.24 * sc, 0.14 * sc, 0.0, 1.8 * sc, segs=6, mat=P["tree_trunk"], offset=(tx, ty, 0.0))
                b.cyl(1.85 * sc, 0.35 * sc, 1.3 * sc, 4.4 * sc, segs=8, mat=P["tree_pine"], offset=(tx, ty, 0.0))
                b.cyl(1.35 * sc, 0.08 * sc, 3.3 * sc, 6.2 * sc, segs=8, mat=P["tree_pine"], offset=(tx, ty, 0.0))
            else:
                # Clustered broadleaf tree
                b.cyl(0.28 * sc, 0.18 * sc, 0.0, 2.1 * sc, segs=6, mat=P["tree_trunk"], offset=(tx, ty, 0.0))
                b.sphere(1.75 * sc, center=(tx, ty, 3.2 * sc), segs=9, rings=6, mat=P["tree_foliage"], scale=(1.15, 1.05, 0.92))
                b.sphere(1.30 * sc, center=(tx + 0.85 * sc, ty + 0.4 * sc, 2.7 * sc), segs=8, rings=5, mat=P["tree_foliage"])
                b.sphere(1.20 * sc, center=(tx - 0.75 * sc, ty - 0.3 * sc, 2.9 * sc), segs=8, rings=5, mat=P["tree_foliage"])

    # 6. Layered Distant Mountain Ranges along the Horizon (Y: 310..410m, Ref Image 2 backdrop!)
    near_peaks = [(-220, 315, 78, 34), (-135, 325, 68, 29), (-58, 332, 64, 26),
                  ( 25, 335, 72, 28), (115, 322, 82, 36), (205, 312, 86, 38)]
    for mx, my, mr, mh in near_peaks:
        b.cyl(mr, mr * 0.12, -1.0, mh, segs=9, mat=P["mtn_near"], offset=(mx, my, 0.0), rot=(0, 0, float(mx) * 0.01))

    far_peaks = [(-260, 385, 110, 56), (-150, 395, 105, 62), (-40, 402, 98, 52),
                 ( 70, 398, 112, 58), (185, 390, 118, 64)]
    for mx, my, mr, mh in far_peaks:
        b.cyl(mr, mr * 0.15, -1.0, mh, segs=9, mat=P["mtn_far"], offset=(mx, my, 0.0), rot=(0, 0, float(mx) * 0.007))

    return [b.finalize(col, weighted_normals=False)]


# ---------------------------------------------------------------------------
# Export Pipeline Across 7 Organized Collections
# ---------------------------------------------------------------------------

def export_glb(objs, out_path):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        use_selection=True,
        export_format='GLB',
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
        export_materials='EXPORT',
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )
    kb = round(os.path.getsize(out_path) / 1024.0, 1)
    deps = bpy.context.evaluated_depsgraph_get()
    tris = 0
    for o in objs:
        ev = o.evaluated_get(deps)
        em = ev.to_mesh()
        em.calc_loop_triangles()
        tris += len(em.loop_triangles)
        ev.to_mesh_clear()
    return {"path": out_path, "size_kb": kb, "tris": tris}


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "METRIC"
    sc.unit_settings.scale_length = 1.0

    generate_detail_maps()
    P = build_hangar_palette()

    collections = {}
    for cname in ("Structural", "Platforms", "Cranes", "Lighting", "Doors", "Floor", "Props"):
        c = bpy.data.collections.new(cname)
        sc.collection.children.link(c)
        collections[cname] = c

    specs = [
        ("Structural", "structural", "mod_steel_column",          build_steel_column),
        ("Structural", "structural", "mod_wall_truss_bay",        build_wall_truss_bay),
        ("Structural", "structural", "mod_roof_truss",            build_roof_truss),
        ("Structural", "structural", "mod_rear_wall",             build_rear_wall),
        ("Platforms",  "platforms",  "mod_gantry_platform",       build_gantry_platform),
        ("Platforms",  "platforms",  "mod_wrap_platform",         build_wrap_platform),
        ("Platforms",  "platforms",  "mod_elevator_shaft",        build_elevator_shaft),
        ("Platforms",  "platforms",  "mod_access_stair",          build_access_stair),
        ("Cranes",     "cranes",     "mod_bridge_crane",          build_bridge_crane),
        ("Cranes",     "cranes",     "mod_cantilever_jib",        build_cantilever_jib),
        ("Lighting",   "lighting",   "mod_highbay_luminaire",     build_highbay_luminaire),
        ("Lighting",   "lighting",   "mod_warning_beacon",        build_warning_beacon),
        ("Doors",      "doors",      "mod_door_portal",           build_door_portal),
        ("Doors",      "doors",      "mod_sliding_door_panel",    build_sliding_door_panel),
        ("Doors",      "doors",      "mod_overhead_shutter",      build_overhead_shutter),
        ("Floor",      "floor",      "mod_floor_slab",            build_floor_slab),
        ("Floor",      "floor",      "mod_integration_turntable", build_integration_turntable),
        ("Floor",      "floor",      "mod_trench_grate",          build_trench_grate),
        ("Props",      "props",      "mod_scissor_lift",          build_scissor_lift),
        ("Props",      "props",      "mod_cable_duct_run",        build_cable_duct_run),
        ("Props",      "props",      "mod_tool_station",          build_tool_station),
        ("Props",      "props",      "mod_exterior_facility",     build_exterior_facility),
    ]

    manifest = {}
    built = []
    for col_name, folder, asset_id, fn in specs:
        objs = fn(collections[col_name], P)
        bpy.context.view_layer.update()
        out_p = os.path.join(HANGAR_DIR, folder, f"{asset_id}.glb")
        info = export_glb(objs, out_p)
        manifest[asset_id] = {"collection": col_name, "folder": folder, "size_kb": info["size_kb"], "tris": info["tris"]}
        built.append((asset_id, objs))
        print(f"[MODULAR] {col_name:10s} | {asset_id:28s} -> {info['size_kb']:6.1f} KB | {info['tris']:5d} tris")

    # Space modular kit pieces cleanly in master .blend file for artist inspection
    for idx, (aid, objs) in enumerate(built):
        if aid in ("mod_exterior_facility", "mod_floor_slab"):
            off = Vector((0.0, -90.0 if aid == "mod_floor_slab" else 80.0, 0.0))
        else:
            off = Vector(((idx % 6) * 14.0 - 35.0, (idx // 6) * 14.0 - 25.0, 0.0))
        for o in objs:
            if o.parent is None:
                o.location = off

    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    with open(MANIFEST_OUT, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
    print(f"[DONE] Saved {BLEND_OUT} with {len(manifest)} modular glTF 2.0 hangar assets.")


if __name__ == "__main__":
    main()
