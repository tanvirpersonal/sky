#!/usr/bin/env python3
"""
Photorealistic Aerospace Connectors, Stage/Booster/Capsule Separators & Ablative Heat Shields
Built LIVE in Blender 5.3 via Blender MCP (`localhost:9876`).

Builds & exports ALL 11 connector/separator/heat-shield GLBs (`export_image_format='NONE'` for
shared-VRAM 2K CC0 PBR in Godot 4.8) plus 13 studio-lit 256x256 HDRI part icons (including
dedicated icons for `strut_connector` & `fuel_duct`) and a full HDRI showcase render!

Exact Mating Envelopes (Blender Z-up -> Godot Y-up):
  1. decoupler_micro        H=0.26, R=0.340 (0.625m Probe/Capsule Separator)
  2. decoupler              H=0.36, R=0.625 (TR-18A 1.25m Stage & Capsule Separator)
  3. decoupler_heavy        H=0.42, R=0.940 (TR-2V 1.875m Heavy Stage Separator)
  4. decoupler_super        H=0.48, R=1.300 (TD-37 2.60m Super-Heavy Stage Separator)
  5. radial_decoupler       H=1.15, X=[0.00..0.220] (TT-38K Radial Booster Separator)
  6. radial_decoupler_heavy H=1.45, X=[0.00..0.340] (TT-70 Heavy Wide Booster Separator)
  7. docking_port           H=0.34, R=0.625 (Clamp-O-Tron 1.25m Orbital Docking Port)
  8. fairing_base           H=0.46, R=0.940 (AE-FF2 1.875m Payload Fairing Base)
  9. heat_shield_micro      H=0.18, R_max=0.355 / R_mate=0.340 (0.625m Probe Heat Shield)
 10. heat_shield            H=0.24, R_max=0.645 / R_mate=0.625 (1.25m Ablative Heat Shield)
 11. heat_shield_heavy      H=0.30, R_max=0.960 / R_mate=0.940 (1.875m Heavy Heat Shield)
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
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_connectors.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene & Material Helpers (Shared 2K CC0 PBR matching Capsules/Tanks/Engines)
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


def setup_hdri_world():
    scene = bpy.context.scene
    world = bpy.data.worlds.new("SkyConnectorStudioWorld")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 1.45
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
        bg.inputs["Color"].default_value = (0.28, 0.30, 0.34, 1.0)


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
        bsdf.inputs["Coat Roughness"].default_value = 0.08
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 0.99:
        bsdf.inputs["Alpha"].default_value = alpha
    return mat


def build_material_library() -> dict:
    return {
        # Paintable glossy white ceramic aerospace hull (PAW paintable via M_Cap_Hull_Paint!)
        "hull_white": make_pbr_mat(
            "M_Cap_Hull_Paint", "T_Cap_HullWhite_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.84,
            normal_strength=0.92, coat=0.86, coat_rough=0.075
        ),
        # Pyrotechnic stage/booster separator yellow/black hazard chevron skin
        "pyro_hazard": make_pbr_mat(
            "M_Cap_Dark_PyroHazard", "T_Conn_Hazard_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.90,
            normal_strength=1.12, coat=0.26, coat_rough=0.16
        ),
        # Polar-mapped AVCOAT / PICA-X ablative thermal heat shield dome
        "pica_shield": make_pbr_mat(
            "M_Cap_Dark_PICA", "T_HeatShield_PICA_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.94,
            normal_strength=1.22, coat=0.08, coat_rough=0.38
        ),
        # Machined brushed aerospace titanium
        "titanium": make_pbr_mat(
            "M_Cap_Dark_Titanium", "T_Cap_Titanium_2K",
            tint=(0.93, 0.96, 0.99, 1.0), metallic_mul=1.0, rough_mul=0.76,
            normal_strength=0.90, coat=0.24, coat_rough=0.13, aniso=0.58
        ),
        # Dark anodized gunmetal / heavy structural titanium
        "titanium_dark": make_pbr_mat(
            "M_Cap_Dark_TitaniumTrim", "T_Cap_Titanium_2K",
            tint=(0.34, 0.38, 0.44, 1.0), metallic_mul=1.0, rough_mul=0.86,
            normal_strength=0.94, aniso=0.52
        ),
        # Golden-bronze aerospace Marman clamps, clevis pins & latch hardware
        "bronze": make_pbr_mat(
            "M_Cap_Dark_Bronze", "T_Cap_Titanium_2K",
            tint=(0.98, 0.74, 0.28, 1.0), metallic_mul=1.0, rough_mul=0.70,
            normal_strength=0.74, coat=0.38, coat_rough=0.09, aniso=0.55
        ),
        # Black-TPS thermal panels & roll stripes
        "tps": make_pbr_mat(
            "M_Cap_Dark_TPS", "T_Cap_DarkTPS_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.78,
            normal_strength=1.18, coat=0.34, coat_rough=0.20, uv_scale=2.2
        ),
        # Dark carbon-composite avionics housings & gaskets
        "composite": make_pbr_mat(
            "M_Cap_Dark_Composite", "T_Cap_DarkComposite_2K",
            tint=(1.0, 1.0, 1.0, 1.0), metallic_mul=1.0, rough_mul=0.82,
            normal_strength=0.88, coat=0.42, coat_rough=0.12, uv_scale=3.2
        ),
        # Safety accents, docking glass, and alignment telemetry LEDs
        "stripe_orange": make_solid_mat("M_Cap_Dark_SafetyOrange", (0.92, 0.30, 0.05), metallic=0.08, rough=0.30, coat=0.62),
        "yellow_hazard": make_solid_mat("M_Cap_Dark_YellowHandrail", (0.94, 0.68, 0.08), metallic=0.10, rough=0.30, coat=0.62),
        "glass": make_solid_mat("M_Cap_Glass_Window", (0.18, 0.34, 0.48), metallic=0.45, rough=0.02, coat=1.0, alpha=0.76),
        "cyan_led": make_solid_mat("M_Cap_Dark_CyanLED", (0.16, 0.90, 1.0), metallic=0.0, rough=0.12, emission=(0.18, 0.92, 1.0), emission_strength=4.2),
    }


# ---------------------------------------------------------------------------
# Precision BMesh Modeling & UV Projection Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box",
                      uv_scale: float = 1.6, cyl_wraps: float = 1.0,
                      z_uv_range=None, center_xy=(0.0, 0.0), polar_r: float = 0.65):
    uv_layer = bm.loops.layers.uv.verify()
    cx, cy = center_xy
    for f in bm.faces:
        if uv_mode == "band" and z_uv_range is not None:
            # Cylindrical band mapping: V strictly 0..1 across [z_bot, z_top]
            z0, z1 = z_uv_range
            dz = max(abs(z1 - z0), 1e-4)
            us, vs = [], []
            for loop in f.loops:
                co = loop.vert.co
                ang = math.atan2(co.y - cy, co.x - cx)
                us.append((ang / (2.0 * math.pi)) + 0.5)
                vs.append(max(0.0, min(1.0, (co.z - z0) / dz)))
            if max(us) - min(us) > 0.5:
                us = [u + 1.0 if u < 0.5 else u for u in us]
            for loop, u, v in zip(f.loops, us, vs):
                loop[uv_layer].uv = (u * cyl_wraps, v)
        elif uv_mode == "polar":
            # Planar polar projection centered at (0.5, 0.5) for circular PICA-X heat shield dome!
            inv_d = 0.495 / max(polar_r, 0.05)
            for loop in f.loops:
                co = loop.vert.co
                u = 0.5 + (co.x - cx) * inv_d
                v = 0.5 + (co.y - cy) * inv_d
                loop[uv_layer].uv = (u, v)
        elif uv_mode == "cyl":
            n = f.normal
            if abs(n.z) > 0.85:
                for loop in f.loops:
                    co = loop.vert.co
                    loop[uv_layer].uv = ((co.x - cx) / uv_scale + 0.5, (co.y - cy) / uv_scale + 0.5)
            else:
                us, vs = [], []
                for loop in f.loops:
                    co = loop.vert.co
                    ang = math.atan2(co.y - cy, co.x - cx)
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
             uv_scale: float = 1.6, smooth_angle_deg: float = 32.0,
             cyl_wraps: float = 1.0, z_uv_range=None, center_xy=(0.0, 0.0),
             polar_r: float = 0.65) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    project_uvs_on_bm(bm, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=cyl_wraps,
                      z_uv_range=z_uv_range, center_xy=center_xy, polar_r=polar_r)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)
    apply_sharp_edges_and_modifiers(ob, smooth_angle_deg=smooth_angle_deg)
    return ob


def add_lathe_profile(bm: bmesh.types.BMesh, profile: list[tuple[float, float]],
                      segs: int = 64, cap_bottom: bool = True, cap_top: bool = True,
                      center_xy=(0.0, 0.0), phase: float = 0.0):
    cx, cy = center_xy
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segs):
            a = phase + (2.0 * math.pi * i / segs)
            ring.append(bm.verts.new((cx + math.cos(a) * r, cy + math.sin(a) * r, z)))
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


def add_strut_between(bm: bmesh.types.BMesh, p0: Vector, p1: Vector, r0: float, r1: float = None, segs: int = 12):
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
                  bolt_r: float = 0.009, bolt_h: float = 0.011,
                  radial_out: bool = False, phase: float = 0.0, center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    for i in range(count):
        a = phase + 2.0 * math.pi * i / count
        pos = Vector((cx + math.cos(a) * radius, cy + math.sin(a) * radius, z))
        if radial_out:
            quat = Vector((0, 0, 1)).rotation_difference(Vector((math.cos(a), math.sin(a), 0.0)))
            m = Matrix.Translation(pos) @ quat.to_matrix().to_4x4()
        else:
            m = Matrix.Translation(pos)
        add_cylinder_at(bm, m, bolt_r, bolt_r * 0.88, bolt_h, segs=6, cap=True)


def surface_frame(angle_rad: float, r: float, z: float, slope_dr_dz: float = 0.0, center_xy=(0.0, 0.0)) -> Matrix:
    cx, cy = center_xy
    rad = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    right = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    up = (rad * slope_dr_dz + Vector((0.0, 0.0, 1.0))).normalized()
    normal = right.cross(up).normalized()
    if normal.dot(rad) < 0.0:
        normal = -normal
        right = -right
    return Matrix((
        (right.x, up.x, normal.x, cx + math.cos(angle_rad) * r),
        (right.y, up.y, normal.y, cy + math.sin(angle_rad) * r),
        (right.z, up.z, normal.z, z),
        (0.0, 0.0, 0.0, 1.0),
    ))


# ---------------------------------------------------------------------------
# 1-4: Photorealistic Stack Stage & Capsule Separators (ALL 4 Rocket Diameters!)
# ---------------------------------------------------------------------------

def _build_stack_separator(prefix: str, H: float, R: float, n_latches: int, n_bolts: int,
                           n_umbilicals: int, mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """
    Shared KSP2 / Saturn-V / Falcon-9 Pyrotechnic Stage & Capsule Separator Ring.
    Exact top & bottom Marman mating planes at Z = +H/2 and Z = -H/2 with radius R!
    """
    hh = H * 0.5
    segs = 64 if R >= 0.60 else 48
    bm_hull, bm_haz = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_orange = [bmesh.new() for _ in range(5)]

    flange_h = max(0.036, H * 0.13)
    haz_hh = H * 0.24
    wall_t = max(0.048, R * 0.115)

    # Top & Bottom bolted Marman structural mating flanges flush at Z = +-hh!
    for sgn in (-1.0, 1.0):
        z_ext = sgn * hh
        z_in = sgn * (hh - flange_h)
        zb, zt = min(z_ext, z_in), max(z_ext, z_in)
        add_collar_ring(bm_ti_dark, R, R - wall_t * 1.15, zb, zt, segs=segs, bevel=0.005)
        # Raised golden-bronze Marman V-band tension collar right beside the flange
        z_br0 = z_in - sgn * (flange_h * 0.42)
        add_collar_ring(bm_bronze, R + 0.007, R - 0.015, min(z_in, z_br0), max(z_in, z_br0), segs=segs, bevel=0.003)
        add_bolt_ring(bm_ti, R + 0.005, 0.5 * (zb + zt), n_bolts,
                      bolt_r=max(0.0055, R * 0.0095), bolt_h=0.010, radial_out=True)

    # Glossy ceramic white aerodynamic shoulders above & below the central pyrotechnic hazard band (PAW paintable!)
    add_collar_ring(bm_hull, R - 0.001, R - wall_t, haz_hh - 0.005, hh - flange_h + 0.004, segs=segs, bevel=0.004)
    add_collar_ring(bm_hull, R - 0.001, R - wall_t, -hh + flange_h - 0.004, -haz_hh + 0.005, segs=segs, bevel=0.004)

    # Central high-contrast 45-degree yellow/black pyrotechnic chevron separation ring!
    add_collar_ring(bm_haz, R + 0.004, R - wall_t * 0.72, -haz_hh, haz_hh, segs=segs, bevel=0.004)

    # Recessed hollow inner structural diaphragm with radial forged titanium ribs & center umbilical boss
    r_inner_wall = R - wall_t
    add_collar_ring(bm_ti_dark, r_inner_wall + 0.006, r_inner_wall * 0.46, -0.022, 0.022, segs=segs, bevel=0.003)
    add_cylinder_at(bm_comp, Matrix.Translation((0, 0, 0.0)), r_inner_wall * 0.30, r_inner_wall * 0.30, H * 0.34, segs=24)
    add_collar_ring(bm_bronze, r_inner_wall * 0.34, r_inner_wall * 0.22, -H * 0.19, H * 0.19, segs=24, bevel=0.004)
    n_spokes = max(6, n_latches)
    for k in range(n_spokes):
        a = k * (2.0 * math.pi / n_spokes)
        p0 = Vector((math.cos(a) * r_inner_wall * 0.28, math.sin(a) * r_inner_wall * 0.28, 0.0))
        p1 = Vector((math.cos(a) * r_inner_wall * 0.96, math.sin(a) * r_inner_wall * 0.96, 0.0))
        add_strut_between(bm_ti, p0, p1, max(0.012, H * 0.042), max(0.012, H * 0.042), segs=8)

    # External machined explosive separation bolt latches & spring-pusher housings around circumference!
    latch_w = max(0.042, R * 0.095)
    latch_h = H * 0.54
    latch_d = max(0.016, R * 0.030)
    for i in range(n_latches):
        a = i * (2.0 * math.pi / n_latches) + math.pi / n_latches
        fr = surface_frame(a, R + latch_d * 0.28, 0.0, 0.0)
        add_box_at(bm_ti_dark, fr, (latch_w, latch_h, latch_d), bevel_w=0.004)
        # Dual chrome actuator pins inside each housing
        for sx in (-0.28, 0.28):
            add_cylinder_at(bm_ti, fr @ Matrix.Translation((sx * latch_w, 0.0, latch_d * 0.32)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                            latch_w * 0.13, latch_w * 0.13, latch_h * 0.86, segs=10)
        # High-visibility safety-orange pyrotechnic initiator tab right on the shear plane
        add_box_at(bm_orange, fr @ Matrix.Translation((0.0, 0.0, latch_d * 0.52)),
                   (latch_w * 0.58, max(0.018, H * 0.085), latch_d * 0.26), bevel_w=0.002)

    # External umbilical quick-disconnect avionics pods (opposite sides)
    for u in range(n_umbilicals):
        a = u * (2.0 * math.pi / n_umbilicals)
        fr = surface_frame(a, R + latch_d * 0.35, 0.0, 0.0)
        add_box_at(bm_comp, fr, (latch_w * 1.45, H * 0.66, latch_d * 1.25), bevel_w=0.005)
        add_box_at(bm_bronze, fr @ Matrix.Translation((0.0, 0.0, latch_d * 0.62)),
                   (latch_w * 0.90, H * 0.22, latch_d * 0.22), bevel_w=0.002)

    wraps = max(1.0, round(R * 3.0))
    return [
        make_obj(f"{prefix}_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8, cyl_wraps=wraps),
        make_obj(f"{prefix}_Hazard", bm_haz, mats["pyro_hazard"], col, "band", cyl_wraps=wraps, z_uv_range=(-haz_hh, haz_hh)),
        make_obj(f"{prefix}_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj(f"{prefix}_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj(f"{prefix}_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj(f"{prefix}_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj(f"{prefix}_Orange", bm_orange, mats["stripe_orange"], col, "box", 0.8),
    ]


def build_decoupler_micro(mats: dict, col: bpy.types.Collection):
    return _build_stack_separator("dec_micro", 0.26, 0.340, n_latches=6, n_bolts=16, n_umbilicals=2, mats=mats, col=col)


def build_decoupler(mats: dict, col: bpy.types.Collection):
    return _build_stack_separator("dec_125", 0.36, 0.625, n_latches=8, n_bolts=24, n_umbilicals=2, mats=mats, col=col)


def build_decoupler_heavy(mats: dict, col: bpy.types.Collection):
    return _build_stack_separator("dec_188", 0.42, 0.940, n_latches=12, n_bolts=36, n_umbilicals=4, mats=mats, col=col)


def build_decoupler_super(mats: dict, col: bpy.types.Collection):
    return _build_stack_separator("dec_260", 0.48, 1.300, n_latches=16, n_bolts=48, n_umbilicals=4, mats=mats, col=col)


# ---------------------------------------------------------------------------
# 5-6: Photorealistic Radial Booster Separators (TT-38K & TT-70 Wide Heavy!)
# ---------------------------------------------------------------------------

def _build_radial_separator(prefix: str, H: float, outboard_x: float, n_pistons: int,
                            mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """
    Forged hydraulic side-booster separator pylon spanning cleanly from core tank (X = 0.000)
    to booster cradle plane (X = +outboard_x). Zero floating gap!
    """
    hh = H * 0.5
    w = max(0.24, outboard_x * 1.15)
    bm_hull, bm_haz = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_orange = [bmesh.new() for _ in range(5)]

    # 1. Core-side deep curved-hugging titanium mounting saddle (sinks cleanly -0.032m into curved core tanks -> ZERO edge gap!)
    add_box_at(bm_ti_dark, Matrix.Translation((-0.004, 0.0, 0.0)), (0.056, w * 1.00, H * 0.98), bevel_w=0.008)
    add_box_at(bm_hull, Matrix.Translation((0.022, 0.0, 0.0)), (0.024, w * 0.82, H * 0.84), bevel_w=0.005)
    # 12 mounting flange hex bolts along the core baseplate
    for iz in range(6):
        zb = -hh * 0.82 + (H * 0.82) * (iz / 5.0)
        for sy in (-1.0, 1.0):
            add_cylinder_at(bm_ti, Matrix.Translation((0.024, sy * w * 0.42, zb)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                            0.010, 0.009, 0.014, segs=6)

    # 2. Outboard booster cradle plate & hugging clamp jaws extending slightly into curved booster wall (+0.034m -> ZERO air gap!)
    cradle_x = outboard_x + 0.002
    add_box_at(bm_ti_dark, Matrix.Translation((cradle_x, 0.0, 0.0)), (0.056, w * 0.92, H * 0.92), bevel_w=0.008)
    # Upper & lower machined curved-hugging booster guide jaws embracing booster wall
    for sz in (-1.0, 1.0):
        add_box_at(bm_ti, Matrix.Translation((outboard_x + 0.008, 0.0, sz * hh * 0.72)),
                   (0.052, w * 1.12, 0.14), bevel_w=0.006)
        add_box_at(bm_bronze, Matrix.Translation((outboard_x - 0.028, 0.0, sz * hh * 0.72)),
                   (0.032, w * 0.76, 0.075), bevel_w=0.003)

    # 3. Forged dark-titanium scissor-truss A-frame arms spanning X = 0.02 -> outboard_x - 0.02
    x0, x1 = 0.025, outboard_x - 0.020
    strut_r = max(0.016, outboard_x * 0.072)
    z_top, z_bot = hh * 0.72, -hh * 0.72
    for sy in (-1.0, 1.0):
        yy = sy * w * 0.34
        # Upper & lower horizontal beams + cross-braced X diagonals
        add_strut_between(bm_ti_dark, Vector((x0, yy, z_top)), Vector((x1, yy, z_top)), strut_r, strut_r, segs=10)
        add_strut_between(bm_ti_dark, Vector((x0, yy, z_bot)), Vector((x1, yy, z_bot)), strut_r, strut_r, segs=10)
        add_strut_between(bm_ti, Vector((x0, yy, z_bot)), Vector((x1, yy, 0.0)), strut_r * 0.85, strut_r * 0.85, segs=10)
        add_strut_between(bm_ti, Vector((x0, yy, z_top)), Vector((x1, yy, 0.0)), strut_r * 0.85, strut_r * 0.85, segs=10)
        add_strut_between(bm_ti_dark, Vector((x0, yy, 0.0)), Vector((x1, yy, z_top)), strut_r * 0.78, strut_r * 0.78, segs=10)
        add_strut_between(bm_ti_dark, Vector((x0, yy, 0.0)), Vector((x1, yy, z_bot)), strut_r * 0.78, strut_r * 0.78, segs=10)

    # 4. Bright brushed-titanium hydraulic push-off pistons with golden-bronze clevis joints
    piston_zs = [(-hh * 0.44 + (H * 0.44) * (k / max(n_pistons - 1, 1))) for k in range(n_pistons)] if n_pistons > 1 else [0.0]
    for zp in piston_zs:
        xm = 0.5 * (x0 + x1)
        # Outer hydraulic cylinder barrel (core half)
        add_strut_between(bm_ti_dark, Vector((x0, 0.0, zp)), Vector((xm + 0.02, 0.0, zp)), strut_r * 1.45, strut_r * 1.35, segs=14)
        # Gleaming inner chrome ejector ram (outboard half)
        add_strut_between(bm_ti, Vector((xm, 0.0, zp)), Vector((x1, 0.0, zp)), strut_r * 0.88, strut_r * 0.88, segs=14)
        # Golden-bronze clevis collars at both ends
        add_cylinder_at(bm_bronze, Matrix.Translation((x0 + 0.014, 0.0, zp)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                        strut_r * 1.75, strut_r * 1.65, 0.028, segs=14)
        add_cylinder_at(bm_bronze, Matrix.Translation((x1 - 0.012, 0.0, zp)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                        strut_r * 1.50, strut_r * 1.50, 0.024, segs=14)

    # 5. Central pyrotechnic hazard-striped separation cartridge box & safety-orange shear locks!
    box_x = 0.5 * (x0 + x1)
    add_box_at(bm_haz, Matrix.Translation((box_x, 0.0, 0.0)), (outboard_x * 0.62, w * 0.72, H * 0.24), bevel_w=0.005)
    add_box_at(bm_comp, Matrix.Translation((box_x, 0.0, hh * 0.34)), (outboard_x * 0.54, w * 0.48, H * 0.14), bevel_w=0.004)
    add_box_at(bm_comp, Matrix.Translation((box_x, 0.0, -hh * 0.34)), (outboard_x * 0.54, w * 0.48, H * 0.14), bevel_w=0.004)
    for sy in (-1.0, 1.0):
        add_box_at(bm_orange, Matrix.Translation((box_x, sy * w * 0.38, 0.0)), (outboard_x * 0.42, 0.018, H * 0.16), bevel_w=0.003)

    return [
        make_obj(f"{prefix}_Hull", bm_hull, mats["hull_white"], col, "box", 1.2),
        make_obj(f"{prefix}_Hazard", bm_haz, mats["pyro_hazard"], col, "box", 0.45),
        make_obj(f"{prefix}_Titanium", bm_ti, mats["titanium"], col, "box", 1.0),
        make_obj(f"{prefix}_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj(f"{prefix}_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj(f"{prefix}_Composite", bm_comp, mats["composite"], col, "box", 0.8),
        make_obj(f"{prefix}_Orange", bm_orange, mats["stripe_orange"], col, "box", 0.6),
    ]


def build_radial_decoupler(mats: dict, col: bpy.types.Collection):
    return _build_radial_separator("rdec_tt38k", 1.15, 0.220, n_pistons=2, mats=mats, col=col)


def build_radial_decoupler_heavy(mats: dict, col: bpy.types.Collection):
    return _build_radial_separator("rdec_tt70", 1.45, 0.340, n_pistons=3, mats=mats, col=col)


# ---------------------------------------------------------------------------
# 7: Clamp-O-Tron 1.25m Orbital Docking Port (NASA IDSS Inspired!)
# ---------------------------------------------------------------------------

def build_docking_port(mats: dict, col: bpy.types.Collection):
    H, R = 0.34, 0.625
    hh = H * 0.5
    bm_hull, bm_ti, bm_ti_dark = bmesh.new(), bmesh.new(), bmesh.new()
    bm_bronze, bm_comp, bm_yel, bm_glass, bm_led = [bmesh.new() for _ in range(5)]

    # Bottom bolted Marman flange flush at Z = -hh
    add_collar_ring(bm_ti_dark, R, R * 0.72, -hh, -hh + 0.048, segs=64, bevel=0.005)
    add_bolt_ring(bm_ti, R + 0.004, -hh + 0.024, 24, bolt_r=0.006, bolt_h=0.009, radial_out=True)

    # Tapered glossy white aerospace outer docking cone (PAW paintable!)
    cone_prof = [
        (R * 0.995, -hh + 0.044),
        (R * 0.975, -hh + 0.12),
        (0.515, hh - 0.085),
        (0.495, hh - 0.055),
    ]
    add_lathe_profile(bm_hull, cone_prof, segs=64, cap_bottom=True, cap_top=True)

    # Machined brushed-titanium top IDSS hard-capture mating ring flush at Z = +hh!
    add_collar_ring(bm_ti, 0.505, 0.385, hh - 0.062, hh, segs=64, bevel=0.006)
    add_collar_ring(bm_bronze, 0.518, 0.490, hh - 0.072, hh - 0.048, segs=64, bevel=0.003)
    # Recessed dark silicone pressure seal gasket ring
    add_collar_ring(bm_comp, 0.465, 0.425, hh - 0.008, hh + 0.001, segs=56, bevel=0.002)

    # 3 iconic NASA IDSS inward-angled titanium alignment petals (120 degrees apart)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.radians(30.0)
        fr = surface_frame(a, 0.378, hh - 0.036, -0.35)
        add_box_at(bm_ti_dark, fr, (0.20, 0.062, 0.022), bevel_w=0.004)
        add_box_at(bm_yel, fr @ Matrix.Translation((0.0, 0.015, 0.012)), (0.14, 0.018, 0.006), bevel_w=0.002)

    # 6 yellow mechanical hard-capture hooks around inner docking tunnel
    for k in range(6):
        a = k * (math.pi / 3.0)
        fr = surface_frame(a, 0.415, hh - 0.032, 0.0)
        add_box_at(bm_yel, fr, (0.042, 0.034, 0.022), bevel_w=0.003)

    # Pressurized circular inner transfer hatch + reflective glass viewport + 4 cyan laser alignment LEDs
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, hh - 0.068)), 0.388, 0.388, 0.032, segs=48)
    add_collar_ring(bm_ti, 0.145, 0.112, hh - 0.056, hh - 0.036, segs=32, bevel=0.003)
    add_cylinder_at(bm_glass, Matrix.Translation((0, 0, hh - 0.044)), 0.116, 0.116, 0.010, segs=32)
    # Recessed hatch locking wheel bar
    add_box_at(bm_bronze, Matrix.Translation((0.22, 0.0, hh - 0.046)), (0.08, 0.028, 0.018), bevel_w=0.003)
    for k in range(4):
        a = k * (math.pi * 0.5)
        pos = Vector((math.cos(a) * 0.545, math.sin(a) * 0.545, hh - 0.095))
        fr = surface_frame(a, 0.545, hh - 0.095, -0.30)
        add_box_at(bm_comp, fr, (0.055, 0.038, 0.024), bevel_w=0.003)
        add_box_at(bm_led, fr @ Matrix.Translation((0, 0, 0.013)), (0.032, 0.012, 0.006), bevel_w=0.001)

    return [
        make_obj("dock_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8, cyl_wraps=2.0),
        make_obj("dock_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("dock_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("dock_Bronze", bm_bronze, mats["bronze"], col, "box", 0.9),
        make_obj("dock_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj("dock_Yellow", bm_yel, mats["yellow_hazard"], col, "box", 0.8),
        make_obj("dock_Glass", bm_glass, mats["glass"], col, "box", 0.6),
        make_obj("dock_CyanLED", bm_led, mats["cyan_led"], col, "box", 0.5),
    ]


# ---------------------------------------------------------------------------
# 8: AE-FF2 1.875m Payload Fairing Base
# ---------------------------------------------------------------------------

def build_fairing_base(mats: dict, col: bpy.types.Collection):
    H, R = 0.46, 0.940
    hh = H * 0.5
    bm_hull, bm_haz, bm_ti, bm_ti_dark = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    bm_bronze, bm_comp, bm_orange = bmesh.new(), bmesh.new(), bmesh.new()

    # Heavy bottom Marman thrust flange flush at Z = -hh
    add_collar_ring(bm_ti_dark, R, R * 0.78, -hh, -hh + 0.058, segs=64, bevel=0.006)
    add_bolt_ring(bm_ti, R + 0.006, -hh + 0.029, 36, bolt_r=0.008, bolt_h=0.011, radial_out=True)

    # White ceramic outer fairing base shroud (PAW paintable!)
    add_collar_ring(bm_hull, R * 1.002, R * 0.88, -hh + 0.054, hh - 0.095, segs=64, bevel=0.005)
    # Recessed upper pyrotechnic fairing-jettison chevron track + safety-orange release rim!
    add_collar_ring(bm_haz, R * 1.008, R * 0.91, hh - 0.098, hh - 0.026, segs=64, bevel=0.004)
    add_collar_ring(bm_orange, R * 1.012, R * 0.94, hh - 0.028, hh - 0.008, segs=64, bevel=0.003)
    # Top lip flush at Z = +hh for the procedural fairing shell seat!
    add_collar_ring(bm_ti_dark, R * 0.995, R * 0.89, hh - 0.012, hh, segs=64, bevel=0.003)

    # 12 external fairing acoustic latch hooks around perimeter
    for i in range(12):
        a = i * (2.0 * math.pi / 12.0)
        fr = surface_frame(a, R + 0.016, hh - 0.08, 0.0)
        add_box_at(bm_ti, fr, (0.068, 0.14, 0.032), bevel_w=0.004)
        add_box_at(bm_bronze, fr @ Matrix.Translation((0, 0.05, 0.016)), (0.044, 0.032, 0.012), bevel_w=0.002)

    # Stepped conical inner Payload Attach Fitting (PAF) cone + 12 stiffening ribs + golden satellite clamp!
    paf_prof = [
        (R * 0.89, -hh + 0.04),
        (R * 0.82, -hh + 0.14),
        (R * 0.62, hh - 0.05),
        (R * 0.56, hh),
    ]
    add_lathe_profile(bm_ti_dark, paf_prof, segs=64, cap_bottom=True, cap_top=True)
    add_collar_ring(bm_bronze, R * 0.60, R * 0.48, hh - 0.038, hh, segs=48, bevel=0.004)
    add_cylinder_at(bm_comp, Matrix.Translation((0, 0, hh - 0.04)), R * 0.46, R * 0.46, 0.06, segs=36)
    for i in range(12):
        a = i * (2.0 * math.pi / 12.0) + math.pi / 12.0
        add_strut_between(bm_ti,
                          Vector((math.cos(a) * R * 0.86, math.sin(a) * R * 0.86, -hh + 0.09)),
                          Vector((math.cos(a) * R * 0.60, math.sin(a) * R * 0.60, hh - 0.03)), 0.018, 0.014, segs=8)

    return [
        make_obj("fair_Hull", bm_hull, mats["hull_white"], col, "cyl", 2.0, cyl_wraps=3.0),
        make_obj("fair_Hazard", bm_haz, mats["pyro_hazard"], col, "band", cyl_wraps=3.0, z_uv_range=(hh - 0.098, hh - 0.026)),
        make_obj("fair_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("fair_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 1.4),
        make_obj("fair_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("fair_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("fair_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.2),
    ]


# ---------------------------------------------------------------------------
# 9-11: Photorealistic AVCOAT / PICA-X Ablative Capsule Heat Shields (3 Sizes!)
# ---------------------------------------------------------------------------

def _build_heat_shield(prefix: str, H: float, r_mate: float, r_max: float, n_bolts: int,
                       mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """
    Authentic Apollo / NASA Orion / SpaceX Dragon blunt-body convex PICA-X Ablative Heat Shield.
    - Top Marman mounting collar sits flush at Z = +H/2 with exact radius `r_mate`.
    - Convex PICA-X tiled ablator dome sweeps smoothly down to exact Z = -H/2.
    - Heavy beveled dark-titanium thermal lip & bolted retention flange slightly overhangs (`r_max`)
      to shield the capsule sidewall from reentry plasma!
    """
    hh = H * 0.5
    segs = 64 if r_mate >= 0.60 else 48
    bm_pica, bm_ti, bm_ti_dark, bm_bronze, bm_orange, bm_comp = [bmesh.new() for _ in range(6)]

    # 1. Upper capsule Marman mating collar flush at Z = +hh (exact radius r_mate)
    top_flange_h = H * 0.28
    add_collar_ring(bm_ti_dark, r_mate, r_mate * 0.68, hh - top_flange_h, hh, segs=segs, bevel=0.004)
    add_collar_ring(bm_bronze, r_mate * 0.96, r_mate * 0.72, hh - top_flange_h * 0.65, hh - 0.001, segs=segs, bevel=0.003)
    # Recessed internal thermal backing honeycomb plate
    add_cylinder_at(bm_comp, Matrix.Translation((0, 0, hh - top_flange_h * 0.55)),
                    r_mate * 0.74, r_mate * 0.74, top_flange_h * 0.80, segs=segs)

    # 2. Heavy beveled dark-titanium perimeter compression shoulder & safety-orange jettison strip
    z_lip_top = hh - top_flange_h * 0.65
    z_lip_bot = -hh + H * 0.36
    shoulder_prof = [
        (r_max * 0.965, z_lip_bot),
        (r_max, z_lip_bot + 0.016),
        (r_max, z_lip_top - 0.014),
        (r_mate * 1.006, z_lip_top + 0.004),
    ]
    add_lathe_profile(bm_ti_dark, shoulder_prof, segs=segs, cap_bottom=False, cap_top=True)
    # Crisp thin safety-orange pyrotechnic heat-shield jettison line right below capsule seam
    add_collar_ring(bm_orange, r_max + 0.003, r_max - 0.012, z_lip_top - 0.022, z_lip_top - 0.006, segs=segs, bevel=0.002)
    # Radial titanium retention bolts + 6 forged tie-down lugs around the thermal rim
    add_bolt_ring(bm_ti, r_max + 0.002, 0.5 * (z_lip_bot + z_lip_top - 0.018), n_bolts,
                  bolt_r=max(0.005, r_mate * 0.009), bolt_h=0.008, radial_out=True)
    n_lugs = 6 if r_mate >= 0.60 else 4
    for i in range(n_lugs):
        a = i * (2.0 * math.pi / n_lugs)
        fr = surface_frame(a, r_max + 0.005, 0.5 * (z_lip_bot + z_lip_top), 0.0)
        add_box_at(bm_ti, fr, (max(0.036, r_mate * 0.075), max(0.042, H * 0.24), max(0.016, r_mate * 0.024)), bevel_w=0.003)

    # 3. Sculpted convex spherical-cap PICA-X / AVCOAT ablative thermal dome reaching Z = -hh!
    dome_steps = 14
    dome_prof = []
    # Profile runs bottom-center (Z=-hh) outward to outer bevel lip (Z=z_lip_bot + 0.012)
    # Reverse order? Remember add_lathe_profile: outer normal points RIGHT of increasing index!
    # Going from outer rim (r_max*0.97, z_lip_bot) INWARD to center (0.012, -hh): dr < 0, dz < 0 -> right-hand normal points DOWN-OUT (-Z, +R)!
    for i in range(dome_steps + 1):
        t = i / dome_steps  # 0 at outer rim -> 1 at center apex
        rad_f = 1.0 - t
        rr = max(r_max * 0.975 * rad_f, 0.010)
        # Authentic shallow spherical-cap blunt-body reentry profile (smoothly tangent at center)
        sag = (z_lip_bot - (-hh)) * (1.0 - rad_f * rad_f)
        zz = z_lip_bot - sag
        dome_prof.append((rr, zz))
    # Add a subtle inner top cap for watertightness, then build the convex dome
    add_lathe_profile(bm_pica, dome_prof, segs=segs, cap_bottom=False, cap_top=True)

    # Subtle machined bronze center thermal-sensor plug flush at the stagnation apex (Z = -hh)
    add_cylinder_at(bm_bronze, Matrix.Translation((0, 0, -hh + 0.006)),
                    max(0.026, r_mate * 0.065), max(0.032, r_mate * 0.075), 0.012, segs=20)

    return [
        make_obj(f"{prefix}_PICA", bm_pica, mats["pica_shield"], col, "polar", polar_r=r_max * 0.98),
        make_obj(f"{prefix}_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj(f"{prefix}_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 1.2),
        make_obj(f"{prefix}_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj(f"{prefix}_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.0),
        make_obj(f"{prefix}_Composite", bm_comp, mats["composite"], col, "box", 0.9),
    ]


def build_heat_shield_micro(mats: dict, col: bpy.types.Collection):
    return _build_heat_shield("hs_062", 0.18, 0.340, 0.355, n_bolts=16, mats=mats, col=col)


def build_heat_shield(mats: dict, col: bpy.types.Collection):
    return _build_heat_shield("hs_125", 0.24, 0.625, 0.645, n_bolts=28, mats=mats, col=col)


def build_heat_shield_heavy(mats: dict, col: bpy.types.Collection):
    return _build_heat_shield("hs_188", 0.30, 0.940, 0.960, n_bolts=36, mats=mats, col=col)


# ---------------------------------------------------------------------------
# Bonus Icon-Only Display Props for Compound Links (`strut_connector` & `fuel_duct`)
# ---------------------------------------------------------------------------

def build_icon_strut(mats: dict, col: bpy.types.Collection):
    bm_ti, bm_ti_dark, bm_bronze = bmesh.new(), bmesh.new(), bmesh.new()
    p0, p1 = Vector((-0.55, 0.0, -0.35)), Vector((0.55, 0.0, 0.35))
    mid = Vector((0.0, 0.0, 0.0))
    add_strut_between(bm_ti_dark, p0, mid, 0.065, 0.065, segs=14)
    add_strut_between(bm_ti, mid, p1, 0.044, 0.044, segs=14)
    for ep in (p0, p1):
        add_box_at(bm_ti_dark, Matrix.Translation(ep), (0.20, 0.18, 0.18), bevel_w=0.015)
        add_box_at(bm_bronze, Matrix.Translation(ep + Vector((0, 0, 0.04))), (0.12, 0.21, 0.07), bevel_w=0.008)
    return [
        make_obj("ic_strut_Ti", bm_ti, mats["titanium"], col, "box", 0.8),
        make_obj("ic_strut_TiDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.8),
        make_obj("ic_strut_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
    ]


def build_icon_fuel_duct(mats: dict, col: bpy.types.Collection):
    bm_yel, bm_ti_dark, bm_bronze = bmesh.new(), bmesh.new(), bmesh.new()
    p0, p1 = Vector((-0.55, 0.0, -0.32)), Vector((0.55, 0.0, 0.32))
    add_strut_between(bm_yel, p0, p1, 0.072, 0.072, segs=16)
    for frac in (0.25, 0.50, 0.75):
        pm = p0.lerp(p1, frac)
        add_strut_between(bm_ti_dark, pm - Vector((0.04, 0, 0.025)), pm + Vector((0.04, 0, 0.025)), 0.084, 0.084, segs=16)
    for ep in (p0, p1):
        add_box_at(bm_ti_dark, Matrix.Translation(ep), (0.22, 0.20, 0.20), bevel_w=0.015)
        add_box_at(bm_bronze, Matrix.Translation(ep), (0.14, 0.23, 0.12), bevel_w=0.008)
    return [
        make_obj("ic_duct_Yel", bm_yel, mats["yellow_hazard"], col, "box", 0.8),
        make_obj("ic_duct_TiDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.8),
        make_obj("ic_duct_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
    ]


# ---------------------------------------------------------------------------
# QA Audit, GLB Export, HDRI Icon Renderer & Live Showcase Presentation
# ---------------------------------------------------------------------------

def qa_check_part(part_id: str, objs: list[bpy.types.Object], expected_h: float, expected_r: float) -> dict:
    deps = bpy.context.evaluated_depsgraph_get()
    total_tris, total_verts = 0, 0
    min_b = Vector((1e9, 1e9, 1e9))
    max_b = Vector((-1e9, -1e9, -1e9))
    missing_uv = []
    for ob in objs:
        ev = ob.evaluated_get(deps)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        total_tris += len(me.loop_triangles)
        total_verts += len(me.vertices)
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
        "objects": len(objs),
        "tris": total_tris,
        "verts": total_verts,
        "x_range": [round(min_b.x, 3), round(max_b.x, 3)],
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "h_expected": expected_h,
        "h_actual": round(max_b.z - min_b.z, 3),
        "r_expected": expected_r,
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
    scene.view_settings.exposure = 0.25


def ensure_studio_lights():
    col = bpy.context.scene.collection
    lights = [
        ("KeyLight", "AREA", (6.0, -7.0, 8.0), (52, 0, 38), 1100.0, (1.0, 0.96, 0.90), 5.0),
        ("RimLight", "AREA", (-5.5, 6.5, 5.5), (62, 0, -142), 850.0, (0.78, 0.88, 1.0), 4.5),
        ("LowFill", "AREA", (0.0, -5.5, -3.5), (125, 0, 0), 380.0, (0.94, 0.90, 0.86), 4.0),
    ]
    created = []
    for name, ltype, loc, rot_deg, energy, color, sz in lights:
        ld = bpy.data.lights.new(name, type=ltype)
        ld.energy = energy
        ld.color = color
        if hasattr(ld, "size"):
            ld.size = sz
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        col.objects.link(lo)
        created.append(lo)
    return created


def render_part_icon(part_id: str, objs: list[bpy.types.Object], cam_ob: bpy.types.Object, tilt_under: bool = False):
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
    radius = max(size.length * 0.5, 0.25)

    # Tilt slightly upward for heat shields so the golden-brown PICA-X tiled dome reads heroically in the icon!
    az = math.radians(-34.0)
    el = math.radians(-26.0 if tilt_under else 24.0)
    dist = radius * 2.75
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


def run_live_pipeline(showcase_out: str) -> dict:
    clear_scene()
    setup_hdri_world()
    mats = build_material_library()
    ensure_studio_lights()

    cam_d = bpy.data.cameras.new("StudioCam")
    cam_ob = bpy.data.objects.new("StudioCam", cam_d)
    bpy.context.scene.collection.objects.link(cam_ob)

    # All 11 real GLB parts + layout positions for studio presentation
    specs = [
        ("decoupler_micro",        build_decoupler_micro,        0.26, 0.340, (-5.20, 1.35, 0.13),  False),
        ("decoupler",              build_decoupler,              0.36, 0.625, (-3.65, 1.35, 0.18),  False),
        ("decoupler_heavy",        build_decoupler_heavy,        0.42, 0.940, (-1.45, 1.35, 0.21),  False),
        ("decoupler_super",        build_decoupler_super,        0.48, 1.300, (1.40,  1.35, 0.24),  False),
        ("docking_port",           build_docking_port,           0.34, 0.625, (4.05,  1.35, 0.17),  False),
        ("fairing_base",           build_fairing_base,           0.46, 0.940, (-4.15, -1.65, 0.23), False),
        ("radial_decoupler",       build_radial_decoupler,       1.15, 0.220, (-2.10, -1.65, 0.58), False),
        ("radial_decoupler_heavy", build_radial_decoupler_heavy, 1.45, 0.340, (-0.75, -1.65, 0.73), False),
        ("heat_shield_micro",      build_heat_shield_micro,      0.18, 0.355, (0.65,  -1.65, 0.42), True),
        ("heat_shield",            build_heat_shield,            0.24, 0.645, (2.15,  -1.65, 0.68), True),
        ("heat_shield_heavy",      build_heat_shield_heavy,      0.30, 0.960, (4.25,  -1.65, 0.98), True),
    ]

    qa_results = []
    built_groups = []
    for pid, builder, exp_h, exp_r, showcase_loc, tilt_under in specs:
        col = bpy.data.collections.new(f"Col_{pid}")
        bpy.context.scene.collection.children.link(col)
        objs = builder(mats, col)
        qa = qa_check_part(pid, objs, exp_h, exp_r)
        qa["glb_kb"] = export_part_glb(pid, objs)
        qa_results.append(qa)

        # Render isolated 256x256 transparent HDRI icon at origin
        for prev_objs, _ in built_groups:
            for po in prev_objs:
                po.hide_render = True
        render_part_icon(pid, objs, cam_ob, tilt_under=tilt_under)
        for prev_objs, _ in built_groups:
            for po in prev_objs:
                po.hide_render = False
        built_groups.append((objs, (showcase_loc, tilt_under)))

    # Render dedicated crisp 3D icons for compound links (`strut_connector` & `fuel_duct`)!
    for prev_objs, _ in built_groups:
        for po in prev_objs:
            po.hide_render = True
    for ic_id, ic_builder in [("strut_connector", build_icon_strut), ("fuel_duct", build_icon_fuel_duct)]:
        col = bpy.data.collections.new(f"Col_icon_{ic_id}")
        bpy.context.scene.collection.children.link(col)
        ic_objs = ic_builder(mats, col)
        render_part_icon(ic_id, ic_objs, cam_ob, tilt_under=False)
        for o in ic_objs:
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(col)
    for prev_objs, _ in built_groups:
        for po in prev_objs:
            po.hide_render = False

    # Arrange ALL 11 connectors & heat shields on a studio bench (tilt heat shields up slightly so PICA tiles shine!)
    bm_floor = bmesh.new()
    add_box_at(bm_floor, Matrix.Translation((0.2, -0.3, -0.05)), (14.5, 6.2, 0.10), bevel_w=0.01)
    bench_mat = make_solid_mat("M_StudioBench", (0.14, 0.16, 0.19), metallic=0.55, rough=0.32)
    make_obj("StudioBench", bm_floor, bench_mat, bpy.context.scene.collection, "box", 4.0)

    for objs, (loc, is_hs) in built_groups:
        for ob in objs:
            ob.location = Vector(loc)
            if is_hs:
                # Stand the heat shields upright tilted toward camera so the gorgeous PICA-X hexagonal tiles face the lens!
                ob.rotation_euler = (math.radians(-64.0), 0.0, math.radians(14.0))

    cam_ob.location = Vector((-0.05, -12.6, 4.45))
    cam_ob.rotation_euler = (Vector((-0.05, -0.15, 0.42)) - cam_ob.location).to_track_quat("-Z", "Y").to_euler()
    cam_ob.data.lens = 42.0
    configure_eevee(1600, 900, transparent=False)
    bpy.context.scene.camera = cam_ob
    bpy.context.scene.render.filepath = showcase_out
    bpy.ops.render.render(write_still=True)

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    return {"qa": qa_results, "blend": BLEND_OUT, "showcase": showcase_out}
