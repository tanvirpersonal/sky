#!/usr/bin/env python3
"""
HL-1 'Hyper Leap' Interstellar Wormhole Drive Module — Photorealistic Hard-Sci-Fi Redesign
Built LIVE in Blender 5.3 via Blender MCP (`localhost:9876`).

Exact Mating Envelope (Blender Z-up -> Godot Y-up):
  - Height: H = 1.100m (Z strictly [-0.550, +0.550])
  - Top & Bottom Marman Mating Radius: R = 0.625m (1.25m standard stack profile!)
  - Exports:
      - assets/models/parts/part_hyper_leap.glb (shared-VRAM 2K PBR, export_image_format='NONE')
      - assets/icons/parts/icon_hyper_leap.png (256x256 HDRI icon with live glowing core)
      - blender_src/sky_hyper_leap.blend
      - Studio hero lookdev render

Animatable Separate Sub-Objects (all pivoted at exact origin 0,0,0 for smooth Godot rotation!):
  - HL_Ring_Equatorial  : Outer electromagnetic phase-accelerator ring (machined titanium + cyan emitters)
  - HL_Ring_GyroA       : Mid superconducting bronze + violet plasma gimbal ring
  - HL_Ring_GyroB       : Inner brushed-titanium + cyan stabilization gimbal ring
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
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_hyper_leap.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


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
    world = bpy.data.worlds.new("HyperLeapStudioWorld")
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
        bg.inputs["Color"].default_value = (0.12, 0.14, 0.18, 1.0)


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


def make_solid_mat(name: str, color, metallic: float = 0.0, rough: float = 0.30,
                   coat: float = 0.0, emission=None, emission_strength: float = 0.0,
                   alpha: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if coat > 0.0 and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = 0.06
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 0.99:
        bsdf.inputs["Alpha"].default_value = alpha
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
            normal_strength=0.90, coat=0.26, coat_rough=0.12, aniso=0.60
        ),
        "titanium_dark": make_pbr_mat(
            "M_Cap_Dark_TitaniumTrim", "T_Cap_Titanium_2K",
            tint=(0.30, 0.34, 0.42, 1.0), metallic_mul=1.0, rough_mul=0.84,
            normal_strength=0.94, aniso=0.55
        ),
        "copper": make_pbr_mat(
            "M_Cap_Dark_Copper", "T_Eng_CopperCoil_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.78,
            normal_strength=1.08, coat=0.32, coat_rough=0.11, aniso=0.58
        ),
        "bronze": make_pbr_mat(
            "M_Cap_Dark_Bronze", "T_Cap_Titanium_2K",
            tint=(0.98, 0.74, 0.28, 1.0), metallic_mul=1.0, rough_mul=0.70,
            normal_strength=0.74, coat=0.38, coat_rough=0.09, aniso=0.56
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
        "glass": make_solid_mat("M_Cap_Glass_Quartz", (0.28, 0.52, 0.76), metallic=0.18, rough=0.018, coat=1.0, alpha=0.16),
        "cyan_plasma": make_solid_mat(
            "M_Cap_Dark_CyanPlasma", (0.08, 0.78, 1.0), metallic=0.05, rough=0.12,
            emission=(0.14, 0.92, 1.0), emission_strength=6.5
        ),
        "violet_plasma": make_solid_mat(
            "M_Cap_Dark_VioletPlasma", (0.48, 0.16, 1.0), metallic=0.05, rough=0.14,
            emission=(0.56, 0.22, 1.0), emission_strength=7.2
        ),
        "core_preview": make_solid_mat(
            "M_Cap_Dark_VioletPlasma_IconCore", (0.34, 0.18, 0.95), metallic=0.0, rough=0.08,
            emission=(0.42, 0.58, 1.0), emission_strength=9.0
        ),
    }


# ---------------------------------------------------------------------------
# BMesh Precision Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box", uv_scale: float = 1.6, cyl_wraps: float = 1.0):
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


def apply_sharp_edges_and_modifiers(ob: bpy.types.Object, smooth_angle_deg: float = 32.0):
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
             uv_scale: float = 1.4, cyl_wraps: float = 1.0,
             smooth_angle_deg: float = 32.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    project_uvs_on_bm(bm, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=cyl_wraps)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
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
                    z_bot: float, z_top: float, segs: int = 64, bevel: float = 0.005):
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
            ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, z)))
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


def add_tube_path(bm: bmesh.types.BMesh, pts: list[Vector], radius: float, segs: int = 10, closed: bool = False):
    rings = []
    n_pts = len(pts)
    ref_n = None
    for idx, p in enumerate(pts):
        if closed:
            t = (pts[(idx + 1) % n_pts] - pts[(idx - 1) % n_pts]).normalized()
        elif idx == 0:
            t = (pts[1] - pts[0]).normalized()
        elif idx == n_pts - 1:
            t = (pts[-1] - pts[-2]).normalized()
        else:
            t = (pts[idx + 1] - pts[idx - 1]).normalized()
        if ref_n is None:
            up = Vector((0, 0, 1)) if abs(t.z) < 0.92 else Vector((1, 0, 0))
            n = t.cross(up).normalized()
        else:
            n = ref_n - t * ref_n.dot(t)
            if n.length < 1e-4:
                up = Vector((0, 0, 1)) if abs(t.z) < 0.92 else Vector((1, 0, 0))
                n = t.cross(up)
            n.normalize()
        b = t.cross(n).normalized()
        ref_n = n
        ring = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            ring.append(bm.verts.new(p + (n * math.cos(a) + b * math.sin(a)) * radius))
        rings.append(ring)
    limit = n_pts if closed else n_pts - 1
    for k in range(limit):
        r0, r1 = rings[k], rings[(k + 1) % n_pts]
        for s in range(segs):
            sn = (s + 1) % segs
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
    if not closed:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])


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


def surface_frame(angle_rad: float, r: float, z: float, slope_dr_dz: float = 0.0) -> Matrix:
    rad = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    right = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    up = (rad * slope_dr_dz + Vector((0.0, 0.0, 1.0))).normalized()
    normal = right.cross(up).normalized()
    if normal.dot(rad) < 0.0:
        normal = -normal
        right = -right
    return Matrix((
        (right.x, up.x, normal.x, math.cos(angle_rad) * r),
        (right.y, up.y, normal.y, math.sin(angle_rad) * r),
        (right.z, up.z, normal.z, z),
        (0.0, 0.0, 0.0, 1.0),
    ))


def add_multi_mat_ring_obj(name: str, bm_parts: list[tuple[bmesh.types.BMesh, bpy.types.Material, str]],
                           col: bpy.types.Collection) -> bpy.types.Object:
    """Combines multiple sub-BMeshes with distinct PBR/emissive material slots into ONE clean animatable Object pivoted at (0,0,0)!"""
    bm_all = bmesh.new()
    uv_all = bm_all.loops.layers.uv.verify()
    mats = []
    for mat_idx, (bm_sub, mat, uv_mode) in enumerate(bm_parts):
        bmesh.ops.recalc_face_normals(bm_sub, faces=bm_sub.faces)
        project_uvs_on_bm(bm_sub, uv_mode=uv_mode, uv_scale=1.0, cyl_wraps=2.0)
        uv_sub = bm_sub.loops.layers.uv.verify()
        vmap = {}
        for v in bm_sub.verts:
            vmap[v] = bm_all.verts.new(v.co)
        for f in bm_sub.faces:
            nf = bm_all.faces.new([vmap[v] for v in f.verts])
            nf.material_index = mat_idx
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
    apply_sharp_edges_and_modifiers(ob, smooth_angle_deg=32.0)
    return ob


# ---------------------------------------------------------------------------
# Hero Sculpt: HL-1 Hyper Leap Interstellar Wormhole Drive (H=1.10, R=0.625)
# ---------------------------------------------------------------------------

def build_hyper_leap(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H, R = 1.10, 0.625
    hh = H * 0.5  # 0.550m

    bm_hull = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_copper = bmesh.new()
    bm_bronze = bmesh.new()
    bm_gold = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_cyan = bmesh.new()
    bm_violet = bmesh.new()

    # 1. Exact top & bottom bolted Marman thrust bulkheads flush at Z = +-0.550m!
    for sgn in (-1.0, 1.0):
        z_ext = sgn * hh
        z_f1 = sgn * (hh - 0.048)
        z_f2 = sgn * (hh - 0.148)
        z_f3 = sgn * (hh - 0.215)
        # Outer dark-titanium Marman mating flange flush at Z = +-hh
        add_collar_ring(bm_ti_dark, R, R * 0.68, min(z_ext, z_f1), max(z_ext, z_f1), segs=64, bevel=0.005)
        add_bolt_ring(bm_ti, R + 0.005, 0.5 * (z_ext + z_f1), 24, bolt_r=0.0065, bolt_h=0.010, radial_out=True)
        # Solid armored interior endplate capping top/bottom cleanly
        add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, sgn * (hh - 0.052))), R * 0.78, R * 0.78, 0.075, segs=48)
        # Glossy ceramic white aerodynamic shoulder shroud (PAW paintable!)
        add_collar_ring(bm_hull, R * 0.998, R * 0.74, min(z_f1, z_f2), max(z_f1, z_f2), segs=64, bevel=0.005)
        # Raised golden-bronze cryogenic magnetic clamp collar
        add_collar_ring(bm_bronze, R * 1.012, R * 0.78, min(z_f2, z_f2 - sgn * 0.022), max(z_f2, z_f2 - sgn * 0.022), segs=64, bevel=0.004)
        # Tapered dark-titanium magnetic containment throat funneling toward the singularity chamber
        taper_prof = [
            (0.41, z_f3),
            (0.49, z_f2 - sgn * 0.02),
            (R * 0.92, z_f2),
        ]
        if sgn > 0:
            taper_prof = list(reversed(taper_prof))
        add_lathe_profile(bm_ti_dark, taper_prof, segs=56, cap_bottom=True, cap_top=True)
        # Crinkled Gold Kapton MLI cryogenic radiation reflector cone inside each magnetic throat!
        mli_prof = [
            (0.32, sgn * (hh - 0.255)),
            (0.43, z_f3),
        ]
        if sgn > 0:
            mli_prof = list(reversed(mli_prof))
        add_lathe_profile(bm_gold, mli_prof, segs=40, cap_bottom=False, cap_top=False)

        # 2. Tokamak Superconducting Toroidal Magnet Ring (16 brazed copper induction coils + glowing violet plasma injector!)
        z_mag = sgn * 0.285
        r_mag = 0.445
        tor_pts = [Vector((math.cos(2.0 * math.pi * i / 48.0) * r_mag, math.sin(2.0 * math.pi * i / 48.0) * r_mag, z_mag)) for i in range(48)]
        add_tube_path(bm_copper, tor_pts, 0.036, segs=12, closed=True)
        # 16 machined titanium field-shaping C-clamps wrapping the copper superconducting torus
        for k in range(16):
            a = k * (2.0 * math.pi / 16.0)
            fr = surface_frame(a, r_mag, z_mag, 0.0)
            add_box_at(bm_ti, fr, (0.042, 0.088, 0.094), bevel_w=0.004)
            add_box_at(bm_bronze, fr @ Matrix.Translation((0, 0, 0.046)), (0.028, 0.056, 0.016), bevel_w=0.002)
        # Glowing violet Cherenkov magnetic pinch emitter ring facing inward toward the singularity core!
        z_inj = sgn * 0.235
        r_inj = 0.315
        inj_pts = [Vector((math.cos(2.0 * math.pi * i / 40.0) * r_inj, math.sin(2.0 * math.pi * i / 40.0) * r_inj, z_inj)) for i in range(40)]
        add_tube_path(bm_violet, inj_pts, 0.018, segs=10, closed=True)
        # Central magnetic emitter pole emitter focusing down into the singularity!
        add_cylinder_at(bm_ti, Matrix.Translation((0, 0, sgn * 0.285)), 0.145 if sgn < 0 else 0.095, 0.095 if sgn < 0 else 0.145, 0.11, segs=32)
        add_cylinder_at(bm_bronze, Matrix.Translation((0, 0, sgn * 0.232)), 0.098, 0.098, 0.024, segs=32)
        add_cylinder_at(bm_cyan, Matrix.Translation((0, 0, sgn * 0.218)), 0.068, 0.068, 0.014, segs=24)

    # 3. Four Sculpted Forged Structural Containment Bridge Pylons (0, 90, 180, 270 deg) with Cryo Pipes & Capacitor Bays!
    for i in range(4):
        a = i * (math.pi * 0.5) + math.pi * 0.25
        # Main curved/stepped structural titanium pylon spine spanning Z = -0.44 .. +0.44 at R = 0.575m
        fr_main = surface_frame(a, 0.570, 0.0, 0.0)
        add_box_at(bm_ti_dark, fr_main, (0.115, 0.86, 0.092), bevel_w=0.008)
        # Raised brushed-titanium outer armor spine rib
        add_box_at(bm_ti, fr_main @ Matrix.Translation((0.0, 0.0, 0.044)), (0.062, 0.78, 0.028), bevel_w=0.005)
        # Upper & lower dark-composite capacitor modules mounted onto each pylon
        for sgn in (-1.0, 1.0):
            add_box_at(bm_comp, fr_main @ Matrix.Translation((0.0, sgn * 0.27, 0.056)), (0.105, 0.16, 0.036), bevel_w=0.005)
            add_box_at(bm_bronze, fr_main @ Matrix.Translation((0.0, sgn * 0.165, 0.048)), (0.088, 0.030, 0.026), bevel_w=0.003)
        # Crisp glowing cyan power-bus status bar embedded along the pylon midline!
        add_box_at(bm_cyan, fr_main @ Matrix.Translation((0.0, 0.0, 0.059)), (0.022, 0.24, 0.010), bevel_w=0.002)

        # Twin brazed copper liquid-helium cryogenic feed pipes flanking each structural pylon!
        for side_ang in (-0.13, 0.13):
            aa = a + side_ang
            p_pipe = [
                Vector((math.cos(aa) * 0.54, math.sin(aa) * 0.54, -0.42)),
                Vector((math.cos(aa) * 0.525, math.sin(aa) * 0.525, -0.26)),
                Vector((math.cos(aa) * 0.525, math.sin(aa) * 0.525,  0.26)),
                Vector((math.cos(aa) * 0.54, math.sin(aa) * 0.54,  0.42)),
            ]
            add_tube_path(bm_copper, p_pipe, 0.017, segs=10)

    # 4. Armored Cylindrical Quartz Containment Chamber Glass Barrel around the central singularity!
    add_collar_ring(bm_glass, 0.295, 0.282, -0.225, 0.225, segs=48, bevel=0.002)

    static_objs = [
        make_obj("HL_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8, cyl_wraps=2.0),
        make_obj("HL_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("HL_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.1),
        make_obj("HL_Copper", bm_copper, mats["copper"], col, "cyl", 0.9),
        make_obj("HL_Bronze", bm_bronze, mats["bronze"], col, "box", 0.9),
        make_obj("HL_GoldMLI", bm_gold, mats["gold_mli"], col, "cyl", 1.0),
        make_obj("HL_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj("HL_QuartzGlass", bm_glass, mats["glass"], col, "cyl", 1.0),
        make_obj("HL_CyanBus", bm_cyan, mats["cyan_plasma"], col, "box", 0.8),
        make_obj("HL_VioletInjectors", bm_violet, mats["violet_plasma"], col, "cyl", 1.0),
    ]

    # 5. ANIMATABLE RING 1 — Outer Equatorial Electromagnetic Phase-Accelerator Ring (R = 0.51..0.64m)!
    bm_r1_ti, bm_r1_br, bm_r1_cy = bmesh.new(), bmesh.new(), bmesh.new()
    # Sleek precision-machined outer accelerator chassis (passes cleanly inside the 4 outer pylons OR wraps right outside R=0.635!)
    # Wrapping outside at R=0.632..0.668 gives an iconic sci-fi gravitic ring silhouette around the 1.25m waist!
    add_collar_ring(bm_r1_ti, 0.662, 0.618, -0.044, 0.044, segs=64, bevel=0.006)
    add_collar_ring(bm_r1_br, 0.670, 0.654, -0.018, 0.018, segs=64, bevel=0.003)
    # Recessed glowing cyan plasma phase track running 360 degrees along the upper & lower bevels!
    for sz in (-0.032, 0.032):
        r_pt = [Vector((math.cos(2.0 * math.pi * k / 48.0) * 0.664, math.sin(2.0 * math.pi * k / 48.0) * 0.664, sz)) for k in range(48)]
        add_tube_path(bm_r1_cy, r_pt, 0.0085, segs=8, closed=True)
    # 12 precision field-emitter fins around the outer ring
    for k in range(12):
        a = k * (2.0 * math.pi / 12.0)
        fr = surface_frame(a, 0.664, 0.0, 0.0)
        add_box_at(bm_r1_ti, fr, (0.046, 0.112, 0.028), bevel_w=0.004)
        add_box_at(bm_r1_cy, fr @ Matrix.Translation((0.0, 0.0, 0.016)), (0.022, 0.072, 0.008), bevel_w=0.002)
    ring_eq = add_multi_mat_ring_obj("HL_Ring_Equatorial", [
        (bm_r1_ti, mats["titanium_dark"], "cyl"),
        (bm_r1_br, mats["bronze"], "cyl"),
        (bm_r1_cy, mats["cyan_plasma"], "box"),
    ], col)

    # 6. ANIMATABLE RING 2 — Mid Superconducting Bronze + Violet Plasma Gimbal Ring (R = 0.43m)!
    bm_r2_br, bm_r2_vi = bmesh.new(), bmesh.new()
    add_collar_ring(bm_r2_br, 0.432, 0.394, -0.024, 0.024, segs=56, bevel=0.004)
    vi_pts = [Vector((math.cos(2.0 * math.pi * k / 44.0) * 0.412, math.sin(2.0 * math.pi * k / 44.0) * 0.412, 0.0)) for k in range(44)]
    add_tube_path(bm_r2_vi, vi_pts, 0.012, segs=8, closed=True)
    for k in range(8):
        a = k * (2.0 * math.pi / 8.0)
        fr = surface_frame(a, 0.432, 0.0, 0.0)
        add_box_at(bm_r2_br, fr, (0.036, 0.056, 0.020), bevel_w=0.003)
    ring_ga = add_multi_mat_ring_obj("HL_Ring_GyroA", [
        (bm_r2_br, mats["bronze"], "cyl"),
        (bm_r2_vi, mats["violet_plasma"], "box"),
    ], col)

    # 7. ANIMATABLE RING 3 — Inner Brushed-Titanium + Cyan Stabilization Gimbal Ring (R = 0.345m)!
    bm_r3_ti, bm_r3_cy = bmesh.new(), bmesh.new()
    add_collar_ring(bm_r3_ti, 0.352, 0.324, -0.018, 0.018, segs=48, bevel=0.003)
    cy_pts = [Vector((math.cos(2.0 * math.pi * k / 40.0) * 0.322, math.sin(2.0 * math.pi * k / 40.0) * 0.322, 0.0)) for k in range(40)]
    add_tube_path(bm_r3_cy, cy_pts, 0.009, segs=8, closed=True)
    ring_gb = add_multi_mat_ring_obj("HL_Ring_GyroB", [
        (bm_r3_ti, mats["titanium"], "cyl"),
        (bm_r3_cy, mats["cyan_plasma"], "box"),
    ], col)

    return static_objs + [ring_eq, ring_ga, ring_gb]


def qa_check(objs: list[bpy.types.Object]) -> dict:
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
        "objects": len(objs),
        "tris": tris,
        "verts": verts,
        "x_range": [round(min_b.x, 3), round(max_b.x, 3)],
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "h_actual": round(max_b.z - min_b.z, 3),
        "missing_uv": missing_uv,
    }


def configure_eevee(res_x: int, res_y: int, transparent: bool = False):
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
    scene.view_settings.exposure = 0.20


def run_live_pipeline(showcase_out: str) -> dict:
    clear_scene()
    setup_hdri_world(strength=1.15)
    mats = build_materials()

    col = bpy.data.collections.new("Col_hyper_leap")
    bpy.context.scene.collection.children.link(col)
    objs = build_hyper_leap(mats, col)
    qa = qa_check(objs)

    # Export clean GLB at exact neutral rotation (gyro tilt & animation driven live in Godot!)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    glb_path = os.path.join(MODELS_DIR, "part_hyper_leap.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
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
    qa["glb_kb"] = round(os.path.getsize(glb_path) / 1024.0, 1)

    # Add temporary preview Singularity Core + tilted gyro rings ONLY for Blender icon & studio showcase render!
    bm_core = bmesh.new()
    bmesh.ops.create_uvsphere(bm_core, u_segments=32, v_segments=20, radius=0.165)
    core_ob = make_obj("Preview_SingularityCore", bm_core, mats["core_preview"], col, "box", 1.0)

    ring_ga = bpy.data.objects.get("HL_Ring_GyroA")
    ring_gb = bpy.data.objects.get("HL_Ring_GyroB")
    if ring_ga:
        ring_ga.rotation_euler = (math.radians(24.0), math.radians(-14.0), math.radians(18.0))
    if ring_gb:
        ring_gb.rotation_euler = (math.radians(-26.0), math.radians(18.0), math.radians(-30.0))

    # Studio lights + violet-cyan core interior point light for dramatic icon & showcase reflections
    scol = bpy.context.scene.collection
    for name, ltype, loc, rot_deg, energy, color, sz in [
        ("KeyLight", "AREA", (3.5, -4.5, 4.5), (50, 0, 36), 420.0, (1.0, 0.96, 0.92), 3.0),
        ("RimLight", "AREA", (-3.5, 4.0, 3.0), (60, 0, -140), 340.0, (0.72, 0.88, 1.0), 2.5),
        ("CoreBounce", "POINT", (0.0, 0.0, 0.0), (0, 0, 0), 95.0, (0.45, 0.55, 1.0), 0.12),
    ]:
        ld = bpy.data.lights.new(name, type=ltype)
        ld.energy = energy
        ld.color = color
        if hasattr(ld, "size"):
            ld.size = sz
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scol.objects.link(lo)

    cam_d = bpy.data.cameras.new("StudioCam")
    cam_ob = bpy.data.objects.new("StudioCam", cam_d)
    scol.objects.link(cam_ob)
    bpy.context.scene.camera = cam_ob

    # 1. Render crisp 256x256 transparent HDRI Icon!
    cam_ob.location = Vector((-1.45, -2.05, 0.88))
    cam_ob.rotation_euler = (Vector((0.0, 0.0, 0.0)) - cam_ob.location).to_track_quat("-Z", "Y").to_euler()
    cam_ob.data.lens = 58.0
    configure_eevee(256, 256, transparent=True)
    bpy.context.scene.render.filepath = os.path.join(ICONS_DIR, "icon_hyper_leap.png")
    bpy.ops.render.render(write_still=True)

    # 2. Render 1600x900 Hero Studio Showcase!
    bm_bench = bmesh.new()
    add_box_at(bm_bench, Matrix.Translation((0.0, 0.0, -0.60)), (6.0, 6.0, 0.10), bevel_w=0.01)
    bench_mat = make_solid_mat("M_StudioBench", (0.10, 0.12, 0.15), metallic=0.62, rough=0.28)
    make_obj("StudioBench", bm_bench, bench_mat, scol, "box", 3.0)

    cam_ob.location = Vector((-1.65, -2.25, 0.72))
    cam_ob.rotation_euler = (Vector((0.0, 0.0, -0.02)) - cam_ob.location).to_track_quat("-Z", "Y").to_euler()
    cam_ob.data.lens = 54.0
    configure_eevee(1600, 900, transparent=False)
    bpy.context.scene.render.filepath = showcase_out
    bpy.ops.render.render(write_still=True)

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    return {"qa": qa, "glb": glb_path, "icon": os.path.join(ICONS_DIR, "icon_hyper_leap.png"), "showcase": showcase_out}
