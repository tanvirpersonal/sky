#!/usr/bin/env python3
"""
KSP-Inspired Articulated Folding & Unfolding Aerospace Antennas for Skyward
Built in Blender 5.3 with Shared-VRAM 2K PBR Materials (`M_Cap_*`) + 256x256 HDRI VAB Icons.

Exports 4 articulated GLBs (in DEPLOYED t=1.0 rest pose with exact mechanical pivot hierarchies
so Godot's `AntennaRig` smoothly folds & unfolds every boom, petal, clamshell door & whip stage!):
  1. science_dish   (radial) — Communotron HG-55 High-Gain Folding 8-Petal Dish
  2. antenna_whip   (radial) — Communotron 16 5-Stage Telescoping Whip Antenna
  3. antenna_dts    (radial) — Communotron DTS-M1 Clamshell Tri-Fold Planar Dish
  4. antenna_relay  (stack)  — RA-15 Deep-Space Folding Golden Umbrella Relay Dish
"""

import os
import math
import bpy
import bmesh
from mathutils import Matrix, Vector, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ICONS_DIR = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
HDRI_PATH = os.path.join(PROJECT_DIR, "assets", "textures", "hdri", "aircraft_workshop_01_2k.hdr")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_ksp_antennas.blend")
PREVIEW_OUT = "/home/tanvir/.gemini/antigravity/brain/855345f5-40fc-4fc7-a57b-a8100fbc072c/scratch/blender_antennas_check.png"

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)
os.makedirs(os.path.dirname(PREVIEW_OUT), exist_ok=True)


# ---------------------------------------------------------------------------
# Scene Cleanup, HDRI Lookdev & Shared-VRAM 2K PBR Materials (`M_Cap_*`)
# ---------------------------------------------------------------------------

def clear_scene():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for col in list(bpy.data.collections):
        bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me, do_unlink=True)
    for ma in list(bpy.data.materials):
        bpy.data.materials.remove(ma, do_unlink=True)
    for im in list(bpy.data.images):
        bpy.data.images.remove(im, do_unlink=True)
    for ca in list(bpy.data.cameras):
        bpy.data.cameras.remove(ca, do_unlink=True)
    for li in list(bpy.data.lights):
        bpy.data.lights.remove(li, do_unlink=True)


def setup_hdri_world(strength: float = 1.25):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("SkyAntennaStudioWorld")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = strength
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    if os.path.isfile(HDRI_PATH):
        env = nt.nodes.new("ShaderNodeTexEnvironment")
        env.image = bpy.data.images.load(HDRI_PATH, check_existing=True)
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(42.0))
        tc = nt.nodes.new("ShaderNodeTexCoord")
        nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
        nt.links.new(mp.outputs["Vector"], env.inputs["Vector"])
        nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    else:
        bg.inputs["Color"].default_value = (0.24, 0.27, 0.32, 1.0)


def load_img(path: str, non_color: bool = False):
    if not os.path.isfile(path):
        return None
    img = bpy.data.images.load(path, check_existing=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


def make_pbr_mat(name: str, prefix: str, tint=(1.0, 1.0, 1.0, 1.0),
                 metallic_mul: float = 1.0, rough_mul: float = 1.0,
                 normal_strength: float = 0.95, coat: float = 0.0,
                 coat_rough: float = 0.12, aniso: float = 0.0,
                 uv_scale: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (uv_scale, uv_scale, 1.0)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])

    alb = load_img(os.path.join(TEX_DIR, f"{prefix}_Albedo.png"), False)
    nrm = load_img(os.path.join(TEX_DIR, f"{prefix}_Normal.png"), True)
    orm = load_img(os.path.join(TEX_DIR, f"{prefix}_ORM.png"), True)

    if alb is not None:
        tex_a = nt.nodes.new("ShaderNodeTexImage")
        tex_a.image = alb
        nt.links.new(mp.outputs["Vector"], tex_a.inputs["Vector"])
        if tint != (1.0, 1.0, 1.0, 1.0):
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs[7].default_value = tint
            nt.links.new(tex_a.outputs["Color"], mix.inputs[6])
            nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
        else:
            nt.links.new(tex_a.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = tint

    if orm is not None:
        tex_o = nt.nodes.new("ShaderNodeTexImage")
        tex_o.image = orm
        nt.links.new(mp.outputs["Vector"], tex_o.inputs["Vector"])
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(tex_o.outputs["Color"], sep.inputs["Color"])

        mr = nt.nodes.new("ShaderNodeMath")
        mr.operation = "MULTIPLY"
        mr.inputs[1].default_value = rough_mul
        nt.links.new(sep.outputs["Green"], mr.inputs[0])
        nt.links.new(mr.outputs["Value"], bsdf.inputs["Roughness"])

        mm = nt.nodes.new("ShaderNodeMath")
        mm.operation = "MULTIPLY"
        mm.inputs[1].default_value = metallic_mul
        nt.links.new(sep.outputs["Blue"], mm.inputs[0])
        nt.links.new(mm.outputs["Value"], bsdf.inputs["Metallic"])

    if nrm is not None:
        tex_n = nt.nodes.new("ShaderNodeTexImage")
        tex_n.image = nrm
        nt.links.new(mp.outputs["Vector"], tex_n.inputs["Vector"])
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = normal_strength
        nt.links.new(tex_n.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    if coat > 0.0 and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = coat_rough
    if aniso > 0.0 and "Anisotropic" in bsdf.inputs:
        bsdf.inputs["Anisotropic"].default_value = aniso
    return mat


def make_solid_mat(name: str, color, metallic: float = 0.0, rough: float = 0.35,
                   coat: float = 0.0, emission=None, emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if coat > 0.0 and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = 0.08
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def build_materials() -> dict:
    return {
        "hull_white": make_pbr_mat(
            "M_Cap_Hull_Paint", "T_Cap_HullWhite_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.84,
            normal_strength=0.92, coat=0.86, coat_rough=0.075
        ),
        "titanium": make_pbr_mat(
            "M_Cap_Dark_Titanium", "T_Cap_Titanium_2K",
            tint=(0.93, 0.96, 0.99, 1.0), metallic_mul=1.0, rough_mul=0.74,
            normal_strength=0.90, coat=0.24, coat_rough=0.12, aniso=0.58
        ),
        "titanium_dark": make_pbr_mat(
            "M_Cap_Dark_TitaniumTrim", "T_Cap_Titanium_2K",
            tint=(0.32, 0.36, 0.42, 1.0), metallic_mul=1.0, rough_mul=0.84,
            normal_strength=0.92, aniso=0.52
        ),
        "bronze": make_pbr_mat(
            "M_Cap_Dark_Bronze", "T_Cap_Titanium_2K",
            tint=(0.98, 0.74, 0.28, 1.0), metallic_mul=1.0, rough_mul=0.70,
            normal_strength=0.74, coat=0.38, coat_rough=0.09, aniso=0.55
        ),
        "copper": make_pbr_mat(
            "M_Cap_Dark_Copper", "T_Eng_CopperCoil_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.80,
            normal_strength=1.05, coat=0.30, coat_rough=0.12, aniso=0.56
        ),
        "gold_mli": make_pbr_mat(
            "M_Cap_Dark_GoldMLI", "T_Cap_GoldMLI_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.80,
            normal_strength=1.35
        ),
        "composite": make_pbr_mat(
            "M_Cap_Dark_Composite", "T_Cap_DarkComposite_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.80,
            normal_strength=0.90, coat=0.45, coat_rough=0.12, uv_scale=3.2
        ),
        "pyro_hazard": make_pbr_mat(
            "M_Cap_Dark_PyroHazard", "T_Conn_Hazard_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.88,
            normal_strength=1.12, coat=0.24, coat_rough=0.16
        ),
        "cyan_led": make_solid_mat(
            "M_Cap_Dark_CyanLED", (0.14, 0.92, 1.0),
            metallic=0.0, rough=0.12, emission=(0.16, 0.94, 1.0), emission_strength=4.8
        ),
    }


# ---------------------------------------------------------------------------
# BMesh Precision Geometry Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box", uv_scale: float = 1.2, cyl_wraps: float = 1.0):
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        if uv_mode == "cyl":
            n = f.normal
            if abs(n.z) > 0.85:
                for loop in f.loops:
                    co = loop.vert.co
                    loop[uv_layer].uv = (co.x / uv_scale + 0.5, co.y / uv_scale + 0.5)
            else:
                us, vs = [], []
                for loop in f.loops:
                    co = loop.vert.co
                    ang = math.atan2(co.y, co.x)
                    us.append((ang / (2.0 * math.pi)) + 0.5)
                    vs.append(co.z / max(uv_scale, 0.1) + 0.5)
                if max(us) - min(us) > 0.5:
                    us = [u + 1.0 if u < 0.5 else u for u in us]
                for loop, u, v in zip(f.loops, us, vs):
                    loop[uv_layer].uv = (u * cyl_wraps, v)
        else:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    u, v = co.x, co.y
                elif ax >= ay:
                    u, v = co.y, co.z
                else:
                    u, v = co.x, co.z
                loop[uv_layer].uv = (u / uv_scale + 0.5, v / uv_scale + 0.5)


def apply_sharp_edges_and_modifiers(ob: bpy.types.Object, smooth_angle_deg: float = 34.0):
    mesh = ob.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    thresh = math.radians(smooth_angle_deg)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2:
            ang = e.calc_face_angle(0.0)
            f0, f1 = e.link_faces[0], e.link_faces[1]
            e.smooth = (ang <= thresh) and (f0.material_index == f1.material_index)
        else:
            e.smooth = False
    bm.to_mesh(mesh)
    bm.free()

    if len(mesh.polygons) > 0:
        ob.modifiers.clear()
        wn = ob.modifiers.new(name="WeightedNormal", type="WEIGHTED_NORMAL")
        wn.mode = "FACE_AREA"
        wn.keep_sharp = True
        wn.weight = 50
        tri = ob.modifiers.new(name="Triangulate", type="TRIANGULATE")
        tri.quad_method = "BEAUTY"
        tri.ngon_method = "BEAUTY"
        tri.keep_custom_normals = True


def make_multi_mat_obj(name: str, bm_parts: list, col: bpy.types.Collection,
                       smooth_angle_deg: float = 34.0) -> bpy.types.Object:
    bm_all = bmesh.new()
    uv_all = bm_all.loops.layers.uv.verify()
    mats = []
    for bm_sub, mat, uv_mode, uv_scale in bm_parts:
        if len(bm_sub.verts) == 0:
            bm_sub.free()
            continue
        bmesh.ops.recalc_face_normals(bm_sub, faces=bm_sub.faces)
        project_uvs_on_bm(bm_sub, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=1.5)
        uv_sub = bm_sub.loops.layers.uv.verify()
        vmap = {v: bm_all.verts.new(v.co) for v in bm_sub.verts}
        for f in bm_sub.faces:
            try:
                nf = bm_all.faces.new([vmap[v] for v in f.verts])
                nf.material_index = len(mats)
                for nl, ol in zip(nf.loops, f.loops):
                    nl[uv_all].uv = ol[uv_sub].uv
            except ValueError:
                pass
        bm_sub.free()
        mats.append(mat)

    mesh = bpy.data.meshes.new(name)
    bm_all.to_mesh(mesh)
    bm_all.free()
    for m in mats:
        mesh.materials.append(m)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)
    apply_sharp_edges_and_modifiers(ob, smooth_angle_deg=smooth_angle_deg)
    return ob


def add_box_at(bm: bmesh.types.BMesh, mat4: Matrix, size_xyz, bevel_w: float = 0.005, segs: int = 2):
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    sx, sy, sz = size_xyz
    scale_m = Matrix.Diagonal((sx, sy, sz, 1.0))
    for v in verts:
        v.co = scale_m @ v.co
    if bevel_w > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        b_res = bmesh.ops.bevel(bm, geom=edges, offset=bevel_w, segments=segs, affect="EDGES", clamp_overlap=True)
        verts = list({v for v in verts if v.is_valid} | {v for v in b_res.get("verts", []) if v.is_valid})
    for v in verts:
        v.co = mat4 @ v.co


def add_cylinder_at(bm: bmesh.types.BMesh, mat4: Matrix, r1: float, r2: float, depth: float,
                    segs: int = 20, cap: bool = True):
    res = bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=segs,
                                radius1=r1, radius2=r2, depth=depth)
    for v in res["verts"]:
        v.co = mat4 @ v.co


def add_strut_between(bm: bmesh.types.BMesh, p0: Vector, p1: Vector, r0: float, r1: float = None, segs: int = 10):
    if r1 is None:
        r1 = r0
    vec = p1 - p0
    length = vec.length
    if length < 1e-5:
        return
    mid = (p0 + p1) * 0.5
    quat = Vector((0, 0, 1)).rotation_difference(vec.normalized())
    m = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    add_cylinder_at(bm, m, r0, r1, length, segs=segs, cap=True)


def add_collar_ring(bm: bmesh.types.BMesh, r_outer: float, r_inner: float,
                    z_bot: float, z_top: float, segs: int = 48, bevel: float = 0.004,
                    center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    b = min(bevel, (z_top - z_bot) * 0.30, max(r_outer - r_inner, 0.004) * 0.30)
    pts = [
        (r_inner + b, z_bot), (r_outer - b, z_bot),
        (r_outer, z_bot + b), (r_outer, z_top - b),
        (r_outer - b, z_top), (r_inner + b, z_top),
        (r_inner, z_top - b), (r_inner, z_bot + b),
    ]
    rings = []
    for r, z in pts:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ring.append(bm.verts.new((cx + math.cos(a) * r, cy + math.sin(a) * r, z)))
        rings.append(ring)
    n_p = len(rings)
    for k in range(n_p):
        r0, r1 = rings[k], rings[(k + 1) % n_p]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))


def add_parabolic_petal_mesh(bm_face: bmesh.types.BMesh, bm_rib: bmesh.types.BMesh,
                             r_hinge: float, petal_len: float, dish_depth: float,
                             half_angle_rad: float, thick: float = 0.012,
                             n_rad: int = 7, n_ang: int = 5):
    """
    Builds a single thick curved parabolic dish petal in LOCAL petal space where:
      - Origin (0,0,0) is the hinge axis along local Y
      - +X points radially outward along the petal center rib (0 .. petal_len)
      - +Z points along the dish bore axis (parabolic upward curve)
    The petal spans angular sector [-half_angle_rad .. +half_angle_rad] around the hub center (-r_hinge, 0, 0).
    """
    r_max = r_hinge + petal_len
    z0 = dish_depth * ((r_hinge / r_max) ** 2)

    top_grid = []
    bot_grid = []
    for ir in range(n_rad + 1):
        tr = ir / n_rad
        r = r_hinge + petal_len * tr
        z_top = dish_depth * ((r / r_max) ** 2) - z0
        # Slight circumferential gap taper near outer rim so petals never overlap when folding
        ang_span = half_angle_rad * (0.94 - 0.04 * tr)
        t_row, b_row = [], []
        for ia in range(n_ang + 1):
            ta = (ia / n_ang) * 2.0 - 1.0
            a = ta * ang_span
            lx = r * math.cos(a) - r_hinge
            ly = r * math.sin(a)
            t_row.append(bm_face.verts.new((lx, ly, z_top)))
            b_row.append(bm_face.verts.new((lx, ly, z_top - thick)))
        top_grid.append(t_row)
        bot_grid.append(b_row)

    # Top and bottom surfaces
    for ir in range(n_rad):
        for ia in range(n_ang):
            bm_face.faces.new((top_grid[ir][ia], top_grid[ir + 1][ia], top_grid[ir + 1][ia + 1], top_grid[ir][ia + 1]))
            bm_face.faces.new((bot_grid[ir][ia + 1], bot_grid[ir + 1][ia + 1], bot_grid[ir + 1][ia], bot_grid[ir][ia]))

    # Side rims
    for ir in range(n_rad):
        bm_face.faces.new((top_grid[ir][0], bot_grid[ir][0], bot_grid[ir + 1][0], top_grid[ir + 1][0]))
        bm_face.faces.new((top_grid[ir + 1][n_ang], bot_grid[ir + 1][n_ang], bot_grid[ir][n_ang], top_grid[ir][n_ang]))
    # Inner & outer end caps
    for ia in range(n_ang):
        bm_face.faces.new((top_grid[0][ia + 1], bot_grid[0][ia + 1], bot_grid[0][ia], top_grid[0][ia]))
        bm_face.faces.new((top_grid[n_rad][ia], bot_grid[n_rad][ia], bot_grid[n_rad][ia + 1], top_grid[n_rad][ia + 1]))

    # Backside stiffening titanium spine rib + hinge knuckle along local Y
    p_prev = None
    for ir in range(n_rad + 1):
        tr = ir / n_rad
        r = r_hinge + petal_len * tr
        z_b = dish_depth * ((r / r_max) ** 2) - z0 - thick - 0.008
        p = Vector((r - r_hinge, 0.0, z_b))
        if p_prev is not None:
            add_strut_between(bm_rib, p_prev, p, 0.011 * (1.0 - 0.25 * tr), 0.009 * (1.0 - 0.25 * tr), segs=8)
        p_prev = p
    # Outer curved rim edge trim rib
    p_prev_rim = None
    for ia in range(n_ang + 1):
        ta = (ia / n_ang) * 2.0 - 1.0
        a = ta * half_angle_rad * 0.90
        r = r_max
        z_rim = dish_depth - z0 - thick * 0.45
        p = Vector((r * math.cos(a) - r_hinge, r * math.sin(a), z_rim))
        if p_prev_rim is not None:
            add_strut_between(bm_rib, p_prev_rim, p, 0.008, 0.008, segs=6)
        p_prev_rim = p
    # Hinge knuckle cylinder along local Y at (0,0,0)
    add_cylinder_at(bm_rib, Matrix.Translation((0.0, 0.0, -thick * 0.6)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.014, 0.014, r_hinge * half_angle_rad * 1.15, segs=12)


# ---------------------------------------------------------------------------
# 1. science_dish — Communotron HG-55 High-Gain Folding 8-Petal Dish (Radial)
# ---------------------------------------------------------------------------

def build_science_dish(mats: dict, col: bpy.types.Collection) -> list:
    # --- AntBase (Fixed hull mount at X=0) ---
    bm_b_tid, bm_b_ti, bm_b_br, bm_b_haz, bm_b_led = [bmesh.new() for _ in range(5)]
    add_box_at(bm_b_tid, Matrix.Translation((0.004, 0.0, 0.0)), (0.056, 0.22, 0.26), bevel_w=0.008)
    add_box_at(bm_b_haz, Matrix.Translation((0.032, 0.0, -0.095)), (0.012, 0.17, 0.036), bevel_w=0.002)
    add_cylinder_at(bm_b_br, Matrix.Translation((0.056, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    0.068, 0.058, 0.054, segs=22)
    # Twin clevis hinge ears at X = 0.085
    for sy in (-0.044, 0.044):
        add_box_at(bm_b_ti, Matrix.Translation((0.080, sy, 0.0)), (0.052, 0.016, 0.064), bevel_w=0.003)
    add_cylinder_at(bm_b_br, Matrix.Translation((0.088, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.018, 0.018, 0.118, segs=14)
    add_box_at(bm_b_led, Matrix.Translation((0.036, 0.0, 0.095)), (0.010, 0.050, 0.016), bevel_w=0.002)

    base_ob = make_multi_mat_obj("AntBase", [
        (bm_b_tid, mats["titanium_dark"], "box", 0.8),
        (bm_b_ti, mats["titanium"], "box", 0.8),
        (bm_b_br, mats["bronze"], "box", 0.6),
        (bm_b_haz, mats["pyro_hazard"], "box", 0.4),
        (bm_b_led, mats["cyan_led"], "box", 0.3),
    ], col)

    # --- AntArm (Pivots at (0.088, 0, 0); swings +70 deg up in Godot +Z to fold flush!) ---
    bm_a_ti, bm_a_tid, bm_a_br, bm_a_cop = [bmesh.new() for _ in range(4)]
    arm_tip = Vector((0.33, 0.0, 0.055))
    # Twin parallel titanium boom struts + copper RF waveguide conduit
    for sy in (-0.026, 0.026):
        add_strut_between(bm_a_ti, Vector((0.0, sy, 0.0)), arm_tip + Vector((0.0, sy * 0.85, 0.0)), 0.016, 0.014, segs=12)
    add_strut_between(bm_a_cop, Vector((0.02, 0.0, -0.020)), arm_tip + Vector((-0.02, 0.0, -0.018)), 0.009, 0.009, segs=10)
    # Cross-brace rings along boom
    for f in (0.35, 0.72):
        pm = arm_tip * f
        add_box_at(bm_a_tid, Matrix.Translation(pm), (0.024, 0.068, 0.036), bevel_w=0.004)
    # Elbow rotary knuckle at arm tip
    add_cylinder_at(bm_a_br, Matrix.Translation(arm_tip) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.036, 0.036, 0.074, segs=18)

    arm_ob = make_multi_mat_obj("AntArm", [
        (bm_a_ti, mats["titanium"], "box", 0.7),
        (bm_a_tid, mats["titanium_dark"], "box", 0.7),
        (bm_a_br, mats["bronze"], "box", 0.5),
        (bm_a_cop, mats["copper"], "box", 0.5),
    ], col)
    arm_ob.location = Vector((0.088, 0.0, 0.0))
    arm_ob.parent = base_ob

    # --- AntDishHub (Tilted +48 deg around Blender Y = -48 deg around Godot Z!) ---
    bm_h_hull, bm_h_gold, bm_h_br, bm_h_tid = [bmesh.new() for _ in range(4)]
    # Central parabolic vertex dish core (R=0.108)
    add_cylinder_at(bm_h_hull, Matrix.Translation((0.0, 0.0, 0.006)), 0.108, 0.112, 0.018, segs=32)
    add_collar_ring(bm_h_br, 0.116, 0.088, -0.012, 0.014, segs=32, bevel=0.003)
    # Gold Kapton thermal electronics housing on dish back
    add_cylinder_at(bm_h_gold, Matrix.Translation((0.0, 0.0, -0.032)), 0.092, 0.110, 0.056, segs=24)
    add_cylinder_at(bm_h_tid, Matrix.Translation((0.0, 0.0, -0.068)), 0.056, 0.074, 0.028, segs=20)

    hub_ob = make_multi_mat_obj("AntDishHub", [
        (bm_h_hull, mats["hull_white"], "cyl", 0.7),
        (bm_h_gold, mats["gold_mli"], "cyl", 0.5),
        (bm_h_br, mats["bronze"], "cyl", 0.5),
        (bm_h_tid, mats["titanium_dark"], "cyl", 0.6),
    ], col)
    hub_ob.location = arm_tip + Vector((0.032, 0.0, 0.026))
    hub_ob.rotation_euler = Euler((0.0, math.radians(48.0), 0.0), "XYZ")
    hub_ob.parent = arm_ob

    # --- 8 Articulated Parabolic Folding Petals (AntPetal_0..7) ---
    n_petals = 8
    r_hinge = 0.105
    petal_len = 0.305
    dish_depth = 0.135
    half_ang = math.pi / n_petals
    objs = [base_ob, arm_ob, hub_ob]

    for k in range(n_petals):
        ak = k * (2.0 * math.pi / n_petals)
        bm_pf, bm_pr = bmesh.new(), bmesh.new()
        add_parabolic_petal_mesh(bm_pf, bm_pr, r_hinge, petal_len, dish_depth, half_ang, thick=0.011)
        p_ob = make_multi_mat_obj(f"AntPetal_{k}", [
            (bm_pf, mats["hull_white"], "box", 0.7),
            (bm_pr, mats["titanium_dark"], "box", 0.6),
        ], col)
        p_ob.location = Vector((math.cos(ak) * r_hinge, math.sin(ak) * r_hinge, 0.010))
        p_ob.rotation_euler = Euler((0.0, 0.0, ak), "XYZ")
        p_ob.parent = hub_ob
        objs.append(p_ob)

    # --- AntFeed (Telescoping central Cassegrain copper feed horn + cyan beacon) ---
    bm_f_ti, bm_f_cop, bm_f_br, bm_f_led = [bmesh.new() for _ in range(4)]
    add_cylinder_at(bm_f_ti, Matrix.Translation((0.0, 0.0, 0.145)), 0.016, 0.012, 0.27, segs=16)
    add_cylinder_at(bm_f_br, Matrix.Translation((0.0, 0.0, 0.032)), 0.038, 0.026, 0.048, segs=18)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        add_strut_between(bm_f_ti, Vector((math.cos(a) * 0.088, math.sin(a) * 0.088, 0.010)),
                          Vector((math.cos(a) * 0.024, math.sin(a) * 0.024, 0.265)), 0.006, 0.005, segs=8)
    add_cylinder_at(bm_f_cop, Matrix.Translation((0.0, 0.0, 0.278)), 0.052, 0.032, 0.048, segs=20)
    add_cylinder_at(bm_f_led, Matrix.Translation((0.0, 0.0, 0.312)), 0.019, 0.014, 0.022, segs=16)

    feed_ob = make_multi_mat_obj("AntFeed", [
        (bm_f_ti, mats["titanium"], "cyl", 0.5),
        (bm_f_cop, mats["copper"], "cyl", 0.4),
        (bm_f_br, mats["bronze"], "cyl", 0.4),
        (bm_f_led, mats["cyan_led"], "box", 0.3),
    ], col)
    feed_ob.location = Vector((0.0, 0.0, 0.012))
    feed_ob.parent = hub_ob
    objs.append(feed_ob)
    return objs


# ---------------------------------------------------------------------------
# 2. antenna_whip — Communotron 16 5-Stage Telescoping Whip (Radial)
# ---------------------------------------------------------------------------

def build_antenna_whip(mats: dict, col: bpy.types.Collection) -> list:
    rot_x = Matrix.Rotation(math.pi * 0.5, 4, "Y")

    # --- AntBase: Compact radial housing canister (X = -0.02..0.34, hollow front bore) ---
    bm_b_hull, bm_b_tid, bm_b_br, bm_b_haz, bm_b_led = [bmesh.new() for _ in range(5)]
    add_box_at(bm_b_tid, Matrix.Translation((0.004, 0.0, 0.0)), (0.046, 0.145, 0.165), bevel_w=0.007)
    # Main cylindrical white ceramic stow canister
    add_cylinder_at(bm_b_hull, Matrix.Translation((0.17, 0.0, 0.0)) @ rot_x, 0.052, 0.046, 0.30, segs=24)
    # Bronze actuator collar + yellow/black hazard ring + muzzle flange
    add_cylinder_at(bm_b_br, Matrix.Translation((0.055, 0.0, 0.0)) @ rot_x, 0.058, 0.056, 0.044, segs=24)
    add_cylinder_at(bm_b_haz, Matrix.Translation((0.255, 0.0, 0.0)) @ rot_x, 0.049, 0.048, 0.036, segs=24)
    add_cylinder_at(bm_b_tid, Matrix.Translation((0.325, 0.0, 0.0)) @ rot_x, 0.048, 0.042, 0.032, segs=24)
    add_box_at(bm_b_led, Matrix.Translation((0.065, 0.0, 0.060)), (0.028, 0.024, 0.010), bevel_w=0.002)

    base_ob = make_multi_mat_obj("AntBase", [
        (bm_b_hull, mats["hull_white"], "cyl", 0.6),
        (bm_b_tid, mats["titanium_dark"], "box", 0.6),
        (bm_b_br, mats["bronze"], "cyl", 0.5),
        (bm_b_haz, mats["pyro_hazard"], "cyl", 0.35),
        (bm_b_led, mats["cyan_led"], "box", 0.3),
    ], col)

    # 5 physically nested telescoping whip stages (EVERY stage length <= 0.29m so 100% fits inside 0.34m canister!)
    # Deployed total reach = 0.31 + 0.27 + 0.26 + 0.25 + 0.24 + 0.26 = 1.59 m!
    stage_specs = [
        ("WhipSeg_1", 0.31, 0.29, 0.032, 0.028, "titanium"),
        ("WhipSeg_2", 0.27, 0.28, 0.025, 0.021, "hull_white"),
        ("WhipSeg_3", 0.26, 0.27, 0.019, 0.016, "titanium"),
        ("WhipSeg_4", 0.25, 0.26, 0.014, 0.011, "hull_white"),
        ("WhipSeg_5", 0.24, 0.25, 0.009, 0.006, "titanium"),
    ]
    objs = [base_ob]
    parent_ob = base_ob
    for idx, (sname, dep_x, slen, r0, r1, mat_k) in enumerate(stage_specs):
        bm_rod, bm_col_m, bm_cop, bm_led = [bmesh.new() for _ in range(4)]
        add_cylinder_at(bm_rod, Matrix.Translation((slen * 0.5, 0.0, 0.0)) @ rot_x, r0, r1, slen, segs=16)
        # Machined bronze locking ferrule at segment root
        add_cylinder_at(bm_col_m, Matrix.Translation((0.012, 0.0, 0.0)) @ rot_x, r0 * 1.18, r0 * 1.12, 0.022, segs=16)
        if idx == len(stage_specs) - 1:
            # Final tip: copper helical loading coil + bright cyan omni-transceiver sphere!
            add_cylinder_at(bm_cop, Matrix.Translation((slen * 0.72, 0.0, 0.0)) @ rot_x, 0.014, 0.014, 0.044, segs=16)
            bmesh.ops.create_uvsphere(bm_led, u_segments=16, v_segments=12, radius=0.022,
                                      matrix=Matrix.Translation((slen + 0.014, 0.0, 0.0)))
            add_cylinder_at(bm_col_m, Matrix.Translation((slen - 0.004, 0.0, 0.0)) @ rot_x, 0.015, 0.012, 0.018, segs=14)
        parts_list = [(bm_rod, mats[mat_k], "cyl", 0.5), (bm_col_m, mats["bronze"], "cyl", 0.4)]
        if len(bm_cop.verts) > 0:
            parts_list.append((bm_cop, mats["copper"], "cyl", 0.4))
        else:
            bm_cop.free()
        if len(bm_led.verts) > 0:
            parts_list.append((bm_led, mats["cyan_led"], "box", 0.3))
        else:
            bm_led.free()
        seg_ob = make_multi_mat_obj(sname, parts_list, col)
        seg_ob.location = Vector((dep_x, 0.0, 0.0))
        seg_ob.parent = parent_ob
        objs.append(seg_ob)
        parent_ob = seg_ob
    return objs


# ---------------------------------------------------------------------------
# 3. antenna_dts — Communotron DTS-M1 Clamshell Tri-Fold Planar Dish (Radial)
# ---------------------------------------------------------------------------

def build_antenna_dts(mats: dict, col: bpy.types.Collection) -> list:
    # --- AntBase: Recessed armored clamshell bay (X = -0.02..0.11, Y = +-0.175, Z = +-0.32) ---
    bm_hull, bm_tid, bm_br, bm_gold, bm_haz = [bmesh.new() for _ in range(5)]
    # Curved-hugging base backing plate
    add_box_at(bm_tid, Matrix.Translation((0.006, 0.0, 0.0)), (0.048, 0.35, 0.64), bevel_w=0.008)
    # Recessed bay surround walls (top, bottom, left, right framing an open cavity X=0.03..0.11)
    add_box_at(bm_hull, Matrix.Translation((0.070, 0.0,  0.295)), (0.088, 0.34, 0.048), bevel_w=0.006)
    add_box_at(bm_hull, Matrix.Translation((0.070, 0.0, -0.295)), (0.088, 0.34, 0.048), bevel_w=0.006)
    for sy in (-0.158, 0.158):
        add_box_at(bm_hull, Matrix.Translation((0.070, sy, 0.0)), (0.088, 0.030, 0.56), bevel_w=0.005)
    # Gold MLI electronics liner on inner cavity back wall
    add_box_at(bm_gold, Matrix.Translation((0.034, 0.0, 0.0)), (0.012, 0.27, 0.52), bevel_w=0.002)
    add_box_at(bm_haz, Matrix.Translation((0.074, 0.0, 0.322)), (0.068, 0.24, 0.014), bevel_w=0.002)
    # Hinge pins along front-left & front-right edges + bottom arm clevis
    for sy in (-0.168, 0.168):
        for sz in (-0.18, 0.18):
            add_cylinder_at(bm_br, Matrix.Translation((0.112, sy, sz)), 0.012, 0.012, 0.065, segs=12)
    add_cylinder_at(bm_br, Matrix.Translation((0.056, 0.0, -0.240)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.020, 0.020, 0.12, segs=14)

    base_ob = make_multi_mat_obj("AntBase", [
        (bm_hull, mats["hull_white"], "box", 0.8),
        (bm_tid, mats["titanium_dark"], "box", 0.8),
        (bm_br, mats["bronze"], "box", 0.6),
        (bm_gold, mats["gold_mli"], "box", 0.5),
        (bm_haz, mats["pyro_hazard"], "box", 0.4),
    ], col)

    # --- Clamshell Doors: ClamDoorL (+Y hinge) & ClamDoorR (-Y hinge), exported OPEN (+-118 deg Z) ---
    doors = []
    for dname, sy_hinge, dir_y, open_deg in [
        ("ClamDoorL",  0.168, -1.0,  118.0),
        ("ClamDoorR", -0.168,  1.0, -118.0),
    ]:
        bm_dh, bm_dt, bm_dhz = bmesh.new(), bmesh.new(), bmesh.new()
        add_box_at(bm_dh, Matrix.Translation((0.012, dir_y * 0.082, 0.0)), (0.020, 0.162, 0.545), bevel_w=0.004)
        add_box_at(bm_dt, Matrix.Translation((0.002, dir_y * 0.082, 0.0)), (0.008, 0.130, 0.480), bevel_w=0.002)
        add_box_at(bm_dhz, Matrix.Translation((0.023, dir_y * 0.082, -0.20)), (0.006, 0.135, 0.044), bevel_w=0.001)
        d_ob = make_multi_mat_obj(dname, [
            (bm_dh, mats["hull_white"], "box", 0.7),
            (bm_dt, mats["titanium_dark"], "box", 0.7),
            (bm_dhz, mats["pyro_hazard"], "box", 0.4),
        ], col)
        d_ob.location = Vector((0.112, sy_hinge, 0.0))
        d_ob.rotation_euler = Euler((0.0, 0.0, math.radians(open_deg)), "XYZ")
        d_ob.parent = base_ob
        doors.append(d_ob)

    # --- AntArm: Pivots at (0.056, 0, -0.240), length 0.245m along +X ---
    # When stowed: rotates +90 deg in Godot +Z -> tip sits at Z = 0.005 (dead center of bay!)
    bm_a_ti, bm_a_tid, bm_a_br = bmesh.new(), bmesh.new(), bmesh.new()
    arm_len = 0.245
    for sy in (-0.030, 0.030):
        add_strut_between(bm_a_ti, Vector((0.0, sy, 0.0)), Vector((arm_len, sy, 0.0)), 0.014, 0.013, segs=10)
    add_box_at(bm_a_tid, Matrix.Translation((arm_len * 0.5, 0.0, 0.0)), (0.042, 0.072, 0.024), bevel_w=0.003)
    add_cylinder_at(bm_a_br, Matrix.Translation((arm_len, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.022, 0.022, 0.095, segs=14)
    arm_ob = make_multi_mat_obj("AntArm", [
        (bm_a_ti, mats["titanium"], "box", 0.6),
        (bm_a_tid, mats["titanium_dark"], "box", 0.6),
        (bm_a_br, mats["bronze"], "box", 0.5),
    ], col)
    arm_ob.location = Vector((0.056, 0.0, -0.240))
    arm_ob.parent = base_ob

    # --- AntDishHub: Center planar phased-array dish (0.22m wide x 0.43m tall, thin along X) ---
    bm_c_hull, bm_c_tid, bm_c_gold, bm_c_cop, bm_c_led = [bmesh.new() for _ in range(5)]
    add_box_at(bm_c_tid, Matrix.Translation((0.018, 0.0, 0.0)), (0.022, 0.220, 0.430), bevel_w=0.005)
    add_box_at(bm_c_hull, Matrix.Translation((0.028, 0.0, 0.0)), (0.014, 0.195, 0.400), bevel_w=0.003)
    # Recessed phased-array gold/copper RF tile grid on front face (+X)
    for rz in (-0.11, 0.0, 0.11):
        for ry in (-0.048, 0.048):
            add_box_at(bm_c_gold, Matrix.Translation((0.036, ry, rz)), (0.008, 0.072, 0.088), bevel_w=0.002)
    # Central protruding copper RF horn & cyan status beacon
    add_cylinder_at(bm_c_cop, Matrix.Translation((0.068, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    0.036, 0.022, 0.062, segs=18)
    add_cylinder_at(bm_c_led, Matrix.Translation((0.102, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    0.014, 0.012, 0.014, segs=14)
    # Outer wing hinge knuckles at Y = +-0.112
    for sy in (-0.112, 0.112):
        for sz in (-0.14, 0.14):
            add_cylinder_at(bm_c_tid, Matrix.Translation((0.024, sy, sz)), 0.010, 0.010, 0.052, segs=10)

    hub_ob = make_multi_mat_obj("AntDishHub", [
        (bm_c_hull, mats["hull_white"], "box", 0.6),
        (bm_c_tid, mats["titanium_dark"], "box", 0.6),
        (bm_c_gold, mats["gold_mli"], "box", 0.4),
        (bm_c_cop, mats["copper"], "cyl", 0.4),
        (bm_c_led, mats["cyan_led"], "box", 0.3),
    ], col)
    hub_ob.location = Vector((arm_len, 0.0, 0.0))
    hub_ob.parent = arm_ob

    # --- Origami Tri-Fold Side Wings: DishWingL (+Y) & DishWingR (-Y) ---
    # Deployed: flat coplanar (0 deg). Stowed: fold inward +-170 deg across center dish!
    wings = []
    for wname, sy_w, dir_y in [("DishWingL", 0.112, 1.0), ("DishWingR", -0.112, -1.0)]:
        bm_wh, bm_wt, bm_wg = bmesh.new(), bmesh.new(), bmesh.new()
        add_box_at(bm_wt, Matrix.Translation((0.0, dir_y * 0.095, 0.0)), (0.018, 0.185, 0.390), bevel_w=0.004)
        add_box_at(bm_wh, Matrix.Translation((0.008, dir_y * 0.095, 0.0)), (0.010, 0.165, 0.365), bevel_w=0.003)
        for rz in (-0.11, 0.0, 0.11):
            add_box_at(bm_wg, Matrix.Translation((0.015, dir_y * 0.092, rz)), (0.007, 0.125, 0.086), bevel_w=0.002)
        w_ob = make_multi_mat_obj(wname, [
            (bm_wh, mats["hull_white"], "box", 0.6),
            (bm_wt, mats["titanium_dark"], "box", 0.6),
            (bm_wg, mats["gold_mli"], "box", 0.4),
        ], col)
        w_ob.location = Vector((0.022, sy_w, 0.0))
        w_ob.parent = hub_ob
        wings.append(w_ob)

    return [base_ob, *doors, arm_ob, hub_ob, *wings]


# ---------------------------------------------------------------------------
# 4. antenna_relay — RA-15 Deep-Space Folding Golden Umbrella Dish (Stack 0.6m)
# ---------------------------------------------------------------------------

def build_antenna_relay(mats: dict, col: bpy.types.Collection) -> list:
    # Size 0 stack mount: bottom node at Z = -0.34, top body Z = +0.34, R_base = 0.34
    bm_b_tid, bm_b_ti, bm_b_br, bm_b_gold, bm_b_haz = [bmesh.new() for _ in range(5)]
    # Bolted Size 0 Marman mounting flange flush at Z = -0.34
    add_collar_ring(bm_b_tid, 0.340, 0.210, -0.340, -0.275, segs=48, bevel=0.005)
    add_cylinder_at(bm_b_tid, Matrix.Translation((0.0, 0.0, -0.305)), 0.24, 0.24, 0.068, segs=36)
    add_collar_ring(bm_b_br, 0.346, 0.280, -0.278, -0.248, segs=48, bevel=0.003)
    # Octagonal gold-MLI deep-space transceiver plinth (Z = -0.25 .. -0.02)
    add_cylinder_at(bm_b_gold, Matrix.Translation((0.0, 0.0, -0.140)), 0.285, 0.240, 0.220, segs=8)
    add_collar_ring(bm_b_haz, 0.262, 0.225, -0.225, -0.185, segs=24, bevel=0.002)
    # 4 vertical brushed-titanium corner bumper ribs around plinth
    for k in range(4):
        a = k * math.pi * 0.5 + math.pi * 0.25
        add_strut_between(bm_b_ti, Vector((math.cos(a) * 0.30, math.sin(a) * 0.30, -0.27)),
                          Vector((math.cos(a) * 0.24, math.sin(a) * 0.24, -0.03)), 0.018, 0.015, segs=8)
    # Telescoping elevation guide sleeve at top of plinth (Z = -0.03 .. +0.10)
    add_collar_ring(bm_b_tid, 0.128, 0.088, -0.035, 0.095, segs=32, bevel=0.004)
    add_collar_ring(bm_b_br, 0.134, 0.108, 0.070, 0.102, segs=32, bevel=0.003)

    base_ob = make_multi_mat_obj("AntBase", [
        (bm_b_tid, mats["titanium_dark"], "cyl", 0.9),
        (bm_b_ti, mats["titanium"], "cyl", 0.8),
        (bm_b_br, mats["bronze"], "cyl", 0.6),
        (bm_b_gold, mats["gold_mli"], "cyl", 0.6),
        (bm_b_haz, mats["pyro_hazard"], "cyl", 0.4),
    ], col)

    # --- RelayMast (Telescoping central elevation shaft + gold-MLI reflector hub) ---
    # Deployed at Z = +0.25; stowed drops down to Z = +0.04 inside plinth!
    bm_m_ti, bm_m_gold, bm_m_br, bm_m_tid = [bmesh.new() for _ in range(4)]
    add_cylinder_at(bm_m_ti, Matrix.Translation((0.0, 0.0, -0.155)), 0.076, 0.076, 0.29, segs=24)
    add_cylinder_at(bm_m_gold, Matrix.Translation((0.0, 0.0, 0.005)), 0.132, 0.138, 0.024, segs=32)
    add_collar_ring(bm_m_br, 0.142, 0.108, -0.018, 0.018, segs=32, bevel=0.003)
    add_cylinder_at(bm_m_tid, Matrix.Translation((0.0, 0.0, -0.038)), 0.105, 0.128, 0.050, segs=24)

    mast_ob = make_multi_mat_obj("RelayMast", [
        (bm_m_ti, mats["titanium"], "cyl", 0.7),
        (bm_m_gold, mats["gold_mli"], "cyl", 0.6),
        (bm_m_br, mats["bronze"], "cyl", 0.5),
        (bm_m_tid, mats["titanium_dark"], "cyl", 0.7),
    ], col)
    mast_ob.location = Vector((0.0, 0.0, 0.25))
    mast_ob.parent = base_ob

    # --- 8 Giant Deep-Space Golden Parabolic Umbrella Petals (RelayPetal_0..7) ---
    # Deployed diameter = 2 * (0.125 + 0.60) = 1.45 m! Stowed folds to R ~ 0.135 m cylinder!
    n_petals = 8
    r_hinge = 0.125
    petal_len = 0.60
    dish_depth = 0.235
    half_ang = math.pi / n_petals
    objs = [base_ob, mast_ob]

    for k in range(n_petals):
        ak = k * (2.0 * math.pi / n_petals)
        bm_pf, bm_pr = bmesh.new(), bmesh.new()
        add_parabolic_petal_mesh(bm_pf, bm_pr, r_hinge, petal_len, dish_depth, half_ang, thick=0.014, n_rad=8, n_ang=5)
        p_ob = make_multi_mat_obj(f"RelayPetal_{k}", [
            (bm_pf, mats["gold_mli"], "box", 0.65),
            (bm_pr, mats["titanium_dark"], "box", 0.75),
        ], col)
        p_ob.location = Vector((math.cos(ak) * r_hinge, math.sin(ak) * r_hinge, 0.012))
        p_ob.rotation_euler = Euler((0.0, 0.0, ak), "XYZ")
        p_ob.parent = mast_ob
        objs.append(p_ob)

    # --- AntFeed: Telescoping central deep-space Cassegrain tower + copper sub-dish + cyan beacon ---
    bm_f_ti, bm_f_cop, bm_f_br, bm_f_led = [bmesh.new() for _ in range(4)]
    add_cylinder_at(bm_f_ti, Matrix.Translation((0.0, 0.0, 0.265)), 0.024, 0.016, 0.51, segs=18)
    add_cylinder_at(bm_f_br, Matrix.Translation((0.0, 0.0, 0.055)), 0.052, 0.036, 0.085, segs=20)
    for k in range(4):
        a = k * math.pi * 0.5
        add_strut_between(bm_f_ti, Vector((math.cos(a) * 0.11, math.sin(a) * 0.11, 0.015)),
                          Vector((math.cos(a) * 0.032, math.sin(a) * 0.032, 0.49)), 0.008, 0.006, segs=8)
    add_cylinder_at(bm_f_cop, Matrix.Translation((0.0, 0.0, 0.515)), 0.095, 0.048, 0.072, segs=24)
    add_cylinder_at(bm_f_br, Matrix.Translation((0.0, 0.0, 0.556)), 0.046, 0.026, 0.032, segs=20)
    bmesh.ops.create_uvsphere(bm_f_led, u_segments=16, v_segments=12, radius=0.026,
                              matrix=Matrix.Translation((0.0, 0.0, 0.585)))

    feed_ob = make_multi_mat_obj("AntFeed", [
        (bm_f_ti, mats["titanium"], "cyl", 0.6),
        (bm_f_cop, mats["copper"], "cyl", 0.5),
        (bm_f_br, mats["bronze"], "cyl", 0.5),
        (bm_f_led, mats["cyan_led"], "box", 0.3),
    ], col)
    feed_ob.location = Vector((0.0, 0.0, 0.016))
    feed_ob.parent = mast_ob
    objs.append(feed_ob)
    return objs


# ---------------------------------------------------------------------------
# Preview Fold Pose Helper (Mirrors Godot's AntennaRig.apply_pose(t=0.0) 1-to-1!)
# ---------------------------------------------------------------------------

def apply_stowed_pose_blender(pid: str, objs: list):
    by_name = {}
    for o in objs:
        base = o.name.split(".")[0]
        by_name[base] = o
    if pid == "science_dish":
        by_name["AntArm"].rotation_euler = Euler((0.0, math.radians(-70.0), 0.0), "XYZ")
        by_name["AntDishHub"].rotation_euler = Euler((0.0, math.radians(70.0), 0.0), "XYZ")
        for k in range(8):
            p = by_name[f"AntPetal_{k}"]
            # Local -Y rotation by 66 deg = Godot local +Z rotation by +66 deg!
            p.rotation_euler = Euler((0.0, math.radians(-66.0), p.rotation_euler.z), "XYZ")
        by_name["AntFeed"].scale = Vector((1.0, 1.0, 0.34))
    elif pid == "antenna_whip":
        by_name["WhipSeg_1"].location = Vector((0.04, 0.0, 0.0))
        for k in range(2, 6):
            by_name[f"WhipSeg_{k}"].location = Vector((0.01, 0.0, 0.0))
    elif pid == "antenna_dts":
        by_name["ClamDoorL"].rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
        by_name["ClamDoorR"].rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
        by_name["AntArm"].rotation_euler = Euler((0.0, math.radians(-90.0), 0.0), "XYZ")
        by_name["AntDishHub"].rotation_euler = Euler((0.0, math.radians(90.0), 0.0), "XYZ")
        by_name["DishWingL"].rotation_euler = Euler((0.0, 0.0, math.radians(-172.0)), "XYZ")
        by_name["DishWingR"].rotation_euler = Euler((0.0, 0.0, math.radians(172.0)), "XYZ")
    elif pid == "antenna_relay":
        by_name["RelayMast"].location = Vector((0.0, 0.0, 0.04))
        for k in range(8):
            p = by_name[f"RelayPetal_{k}"]
            p.rotation_euler = Euler((0.0, math.radians(-68.0), p.rotation_euler.z), "XYZ")
        by_name["AntFeed"].scale = Vector((1.0, 1.0, 0.42))


# ---------------------------------------------------------------------------
# Export, Icon Studio & Folded vs Unfolded Contact Sheet Renderer
# ---------------------------------------------------------------------------

def export_part_glb(part_id: str, objs: list) -> float:
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    out_path = os.path.join(MODELS_DIR, f"part_{part_id}.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_normals=True,
        export_tangents=True,
        export_texcoords=True,
        export_materials="EXPORT",
        export_image_format="NONE",
    )
    return round(os.path.getsize(out_path) / 1024.0, 1)


def configure_eevee(res_x: int, res_y: int, transparent: bool = True):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = transparent
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA" if transparent else "RGB"
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    scene.view_settings.exposure = 0.25


def ensure_studio_lights():
    col = bpy.context.scene.collection
    for name, ltype, loc, rot_deg, energy, color, sz in [
        ("KeyLight", "AREA", (5.5, -6.5, 7.5), (52, 0, 38), 1050.0, (1.0, 0.96, 0.90), 4.5),
        ("RimLight", "AREA", (-5.0, 6.0, 5.0), (62, 0, -142), 820.0, (0.78, 0.88, 1.0), 4.0),
    ]:
        ld = bpy.data.lights.new(name, type=ltype)
        ld.energy = energy
        ld.color = color
        if hasattr(ld, "size"):
            ld.size = sz
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        col.objects.link(lo)


def render_part_icon(part_id: str, objs: list, cam_ob: bpy.types.Object,
                     az_deg: float = 34.0, el_deg: float = 22.0, dist_mul: float = 3.0):
    deps = bpy.context.evaluated_depsgraph_get()
    min_b = Vector((1e9, 1e9, 1e9))
    max_b = Vector((-1e9, -1e9, -1e9))
    for ob in objs:
        ev = ob.evaluated_get(deps)
        me = ev.to_mesh()
        for v in me.vertices:
            co = ob.matrix_world @ v.co
            min_b.x = min(min_b.x, co.x); max_b.x = max(max_b.x, co.x)
            min_b.y = min(min_b.y, co.y); max_b.y = max(max_b.y, co.y)
            min_b.z = min(min_b.z, co.z); max_b.z = max(max_b.z, co.z)
        ev.to_mesh_clear()

    center = (min_b + max_b) * 0.5
    size = max_b - min_b
    radius = max(size.length * 0.5, 0.16)
    az = math.radians(az_deg)
    el = math.radians(el_deg)
    dist = radius * dist_mul
    cam_pos = center + Vector((
        math.cos(el) * math.sin(az) * dist,
        -math.cos(el) * math.cos(az) * dist,
        math.sin(el) * dist,
    ))
    cam_ob.location = cam_pos
    cam_ob.rotation_euler = (center - cam_pos).to_track_quat("-Z", "Y").to_euler()
    cam_ob.data.lens = 58.0

    configure_eevee(256, 256, transparent=True)
    bpy.context.scene.camera = cam_ob
    bpy.context.scene.render.filepath = os.path.join(ICONS_DIR, f"icon_{part_id}.png")
    bpy.ops.render.render(write_still=True)


def run_pipeline():
    clear_scene()
    setup_hdri_world(strength=1.25)
    mats = build_materials()
    ensure_studio_lights()

    cam_d = bpy.data.cameras.new("StudioCam")
    cam_ob = bpy.data.objects.new("StudioCam", cam_d)
    bpy.context.scene.collection.objects.link(cam_ob)

    specs = [
        ("science_dish",  build_science_dish,  32.0, 20.0, 3.05),
        ("antenna_whip",  build_antenna_whip,  22.0, 18.0, 3.55),
        ("antenna_dts",   build_antenna_dts,   38.0, 16.0, 3.05),
        ("antenna_relay", build_antenna_relay, -32.0, 26.0, 2.95),
    ]

    exported_info = []
    # Build, export GLB, and render 256x256 HDRI icon one at a time in clean isolation
    for pid, builder, az_d, el_d, dmul in specs:
        col = bpy.data.collections.new(f"Col_{pid}")
        bpy.context.scene.collection.children.link(col)
        objs = builder(mats, col)
        bpy.context.view_layer.update()

        kb = export_part_glb(pid, objs)
        render_part_icon(pid, objs, cam_ob, az_deg=az_d, el_deg=el_d, dist_mul=dmul)

        exported_info.append((pid, kb, [o.name for o in objs]))
        # Clean up temporary objects & orphan meshes before building next part so names stay 100% exact!
        for ob in list(objs):
            me = ob.data
            bpy.data.objects.remove(ob, do_unlink=True)
            if me is not None and me.users == 0:
                bpy.data.meshes.remove(me, do_unlink=True)
        bpy.data.collections.remove(col)

    # Now build a side-by-side STUDIO VERIFICATION LINEUP:
    # Back row (Z=+1.35): ALL 4 ANTENNAS DEPLOYED (t=1.0)
    # Front row (Z=-0.10): ALL 4 ANTENNAS FOLDED / STOWED (t=0.0)
    xs = [-2.55, -0.85, 0.85, 2.55]
    for idx, (pid, builder, _az, _el, _dm) in enumerate(specs):
        # Deployed copy (top row)
        col_d = bpy.data.collections.new(f"Lineup_Dep_{pid}")
        bpy.context.scene.collection.children.link(col_d)
        objs_d = builder(mats, col_d)
        objs_d[0].location = Vector((xs[idx], 0.0, 1.45))

        # Folded/stowed copy (bottom row)
        col_f = bpy.data.collections.new(f"Lineup_Fold_{pid}")
        bpy.context.scene.collection.children.link(col_f)
        objs_f = builder(mats, col_f)
        apply_stowed_pose_blender(pid, objs_f)
        objs_f[0].location = Vector((xs[idx], 0.0, -0.25))

    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)

    # Render 1280x720 folded vs unfolded contact sheet
    cam_ob.location = Vector((0.45, -6.9, 1.45))
    cam_ob.rotation_euler = (Vector((0.20, 0.0, 0.65)) - cam_ob.location).to_track_quat("-Z", "Y").to_euler()
    cam_ob.data.lens = 45.0
    configure_eevee(1280, 720, transparent=False)
    bpy.context.scene.camera = cam_ob
    bpy.context.scene.render.filepath = PREVIEW_OUT
    bpy.ops.render.render(write_still=True)

    print("=== KSP ARTICULATED ANTENNAS EXPORT SUMMARY ===")
    for pid, kb, names in exported_info:
        print(f"  part_{pid}.glb ({kb} KB) -> nodes: {names}")
    print(f"  Preview saved to: {PREVIEW_OUT}")


if __name__ == "__main__":
    run_pipeline()
