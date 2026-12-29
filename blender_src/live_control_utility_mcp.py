#!/usr/bin/env python3
"""
Final Batch — Photorealistic Control, Utility & Structural Support Hardware
Built LIVE in Blender 5.3 via Blender MCP (`localhost:9876`) — Completing 100% of Sky's Part Catalog!

Builds & exports ALL 10 remaining GLBs (`export_image_format='NONE'` shared-VRAM 2K PBR) + 10 HDRI icons:
  1. reaction_wheel   (H=0.44, R=0.625) — Exposed CMG Gold Flywheel & Stator SAS Module
  2. rcs_block        (H=0.28, X=[-0.025..0.17]) — RV-105 Quad Hypergolic Vernier Thruster Pod
  3. battery_bank     (H=0.42, X=[-0.025..0.185]) — Z-400 Orbital Li-Ion Battery Pack w/ Charge LEDs
  4. solar_panel      (SolarHousing -> SolarWing at (0.14,0,0), X_max=1.84) — OX-4L Folding Solar Array
  5. solar_gigantor   (PartSolarGigantor -> SolarWing at (0.22,0,0), X_max=4.46) — Gigantor XL ISS Wing
  6. science_dish     (H=0.65, X=[-0.025..0.82]) — Communotron HG-55 High-Gain Cassegrain Dish
  7. rtg_generator    (H=0.82, X=[-0.025..0.38]) — PB-NUK Finned MMRTG Radioisotope Generator
  8. science_lab      (H=1.10, R=0.625) — SC-9001 Science Jr. Pressurized Materials Bay w/ Glass Windows
  9. girder_truss     (H=1.80, R=0.625) — ISS Modular Octagonal Space-Frame Lattice Truss
 10. launch_clamp     (H=3.20, X=[-0.03..1.70], Z=[-2.94..0.35]) — TT18-A LC-39A Umbilical Gantry Clamp
"""

import os
import math
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
SOLAR_TEX = os.path.join(PROJECT_DIR, "assets", "textures", "T_SolarCell_Albedo.png")
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ICONS_DIR = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
HDRI_PATH = os.path.join(PROJECT_DIR, "assets", "textures", "hdri", "aircraft_workshop_01_2k.hdr")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_control_utility.blend")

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
    world = bpy.data.worlds.new("SkyUtilityStudioWorld")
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


def make_solar_mat() -> bpy.types.Material:
    mat = bpy.data.materials.new("M_Cap_Dark_SolarCell")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    img = load_img(SOLAR_TEX, False)
    if img is not None:
        tc = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = (2.8, 2.8, 1.0)
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])
        nt.links.new(mp.outputs["Vector"], tex.inputs["Vector"])
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (0.04, 0.14, 0.36, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.45
    bsdf.inputs["Roughness"].default_value = 0.14
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.95
        bsdf.inputs["Coat Roughness"].default_value = 0.04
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
        "nozzle_dark": make_pbr_mat(
            "M_Cap_Dark_NozzleNiobium", "T_Eng_NozzleBell_2K",
            tint=(0.76, 0.80, 0.88, 1.0), metallic_mul=1.0, rough_mul=0.84,
            normal_strength=1.15, coat=0.20, coat_rough=0.16, aniso=0.55
        ),
        "solar": make_solar_mat(),
        "glass": make_solid_mat("M_Cap_Glass_Quartz", (0.28, 0.54, 0.78), metallic=0.22, rough=0.018, coat=1.0, alpha=0.20),
        "stripe_orange": make_solid_mat("M_Cap_Dark_SafetyOrange", (0.94, 0.30, 0.05), metallic=0.06, rough=0.32, coat=0.58),
        "gantry_red": make_solid_mat("M_Cap_Dark_GantryRed", (0.52, 0.048, 0.032), metallic=0.22, rough=0.36, coat=0.45),
        "yellow_hazard": make_solid_mat("M_Cap_Dark_YellowHandrail", (0.94, 0.68, 0.08), metallic=0.08, rough=0.32, coat=0.58),
        "cyan_led": make_solid_mat("M_Cap_Dark_CyanLED", (0.14, 0.92, 1.0), metallic=0.0, rough=0.12, emission=(0.16, 0.94, 1.0), emission_strength=4.5),
        "amber_glow": make_solid_mat("M_Cap_Dark_AmberGlow", (1.0, 0.44, 0.08), metallic=0.0, rough=0.16, emission=(1.0, 0.46, 0.10), emission_strength=5.2),
        "green_led": make_solid_mat("M_Cap_Dark_GreenLED", (0.18, 0.96, 0.42), metallic=0.0, rough=0.12, emission=(0.22, 1.0, 0.46), emission_strength=4.2),
    }


# ---------------------------------------------------------------------------
# BMesh Precision Helpers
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
                      segs: int = 56, cap_bottom: bool = True, cap_top: bool = True,
                      center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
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
                    z_bot: float, z_top: float, segs: int = 56, bevel: float = 0.005,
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
                  bolt_r: float = 0.007, bolt_h: float = 0.010, radial_out: bool = True,
                  center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    for i in range(count):
        a = 2.0 * math.pi * i / count
        pos = Vector((cx + math.cos(a) * radius, cy + math.sin(a) * radius, z))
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


# ---------------------------------------------------------------------------
# 1. Inline Reaction Wheel SAS (H=0.44, R=0.625, Z=[-0.22, +0.22])
# ---------------------------------------------------------------------------

def build_reaction_wheel(mats: dict, col: bpy.types.Collection):
    H, R = 0.44, 0.625
    hh = H * 0.5
    bm_hull, bm_ti, bm_ti_dark = bmesh.new(), bmesh.new(), bmesh.new()
    bm_bronze, bm_copper, bm_comp, bm_led = [bmesh.new() for _ in range(4)]

    # Top & bottom bolted Marman flanges flush at Z = +-0.220
    for sgn in (-1.0, 1.0):
        ze = sgn * hh
        zi = sgn * (hh - 0.052)
        add_collar_ring(bm_ti_dark, R, R * 0.68, min(ze, zi), max(ze, zi), segs=64, bevel=0.005)
        add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, sgn * (hh - 0.036))), R * 0.72, R * 0.72, 0.06, segs=48)
        add_collar_ring(bm_hull, R * 0.996, R * 0.84, min(zi, sgn * (hh - 0.110)), max(zi, sgn * (hh - 0.110)), segs=64, bevel=0.004)
        add_bolt_ring(bm_ti, R + 0.004, 0.5 * (ze + zi), 24, bolt_r=0.006, bolt_h=0.009, radial_out=True)

    # Massive exposed golden-bronze gyro flywheel rotor spinning in the recessed open middle bay!
    add_collar_ring(bm_bronze, 0.555, 0.36, -0.095, 0.095, segs=64, bevel=0.012)
    add_collar_ring(bm_ti, 0.562, 0.52, -0.022, 0.022, segs=64, bevel=0.004)
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, 0.0)), 0.38, 0.38, 0.24, segs=36)

    # 4 heavy structural bridge pillars framing the exposed CMG flywheel + 4 copper stator coils + cyan SAS LEDs
    for i in range(4):
        a = i * math.pi * 0.5
        fr = surface_frame(a, R * 0.94, 0.0)
        add_box_at(bm_hull, fr, (0.22, 0.32, 0.09), bevel_w=0.008)
        add_box_at(bm_ti_dark, fr @ Matrix.Translation((0, 0, 0.042)), (0.14, 0.24, 0.026), bevel_w=0.004)
        add_box_at(bm_led, fr @ Matrix.Translation((0, 0, 0.056)), (0.075, 0.020, 0.008), bevel_w=0.002)
        # Brazed copper electromagnetic torque stator block nestled between pillars
        ac = a + math.pi * 0.25
        fc = surface_frame(ac, 0.565, 0.0)
        add_box_at(bm_copper, fc, (0.12, 0.14, 0.052), bevel_w=0.005)
        add_box_at(bm_comp, fc @ Matrix.Translation((0, 0, 0.026)), (0.06, 0.16, 0.022), bevel_w=0.003)

    return [
        make_obj("rw_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8, cyl_wraps=2.0),
        make_obj("rw_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("rw_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("rw_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.2),
        make_obj("rw_Copper", bm_copper, mats["copper"], col, "box", 0.9),
        make_obj("rw_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj("rw_CyanLED", bm_led, mats["cyan_led"], col, "box", 0.6),
    ]


# ---------------------------------------------------------------------------
# 2. RV-105 4-Way RCS Thruster Block (H=0.28, X=[-0.025..0.17])
# ---------------------------------------------------------------------------

def build_rcs_block(mats: dict, col: bpy.types.Collection):
    bm_hull, bm_ti, bm_ti_dark, bm_bronze, bm_noz = [bmesh.new() for _ in range(5)]

    # Curved-hugging mounting baseplate (X = -0.025..+0.028)
    add_box_at(bm_ti_dark, Matrix.Translation((0.002, 0.0, 0.0)), (0.054, 0.16, 0.22), bevel_w=0.008)
    # Sculpted domed glossy ceramic thermal pod body (PAW paintable!)
    add_cylinder_at(bm_hull, Matrix.Translation((0.070, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    0.095, 0.068, 0.115, segs=24)
    add_cylinder_at(bm_bronze, Matrix.Translation((0.042, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    0.098, 0.095, 0.022, segs=24)
    add_cylinder_at(bm_ti, Matrix.Translation((0.128, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    0.052, 0.036, 0.030, segs=20)

    # 4 precision hollow parabolic dark-niobium micro-thruster bells (+Z, -Z, +Y, -Y)
    dirs = [
        (Vector((0.092, 0.0,  0.098)), Matrix.Identity(4)),
        (Vector((0.092, 0.0, -0.098)), Matrix.Rotation(math.pi, 4, "X")),
        (Vector((0.092,  0.098, 0.0)), Matrix.Rotation(-math.pi * 0.5, 4, "X")),
        (Vector((0.092, -0.098, 0.0)), Matrix.Rotation( math.pi * 0.5, 4, "X")),
    ]
    for pos, rotm in dirs:
        m = Matrix.Translation(pos) @ rotm
        add_cylinder_at(bm_bronze, m @ Matrix.Translation((0, 0, -0.026)), 0.024, 0.022, 0.022, segs=16)
        add_cylinder_at(bm_noz, m @ Matrix.Translation((0, 0, 0.015)), 0.018, 0.036, 0.062, segs=18)
        add_cylinder_at(bm_ti_dark, m @ Matrix.Translation((0, 0, 0.044)), 0.031, 0.028, 0.010, segs=16)

    return [
        make_obj("rcs_Hull", bm_hull, mats["hull_white"], col, "box", 0.6),
        make_obj("rcs_Titanium", bm_ti, mats["titanium"], col, "box", 0.5),
        make_obj("rcs_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.5),
        make_obj("rcs_Bronze", bm_bronze, mats["bronze"], col, "box", 0.5),
        make_obj("rcs_Nozzles", bm_noz, mats["nozzle_dark"], col, "box", 0.5),
    ]


# ---------------------------------------------------------------------------
# 3. Z-400 Rechargeable Battery Pack (H=0.42, X=[-0.025..0.185])
# ---------------------------------------------------------------------------

def build_battery_bank(mats: dict, col: bpy.types.Collection):
    bm_hull, bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_haz, bm_led = [bmesh.new() for _ in range(7)]

    # Curved-hugging baseplate
    add_box_at(bm_ti_dark, Matrix.Translation((0.004, 0.0, 0.0)), (0.056, 0.22, 0.41), bevel_w=0.008)
    # Main armored battery casing (PAW paintable white ceramic shell + dark-composite cooling fins)
    add_box_at(bm_hull, Matrix.Translation((0.095, 0.0, 0.0)), (0.145, 0.20, 0.36), bevel_w=0.014)
    add_box_at(bm_haz, Matrix.Translation((0.102, 0.0, -0.105)), (0.148, 0.206, 0.056), bevel_w=0.004)
    # Cooling ribs along top/bottom ends + twin bronze high-current umbilical posts
    for sgn in (-1.0, 1.0):
        add_box_at(bm_comp, Matrix.Translation((0.088, 0.0, sgn * 0.192)), (0.13, 0.18, 0.032), bevel_w=0.005)
        add_cylinder_at(bm_bronze, Matrix.Translation((0.125, sgn * 0.055, 0.202)), 0.020, 0.018, 0.032, segs=14)
    # 4 recessed glowing green charge-status indicator bars on outboard face!
    add_box_at(bm_ti_dark, Matrix.Translation((0.168, 0.0, 0.055)), (0.018, 0.12, 0.15), bevel_w=0.003)
    for k in range(4):
        zl = 0.005 + k * 0.032
        add_box_at(bm_led, Matrix.Translation((0.178, 0.0, zl)), (0.008, 0.085, 0.014), bevel_w=0.002)
    # Protective brushed-titanium side bumper rails
    for sy in (-1.0, 1.0):
        add_box_at(bm_ti, Matrix.Translation((0.115, sy * 0.108, 0.0)), (0.032, 0.018, 0.34), bevel_w=0.004)

    return [
        make_obj("bat_Hull", bm_hull, mats["hull_white"], col, "box", 0.8),
        make_obj("bat_Titanium", bm_ti, mats["titanium"], col, "box", 0.6),
        make_obj("bat_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.6),
        make_obj("bat_Bronze", bm_bronze, mats["bronze"], col, "box", 0.5),
        make_obj("bat_Composite", bm_comp, mats["composite"], col, "box", 0.6),
        make_obj("bat_Hazard", bm_haz, mats["pyro_hazard"], col, "box", 0.35),
        make_obj("bat_LED", bm_led, mats["green_led"], col, "box", 0.4),
    ]


# ---------------------------------------------------------------------------
# 4-5. Folding Photovoltaic Solar Arrays (EXACT Housing -> SolarWing Hierarchy!)
# ---------------------------------------------------------------------------

def _build_solar_array(housing_name: str, H: float, pivot_x: float, wing_len: float,
                       wing_h: float, n_panels: int, twin_blanket: bool,
                       mats: dict, col: bpy.types.Collection):
    """
    Preserves EXACT Godot animation hierarchy:
      - Parent housing (`SolarHousing` / `PartSolarGigantor`) at (0,0,0)
      - Child `SolarWing` at local `(pivot_x, 0, 0)` extending strictly along +X `[0 .. wing_len]`
        so `SolarWing.scale.x` cleanly animates `0.06` (stowed inside box) -> `1.0` (deployed)!
    """
    # --- Fixed Stowage Housing & Rotary SADA Drive ---
    bm_h_hull, bm_h_tid, bm_h_ti, bm_h_br, bm_h_haz = [bmesh.new() for _ in range(5)]
    box_w = max(0.14, H * 0.24)
    # Curved-hugging baseplate
    add_box_at(bm_h_tid, Matrix.Translation((0.005, 0.0, 0.0)), (0.065, box_w * 1.10, H * 0.98), bevel_w=0.008)
    # Glossy white ceramic clamshell stowage canister (PAW paintable!)
    add_box_at(bm_h_hull, Matrix.Translation((pivot_x * 0.54, 0.0, 0.0)), (pivot_x * 0.88, box_w, H * 0.90), bevel_w=0.012)
    add_box_at(bm_h_haz, Matrix.Translation((pivot_x * 0.56, 0.0, H * 0.34)), (pivot_x * 0.92, box_w * 1.03, H * 0.11), bevel_w=0.004)
    # Golden-bronze SADA rotary tracking drum at (pivot_x, 0, 0)
    add_cylinder_at(bm_h_br, Matrix.Translation((pivot_x - 0.015, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    box_w * 0.42, box_w * 0.38, 0.065, segs=20)
    add_cylinder_at(bm_h_ti, Matrix.Translation((pivot_x + 0.012, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"),
                    box_w * 0.28, box_w * 0.24, 0.035, segs=18)

    housing = make_multi_mat_obj(housing_name, [
        (bm_h_hull, mats["hull_white"], "box", 1.0),
        (bm_h_tid, mats["titanium_dark"], "box", 1.0),
        (bm_h_ti, mats["titanium"], "box", 0.9),
        (bm_h_br, mats["bronze"], "box", 0.8),
        (bm_h_haz, mats["pyro_hazard"], "box", 0.45),
    ], col)

    # --- Animated Child `SolarWing` Pivoted at EXACT (pivot_x, 0, 0) ---
    bm_w_sol, bm_w_tid, bm_w_ti, bm_w_br = [bmesh.new() for _ in range(4)]

    # Root deployment boom extending X = 0.00 -> wing_len
    add_strut_between(bm_w_ti, Vector((0.0, 0.0, 0.0)), Vector((wing_len, 0.0, 0.0)),
                      0.024 if twin_blanket else 0.016, 0.018 if twin_blanket else 0.012, segs=12)

    panel_start_x = 0.14 if twin_blanket else 0.09
    usable_len = wing_len - panel_start_x
    seg_len = usable_len / n_panels

    if twin_blanket:
        # ISS Gigantor XL: Twin parallel solar-blanket wings (+Z and -Z) flanking central lattice mast!
        mast_gap = 0.13
        blanket_h = (wing_h - mast_gap) * 0.5
        for p in range(n_panels):
            xc = panel_start_x + (p + 0.5) * seg_len
            # Spreader bar + titanium lattice cross-bracing
            add_box_at(bm_w_tid, Matrix.Translation((xc - seg_len * 0.5, 0.0, 0.0)), (0.036, 0.045, wing_h * 1.04), bevel_w=0.005)
            add_box_at(bm_w_br, Matrix.Translation((xc - seg_len * 0.5, 0.0, 0.0)), (0.045, 0.052, 0.06), bevel_w=0.004)
            for sgn in (-1.0, 1.0):
                zc = sgn * (mast_gap * 0.5 + blanket_h * 0.5)
                # Dark-titanium tension perimeter frame
                add_box_at(bm_w_tid, Matrix.Translation((xc, 0.0, zc)), (seg_len - 0.028, 0.018, blanket_h), bevel_w=0.003)
                # Glossy sapphire-blue photovoltaic cell blanket on BOTH faces (+Y & -Y)!
                add_box_at(bm_w_sol, Matrix.Translation((xc, 0.0, zc)), (seg_len - 0.068, 0.024, blanket_h - 0.045), bevel_w=0.001)
        # Outer tension cap bar
        add_box_at(bm_w_tid, Matrix.Translation((wing_len, 0.0, 0.0)), (0.042, 0.052, wing_h * 1.05), bevel_w=0.006)
    else:
        # OX-4L: Sleek 4-panel hinged folding photovoltaic wing!
        for p in range(n_panels):
            xc = panel_start_x + (p + 0.5) * seg_len
            add_box_at(bm_w_tid, Matrix.Translation((xc, 0.0, 0.0)), (seg_len - 0.022, 0.016, wing_h), bevel_w=0.003)
            add_box_at(bm_w_sol, Matrix.Translation((xc, 0.0, 0.0)), (seg_len - 0.054, 0.022, wing_h - 0.042), bevel_w=0.001)
            # Golden-bronze accordion hinge knuckles between panels
            if p > 0:
                xh = panel_start_x + p * seg_len
                for sgn in (-0.36, 0.36):
                    add_cylinder_at(bm_w_br, Matrix.Translation((xh, 0.0, sgn * wing_h)), 0.014, 0.014, 0.042, segs=12)

    wing = make_multi_mat_obj("SolarWing", [
        (bm_w_sol, mats["solar"], "box", 1.2 if twin_blanket else 0.75),
        (bm_w_tid, mats["titanium_dark"], "box", 1.0),
        (bm_w_ti, mats["titanium"], "box", 1.0),
        (bm_w_br, mats["bronze"], "box", 0.8),
    ], col)
    wing.location = Vector((pivot_x, 0.0, 0.0))
    wing.parent = housing
    return [housing, wing]


def build_solar_panel(mats: dict, col: bpy.types.Collection):
    return _build_solar_array("SolarHousing", H=0.56, pivot_x=0.14, wing_len=1.70, wing_h=0.46, n_panels=4, twin_blanket=False, mats=mats, col=col)


def build_solar_gigantor(mats: dict, col: bpy.types.Collection):
    return _build_solar_array("PartSolarGigantor", H=1.35, pivot_x=0.22, wing_len=4.24, wing_h=1.26, n_panels=6, twin_blanket=True, mats=mats, col=col)


# ---------------------------------------------------------------------------
# 6. Communotron HG-55 High-Gain Parabolic Dish (X=[-0.025..0.82])
# ---------------------------------------------------------------------------

def build_science_dish(mats: dict, col: bpy.types.Collection):
    bm_hull, bm_ti, bm_ti_dark, bm_bronze, bm_copper, bm_gold, bm_led = [bmesh.new() for _ in range(7)]

    # Curved-hugging base flange + rotary azimuth turret
    add_box_at(bm_ti_dark, Matrix.Translation((0.004, 0.0, 0.0)), (0.058, 0.22, 0.26), bevel_w=0.008)
    add_cylinder_at(bm_bronze, Matrix.Translation((0.065, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y"), 0.072, 0.062, 0.075, segs=20)
    # Articulated titanium support boom sweeping up-and-out to parabolic dish center
    p_base = Vector((0.09, 0.0, 0.0))
    p_elbow = Vector((0.32, 0.0, 0.06))
    p_dish = Vector((0.46, 0.0, 0.22))
    add_strut_between(bm_ti, p_base, p_elbow, 0.032, 0.028, segs=14)
    add_strut_between(bm_ti_dark, p_elbow, p_dish, 0.036, 0.032, segs=14)
    bmesh.ops.create_uvsphere(bm_bronze, u_segments=14, v_segments=10, radius=0.048, matrix=Matrix.Translation(p_elbow))

    # Parabolic reflector dish aimed upward-and-outward (+X, +Z at 42 deg!)
    dish_rot = Matrix.Translation(p_dish) @ Matrix.Rotation(math.radians(48.0), 4, "Y")
    # Lathe dish locally around +Z then transform via dish_rot!
    bm_d_tmp = bmesh.new()
    r_dish = 0.36
    prof_out = []
    for i in range(11):
        t = i / 10.0
        rr = 0.02 + (r_dish - 0.02) * t
        zz = 0.135 * (t * t)
        prof_out.append((rr, zz))
    # Build thick hollow dish shell
    prof_full = list(prof_out) + [(r_dish + 0.008, 0.145)] + [(r, z - 0.016) for r, z in reversed(prof_out)]
    add_lathe_profile(bm_d_tmp, prof_full, segs=44, cap_bottom=True, cap_top=True)
    for v in bm_d_tmp.verts:
        v.co = dish_rot @ v.co
    # Copy bm_d_tmp into bm_hull
    vmap = {v: bm_hull.verts.new(v.co) for v in bm_d_tmp.verts}
    for f in bm_d_tmp.faces:
        bm_hull.faces.new([vmap[v] for v in f.verts])
    bm_d_tmp.free()

    # Gold Kapton thermal backing hub + 8 radial titanium stiffening ribs following the parabolic back shell (ZERO front bleed-through!)
    add_cylinder_at(bm_gold, dish_rot @ Matrix.Translation((0, 0, -0.028)), 0.125, 0.095, 0.045, segs=24)
    for k in range(8):
        a = k * math.pi * 0.25
        ca, sa = math.cos(a), math.sin(a)
        p0 = dish_rot @ Vector((ca * 0.09, sa * 0.09, -0.026))
        p1 = dish_rot @ Vector((ca * (r_dish * 0.56), sa * (r_dish * 0.56), 0.135 * (0.56 ** 2) - 0.030))
        p2 = dish_rot @ Vector((ca * (r_dish - 0.02), sa * (r_dish - 0.02), 0.135 * (0.94 ** 2) - 0.024))
        add_strut_between(bm_ti_dark, p0, p1, 0.009, 0.008, segs=6)
        add_strut_between(bm_ti_dark, p1, p2, 0.008, 0.007, segs=6)

    # 3 sleek tripod feed-horn struts converging to brazed copper Cassegrain RF sub-reflector & cyan laser beacon!
    p_focus = dish_rot @ Vector((0.0, 0.0, 0.30))
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        p_rim = dish_rot @ Vector((math.cos(a) * (r_dish * 0.78), math.sin(a) * (r_dish * 0.78), 0.085))
        add_strut_between(bm_ti, p_rim, p_focus, 0.009, 0.007, segs=8)
    add_cylinder_at(bm_copper, dish_rot @ Matrix.Translation((0, 0, 0.295)), 0.056, 0.036, 0.055, segs=20)
    add_cylinder_at(bm_bronze, dish_rot @ Matrix.Translation((0, 0, 0.035)), 0.042, 0.028, 0.065, segs=18)
    add_cylinder_at(bm_led, dish_rot @ Matrix.Translation((0, 0, 0.330)), 0.020, 0.016, 0.018, segs=16)

    return [
        make_obj("dish_Hull", bm_hull, mats["hull_white"], col, "box", 0.9),
        make_obj("dish_Titanium", bm_ti, mats["titanium"], col, "box", 0.8),
        make_obj("dish_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.8),
        make_obj("dish_Bronze", bm_bronze, mats["bronze"], col, "box", 0.6),
        make_obj("dish_Copper", bm_copper, mats["copper"], col, "box", 0.5),
        make_obj("dish_GoldMLI", bm_gold, mats["gold_mli"], col, "box", 0.6),
        make_obj("dish_LED", bm_led, mats["cyan_led"], col, "box", 0.4),
    ]


# ---------------------------------------------------------------------------
# 7. PB-NUK Radioisotope RTG (H=0.82, X=[-0.025..0.38])
# ---------------------------------------------------------------------------

def build_rtg_generator(mats: dict, col: bpy.types.Collection):
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_yel, bm_amber = [bmesh.new() for _ in range(6)]
    cx = 0.175
    H = 0.82
    hh = H * 0.5

    # Curved-hugging base mounting bracket + twin pylon arms at X = 0.00 -> cx
    add_box_at(bm_ti_dark, Matrix.Translation((0.004, 0.0, 0.0)), (0.056, 0.14, 0.52), bevel_w=0.006)
    for sz in (-0.18, 0.18):
        add_strut_between(bm_ti, Vector((0.02, 0.0, sz)), Vector((cx - 0.06, 0.0, sz)), 0.022, 0.020, segs=10)

    # Central finned MMRTG dark-titanium radioisotope core cylinder (center at X = cx)
    add_cylinder_at(bm_ti_dark, Matrix.Translation((cx, 0.0, 0.0)), 0.088, 0.088, H * 0.86, segs=28)
    # Top & bottom machined bronze thermal caps + yellow nuclear hazard collar
    add_cylinder_at(bm_bronze, Matrix.Translation((cx, 0.0, hh - 0.032)), 0.095, 0.062, 0.064, segs=28)
    add_cylinder_at(bm_bronze, Matrix.Translation((cx, 0.0, -hh + 0.032)), 0.062, 0.095, 0.064, segs=28)
    add_collar_ring(bm_yel, 0.096, 0.082, hh - 0.125, hh - 0.072, segs=28, bevel=0.003, center_xy=(cx, 0.0))

    # 8 radial dark-composite/titanium heat-rejection radiator fins + subtle glowing warm-amber plutonium heat vents!
    for k in range(8):
        a = k * (math.pi * 0.25) + math.pi * 0.125
        m_fin = Matrix.Translation((cx + math.cos(a) * 0.125, math.sin(a) * 0.125, 0.0)) @ Matrix.Rotation(a, 4, "Z")
        add_box_at(bm_comp, m_fin, (0.115, 0.016, H * 0.72), bevel_w=0.003)
        add_box_at(bm_ti, m_fin @ Matrix.Translation((0.056, 0.0, 0.0)), (0.012, 0.022, H * 0.70), bevel_w=0.002)
        # Glowing warm-amber plutonium thermal vent strip deep between fins!
        m_gl = Matrix.Translation((cx + math.cos(a + math.pi * 0.125) * 0.090, math.sin(a + math.pi * 0.125) * 0.090, 0.0)) @ Matrix.Rotation(a + math.pi * 0.125, 4, "Z")
        add_box_at(bm_amber, m_gl, (0.008, 0.016, H * 0.42), bevel_w=0.002)

    return [
        make_obj("rtg_Titanium", bm_ti, mats["titanium"], col, "box", 0.7),
        make_obj("rtg_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 0.8),
        make_obj("rtg_Bronze", bm_bronze, mats["bronze"], col, "box", 0.6),
        make_obj("rtg_Composite", bm_comp, mats["composite"], col, "box", 0.7),
        make_obj("rtg_Yellow", bm_yel, mats["yellow_hazard"], col, "cyl", 0.6),
        make_obj("rtg_AmberGlow", bm_amber, mats["amber_glow"], col, "box", 0.4),
    ]


# ---------------------------------------------------------------------------
# 8. SC-9001 Science Jr. Orbital Materials Bay (H=1.10, R=0.625, Z=[-0.55, +0.55])
# ---------------------------------------------------------------------------

def build_science_lab(mats: dict, col: bpy.types.Collection):
    H, R = 1.10, 0.625
    hh = H * 0.5
    bm_hull, bm_ti, bm_ti_dark = bmesh.new(), bmesh.new(), bmesh.new()
    bm_bronze, bm_copper, bm_comp, bm_orange, bm_glass, bm_led = [bmesh.new() for _ in range(6)]

    # Exact top & bottom bolted Marman mating bulkheads flush at Z = +-0.550m
    for sgn in (-1.0, 1.0):
        ze = sgn * hh
        zi = sgn * (hh - 0.056)
        add_collar_ring(bm_ti_dark, R, R * 0.70, min(ze, zi), max(ze, zi), segs=64, bevel=0.005)
        add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, sgn * (hh - 0.042))), R * 0.76, R * 0.76, 0.07, segs=48)
        add_collar_ring(bm_bronze, R * 1.008, R * 0.88, min(zi, sgn * (hh - 0.082)), max(zi, sgn * (hh - 0.082)), segs=64, bevel=0.003)
        add_bolt_ring(bm_ti, R + 0.005, 0.5 * (ze + zi), 24, bolt_r=0.006, bolt_h=0.009, radial_out=True)

    # Pressurized white ceramic outer barrel with recessed side experiment bay core (PAW paintable!)
    add_collar_ring(bm_hull, R * 0.998, R * 0.78, hh - 0.24, hh - 0.078, segs=64, bevel=0.004)
    add_collar_ring(bm_hull, R * 0.998, R * 0.78, -hh + 0.078, -hh + 0.24, segs=64, bevel=0.004)
    # Recessed internal dark lab chassis cylinder (R=0.43) creating a 15cm deep recessed experiment chamber!
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, 0.0)), 0.43, 0.43, 0.68, segs=48)
    # Orange science module accent bands
    add_collar_ring(bm_orange, R * 1.004, R * 0.94, hh - 0.245, hh - 0.215, segs=64, bevel=0.002)
    add_collar_ring(bm_orange, R * 1.004, R * 0.94, -hh + 0.215, -hh + 0.245, segs=64, bevel=0.002)

    # 4 corner structural hull pillars seamlessly closing the cylindrical drum around the 2 glass bays!
    for a_corner in (math.radians(45.0), math.radians(135.0), math.radians(225.0), math.radians(315.0)):
        fc = surface_frame(a_corner, 0.545, 0.0)
        add_box_at(bm_hull, fc, (0.36, 0.65, 0.13), bevel_w=0.012)

    # 2 opposing solid hull sidewalls (+-Y) tucked cleanly flush inside R <= 0.620m + 2 panoramic glass bays (+-X)!
    for a_wall in (math.pi * 0.5, -math.pi * 0.5):
        fr = surface_frame(a_wall, 0.535, 0.0)
        add_box_at(bm_hull, fr, (0.50, 0.65, 0.155), bevel_w=0.014)
        add_box_at(bm_comp, fr @ Matrix.Translation((0, 0, 0.074)), (0.28, 0.38, 0.022), bevel_w=0.005)
        add_box_at(bm_bronze, fr @ Matrix.Translation((0, 0.12, 0.086)), (0.16, 0.038, 0.012), bevel_w=0.003)

    for a_bay in (0.0, math.pi):
        fr = surface_frame(a_bay, 0.530, 0.0)
        # Flush recessed titanium bay window bezel (outermost corners R = hypot(0.585, 0.19) = 0.615m < 0.625m!)
        for sgn in (-1.0, 1.0):
            add_box_at(bm_ti, fr @ Matrix.Translation((sgn * 0.195, 0.0, 0.038)), (0.052, 0.62, 0.055), bevel_w=0.005)
            add_box_at(bm_ti, fr @ Matrix.Translation((0.0, sgn * 0.290, 0.038)), (0.44, 0.052, 0.055), bevel_w=0.005)
        # Crystal clear armored observation window seated cleanly inside the bezel
        add_box_at(bm_glass, fr @ Matrix.Translation((0.0, 0.0, 0.048)), (0.34, 0.53, 0.012), bevel_w=0.002)
        # Internal spectroscopy experiment hardware standing VERTICALLY (rotated 90 deg X into local Y-up!) behind the glass!
        upright = Matrix.Rotation(math.pi * 0.5, 4, "X")
        add_cylinder_at(bm_bronze, fr @ Matrix.Translation((-0.075, -0.02, -0.045)) @ upright, 0.052, 0.052, 0.34, segs=18)
        add_cylinder_at(bm_copper, fr @ Matrix.Translation((0.082, 0.02, -0.045)) @ upright, 0.038, 0.038, 0.38, segs=16)
        add_box_at(bm_ti_dark, fr @ Matrix.Translation((0.0, -0.22, -0.045)), (0.32, 0.040, 0.10), bevel_w=0.004)
        add_box_at(bm_led, fr @ Matrix.Translation((0.0, 0.215, -0.018)), (0.26, 0.026, 0.016), bevel_w=0.002)
        add_box_at(bm_led, fr @ Matrix.Translation((-0.075, -0.02, 0.010)), (0.045, 0.045, 0.010), bevel_w=0.002)

    return [
        make_obj("lab_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8, cyl_wraps=2.0),
        make_obj("lab_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("lab_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 1.4),
        make_obj("lab_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("lab_Copper", bm_copper, mats["copper"], col, "cyl", 0.8),
        make_obj("lab_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj("lab_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.2),
        make_obj("lab_Glass", bm_glass, mats["glass"], col, "box", 0.8),
        make_obj("lab_CyanLED", bm_led, mats["cyan_led"], col, "box", 0.6),
    ]


# ---------------------------------------------------------------------------
# 9. Modular Octagonal Girder Truss (H=1.80, R=0.625, Z=[-0.90, +0.90])
# ---------------------------------------------------------------------------

def build_girder_truss(mats: dict, col: bpy.types.Collection):
    H, R = 1.80, 0.625
    hh = H * 0.5
    bm_ti, bm_ti_dark, bm_bronze, bm_comp = [bmesh.new() for _ in range(4)]

    # Exact top & bottom bolted Marman docking end-rings flush at Z = +-0.900m
    for sgn in (-1.0, 1.0):
        ze = sgn * hh
        zi = sgn * (hh - 0.068)
        add_collar_ring(bm_ti_dark, R, R * 0.72, min(ze, zi), max(ze, zi), segs=48, bevel=0.006)
        add_collar_ring(bm_bronze, R * 0.98, R * 0.78, min(zi, sgn * (hh - 0.095)), max(zi, sgn * (hh - 0.095)), segs=48, bevel=0.003)
        add_bolt_ring(bm_ti, R + 0.004, 0.5 * (ze + zi), 16, bolt_r=0.007, bolt_h=0.010, radial_out=True)

    # 8 corner tubular brushed-titanium longerons + 3 levels of X-braced diagonal lattice struts!
    r_truss = R * 0.87
    n_sides = 8
    n_bays = 3
    z_levels = [-hh + 0.068 + (H - 0.136) * (k / n_bays) for k in range(n_bays + 1)]

    for i in range(n_sides):
        a0 = i * (2.0 * math.pi / n_sides) + math.pi / n_sides
        a1 = (i + 1) * (2.0 * math.pi / n_sides) + math.pi / n_sides
        p_bot = Vector((math.cos(a0) * r_truss, math.sin(a0) * r_truss, z_levels[0]))
        p_top = Vector((math.cos(a0) * r_truss, math.sin(a0) * r_truss, z_levels[-1]))
        add_strut_between(bm_ti, p_bot, p_top, 0.032, 0.032, segs=12)

        for b in range(n_bays):
            z0, z1 = z_levels[b], z_levels[b + 1]
            c00 = Vector((math.cos(a0) * r_truss, math.sin(a0) * r_truss, z0))
            c10 = Vector((math.cos(a1) * r_truss, math.sin(a1) * r_truss, z0))
            c01 = Vector((math.cos(a0) * r_truss, math.sin(a0) * r_truss, z1))
            c11 = Vector((math.cos(a1) * r_truss, math.sin(a1) * r_truss, z1))
            # Horizontal ring tie & X-diagonals
            if b > 0:
                add_strut_between(bm_ti_dark, c00, c10, 0.022, 0.022, segs=10)
                add_cylinder_at(bm_bronze, Matrix.Translation(c00), 0.044, 0.044, 0.055, segs=12)
            add_strut_between(bm_ti_dark, c00, c11, 0.017, 0.017, segs=8)
            add_strut_between(bm_ti_dark, c10, c01, 0.017, 0.017, segs=8)

    # Central internal carbon-composite avionics cable conduit spine + 4 radial tie-spokes
    add_cylinder_at(bm_comp, Matrix.Translation((0, 0, 0.0)), 0.068, 0.068, H - 0.14, segs=16)
    for zm in (z_levels[1], z_levels[2]):
        add_cylinder_at(bm_bronze, Matrix.Translation((0, 0, zm)), 0.088, 0.088, 0.045, segs=16)
        for k in range(4):
            a = k * math.pi * 0.5 + math.pi / 8.0
            add_strut_between(bm_ti, Vector((0, 0, zm)), Vector((math.cos(a) * r_truss, math.sin(a) * r_truss, zm)), 0.016, 0.016, segs=8)

    return [
        make_obj("truss_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.6),
        make_obj("truss_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.2),
        make_obj("truss_Bronze", bm_bronze, mats["bronze"], col, "box", 0.9),
        make_obj("truss_Composite", bm_comp, mats["composite"], col, "cyl", 1.2),
    ]


# ---------------------------------------------------------------------------
# 10. TT18-A Launch Stability Umbilical Clamp (X=[-0.03..1.70], Z=[-2.94..0.35])
# ---------------------------------------------------------------------------

def build_launch_clamp(mats: dict, col: bpy.types.Collection):
    bm_red, bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_haz = [bmesh.new() for _ in range(6)]

    # 1. Forged rocket hold-down clamp jaws gripping hull at X = -0.03..+0.14!
    add_box_at(bm_ti_dark, Matrix.Translation((0.02, 0.0, 0.0)), (0.11, 0.30, 0.42), bevel_w=0.010)
    for sz in (-0.16, 0.16):
        add_box_at(bm_ti, Matrix.Translation((0.09, 0.0, sz)), (0.18, 0.34, 0.095), bevel_w=0.008)
        add_cylinder_at(bm_bronze, Matrix.Translation((0.15, 0.0, sz)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                        0.036, 0.036, 0.38, segs=16)

    # 2. Horizontal umbilical swing-arm bridge spanning X = 0.12 -> 1.38 + twin hydraulic hold-down rams
    add_box_at(bm_red, Matrix.Translation((0.76, 0.0, 0.06)), (1.24, 0.28, 0.22), bevel_w=0.010)
    add_box_at(bm_haz, Matrix.Translation((0.68, 0.0, 0.185)), (0.95, 0.30, 0.065), bevel_w=0.005)
    for sy in (-0.12, 0.12):
        add_strut_between(bm_ti, Vector((0.14, sy, -0.14)), Vector((1.28, sy, -0.62)), 0.036, 0.032, segs=12)
        add_strut_between(bm_comp, Vector((0.06, sy * 1.15, 0.24)), Vector((1.36, sy * 1.15, 0.24)), 0.026, 0.026, segs=10)

    # 3. Iconic LC-39A Red-Orange Open-Lattice Gantry Tower Column descending to Z = -2.94m!
    tx0, tx1 = 1.24, 1.66
    ty = 0.21
    z_top, z_bot = 0.34, -2.84
    corners_xy = [(tx0, -ty), (tx1, -ty), (tx1, ty), (tx0, ty)]
    for cx, cy in corners_xy:
        add_strut_between(bm_red, Vector((cx, cy, z_bot)), Vector((cx, cy, z_top)), 0.036, 0.036, segs=10)

    n_bays = 6
    z_lvls = [z_bot + (z_top - z_bot) * (k / n_bays) for k in range(n_bays + 1)]
    for b in range(n_bays):
        z0, z1 = z_lvls[b], z_lvls[b + 1]
        for ci in range(4):
            x0, y0 = corners_xy[ci]
            x1, y1 = corners_xy[(ci + 1) % 4]
            p00, p10 = Vector((x0, y0, z0)), Vector((x1, y1, z0))
            p01, p11 = Vector((x0, y0, z1)), Vector((x1, y1, z1))
            add_strut_between(bm_red, p00, p10, 0.024, 0.024, segs=8)
            add_strut_between(bm_red, p00, p11, 0.020, 0.020, segs=8)
            add_strut_between(bm_red, p10, p01, 0.020, 0.020, segs=8)
    # Heavy steel blast-pad anchor footplate at Z = -2.94..-2.82 + hazard collar!
    add_box_at(bm_ti_dark, Matrix.Translation((1.45, 0.0, -2.88)), (0.64, 0.56, 0.12), bevel_w=0.012)
    add_box_at(bm_haz, Matrix.Translation((1.45, 0.0, -2.78)), (0.50, 0.48, 0.08), bevel_w=0.006)
    add_box_at(bm_ti_dark, Matrix.Translation((1.45, 0.0, 0.34)), (0.48, 0.46, 0.05), bevel_w=0.006)

    return [
        make_obj("clamp_Red", bm_red, mats["gantry_red"], col, "box", 1.4),
        make_obj("clamp_Titanium", bm_ti, mats["titanium"], col, "box", 1.0),
        make_obj("clamp_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("clamp_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj("clamp_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("clamp_Hazard", bm_haz, mats["pyro_hazard"], col, "box", 0.55),
    ]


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


def render_part_icon(part_id: str, objs: list[bpy.types.Object], cam_ob: bpy.types.Object,
                     az_deg: float = -34.0, el_deg: float = 22.0, dist_mul: float = 2.95):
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


def run_live_pipeline() -> dict:
    clear_scene()
    setup_hdri_world(strength=1.25)
    mats = build_materials()
    ensure_studio_lights()

    cam_d = bpy.data.cameras.new("StudioCam")
    cam_ob = bpy.data.objects.new("StudioCam", cam_d)
    bpy.context.scene.collection.objects.link(cam_ob)

    specs = [
        ("reaction_wheel", build_reaction_wheel, -34.0, 24.0, 2.95),
        ("rcs_block",      build_rcs_block,       40.0, 20.0, 3.00),
        ("battery_bank",   build_battery_bank,    38.0, 18.0, 3.00),
        ("solar_panel",    build_solar_panel,     22.0, 18.0, 3.30),
        ("solar_gigantor", build_solar_gigantor,  20.0, 20.0, 3.30),
        ("science_dish",   build_science_dish,    34.0, 22.0, 3.05),
        ("rtg_generator",  build_rtg_generator,   34.0, 16.0, 3.15),
        ("science_lab",    build_science_lab,     36.0, 18.0, 2.95),
        ("girder_truss",   build_girder_truss,   -32.0, 18.0, 2.95),
        ("launch_clamp",   build_launch_clamp,    26.0, 14.0, 3.20),
    ]

    qa_results = []
    built_groups = []
    for pid, builder, az_d, el_d, dmul in specs:
        col = bpy.data.collections.new(f"Col_{pid}")
        bpy.context.scene.collection.children.link(col)
        objs = builder(mats, col)
        bpy.context.view_layer.update()
        qa = qa_check_part(pid, objs)
        if pid in ("solar_panel", "solar_gigantor"):
            assert "SolarWing" in qa["objects"], f"CRITICAL: {pid} missing exact SolarWing node: {qa['objects']}"
        qa["glb_kb"] = export_part_glb(pid, objs)
        qa_results.append(qa)

        for prev_objs in built_groups:
            for po in prev_objs:
                po.hide_render = True
        render_part_icon(pid, objs, cam_ob, az_deg=az_d, el_deg=el_d, dist_mul=dmul)
        for prev_objs in built_groups:
            for po in prev_objs:
                po.hide_render = False
        # Rename exported SolarWing (object + mesh) so next solar array claims exact "SolarWing"!
        for ob in objs:
            if ob.name == "SolarWing":
                ob.name = f"SolarWing_{pid}"
                if ob.data is not None:
                    ob.data.name = f"SolarWing_{pid}_mesh"
        built_groups.append(objs)

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    return {"qa": qa_results, "blend": BLEND_OUT}
