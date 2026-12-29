#!/usr/bin/env python3
"""
Photorealistic Aerospace Aero & Landing Hardware — Built LIVE in Blender 5.3 via MCP (`localhost:9876`).

Redesigned ALL 7 Aero & Ground Recovery Assets (shared-VRAM 2K CC0 PBR, export_image_format='NONE'):
  1. nose_cone          (H=1.00, R_bot=0.625) — 1.25m Sears-Haack Supersonic Ogive Nose Cone
  2. nose_cone_heavy    (H=1.50, R_bot=0.940) — 1.875m Heavy Side-Core Protective Nose Cone
  3. fin                (H=1.02, X=[-0.03..0.95]) — AV-R8 NACA Diamond-Airfoil Swept Winglet
  4. tail_fin_delta     (H=1.35, X=[-0.035..1.45]) — Delta-Deluxe Supersonic Tail Stabilizer + Elevon
  5. parachute          (H=0.42, R_bot=0.340) — Mk16 Apollo/Dragon Nose Recovery Parachute Cap
  6. parachute_canopy   (R=2.55, H=5.54) — 16-Gore Alternating Orange/White Ripstop Canopy + 16 Risers
  7. landing_leg        (LegMount + child LegStrut pivoted at exact (0.12, 0, 0) for 0..152 deg fold!)
"""

import os
import math
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ICONS_DIR = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
HDRI_PATH = os.path.join(PROJECT_DIR, "assets", "textures", "hdri", "aircraft_workshop_01_2k.hdr")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_aero_landing.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene Cleanup, HDRI Lookdev & Shared-VRAM 2K PBR Materials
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
    world = bpy.data.worlds.new("SkyAeroLandingWorld")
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
        mp.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(38.0))
        tc = nt.nodes.new("ShaderNodeTexCoord")
        nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
        nt.links.new(mp.outputs["Vector"], env.inputs["Vector"])
        nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    else:
        bg.inputs["Color"].default_value = (0.24, 0.27, 0.32, 1.0)


def load_img(filename: str, non_color: bool = False):
    path = os.path.join(TEX_DIR, filename)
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

    alb = load_img(f"{prefix}_Albedo.png", non_color=False)
    nrm = load_img(f"{prefix}_Normal.png", non_color=True)
    orm = load_img(f"{prefix}_ORM.png", non_color=True)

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
        "tps": make_pbr_mat(
            "M_Cap_Dark_TPS", "T_Cap_DarkTPS_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.78,
            normal_strength=1.18, coat=0.34, coat_rough=0.20, uv_scale=2.2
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
        "stripe_orange": make_solid_mat("M_Cap_Dark_SafetyOrange", (0.94, 0.30, 0.05), metallic=0.06, rough=0.32, coat=0.58),
        "yellow_hazard": make_solid_mat("M_Cap_Dark_YellowHandrail", (0.94, 0.68, 0.08), metallic=0.08, rough=0.32, coat=0.58),
        "chute_orange": make_solid_mat("M_Cap_Dark_ChuteOrange", (0.94, 0.32, 0.06), metallic=0.0, rough=0.72),
        "chute_white": make_solid_mat("M_Cap_Dark_ChuteWhite", (0.93, 0.94, 0.92), metallic=0.0, rough=0.74),
        "cyan_led": make_solid_mat("M_Cap_Dark_CyanLED", (0.14, 0.92, 1.0), metallic=0.0, rough=0.12, emission=(0.16, 0.94, 1.0), emission_strength=4.5),
    }


# ---------------------------------------------------------------------------
# Precision BMesh Geometry, Airfoil & Multi-Material Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box", uv_scale: float = 1.6,
                      cyl_wraps: float = 1.0, z_uv_range=None):
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        if uv_mode == "band" and z_uv_range is not None:
            z0, z1 = z_uv_range
            dz = max(abs(z1 - z0), 1e-4)
            us, vs = [], []
            for loop in f.loops:
                co = loop.vert.co
                ang = math.atan2(co.y, co.x)
                us.append((ang / (2.0 * math.pi)) + 0.5)
                vs.append(max(0.0, min(1.0, (co.z - z0) / dz)))
            if max(us) - min(us) > 0.5:
                us = [u + 1.0 if u < 0.5 else u for u in us]
            for loop, u, v in zip(f.loops, us, vs):
                loop[uv_layer].uv = (u * cyl_wraps, v)
        elif uv_mode == "cyl":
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


def make_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material,
             col: bpy.types.Collection, uv_mode: str = "box",
             uv_scale: float = 1.6, cyl_wraps: float = 1.0,
             z_uv_range=None, smooth_angle_deg: float = 34.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    project_uvs_on_bm(bm, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=cyl_wraps, z_uv_range=z_uv_range)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)
    apply_sharp_edges_and_modifiers(ob, smooth_angle_deg=smooth_angle_deg)
    return ob


def make_multi_mat_obj(name: str, bm_parts: list[tuple[bmesh.types.BMesh, bpy.types.Material, str, float]],
                       col: bpy.types.Collection, smooth_angle_deg: float = 34.0) -> bpy.types.Object:
    """Combines multiple sub-BMeshes with distinct materials into ONE clean Node/Object (ideal for LegMount & LegStrut!)."""
    bm_all = bmesh.new()
    uv_all = bm_all.loops.layers.uv.verify()
    mats = []
    for mat_idx, (bm_sub, mat, uv_mode, uv_scale) in enumerate(bm_parts):
        if len(bm_sub.verts) == 0:
            bm_sub.free()
            continue
        bmesh.ops.recalc_face_normals(bm_sub, faces=bm_sub.faces)
        project_uvs_on_bm(bm_sub, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=1.5)
        uv_sub = bm_sub.loops.layers.uv.verify()
        vmap = {}
        for v in bm_sub.verts:
            vmap[v] = bm_all.verts.new(v.co)
        for f in bm_sub.faces:
            nf = bm_all.faces.new([vmap[v] for v in f.verts])
            nf.material_index = len(mats)
            for nl, ol in zip(nf.loops, f.loops):
                nl[uv_all].uv = ol[uv_sub].uv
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


def add_lathe_profile(bm: bmesh.types.BMesh, profile: list[tuple[float, float]],
                      segs: int = 64, cap_bottom: bool = True, cap_top: bool = True):
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, z)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    if cap_bottom and profile[0][0] > 1e-4:
        bm.faces.new(list(reversed(rings[0])))
    if cap_top and profile[-1][0] > 1e-4:
        bm.faces.new(rings[-1])


def add_collar_ring(bm: bmesh.types.BMesh, r_outer: float, r_inner: float,
                    z_bot: float, z_top: float, segs: int = 64, bevel: float = 0.005,
                    center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    b = min(bevel, (z_top - z_bot) * 0.30, max(r_outer - r_inner, 0.004) * 0.30)
    pts = [
        (r_inner + b, z_bot),
        (r_outer - b, z_bot),
        (r_outer, z_bot + b),
        (r_outer, z_top - b),
        (r_outer - b, z_top),
        (r_inner + b, z_top),
        (r_inner, z_top - b),
        (r_inner, z_bot + b),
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


def add_box_at(bm: bmesh.types.BMesh, mat4: Matrix, size_xyz, bevel_w: float = 0.006, segs: int = 2):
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


def add_strut_between(bm: bmesh.types.BMesh, p0: Vector, p1: Vector, r0: float, r1: float = None, segs: int = 14):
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


def add_bolt_ring(bm: bmesh.types.BMesh, radius: float, z: float, count: int,
                  bolt_r: float = 0.007, bolt_h: float = 0.010, radial_out: bool = True):
    for i in range(count):
        a = 2.0 * math.pi * i / count
        pos = Vector((math.cos(a) * radius, math.sin(a) * radius, z))
        if radial_out:
            quat = Vector((0, 0, 1)).rotation_difference(Vector((math.cos(a), math.sin(a), 0.0)))
            m = Matrix.Translation(pos) @ quat.to_matrix().to_4x4()
        else:
            m = Matrix.Translation(pos)
        add_cylinder_at(bm, m, bolt_r, bolt_r * 0.88, bolt_h, segs=6, cap=True)


def add_curved_hull_patch(bm: bmesh.types.BMesh, r_func, ang_center: float, ang_span: float,
                          z_bot: float, z_top: float, r_in_off: float, r_out_off: float,
                          u_steps: int = 10, v_steps: int = 8):
    outer_grid, inner_grid = [], []
    for iv in range(v_steps + 1):
        tv = iv / v_steps
        z = z_bot + (z_top - z_bot) * tv
        rb = r_func(z)
        row_o, row_i = [], []
        for iu in range(u_steps + 1):
            tu = iu / u_steps
            a = ang_center + (tu - 0.5) * ang_span
            ro = rb + r_out_off
            ri = rb + r_in_off
            ca, sa = math.cos(a), math.sin(a)
            row_o.append(bm.verts.new((ca * ro, sa * ro, z)))
            row_i.append(bm.verts.new((ca * ri, sa * ri, z)))
        outer_grid.append(row_o)
        inner_grid.append(row_i)
    for iv in range(v_steps):
        for iu in range(u_steps):
            bm.faces.new((outer_grid[iv][iu], outer_grid[iv][iu + 1], outer_grid[iv + 1][iu + 1], outer_grid[iv + 1][iu]))
            bm.faces.new((inner_grid[iv][iu], inner_grid[iv + 1][iu], inner_grid[iv + 1][iu + 1], inner_grid[iv][iu + 1]))
    for iu in range(u_steps):
        bm.faces.new((inner_grid[0][iu], outer_grid[0][iu], outer_grid[0][iu + 1], inner_grid[0][iu + 1]))
        bm.faces.new((outer_grid[v_steps][iu], inner_grid[v_steps][iu], inner_grid[v_steps][iu + 1], outer_grid[v_steps][iu + 1]))
    for iv in range(v_steps):
        bm.faces.new((outer_grid[iv][0], inner_grid[iv][0], inner_grid[iv + 1][0], outer_grid[iv + 1][0]))
        bm.faces.new((inner_grid[iv][u_steps], outer_grid[iv][u_steps], outer_grid[iv + 1][u_steps], inner_grid[iv + 1][u_steps]))


def add_lofted_airfoil_section(bm: bmesh.types.BMesh, stations: list[tuple[float, float, float, float]]):
    """
    Lofts a crisp watertight symmetric double-wedge / NACA supersonic diamond airfoil along span +X!
    Each station = (x_span, z_le, z_te, half_thick_y).
    Cross-section has 8 points around chord (sharp LE bevel -> max thickness at 38% chord -> sharp TE bevel).
    """
    rings = []
    for x, z_le, z_te, ty in stations:
        chord = z_le - z_te
        # 8-point aerodynamic diamond-NACA airfoil profile (counter-clockwise looking from +X toward -X)
        z_f1 = z_le - chord * 0.04
        z_pk = z_le - chord * 0.36
        z_r1 = z_te + chord * 0.16
        z_t1 = z_te + chord * 0.03
        pts = [
            (x, 0.0, z_le),
            (x, ty * 0.38, z_f1),
            (x, ty, z_pk),
            (x, ty * 0.56, z_r1),
            (x, ty * 0.18, z_t1),
            (x, 0.0, z_te),
            (x, -ty * 0.18, z_t1),
            (x, -ty * 0.56, z_r1),
            (x, -ty, z_pk),
            (x, -ty * 0.38, z_f1),
        ]
        rings.append([bm.verts.new(p) for p in pts])

    n_p = len(rings[0])
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(n_p):
            j = (i + 1) % n_p
            bm.faces.new((r0[i], r1[i], r1[j], r0[j]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


# ---------------------------------------------------------------------------
# 1-2: Supersonic Sears-Haack Aerodynamic Nose Cones (1.25m & 1.875m)
# ---------------------------------------------------------------------------

def _build_nose_cone(prefix: str, H: float, R: float, n_bolts: int, has_sep_blisters: bool,
                     mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    hh = H * 0.5
    bm_hull, bm_ti, bm_ti_dark = bmesh.new(), bmesh.new(), bmesh.new()
    bm_bronze, bm_tps, bm_orange, bm_comp = [bmesh.new() for _ in range(4)]

    flange_h = max(0.055, H * 0.058)
    z_flange_top = -hh + flange_h
    z_tip_start = hh - H * 0.24
    z_cone_top = hh - H * 0.045

    def r_ogive(z: float) -> float:
        t = max(0.0, min(1.0, (z - z_flange_top) / max(z_cone_top - z_flange_top, 0.05)))
        # Sleek Sears-Haack / Ariane supersonic tangent ogive
        return max(R * math.pow(max(1.0 - t * t, 0.0), 0.66), 0.025)

    # 1. Bolted dark-titanium + golden-bronze base Marman mounting collar flush at Z = -hh!
    add_collar_ring(bm_ti_dark, R, R * 0.72, -hh, z_flange_top, segs=64, bevel=0.005)
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, -hh + flange_h * 0.5)), R * 0.80, R * 0.80, flange_h * 0.90, segs=48)
    add_collar_ring(bm_bronze, R * 1.008, R * 0.94, z_flange_top - 0.006, z_flange_top + 0.022, segs=64, bevel=0.003)
    add_bolt_ring(bm_ti, R + 0.005, -hh + flange_h * 0.48, n_bolts, bolt_r=max(0.006, R * 0.0095), bolt_h=0.010, radial_out=True)

    # 2. Smooth Sears-Haack glossy ceramic white ogive shell (PAW paintable!)
    body_prof = []
    steps = 18
    for i in range(steps + 1):
        z = z_flange_top + (z_tip_start - z_flange_top) * (i / steps)
        body_prof.append((r_ogive(z), z))
    add_lathe_profile(bm_hull, body_prof, segs=64, cap_bottom=True, cap_top=True)

    # 3. Reinforced dark-carbon/titanium thermal stagnation nose cap + machined supersonic Pitot tip!
    tip_prof = []
    t_steps = 10
    for i in range(t_steps + 1):
        z = z_tip_start + (z_cone_top - z_tip_start) * (i / t_steps)
        tip_prof.append((r_ogive(z) + 0.003, z))
    tip_prof.append((0.014, hh - 0.008))
    tip_prof.append((0.006, hh))
    add_lathe_profile(bm_ti_dark, tip_prof, segs=48, cap_bottom=False, cap_top=True)
    # Crisp bronze thermal expansion ring right at the nose cap seam + safety-orange recovery band
    r_seam = r_ogive(z_tip_start)
    add_collar_ring(bm_bronze, r_seam + 0.008, r_seam - 0.012, z_tip_start - 0.016, z_tip_start + 0.006, segs=48, bevel=0.003)
    r_or = r_ogive(z_flange_top + H * 0.12)
    add_collar_ring(bm_orange, r_or + 0.006, r_or - 0.015, z_flange_top + H * 0.08, z_flange_top + H * 0.145, segs=64, bevel=0.003)

    # 4. Opposing Saturn-style black-TPS aerodynamic roll patches on lower ogive
    for a_c in (0.0, math.pi):
        add_curved_hull_patch(bm_tps, r_ogive, a_c, math.radians(52.0),
                              z_flange_top + H * 0.18, z_flange_top + H * 0.44, -0.001, 0.006, u_steps=10, v_steps=6)

    # 5. Twin recessed static pressure ports (+-Y) + optional side-booster separation motor blisters on Heavy Nose Cone!
    for sy in (-1.0, 1.0):
        z_p = z_flange_top + H * 0.30
        rp = r_ogive(z_p)
        add_box_at(bm_comp, Matrix.Translation((0.0, sy * (rp - 0.004), z_p)), (0.075, 0.024, 0.10), bevel_w=0.004)
    if has_sep_blisters:
        for sx in (-1.0, 1.0):
            z_b = z_flange_top + H * 0.34
            rb = r_ogive(z_b)
            m = Matrix.Translation((sx * (rb - 0.02), 0.0, z_b)) @ Matrix.Rotation(sx * math.radians(-18.0), 4, "Y")
            add_box_at(bm_ti_dark, m, (0.11, 0.13, 0.32), bevel_w=0.010)
            add_cylinder_at(bm_bronze, m @ Matrix.Translation((0, 0, 0.15)), 0.032, 0.044, 0.055, segs=14)

    wraps = 2.0 if R < 0.8 else 3.0
    return [
        make_obj(f"{prefix}_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8, cyl_wraps=wraps),
        make_obj(f"{prefix}_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj(f"{prefix}_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 1.2),
        make_obj(f"{prefix}_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj(f"{prefix}_TPS", bm_tps, mats["tps"], col, "cyl", 1.5),
        make_obj(f"{prefix}_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.2),
        make_obj(f"{prefix}_Composite", bm_comp, mats["composite"], col, "box", 0.9),
    ]


def build_nose_cone(mats: dict, col: bpy.types.Collection):
    return _build_nose_cone("nc_125", 1.00, 0.625, n_bolts=24, has_sep_blisters=False, mats=mats, col=col)


def build_nose_cone_heavy(mats: dict, col: bpy.types.Collection):
    return _build_nose_cone("nc_188", 1.50, 0.940, n_bolts=36, has_sep_blisters=True, mats=mats, col=col)


# ---------------------------------------------------------------------------
# 3-4: Supersonic Swept NACA Diamond-Airfoil Delta Fins & Winglets
# ---------------------------------------------------------------------------

def _build_aero_fin(prefix: str, root_h: float, span_x: float, tip_chord: float,
                    tip_z_bot: float, root_ty: float, mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """
    True supersonic double-wedge NACA airfoil delta winglet!
    - Root mounting saddle extends X = -0.035 .. +0.085 (curved-hugging zero-gap seat on tanks & SRBs!)
    - Leading edge clad in reinforced black carbon-carbon TPS thermal armor
    - Main aerodynamic body in riveted glossy ceramic white (PAW paintable!)
    - Articulated trailing-edge dark-titanium elevon control flap with bronze hinges & orange wingtip!
    """
    hh = root_h * 0.5
    z_root_top = hh
    z_root_bot = -hh
    z_tip_top = tip_z_bot + tip_chord
    z_tip_bot = tip_z_bot

    bm_hull, bm_tps, bm_ti, bm_ti_dark, bm_bronze, bm_orange = [bmesh.new() for _ in range(6)]

    # 1. Curved-hugging forged dark-titanium root mounting fillet & fairing shoe (X = -0.035 .. +0.09)
    add_box_at(bm_ti_dark, Matrix.Translation((0.015, 0.0, 0.0)), (0.10, root_ty * 2.55, root_h * 0.96), bevel_w=0.012)
    add_box_at(bm_bronze, Matrix.Translation((0.055, 0.0, -hh * 0.65)), (0.045, root_ty * 2.65, 0.08), bevel_w=0.005)
    add_box_at(bm_bronze, Matrix.Translation((0.055, 0.0,  hh * 0.65)), (0.045, root_ty * 2.65, 0.08), bevel_w=0.005)
    # 6 flange mounting bolts along root saddle
    for iz in range(5):
        zb = -hh * 0.80 + (root_h * 0.80) * (iz / 4.0)
        for sy in (-1.0, 1.0):
            add_cylinder_at(bm_ti, Matrix.Translation((0.032, sy * root_ty * 1.28, zb)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                            0.009, 0.008, 0.012, segs=6)

    # 2. Main aerodynamic airfoil wing body (X = 0.03 -> 0.88 * span_x, ahead of trailing elevon!)
    x_tip_start = span_x * 0.88
    def lerp(a, b, t): return a + (b - a) * t

    body_stations = []
    for t in (0.0, 0.25, 0.55, 0.88):
        x = lerp(0.02, span_x, t)
        z_le = lerp(z_root_top, z_tip_top, t)
        z_te_full = lerp(z_root_bot, z_tip_bot, t)
        # Main ceramic body stops slightly ahead of trailing-edge elevon hinge line (24% from TE)
        z_hinge = z_te_full + (z_le - z_te_full) * 0.24
        z_body_le = z_le - (z_le - z_te_full) * 0.14
        ty = lerp(root_ty, root_ty * 0.34, t)
        body_stations.append((x, z_body_le, z_hinge, ty))
    add_lofted_airfoil_section(bm_hull, body_stations)

    # 3. Reinforced carbon-carbon Black-TPS supersonic thermal leading-edge cuff (front 16% of chord!)
    le_stations = []
    for t in (0.0, 0.30, 0.65, 0.90):
        x = lerp(0.01, span_x, t)
        z_le = lerp(z_root_top, z_tip_top, t)
        z_te_full = lerp(z_root_bot, z_tip_bot, t)
        z_le_aft = z_le - (z_le - z_te_full) * 0.17
        ty = lerp(root_ty * 0.86, root_ty * 0.32, t)
        le_stations.append((x, z_le, z_le_aft, ty))
    add_lofted_airfoil_section(bm_tps, le_stations)

    # 4. Articulated dark-titanium trailing-edge elevon control surface (aft 23% of chord!)
    el_stations = []
    for t in (0.015, 0.45, 0.87):
        x = lerp(0.02, span_x, t)
        z_le = lerp(z_root_top, z_tip_top, t)
        z_te_full = lerp(z_root_bot, z_tip_bot, t)
        z_hinge = z_te_full + (z_le - z_te_full) * 0.23
        ty = lerp(root_ty * 0.66, root_ty * 0.28, t)
        el_stations.append((x, z_hinge, z_te_full, ty))
    add_lofted_airfoil_section(bm_ti_dark, el_stations)

    # 5. High-visibility safety-orange aerodynamic wingtip cap (outer 12% of span!)
    tip_stations = []
    for t in (0.87, 0.95, 1.00):
        x = lerp(0.02, span_x, t)
        z_le = lerp(z_root_top, z_tip_top, t)
        z_te_full = lerp(z_root_bot, z_tip_bot, t)
        ty = lerp(root_ty * 0.34, root_ty * 0.14, (t - 0.87) / 0.13)
        tip_stations.append((x, z_le, z_te_full, ty))
    add_lofted_airfoil_section(bm_orange, tip_stations)

    # 6. 3 Golden-bronze elevon hinge knuckles + 2 sculpted brushed-titanium hydraulic actuator fairings!
    for t_h in (0.20, 0.50, 0.78):
        xh = lerp(0.02, span_x, t_h)
        z_le = lerp(z_root_top, z_tip_top, t_h)
        z_te_full = lerp(z_root_bot, z_tip_bot, t_h)
        zh = z_te_full + (z_le - z_te_full) * 0.235
        ty = lerp(root_ty, root_ty * 0.34, t_h)
        add_box_at(bm_bronze, Matrix.Translation((xh, 0.0, zh)), (0.045, ty * 1.55, 0.055), bevel_w=0.004)
    for t_a in (0.28, 0.62):
        xa = lerp(0.02, span_x, t_a)
        z_le = lerp(z_root_top, z_tip_top, t_a)
        z_te_full = lerp(z_root_bot, z_tip_bot, t_a)
        za = z_te_full + (z_le - z_te_full) * 0.32
        ty = lerp(root_ty, root_ty * 0.34, t_a)
        for sy in (-1.0, 1.0):
            add_box_at(bm_ti, Matrix.Translation((xa, sy * ty * 0.82, za)), (0.042, 0.024, 0.17), bevel_w=0.006)

    return [
        make_obj(f"{prefix}_Hull", bm_hull, mats["hull_white"], col, "box", 1.2),
        make_obj(f"{prefix}_TPS", bm_tps, mats["tps"], col, "box", 1.0),
        make_obj(f"{prefix}_Titanium", bm_ti, mats["titanium"], col, "box", 1.0),
        make_obj(f"{prefix}_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj(f"{prefix}_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj(f"{prefix}_Orange", bm_orange, mats["stripe_orange"], col, "box", 0.8),
    ]


def build_fin(mats: dict, col: bpy.types.Collection):
    return _build_aero_fin("fin_avr8", root_h=1.00, span_x=0.95, tip_chord=0.34, tip_z_bot=-0.50, root_ty=0.046, mats=mats, col=col)


def build_tail_fin_delta(mats: dict, col: bpy.types.Collection):
    return _build_aero_fin("fin_delta", root_h=1.35, span_x=1.44, tip_chord=0.40, tip_z_bot=-0.72, root_ty=0.056, mats=mats, col=col)


# ---------------------------------------------------------------------------
# 5-6: Mk16 Recovery Parachute Cap & 16-Gore Deployed Canopy
# ---------------------------------------------------------------------------

def build_parachute(mats: dict, col: bpy.types.Collection):
    """Mk16 Nose Parachute (H=0.42, R_bot=0.340, Z=[-0.21, +0.21]) — Apollo/Dragon drogue recovery bay!"""
    H, R = 0.42, 0.340
    hh = H * 0.5
    bm_hull, bm_ti, bm_ti_dark = bmesh.new(), bmesh.new(), bmesh.new()
    bm_bronze, bm_orange, bm_haz, bm_led = [bmesh.new() for _ in range(4)]

    # 1. Flush bottom Marman mounting collar at Z = -hh (R = 0.340m -> mates seamlessly atop Mk1 / Mk1-3 / Mk2!)
    add_collar_ring(bm_ti_dark, R, R * 0.65, -hh, -hh + 0.045, segs=48, bevel=0.004)
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, -hh + 0.025)), R * 0.72, R * 0.72, 0.04, segs=36)
    add_bolt_ring(bm_ti, R + 0.004, -hh + 0.022, 16, bolt_r=0.0055, bolt_h=0.008, radial_out=True)

    # 2. Tapered glossy white ceramic drogue pack shell (PAW paintable!)
    body_prof = [
        (R * 0.995, -hh + 0.042),
        (R * 0.96, -hh + 0.12),
        (0.245, hh - 0.085),
        (0.205, hh - 0.032),
    ]
    add_lathe_profile(bm_hull, body_prof, segs=48, cap_bottom=True, cap_top=True)

    # 3. Bold recovery safety-orange band + golden-bronze deployment collar + pyrotechnic chevron ring
    add_collar_ring(bm_orange, 0.312, 0.285, -hh + 0.125, -hh + 0.185, segs=48, bevel=0.003)
    add_collar_ring(bm_haz, 0.278, 0.250, -hh + 0.205, -hh + 0.255, segs=48, bevel=0.003)
    add_collar_ring(bm_bronze, 0.242, 0.200, hh - 0.088, hh - 0.058, segs=48, bevel=0.003)

    # 4. Sculpted 4-petal jettisonable parachute mortar lid + 4 forged riser shackles + cyan recovery strobe!
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, hh - 0.026)), 0.204, 0.175, 0.040, segs=36)
    for k in range(4):
        a = k * math.pi * 0.5
        add_box_at(bm_ti, Matrix.Translation((0, 0, hh - 0.008)) @ Matrix.Rotation(a, 4, "Z"), (0.34, 0.014, 0.012), bevel_w=0.002)
        # Forged recovery riser attach lugs around lower shoulder
        la = a + math.pi * 0.25
        add_box_at(bm_bronze, Matrix.Translation((math.cos(la) * 0.32, math.sin(la) * 0.32, -hh + 0.095)) @ Matrix.Rotation(la, 4, "Z"),
                   (0.036, 0.042, 0.055), bevel_w=0.004)
    # Apex recovery strobe beacon flush at Z = +hh!
    add_cylinder_at(bm_ti, Matrix.Translation((0, 0, hh - 0.010)), 0.042, 0.036, 0.018, segs=20)
    add_cylinder_at(bm_led, Matrix.Translation((0, 0, hh - 0.002)), 0.028, 0.022, 0.012, segs=20)

    return [
        make_obj("chute_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.2, cyl_wraps=2.0),
        make_obj("chute_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.0),
        make_obj("chute_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 1.0),
        make_obj("chute_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj("chute_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.0),
        make_obj("chute_Hazard", bm_haz, mats["pyro_hazard"], col, "band", cyl_wraps=2.0, z_uv_range=(-hh + 0.205, -hh + 0.255)),
        make_obj("chute_LED", bm_led, mats["cyan_led"], col, "box", 0.5),
    ]


def build_parachute_canopy(mats: dict, col: bpy.types.Collection):
    """16-Gore Apollo Alternating Orange/White Scalloped Parachute Canopy + 16 Suspension Risers (R=2.55, Z=0..5.54)."""
    bm_orange, bm_white, bm_risers, bm_bronze = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()

    n_gores = 16
    r_max = 2.52
    z_skirt = 3.55
    z_apex = 5.52
    r_vent = 0.42
    lat_steps = 8

    # Build alternating thick double-sided canopy gores with subtle outward inflated pillowing per gore!
    for g in range(n_gores):
        bm_g = bm_orange if (g % 2 == 0) else bm_white
        a0 = 2.0 * math.pi * g / n_gores
        a1 = 2.0 * math.pi * (g + 1) / n_gores
        u_sub = 4
        grid_out, grid_in = [], []
        for iv in range(lat_steps + 1):
            tv = iv / lat_steps  # 0 at skirt -> 1 at apex vent
            # Hemispherical inflated dome contour
            ang_lat = tv * (math.pi * 0.46)
            rr = r_vent + (r_max - r_vent) * math.cos(ang_lat)
            zz = z_skirt + (z_apex - z_skirt) * math.sin(ang_lat)
            row_o, row_i = [], []
            for iu in range(u_sub + 1):
                tu = iu / u_sub
                a = a0 + (a1 - a0) * tu
                pillow = 0.085 * math.sin(math.pi * tu) * math.sin(math.pi * tv)
                scallop = -0.10 * math.sin(math.pi * tu) * (1.0 - tv) ** 2
                ro = rr + pillow
                ri = ro - 0.025
                row_o.append(bm_g.verts.new((math.cos(a) * ro, math.sin(a) * ro, zz + scallop)))
                row_i.append(bm_g.verts.new((math.cos(a) * ri, math.sin(a) * ri, zz + scallop - 0.015)))
            grid_out.append(row_o)
            grid_in.append(row_i)
        for iv in range(lat_steps):
            for iu in range(u_sub):
                bm_g.faces.new((grid_out[iv][iu], grid_out[iv][iu + 1], grid_out[iv + 1][iu + 1], grid_out[iv + 1][iu]))
                bm_g.faces.new((grid_in[iv][iu], grid_in[iv + 1][iu], grid_in[iv + 1][iu + 1], grid_in[iv][iu + 1]))

    # 16 taut suspension riser lines converging from canopy skirt seams down to forged bronze swivel shackle at (0,0,0)!
    swivel_pt = Vector((0.0, 0.0, 0.06))
    add_cylinder_at(bm_bronze, Matrix.Translation(swivel_pt), 0.055, 0.045, 0.12, segs=16)
    for g in range(n_gores):
        a = 2.0 * math.pi * g / n_gores
        p_skirt = Vector((math.cos(a) * r_max, math.sin(a) * r_max, z_skirt))
        add_strut_between(bm_risers, swivel_pt, p_skirt, 0.012, 0.010, segs=6)

    return [
        make_obj("canopy_Orange", bm_orange, mats["chute_orange"], col, "cyl", 3.0),
        make_obj("canopy_White", bm_white, mats["chute_white"], col, "cyl", 3.0),
        make_obj("canopy_Risers", bm_risers, mats["composite"], col, "box", 1.0),
        make_obj("canopy_Swivel", bm_bronze, mats["bronze"], col, "box", 0.6),
    ]


# ---------------------------------------------------------------------------
# 7: LT-2 Articulated Telescopic Landing Strut (EXACT LegMount -> LegStrut Rig!)
# ---------------------------------------------------------------------------

def build_landing_leg(mats: dict, col: bpy.types.Collection):
    """
    EXACT Godot Animation Hierarchy Preserved:
      - `LegMount` at (0, 0, 0): Curved-hugging fairing pod + forged clevis hinge yoke at (0.12, 0, 0).
      - `LegStrut` (CHILD of `LegMount` at local (0.12, 0, 0)):
          At rotation.z = 0 deg (DEPLOYED): extends down-and-out to footpad at local (+0.66, 0, -1.30)
          -> world (+0.78, 0, -1.30)!
          At rotation_degrees.z = +152 deg (FOLDED): swings smoothly straight UP vertical flush against the rocket hull!
    """
    # --- Part A: Fixed `LegMount` Aero Housing & Forged Hinge Yoke ---
    bm_m_hull, bm_m_ti, bm_m_tid, bm_m_br, bm_m_comp = [bmesh.new() for _ in range(5)]

    # Deep curved-hugging dark-titanium root saddle (X = -0.04 .. +0.06 -> zero corner gap on curved hulls!)
    add_box_at(bm_m_tid, Matrix.Translation((0.006, 0.0, 0.02)), (0.095, 0.24, 0.44), bevel_w=0.012)
    # Sleek tapered glossy white aerodynamic fairing cowling (PAW paintable!)
    add_box_at(bm_m_hull, Matrix.Translation((0.068, 0.0, 0.06)), (0.105, 0.21, 0.34), bevel_w=0.020)
    # Upper aerodynamic nose fairing cap + hydraulic accumulator cylinder
    add_cylinder_at(bm_m_hull, Matrix.Translation((0.055, 0.0, 0.24)), 0.095, 0.035, 0.14, segs=20)
    add_cylinder_at(bm_m_comp, Matrix.Translation((0.095, 0.0, 0.14)), 0.042, 0.042, 0.16, segs=16)
    # Twin forged dark-titanium hinge clevis ears bracketing the pivot at (0.12, 0, 0)!
    for sy in (-0.088, 0.088):
        add_box_at(bm_m_tid, Matrix.Translation((0.105, sy, 0.0)), (0.13, 0.034, 0.13), bevel_w=0.006)
    # Golden-bronze main hinge axle pin dead-centered at (0.12, 0, 0) along Blender Y (Godot Z axis!)
    add_cylinder_at(bm_m_br, Matrix.Translation((0.12, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.034, 0.034, 0.23, segs=18)
    # 6 root mounting bolts
    for zb in (-0.15, 0.02, 0.19):
        for sy in (-1.0, 1.0):
            add_cylinder_at(bm_m_ti, Matrix.Translation((0.042, sy * 0.118, zb)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                            0.009, 0.008, 0.014, segs=6)

    leg_mount = make_multi_mat_obj("LegMount", [
        (bm_m_hull, mats["hull_white"], "box", 1.0),
        (bm_m_tid, mats["titanium_dark"], "box", 1.0),
        (bm_m_ti, mats["titanium"], "box", 1.0),
        (bm_m_br, mats["bronze"], "box", 0.8),
        (bm_m_comp, mats["composite"], "box", 0.9),
    ], col)

    # --- Part B: Animated Child `LegStrut` Pivoted at EXACT local (0.12, 0, 0)! ---
    # All coordinates below are LOCAL to `LegStrut` (pivot = 0,0,0 -> footpad = +0.66, 0, -1.30)!
    bm_s_hull, bm_s_comp, bm_s_ti, bm_s_tid, bm_s_br, bm_s_or = [bmesh.new() for _ in range(6)]

    p_pivot = Vector((0.0, 0.0, 0.0))
    p_mid = Vector((0.36, 0.0, -0.70))
    p_ankle = Vector((0.64, 0.0, -1.25))
    p_foot = Vector((0.66, 0.0, -1.30))

    # Forged pivot knuckle head at (0,0,0)
    add_cylinder_at(bm_s_tid, Matrix.Rotation(math.pi * 0.5, 4, "X"), 0.056, 0.056, 0.13, segs=18)
    # Upper carbon-composite + white ceramic armored aerodynamic strut leg (pivot -> p_mid)
    add_strut_between(bm_s_comp, p_pivot, p_mid, 0.068, 0.056, segs=18)
    # Sleek glossy white aerodynamic heatshield shroud along outer side of upper strut
    vec_leg = (p_mid - p_pivot).normalized()
    q_leg = Vector((0, 0, 1)).rotation_difference(vec_leg)
    m_shroud = Matrix.Translation(p_pivot.lerp(p_mid, 0.48) + Vector((0.042, 0.0, 0.015))) @ q_leg.to_matrix().to_4x4()
    add_box_at(bm_s_hull, m_shroud, (0.048, 0.135, 0.62), bevel_w=0.012)
    # Safety-orange shock lock ring + golden-bronze telescopic wiper seal collar right at p_mid!
    m_seal = Matrix.Translation(p_mid) @ q_leg.to_matrix().to_4x4()
    add_cylinder_at(bm_s_br, m_seal, 0.068, 0.064, 0.065, segs=18)
    add_cylinder_at(bm_s_or, Matrix.Translation(p_pivot.lerp(p_mid, 0.84)) @ q_leg.to_matrix().to_4x4(),
                    0.063, 0.061, 0.045, segs=18)

    # Gleaming brushed-titanium inner telescopic hydraulic shock piston (p_mid -> p_ankle)!
    add_strut_between(bm_s_ti, p_mid, p_ankle, 0.036, 0.034, segs=18)

    # Twin side-mounted secondary stabilizer A-frame drag struts (pivot side lugs -> mid clamp collar)
    for sy in (-0.078, 0.078):
        add_strut_between(bm_s_tid, Vector((-0.02, sy, -0.08)), p_mid + Vector((-0.03, sy * 0.65, 0.0)), 0.016, 0.014, segs=10)
        add_strut_between(bm_s_ti, p_mid + Vector((-0.03, sy * 0.65, 0.0)), p_ankle + Vector((0.0, sy * 0.40, 0.06)), 0.012, 0.012, segs=10)

    # Ball-joint bronze ankle gimbal + wide articulated circular lunar landing footpad resting flat at Z = -1.30!
    bmesh.ops.create_uvsphere(bm_s_br, u_segments=14, v_segments=10, radius=0.048, matrix=Matrix.Translation(p_ankle))
    # Main dark-titanium beveled footpad saucer + dark composite rubberized tread grip pad underneath!
    add_cylinder_at(bm_s_tid, Matrix.Translation(p_foot + Vector((0, 0, 0.022))), 0.215, 0.165, 0.042, segs=28)
    add_cylinder_at(bm_s_comp, Matrix.Translation(p_foot), 0.205, 0.215, 0.018, segs=28)
    add_collar_ring(bm_s_ti, 0.220, 0.185, p_foot.z + 0.008, p_foot.z + 0.032, segs=28, bevel=0.004, center_xy=(p_foot.x, p_foot.y))

    leg_strut = make_multi_mat_obj("LegStrut", [
        (bm_s_hull, mats["hull_white"], "box", 1.0),
        (bm_s_comp, mats["composite"], "box", 0.9),
        (bm_s_ti, mats["titanium"], "box", 1.0),
        (bm_s_tid, mats["titanium_dark"], "box", 1.0),
        (bm_s_br, mats["bronze"], "box", 0.8),
        (bm_s_or, mats["stripe_orange"], "box", 0.7),
    ], col)
    leg_strut.location = Vector((0.12, 0.0, 0.0))
    leg_strut.parent = leg_mount

    return [leg_mount, leg_strut]


# ---------------------------------------------------------------------------
# QA Audit, GLB Export & HDRI Icon Studio
# ---------------------------------------------------------------------------

def qa_check_part(part_id: str, objs: list[bpy.types.Object]) -> dict:
    deps = bpy.context.evaluated_depsgraph_get()
    tris, verts = 0, 0
    min_b = Vector((1e9, 1e9, 1e9))
    max_b = Vector((-1e9, -1e9, -1e9))
    missing_uv = []
    for ob in objs:
        ev = ob.evaluated_get(deps)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        tris += len(me.loop_triangles)
        verts += len(me.vertices)
        if len(me.uv_layers) == 0:
            missing_uv.append(ob.name)
        for v in me.vertices:
            co = ob.matrix_world @ v.co
            min_b.x = min(min_b.x, co.x); max_b.x = max(max_b.x, co.x)
            min_b.y = min(min_b.y, co.y); max_b.y = max(max_b.y, co.y)
            min_b.z = min(min_b.z, co.z); max_b.z = max(max_b.z, co.z)
        ev.to_mesh_clear()
    return {
        "id": part_id,
        "objects": [o.name for o in objs],
        "tris": tris,
        "verts": verts,
        "x_range": [round(min_b.x, 3), round(max_b.x, 3)],
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "missing_uv": missing_uv,
    }


def export_part_glb(part_id: str, objs: list[bpy.types.Object]) -> float:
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
        ("KeyLight", "AREA", (5.5, -6.5, 7.5), (52, 0, 38), 950.0, (1.0, 0.96, 0.90), 4.5),
        ("RimLight", "AREA", (-5.0, 6.0, 5.0), (62, 0, -142), 750.0, (0.78, 0.88, 1.0), 4.0),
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


def render_part_icon(part_id: str, objs: list[bpy.types.Object], cam_ob: bpy.types.Object, az_deg: float = -34.0, el_deg: float = 20.0):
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
    radius = max(size.length * 0.5, 0.22)
    az = math.radians(az_deg)
    el = math.radians(el_deg)
    dist = radius * 2.85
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


def run_live_pipeline() -> dict:
    clear_scene()
    setup_hdri_world(strength=1.25)
    mats = build_materials()
    ensure_studio_lights()

    cam_d = bpy.data.cameras.new("StudioCam")
    cam_ob = bpy.data.objects.new("StudioCam", cam_d)
    bpy.context.scene.collection.objects.link(cam_ob)

    specs = [
        ("nose_cone",        build_nose_cone,        True,  -34.0, 22.0),
        ("nose_cone_heavy",  build_nose_cone_heavy,  True,  -34.0, 22.0),
        ("fin",              build_fin,              True,  -22.0, 14.0),
        ("tail_fin_delta",   build_tail_fin_delta,   True,  -22.0, 14.0),
        ("parachute",        build_parachute,        True,  -34.0, 26.0),
        ("landing_leg",      build_landing_leg,      True,  -24.0, 16.0),
        ("parachute_canopy", build_parachute_canopy, False, -30.0, 15.0),
    ]

    qa_results = []
    built_groups = []
    for pid, builder, render_icon, az_d, el_d in specs:
        col = bpy.data.collections.new(f"Col_{pid}")
        bpy.context.scene.collection.children.link(col)
        objs = builder(mats, col)
        bpy.context.view_layer.update()
        qa = qa_check_part(pid, objs)
        qa["glb_kb"] = export_part_glb(pid, objs)
        qa_results.append(qa)

        if render_icon:
            for prev_objs in built_groups:
                for po in prev_objs:
                    po.hide_render = True
            render_part_icon(pid, objs, cam_ob, az_deg=az_d, el_deg=el_d)
            for prev_objs in built_groups:
                for po in prev_objs:
                    po.hide_render = False
        built_groups.append(objs)

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    return {"qa": qa_results, "blend": BLEND_OUT}
