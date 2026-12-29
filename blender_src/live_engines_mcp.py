#!/usr/bin/env python3
"""
Live Blender 5.3 MCP Aerospace Rocket Engine & Solid Booster Sculptor for Skyward.

Shares the exact CC0 2K PBR texture pipeline & visual identity of our 6 Hero Capsules and
10 Fuel Tanks (`T_Cap_*_2K` + `T_Eng_NozzleBell_2K` + `T_Eng_CopperCoil_2K`), sculpted live
in Blender 5.3 with hollow parabolic regenerative bells, brazed copper chambers, scroll
turbopumps, hydraulic TVC gimbal actuators, braided propellant feedlines, F-1 exhaust
manifolds, NERVA nuclear thermal shielding, and segmented SLS/Ariane/Shuttle SRB boosters.

Sculpts ALL 10 existing Engines-category parts with exact PartCatalog bounds & Flight nozzle offsets:
  1. engine_spark   (48-7S 'Spark' Micro)       H=0.64, R_top=0.340, nozzle_y=-0.34
  2. engine_vacuum  (LV-909 'Terrier' Vacuum)   H=0.90, R_top=0.625, nozzle_y=-0.46
  3. engine_main    (LV-T45 'Swivel' Liquid)    H=1.30, R_top=0.625, nozzle_y=-0.66
  4. engine_nuclear (LV-N 'Nerv' Atomic)        H=2.40, R_top=0.625, nozzle_y=-1.22
  5. engine_poodle  (RE-L10 'Poodle' Twin)      H=1.10, R_top=0.940, nozzle_y=-0.58
  6. engine_heavy   (RE-M3 'Mainsail' Heavy)    H=1.80, R_top=0.940, nozzle_y=-0.92
  7. engine_cluster (S3 KS-25x4 'Mammoth')      H=2.20, R_top=1.300, nozzle_y=-1.12
  8. srb_booster    (RT-10 'Hammer' SRB)        H=3.25, R=0.320, cx=+0.44, nozzle=(0.44,-1.62,0)
  9. srb_heavy      (BACC 'Thumper' Heavy SRB)  H=4.60, R=0.380, cx=+0.50, nozzle=(0.50,-2.32,0)
 10. srb_kickback   (S1 'Kickback' Mega SRB)    H=6.40, R=0.440, cx=+0.56, nozzle=(0.56,-3.22,0)
"""

import os
import math
import json
import bpy
import bmesh
from mathutils import Vector, Matrix

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
HDRI_PATH = os.path.join(PROJECT_DIR, "assets", "textures", "hdri", "aircraft_workshop_01_2k.hdr")
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ICONS_DIR = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_engines.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene Cleanup, HDRI Lookdev & Shared Capsule/Tank/Engine 2K PBR Materials
# ---------------------------------------------------------------------------

def clear_scene_clean():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for col in list(bpy.data.collections):
        bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes):
        if me.users == 0:
            bpy.data.meshes.remove(me)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat)
    for cam in list(bpy.data.cameras):
        bpy.data.cameras.remove(cam)
    for lt in list(bpy.data.lights):
        bpy.data.lights.remove(lt)
    for ng in list(bpy.data.node_groups):
        if ng.name == "glTF Material Output":
            bpy.data.node_groups.remove(ng)


def setup_live_hdri_world(scene: bpy.types.Scene, strength: float = 1.20) -> bpy.types.World:
    world = bpy.data.worlds.get("SkywardWorkshopHDRI") or bpy.data.worlds.new("SkywardWorkshopHDRI")
    scene.world = world
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    out.location = (420, 0)
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.location = (180, 0)
    bg.inputs["Strength"].default_value = strength
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])

    if os.path.exists(HDRI_PATH):
        texcoord = nt.nodes.new("ShaderNodeTexCoord")
        texcoord.location = (-520, 0)
        mapping = nt.nodes.new("ShaderNodeMapping")
        mapping.location = (-320, 0)
        mapping.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(38.0))
        env = nt.nodes.new("ShaderNodeTexEnvironment")
        env.location = (-80, 0)
        env.image = bpy.data.images.load(HDRI_PATH, check_existing=True)
        nt.links.new(texcoord.outputs["Generated"], mapping.inputs["Vector"])
        nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
        nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    else:
        bg.inputs["Color"].default_value = (0.28, 0.34, 0.42, 1.0)

    scene.render.engine = "BLENDER_EEVEE"
    try:
        scene.eevee.use_raytracing = True
    except Exception:
        pass
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    scene.view_settings.exposure = -0.05
    return world


def _get_or_create_gltf_output_group():
    name = "glTF Material Output"
    if name in bpy.data.node_groups:
        return bpy.data.node_groups[name]
    ng = bpy.data.node_groups.new(name, "ShaderNodeTree")
    ng.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    gin = ng.nodes.new("NodeGroupInput")
    gin.location = (-200, 0)
    return ng


def _load_img(filename: str, colorspace: str) -> bpy.types.Image:
    path = os.path.join(TEX_DIR, filename)
    if not os.path.exists(path):
        raise FileNotFoundError(f"Missing 2K texture: {path}")
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    img.pack()
    return img


def make_pbr_tex_mat(name: str, prefix: str, tint=(1.0, 1.0, 1.0),
                     normal_strength: float = 0.90, rough_mult: float = 1.0,
                     metal_override=None, coat_weight: float = 0.0,
                     coat_rough: float = 0.12, anisotropic: float = 0.0,
                     uv_scale=(1.0, 1.0)) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (680, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (340, 0)
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    texcoord.location = (-960, 0)
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.location = (-750, 0)
    mapping.inputs["Scale"].default_value = (uv_scale[0], uv_scale[1], 1.0)
    nt.links.new(texcoord.outputs["UV"], mapping.inputs["Vector"])

    t_alb = nt.nodes.new("ShaderNodeTexImage")
    t_alb.location = (-440, 320)
    t_alb.image = _load_img(f"{prefix}_Albedo.png", "sRGB")
    nt.links.new(mapping.outputs["Vector"], t_alb.inputs["Vector"])

    if tint != (1.0, 1.0, 1.0):
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.location = (-80, 320)
        mix.inputs["Factor"].default_value = 1.0
        mix.inputs["B"].default_value = (tint[0], tint[1], tint[2], 1.0)
        nt.links.new(t_alb.outputs["Color"], mix.inputs["A"])
        nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    else:
        nt.links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])

    t_orm = nt.nodes.new("ShaderNodeTexImage")
    t_orm.location = (-440, 0)
    t_orm.image = _load_img(f"{prefix}_ORM.png", "Non-Color")
    nt.links.new(mapping.outputs["Vector"], t_orm.inputs["Vector"])

    sep = nt.nodes.new("ShaderNodeSeparateColor")
    sep.location = (-120, 0)
    nt.links.new(t_orm.outputs["Color"], sep.inputs["Color"])

    if abs(rough_mult - 1.0) > 1e-3:
        m_r = nt.nodes.new("ShaderNodeMath")
        m_r.operation = "MULTIPLY"
        m_r.use_clamp = True
        m_r.location = (80, -40)
        m_r.inputs[1].default_value = rough_mult
        nt.links.new(sep.outputs["Green"], m_r.inputs[0])
        nt.links.new(m_r.outputs["Value"], bsdf.inputs["Roughness"])
    else:
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])

    if metal_override is not None:
        bsdf.inputs["Metallic"].default_value = float(metal_override)
    else:
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    gltf_out = nt.nodes.new("ShaderNodeGroup")
    gltf_out.node_tree = _get_or_create_gltf_output_group()
    gltf_out.location = (340, -280)
    nt.links.new(sep.outputs["Red"], gltf_out.inputs["Occlusion"])

    t_nrm = nt.nodes.new("ShaderNodeTexImage")
    t_nrm.location = (-440, -320)
    t_nrm.image = _load_img(f"{prefix}_Normal.png", "Non-Color")
    nt.links.new(mapping.outputs["Vector"], t_nrm.inputs["Vector"])

    nrm = nt.nodes.new("ShaderNodeNormalMap")
    nrm.location = (-60, -320)
    nrm.inputs["Strength"].default_value = normal_strength
    nt.links.new(t_nrm.outputs["Color"], nrm.inputs["Color"])
    nt.links.new(nrm.outputs["Normal"], bsdf.inputs["Normal"])

    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = coat_rough
    if "Anisotropic" in bsdf.inputs:
        bsdf.inputs["Anisotropic"].default_value = anisotropic
    return mat


def make_solid_mat(name: str, color, metallic: float = 0.0, roughness: float = 0.35,
                   coat_weight: float = 0.0, coat_rough: float = 0.08,
                   emission=None, emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = coat_rough
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def build_materials() -> dict:
    return {
        # PAW-paintable glossy white ceramic shroud / SRB casing
        "hull_white": make_pbr_tex_mat(
            "M_Cap_Hull_Paint", "T_Cap_HullWhite_2K",
            normal_strength=0.92, rough_mult=0.84, coat_weight=0.82, coat_rough=0.08,
        ),
        # Engine-specific 2K regenerative heat-tinted Inconel bell & brazed copper chamber!
        "nozzle": make_pbr_tex_mat(
            "M_Cap_Dark_Nozzle", "T_Eng_NozzleBell_2K",
            normal_strength=1.18, rough_mult=0.88, coat_weight=0.18, coat_rough=0.16, anisotropic=0.62,
        ),
        "nozzle_dark": make_pbr_tex_mat(
            "M_Cap_Dark_NozzleNiobium", "T_Eng_NozzleBell_2K",
            tint=(0.56, 0.58, 0.64), normal_strength=1.10, rough_mult=0.96, coat_weight=0.12, coat_rough=0.22, anisotropic=0.52,
        ),
        "copper": make_pbr_tex_mat(
            "M_Cap_Dark_Copper", "T_Eng_CopperCoil_2K",
            normal_strength=1.05, rough_mult=0.85, coat_weight=0.28, coat_rough=0.12, anisotropic=0.55,
        ),
        # Shared metallic, thermal & detail materials
        "titanium": make_pbr_tex_mat(
            "M_Cap_Dark_Titanium", "T_Cap_Titanium_2K",
            tint=(0.93, 0.96, 0.99), normal_strength=0.90, rough_mult=0.76, anisotropic=0.58,
        ),
        "titanium_dark": make_pbr_tex_mat(
            "M_Cap_Dark_TitaniumTrim", "T_Cap_Titanium_2K",
            tint=(0.34, 0.38, 0.44), normal_strength=0.92, rough_mult=0.86, anisotropic=0.50,
        ),
        "bronze": make_pbr_tex_mat(
            "M_Cap_Dark_Bronze", "T_Cap_Titanium_2K",
            tint=(0.98, 0.74, 0.28), normal_strength=0.72, rough_mult=0.70,
            coat_weight=0.35, coat_rough=0.10, anisotropic=0.55,
        ),
        "tps": make_pbr_tex_mat(
            "M_Cap_Dark_TPS", "T_Cap_DarkTPS_2K",
            normal_strength=1.12, rough_mult=0.78, coat_weight=0.34, coat_rough=0.18, uv_scale=(2.0, 2.0),
        ),
        "composite": make_pbr_tex_mat(
            "M_Cap_Dark_Composite", "T_Cap_DarkComposite_2K",
            normal_strength=0.88, rough_mult=0.82, coat_weight=0.45, coat_rough=0.12, uv_scale=(3.2, 3.2),
        ),
        "gold_mli": make_pbr_tex_mat(
            "M_Cap_Dark_GoldMLI", "T_Cap_GoldMLI_2K",
            normal_strength=1.38, rough_mult=0.82,
        ),
        "yellow_hazard": make_solid_mat(
            "M_Cap_Dark_YellowHandrail", (0.94, 0.72, 0.10),
            metallic=0.20, roughness=0.26, coat_weight=0.65, coat_rough=0.10,
        ),
        "stripe_orange": make_solid_mat(
            "M_Cap_Dark_SafetyOrange", (0.88, 0.30, 0.06),
            metallic=0.08, roughness=0.26, coat_weight=0.62, coat_rough=0.11,
        ),
        "throat_char": make_solid_mat(
            "M_Cap_Dark_Interior", (0.04, 0.04, 0.048),
            metallic=0.35, roughness=0.72,
        ),
        "nuclear_glow": make_solid_mat(
            "M_Cap_Dark_GreenGlow", (0.06, 0.32, 0.14),
            metallic=0.0, roughness=0.18,
            emission=(0.24, 1.0, 0.48), emission_strength=4.5,
        ),
        "avionics_glow": make_solid_mat(
            "M_Cap_Dark_Emissive", (0.06, 0.18, 0.28),
            metallic=0.0, roughness=0.20,
            emission=(0.22, 0.80, 1.0), emission_strength=4.0,
        ),
        "amber_glow": make_solid_mat(
            "M_Cap_Dark_AmberGlow", (0.30, 0.18, 0.04),
            metallic=0.0, roughness=0.20,
            emission=(1.0, 0.64, 0.16), emission_strength=4.0,
        ),
    }


# ---------------------------------------------------------------------------
# BMesh, Parabolic Hollow Bell & Rocket Engine Mechanical Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box", uv_scale: float = 1.6,
                      cyl_wraps: float = 1.0, z_uv_range=None, center_xy=(0.0, 0.0)):
    uv_layer = bm.loops.layers.uv.verify()
    cx, cy = center_xy
    for f in bm.faces:
        if uv_mode == "bell":
            # Exact [0..1] V gradient from throat (top) to exit lip (bottom) for thermal heat-tint!
            z_top, z_bot = z_uv_range if z_uv_range else (0.5, -0.5)
            z_span = max(abs(z_top - z_bot), 0.05)
            us, vs = [], []
            for loop in f.loops:
                co = loop.vert.co
                ang = math.atan2(co.y - cy, co.x - cx)
                us.append((ang / (2.0 * math.pi)) + 0.5)
                # v=0 at top throat, v=1 at bottom exit -> matches T_Eng_NozzleBell_2K top-to-bottom gradient!
                v = 1.0 - max(0.0, min(1.0, (z_top - co.z) / z_span))
                vs.append(v)
            if max(us) - min(us) > 0.5:
                us = [u + 1.0 if u < 0.5 else u for u in us]
            for loop, u, v in zip(f.loops, us, vs):
                loop[uv_layer].uv = (u * cyl_wraps, v)
        elif uv_mode == "cyl":
            if abs(f.normal.z) > 0.88:
                for loop in f.loops:
                    co = loop.vert.co
                    loop[uv_layer].uv = ((co.x - cx) / max(uv_scale, 0.2) + 0.5, (co.y - cy) / max(uv_scale, 0.2) + 0.5)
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
        elif uv_mode == "top":
            for loop in f.loops:
                co = loop.vert.co
                loop[uv_layer].uv = (co.x / uv_scale + 0.5, co.y / uv_scale + 0.5)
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
             cyl_wraps: float = 1.0, z_uv_range=None, center_xy=(0.0, 0.0)) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    project_uvs_on_bm(bm, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=cyl_wraps,
                      z_uv_range=z_uv_range, center_xy=center_xy)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)
    apply_sharp_edges_and_modifiers(ob, smooth_angle_deg=smooth_angle_deg)
    return ob


def add_lathe_profile(bm: bmesh.types.BMesh, profile: list[tuple[float, float]],
                      segs: int = 56, cap_bottom: bool = True, cap_top: bool = True,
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
                    z_bot: float, z_top: float, segs: int = 56, bevel: float = 0.006,
                    center_xy=(0.0, 0.0)):
    b = min(bevel, (z_top - z_bot) * 0.25, max((r_outer - r_inner) * 0.35, 0.002))
    profile = [
        (r_inner, z_bot),
        (r_outer - b, z_bot),
        (r_outer, z_bot + b),
        (r_outer, z_top - b),
        (r_outer - b, z_top),
        (r_inner, z_top),
        (r_inner, z_bot),
    ]
    add_lathe_profile(bm, profile, segs=segs, cap_bottom=False, cap_top=False, center_xy=center_xy)


def add_cylinder_at(bm: bmesh.types.BMesh, mat4: Matrix, r_bot: float, r_top: float,
                    height: float, segs: int = 20, cap: bool = True):
    bmesh.ops.create_cone(
        bm, cap_ends=cap, cap_tris=False, segments=segs,
        radius1=r_bot, radius2=r_top, depth=height, matrix=mat4,
    )


def add_uv_sphere_at(bm: bmesh.types.BMesh, mat4: Matrix, radius: float, u_segs: int = 20, v_segs: int = 12):
    bmesh.ops.create_uvsphere(bm, u_segments=u_segs, v_segments=v_segs, radius=radius, matrix=mat4)


def add_box_at(bm: bmesh.types.BMesh, mat4: Matrix, size: tuple[float, float, float],
               bevel_w: float = 0.0, bevel_segs: int = 2):
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    bmesh.ops.transform(tmp, matrix=Matrix.Diagonal((size[0], size[1], size[2], 1.0)), verts=tmp.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(
            tmp, geom=list(tmp.edges), offset=bevel_w, segments=bevel_segs,
            profile=0.5, affect="EDGES", clamp_overlap=True,
        )
    bmesh.ops.transform(tmp, matrix=mat4, verts=tmp.verts)
    vmap = [bm.verts.new(v.co) for v in tmp.verts]
    tmp.verts.index_update()
    for f in tmp.faces:
        bm.faces.new([vmap[v.index] for v in f.verts])
    tmp.free()


def add_tube_path(bm: bmesh.types.BMesh, pts: list[Vector], radius: float, segs: int = 10):
    if len(pts) < 2:
        return
    rings = []
    prev_t = None
    ref_n = Vector((0, 0, 1))
    for idx, p in enumerate(pts):
        if idx == 0:
            t = (pts[1] - pts[0]).normalized()
        elif idx == len(pts) - 1:
            t = (pts[-1] - pts[-2]).normalized()
        else:
            t = (pts[idx + 1] - pts[idx - 1]).normalized()
        if prev_t is None:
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
        prev_t = t
        ring = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            ring.append(bm.verts.new(p + (n * math.cos(a) + b * math.sin(a)) * radius))
        rings.append(ring)

    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for s in range(segs):
            sn = (s + 1) % segs
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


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


def add_curved_hull_patch(bm: bmesh.types.BMesh, r_func, ang_center: float, ang_span: float,
                          z_bot: float, z_top: float, r_in_off: float, r_out_off: float,
                          u_steps: int = 16, v_steps: int = 6, pillow: float = 0.0, center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    outer_grid, inner_grid = [], []
    for iv in range(v_steps + 1):
        tv = iv / v_steps
        z = z_bot + (z_top - z_bot) * tv
        rb = r_func(z)
        row_o, row_i = [], []
        for iu in range(u_steps + 1):
            tu = iu / u_steps
            a = ang_center + (tu - 0.5) * ang_span
            bulge = pillow * math.sin(math.pi * tu) * math.sin(math.pi * tv)
            edge_u = min(tu * u_steps, (1.0 - tu) * u_steps, 1.0)
            edge_v = min(tv * v_steps, (1.0 - tv) * v_steps, 1.0)
            chamfer = 0.72 + 0.28 * min(edge_u, edge_v)
            ro = rb + r_in_off + (r_out_off - r_in_off) * chamfer + bulge
            ri = rb + r_in_off
            ca, sa = math.cos(a), math.sin(a)
            row_o.append(bm.verts.new((cx + ca * ro, cy + sa * ro, z)))
            row_i.append(bm.verts.new((cx + ca * ri, cy + sa * ri, z)))
        outer_grid.append(row_o)
        inner_grid.append(row_i)

    for iv in range(v_steps):
        for iu in range(u_steps):
            bm.faces.new((outer_grid[iv][iu], outer_grid[iv][iu + 1],
                          outer_grid[iv + 1][iu + 1], outer_grid[iv + 1][iu]))
            bm.faces.new((inner_grid[iv][iu], inner_grid[iv + 1][iu],
                          inner_grid[iv + 1][iu + 1], inner_grid[iv][iu + 1]))
    for iu in range(u_steps):
        bm.faces.new((inner_grid[0][iu], outer_grid[0][iu],
                      outer_grid[0][iu + 1], inner_grid[0][iu + 1]))
        bm.faces.new((outer_grid[v_steps][iu], inner_grid[v_steps][iu],
                      inner_grid[v_steps][iu + 1], outer_grid[v_steps][iu + 1]))
    for iv in range(v_steps):
        bm.faces.new((outer_grid[iv][0], inner_grid[iv][0],
                      inner_grid[iv + 1][0], outer_grid[iv + 1][0]))
        bm.faces.new((inner_grid[iv][u_steps], outer_grid[iv][u_steps],
                      outer_grid[iv + 1][u_steps], inner_grid[iv + 1][u_steps]))


def add_parabolic_nozzle(bm_bell: bmesh.types.BMesh, bm_throat: bmesh.types.BMesh,
                         bm_hoops: bmesh.types.BMesh, bm_bronze: bmesh.types.BMesh,
                         z_throat: float, z_exit: float, r_throat: float, r_exit: float,
                         hoop_fracs: tuple = (0.28, 0.58, 0.86), wall_t: float = 0.020,
                         segs: int = 56, center_xy=(0.0, 0.0), exponent: float = 0.56):
    """
    Watertight hollow Rao-parabolic regenerative rocket nozzle bell with thick beveled exit lip,
    darkened internal throat cone, and machined stiffening hoops!
    """
    steps = 16

    def r_bell(t: float) -> float:
        # t=0 at z_throat -> t=1 at z_exit (convex Rao bell contour!)
        return r_throat + (r_exit - r_throat) * (t ** exponent)

    outer_pts = []
    for i in range(steps + 1):
        t = i / steps
        z = z_throat + (z_exit - z_throat) * t
        outer_pts.append((r_bell(t), z))

    # Build thick hollow wall: outer contour top->bottom, beveled exit lip, inner contour bottom->top
    wt = min(wall_t, (r_exit - r_throat) * 0.25 + 0.008)
    profile = list(reversed(outer_pts))  # bottom (exit) to top (throat) so outward normals face out!
    # Wait: add_lathe_profile faces are (r0[i], r0[j], r1[j], r1[i]) -> outward normal points RIGHT of increasing index (bottom->top = outward!)
    add_lathe_profile(bm_bell, profile, segs=segs, cap_bottom=False, cap_top=True, center_xy=center_xy)

    # Thick exit lip & darkened inner combustion wall (top->bottom so normals point INWARD!)
    inner_prof = [
        (r_exit, z_exit),
        (r_exit - wt * 0.35, z_exit - wt * 0.15),
        (r_exit - wt, z_exit + wt * 0.15),
    ]
    for i in range(steps - 1, 0, -1):
        t = i / steps
        z = z_throat + (z_exit - z_throat) * t
        inner_prof.append((max(r_bell(t) - wt * 1.15, r_throat * 0.55), z))
    inner_prof.append((r_throat * 0.62, z_throat - 0.01))
    # Reverse inner_prof? Wait: outer went bottom->top (normals OUT). Inner going top->bottom gives normals IN!
    add_lathe_profile(bm_throat, list(reversed(inner_prof)), segs=segs, cap_bottom=False, cap_top=True, center_xy=center_xy)

    # Machined circumferential stiffening hoops + golden-bronze exit manifold ring
    for hf in hoop_fracs:
        zh = z_throat + (z_exit - z_throat) * hf
        rh = r_bell(hf)
        hh_ring = max(0.016, abs(z_throat - z_exit) * 0.038)
        add_collar_ring(bm_hoops, rh + wt * 0.85, rh - wt * 0.25, zh - hh_ring * 0.5, zh + hh_ring * 0.5,
                        segs=segs, bevel=hh_ring * 0.22, center_xy=center_xy)
    # Crisp reinforced exit manifold ring right near lip
    add_collar_ring(bm_bronze, r_exit + wt * 0.45, r_exit - wt * 0.20, z_exit + wt * 0.15, z_exit + wt * 1.15,
                    segs=segs, bevel=wt * 0.22, center_xy=center_xy)


def add_engine_top_bulkhead(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                            bm_bronze: bmesh.types.BMesh, r_top: float, z_top: float,
                            plate_h: float = 0.095, bolt_cnt: int = 24, segs: int = 64):
    """Exact mating top Marman thrust ring flush at Z = +H/2 with hex bolts & central propellant dome."""
    add_collar_ring(bm_ti_dark, r_top, r_top * 0.72, z_top - plate_h * 0.55, z_top, segs=segs, bevel=0.006)
    add_collar_ring(bm_ti, r_top + 0.006, r_top * 0.65, z_top - plate_h, z_top - plate_h * 0.50, segs=segs, bevel=0.006)
    add_collar_ring(bm_bronze, r_top * 0.96, r_top * 0.78, z_top - plate_h * 1.18, z_top - plate_h * 0.98, segs=segs, bevel=0.004)
    add_bolt_ring(bm_ti_dark, r_top + 0.005, z_top - plate_h * 0.74, bolt_cnt,
                  bolt_r=max(0.006, r_top * 0.010), bolt_h=0.010, radial_out=True)
    # Solid thrust bulkhead plate capping the upper mount cleanly
    add_cylinder_at(bm_ti_dark, Matrix.Translation((0, 0, z_top - plate_h * 0.52)),
                    r_top * 0.86, r_top * 0.88, plate_h * 0.88, segs=segs)


def add_gimbal_actuator(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                        bm_bronze: bmesh.types.BMesh, p_top: Vector, p_bot: Vector, r: float = 0.022):
    mid = p_top.lerp(p_bot, 0.54)
    add_strut_between(bm_ti_dark, p_top, mid, r * 1.35, r * 1.25, segs=10)
    add_strut_between(bm_ti, mid, p_bot, r * 0.72, r * 0.72, segs=10)
    add_uv_sphere_at(bm_bronze, Matrix.Translation(p_top), r * 1.45, 10, 8)
    add_uv_sphere_at(bm_bronze, Matrix.Translation(p_bot), r * 1.30, 10, 8)


def add_turbopump_unit(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                       bm_bronze: bmesh.types.BMesh, bm_copper: bmesh.types.BMesh,
                       center: Vector, scale: float = 1.0, ang: float = 0.0):
    m = Matrix.Translation(center) @ Matrix.Rotation(ang, 4, "Z")
    # Main scroll volute casing
    add_cylinder_at(bm_ti, m @ Matrix.Rotation(math.pi * 0.5, 4, "Y"), 0.12 * scale, 0.12 * scale, 0.18 * scale, segs=20)
    add_cylinder_at(bm_ti_dark, m @ Matrix.Translation((0, 0, 0.12 * scale)), 0.095 * scale, 0.085 * scale, 0.18 * scale, segs=18)
    add_cylinder_at(bm_bronze, m @ Matrix.Translation((0, 0, 0.22 * scale)), 0.075 * scale, 0.065 * scale, 0.07 * scale, segs=16)
    add_cylinder_at(bm_copper, m @ Matrix.Translation((0.06 * scale, 0, -0.04 * scale)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                    0.055 * scale, 0.055 * scale, 0.16 * scale, segs=14)


# ---------------------------------------------------------------------------
# 10 Individual Photorealistic Rocket Engines & SRB Boosters
# ---------------------------------------------------------------------------

def build_engine_spark(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """1. 48-7S 'Spark' Micro Engine (H=0.64, R_top=0.340) — Compact high-TWR probe thruster."""
    H, R = 0.64, 0.340
    hh = H * 0.5
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze = bmesh.new(), bmesh.new(), bmesh.new()

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.062, bolt_cnt=16, segs=48)
    # Compact upper combustion chamber & copper injector manifold
    add_cylinder_at(bm_copper, Matrix.Translation((0, 0, hh - 0.145)), 0.115, 0.135, 0.14, segs=28)
    add_collar_ring(bm_bronze, 0.150, 0.100, hh - 0.115, hh - 0.080, segs=28, bevel=0.004)
    # Sleek high-expansion parabolic bell down to Z = -hh
    add_parabolic_nozzle(bm_bell, bm_throat, bm_ti_dark, bm_bronze,
                         z_throat=hh - 0.21, z_exit=-hh, r_throat=0.082, r_exit=0.225,
                         hoop_fracs=(0.35, 0.72), wall_t=0.012, segs=44)
    # Twin micro gimbal actuators & curved propellant feed tubes + tiny turbopump
    for sgn in (-1.0, 1.0):
        add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                            Vector((sgn * 0.24, 0.0, hh - 0.06)),
                            Vector((sgn * 0.12, 0.0, hh - 0.24)), r=0.013)
        pts = [
            Vector((0.0, sgn * 0.22, hh - 0.06)),
            Vector((0.0, sgn * 0.20, hh - 0.14)),
            Vector((0.0, sgn * 0.12, hh - 0.16)),
        ]
        add_tube_path(bm_ti, pts, 0.016, segs=8)
    add_turbopump_unit(bm_ti, bm_ti_dark, bm_bronze, bm_copper, Vector((0.0, 0.21, hh - 0.15)), scale=0.42, ang=math.pi * 0.5)

    return [
        make_obj("spark_Bell", bm_bell, mats["nozzle"], col, "bell", z_uv_range=(hh - 0.21, -hh)),
        make_obj("spark_Throat", bm_throat, mats["throat_char"], col, "box", 0.6),
        make_obj("spark_Copper", bm_copper, mats["copper"], col, "cyl", 0.5),
        make_obj("spark_Titanium", bm_ti, mats["titanium"], col, "cyl", 0.8),
        make_obj("spark_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.6),
        make_obj("spark_Bronze", bm_bronze, mats["bronze"], col, "box", 0.6),
    ]


def build_engine_vacuum(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """2. LV-909 'Terrier' Vacuum Engine (H=0.90, R_top=0.625) — Apollo LM Descent inspired with Gold MLI!"""
    H, R = 0.90, 0.625
    hh = H * 0.5
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_gold = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.075, bolt_cnt=24, segs=64)
    # Recessed Gold Kapton MLI thermal blanket deck wrapping the upper powerhead (classic Apollo LM look!)
    add_lathe_profile(bm_gold, [(R * 0.88, hh - 0.24), (R * 0.92, hh - 0.16), (R * 0.86, hh - 0.08)], segs=40)
    # Twin spherical brushed-titanium helium pressurant spheres + copper preburner manifold
    for ang in (math.radians(35.0), math.radians(215.0)):
        pos = Vector((math.cos(ang) * 0.40, math.sin(ang) * 0.40, hh - 0.18))
        add_uv_sphere_at(bm_ti, Matrix.Translation(pos), 0.115, 18, 12)
        add_collar_ring(bm_bronze, 0.122, 0.105, pos.z - 0.012, pos.z + 0.012, segs=18, bevel=0.003, center_xy=(pos.x, pos.y))
    add_cylinder_at(bm_copper, Matrix.Translation((0, 0, hh - 0.25)), 0.18, 0.22, 0.18, segs=32)
    add_collar_ring(bm_bronze, 0.235, 0.16, hh - 0.21, hh - 0.16, segs=32, bevel=0.005)

    # Wide squat dark niobium vacuum radiative nozzle down to Z = -hh
    add_parabolic_nozzle(bm_bell, bm_throat, bm_ti_dark, bm_bronze,
                         z_throat=hh - 0.34, z_exit=-hh, r_throat=0.145, r_exit=0.455,
                         hoop_fracs=(0.30, 0.62, 0.88), wall_t=0.018, segs=56, exponent=0.52)

    # 2 hydraulic gimbal pistons & 2 braided propellant pipes
    for sgn in (-1.0, 1.0):
        add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                            Vector((sgn * 0.44, 0.0, hh - 0.08)),
                            Vector((sgn * 0.24, 0.0, hh - 0.36)), r=0.018)
        pts = [
            Vector((0.0, sgn * 0.42, hh - 0.08)),
            Vector((0.0, sgn * 0.38, hh - 0.22)),
            Vector((0.0, sgn * 0.21, hh - 0.26)),
        ]
        add_tube_path(bm_ti, pts, 0.024, segs=10)

    return [
        make_obj("vacuum_Bell", bm_bell, mats["nozzle_dark"], col, "bell", z_uv_range=(hh - 0.34, -hh)),
        make_obj("vacuum_Throat", bm_throat, mats["throat_char"], col, "box", 0.8),
        make_obj("vacuum_Copper", bm_copper, mats["copper"], col, "cyl", 0.7),
        make_obj("vacuum_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("vacuum_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.8),
        make_obj("vacuum_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj("vacuum_GoldMLI", bm_gold, mats["gold_mli"], col, "cyl", 0.9),
    ]


def build_engine_main(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """3. LV-T45 'Swivel' Liquid Engine (H=1.30, R_top=0.625) — Merlin 1D / RS-27 thrust-frame workhorse."""
    H, R = 1.30, 0.625
    hh = H * 0.5
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.085, bolt_cnt=24, segs=64)

    # Exposed 8-strut tubular titanium thrust cage transferring thrust into top bulkhead
    z_frame_bot = hh - 0.38
    for i in range(8):
        a0 = i * (2.0 * math.pi / 8.0)
        a1 = (i + 1) * (2.0 * math.pi / 8.0)
        p_t = Vector((math.cos(a0) * R * 0.84, math.sin(a0) * R * 0.84, hh - 0.08))
        p_b = Vector((math.cos(a0 + math.pi / 8.0) * 0.25, math.sin(a0 + math.pi / 8.0) * 0.25, z_frame_bot))
        add_strut_between(bm_ti_dark, p_t, p_b, 0.018, 0.016, segs=8)
        p_b2 = Vector((math.cos(a1 - math.pi / 8.0) * 0.25, math.sin(a1 - math.pi / 8.0) * 0.25, z_frame_bot))
        add_strut_between(bm_ti_dark, p_t, p_b2, 0.016, 0.016, segs=8)

    # Brazed copper regenerative combustion chamber & bronze injector dome
    add_cylinder_at(bm_copper, Matrix.Translation((0, 0, hh - 0.31)), 0.19, 0.24, 0.30, segs=36)
    add_collar_ring(bm_bronze, 0.265, 0.18, hh - 0.24, hh - 0.17, segs=36, bevel=0.006)
    add_collar_ring(bm_ti, 0.230, 0.16, hh - 0.44, hh - 0.38, segs=36, bevel=0.005)

    # Classic high-detail parabolic regenerative bell down to Z = -hh
    add_parabolic_nozzle(bm_bell, bm_throat, bm_ti_dark, bm_bronze,
                         z_throat=hh - 0.46, z_exit=-hh, r_throat=0.165, r_exit=0.450,
                         hoop_fracs=(0.25, 0.54, 0.82), wall_t=0.020, segs=56, exponent=0.58)

    # Side-mounted gas-generator turbopump + sweeping exhaust dump pipe alongside bell!
    add_turbopump_unit(bm_ti, bm_ti_dark, bm_bronze, bm_copper, Vector((0.36, 0.0, hh - 0.30)), scale=0.88, ang=0.0)
    dump_pts = [
        Vector((0.40, 0.0, hh - 0.38)),
        Vector((0.48, 0.05, hh - 0.55)),
        Vector((0.50, 0.05, -hh + 0.30)),
        Vector((0.51, 0.05, -hh + 0.04)),
    ]
    add_tube_path(bm_ti_dark, dump_pts, 0.044, segs=12)
    add_collar_ring(bm_bronze, 0.054, 0.036, -hh + 0.04, -hh + 0.08, segs=14, bevel=0.003, center_xy=(0.51, 0.05))

    # Braided main LOX/RP-1 feedline sweeping into chamber + twin chrome hydraulic TVC gimbal rams
    feed_pts = [
        Vector((-0.34, 0.08, hh - 0.08)),
        Vector((-0.40, 0.08, hh - 0.28)),
        Vector((-0.24, 0.04, hh - 0.40)),
    ]
    add_tube_path(bm_ti, feed_pts, 0.036, segs=10)
    for ang_g in (math.radians(90.0), math.radians(270.0)):
        add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                            Vector((math.cos(ang_g) * 0.48, math.sin(ang_g) * 0.48, hh - 0.08)),
                            Vector((math.cos(ang_g) * 0.23, math.sin(ang_g) * 0.23, hh - 0.44)), r=0.022)
    # Avionics ignition box on top frame
    add_box_at(bm_comp, Matrix.Translation((-0.36, -0.22, hh - 0.16)), (0.14, 0.11, 0.10), bevel_w=0.008)

    return [
        make_obj("main_Bell", bm_bell, mats["nozzle"], col, "bell", z_uv_range=(hh - 0.46, -hh)),
        make_obj("main_Throat", bm_throat, mats["throat_char"], col, "box", 0.9),
        make_obj("main_Copper", bm_copper, mats["copper"], col, "cyl", 0.8),
        make_obj("main_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("main_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.9),
        make_obj("main_Bronze", bm_bronze, mats["bronze"], col, "box", 0.9),
        make_obj("main_Composite", bm_comp, mats["composite"], col, "box", 0.8),
    ]


def build_engine_nuclear(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """4. LV-N 'Nerv' Atomic Rocket (H=2.40, R_top=0.625) — NASA NERVA Nuclear Thermal Engine!"""
    H, R = 2.40, 0.625
    hh = H * 0.5
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_yellow, bm_glow = [bmesh.new() for _ in range(5)]

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.095, bolt_cnt=24, segs=64)

    # Heavy radiation-shielding conical neck tapering into cylindrical NERVA graphite-core reactor vessel!
    vessel_prof = [
        (0.24, hh - 1.24),
        (0.38, hh - 1.12),
        (0.42, hh - 1.02),
        (0.42, hh - 0.36),
        (0.48, hh - 0.24),
        (R * 0.92, hh - 0.09),
    ]
    add_lathe_profile(bm_ti_dark, vessel_prof, segs=56)

    # Machined titanium reactor containment bands + safety-yellow nuclear hazard collar!
    for zr in (hh - 0.42, hh - 0.72, hh - 1.02):
        add_collar_ring(bm_ti, 0.455, 0.40, zr - 0.036, zr + 0.036, segs=56, bevel=0.006)
        add_bolt_ring(bm_bronze, 0.456, zr, 20, bolt_r=0.008, bolt_h=0.010, radial_out=True)
    add_collar_ring(bm_yellow, 0.442, 0.41, hh - 0.36, hh - 0.27, segs=56, bevel=0.004)
    add_collar_ring(bm_bronze, 0.448, 0.41, hh - 0.27, hh - 0.24, segs=56, bevel=0.003)

    # 4 radial control-drum actuator housings with glowing Cherenkov-green telemetry windows
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        fr = surface_frame(a, 0.44, hh - 0.70, 0.0)
        add_box_at(bm_ti, fr, (0.14, 0.54, 0.11), bevel_w=0.010)
        add_cylinder_at(bm_bronze, fr @ Matrix.Translation((0, 0.28, 0.02)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                        0.036, 0.032, 0.08, segs=14)
        add_box_at(bm_glow, fr @ Matrix.Translation((0, 0.0, 0.056)), (0.042, 0.22, 0.010), bevel_w=0.002)

    # Twin exterior LH2 cryogenic turbopump feedlines sweeping down into the regenerative throat!
    for sgn in (-1.0, 1.0):
        pts = [
            Vector((sgn * 0.44, 0.0, hh - 0.12)),
            Vector((sgn * 0.54, 0.0, hh - 0.36)),
            Vector((sgn * 0.52, 0.0, hh - 1.04)),
            Vector((sgn * 0.30, 0.0, hh - 1.24)),
        ]
        add_tube_path(bm_ti, pts, 0.036, segs=10)
        add_turbopump_unit(bm_ti, bm_ti_dark, bm_bronze, bm_copper,
                           Vector((sgn * 0.48, 0.0, hh - 0.56)), scale=0.68, ang=(0.0 if sgn > 0 else math.pi))

    # Brazed copper high-flux throat jacket + long high-expansion radiative vacuum niobium nozzle!
    add_cylinder_at(bm_copper, Matrix.Translation((0, 0, hh - 1.26)), 0.175, 0.245, 0.22, segs=36)
    add_parabolic_nozzle(bm_bell, bm_throat, bm_ti_dark, bm_bronze,
                         z_throat=hh - 1.34, z_exit=-hh, r_throat=0.165, r_exit=0.495,
                         hoop_fracs=(0.22, 0.48, 0.74, 0.92), wall_t=0.020, segs=56, exponent=0.55)

    return [
        make_obj("nuclear_Bell", bm_bell, mats["nozzle_dark"], col, "bell", z_uv_range=(hh - 1.34, -hh)),
        make_obj("nuclear_Throat", bm_throat, mats["throat_char"], col, "box", 1.0),
        make_obj("nuclear_Copper", bm_copper, mats["copper"], col, "cyl", 0.8),
        make_obj("nuclear_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("nuclear_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "cyl", 1.4),
        make_obj("nuclear_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("nuclear_Yellow", bm_yellow, mats["yellow_hazard"], col, "cyl", 1.0),
        make_obj("nuclear_Glow", bm_glow, mats["nuclear_glow"], col, "box", 0.6),
    ]


def build_engine_poodle(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """5. RE-L10 'Poodle' Twin Vacuum (H=1.10, R_top=0.940) — Dual-bell high-Isp orbital transfer deck."""
    H, R = 1.10, 0.940
    hh = H * 0.5
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_gold = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.095, bolt_cnt=32, segs=64)
    # Recessed crinkled Gold Kapton MLI thrust deck protecting upper bulkhead from vacuum radiation!
    add_lathe_profile(bm_gold, [(R * 0.90, hh - 0.25), (R * 0.93, hh - 0.16), (R * 0.90, hh - 0.09)], segs=48)

    # Central shared turbopump manifold & twin spherical titanium helium pressurant bottles (Y = +-0.54)
    add_turbopump_unit(bm_ti, bm_ti_dark, bm_bronze, bm_copper, Vector((0.0, 0.0, hh - 0.31)), scale=0.84, ang=0.0)
    for sy in (-1.0, 1.0):
        pos = Vector((0.0, sy * 0.54, hh - 0.22))
        add_uv_sphere_at(bm_ti, Matrix.Translation(pos), 0.145, 20, 14)
        add_collar_ring(bm_bronze, 0.152, 0.132, pos.z - 0.015, pos.z + 0.015, segs=20, bevel=0.003, center_xy=(pos.x, pos.y))

    # Twin side-by-side high-expansion vacuum bells at X = +-0.405m (individual centered bell UVs!)
    bell_objs = []
    for idx_b, sx in enumerate((-1.0, 1.0)):
        bx = sx * 0.405
        bm_single_bell = bmesh.new()
        add_cylinder_at(bm_copper, Matrix.Translation((bx, 0, hh - 0.28)), 0.145, 0.185, 0.18, segs=28)
        add_collar_ring(bm_bronze, 0.20, 0.13, hh - 0.23, hh - 0.18, segs=28, bevel=0.004, center_xy=(bx, 0.0))
        add_parabolic_nozzle(bm_single_bell, bm_throat, bm_ti_dark, bm_bronze,
                             z_throat=hh - 0.36, z_exit=-hh, r_throat=0.125, r_exit=0.375,
                             hoop_fracs=(0.28, 0.60, 0.86), wall_t=0.017, segs=48, center_xy=(bx, 0.0), exponent=0.54)
        bell_objs.append(make_obj(f"poodle_Bell_{idx_b}", bm_single_bell, mats["nozzle_dark"], col, "bell",
                                  z_uv_range=(hh - 0.36, -hh), center_xy=(bx, 0.0)))
        # Crossover feed pipe from central turbopump to each injector head
        add_tube_path(bm_ti, [Vector((0.0, 0.0, hh - 0.24)), Vector((bx * 0.65, 0.0, hh - 0.24)), Vector((bx, 0.0, hh - 0.28))], 0.032, segs=10)
        # Twin hydraulic gimbal pistons per bell
        for sy in (-1.0, 1.0):
            add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                                Vector((bx + sx * 0.22, sy * 0.30, hh - 0.10)),
                                Vector((bx + sx * 0.10, sy * 0.16, hh - 0.40)), r=0.018)

    bm_bell.free()
    return bell_objs + [
        make_obj("poodle_Throat", bm_throat, mats["throat_char"], col, "box", 1.0),
        make_obj("poodle_Copper", bm_copper, mats["copper"], col, "cyl", 0.9),
        make_obj("poodle_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("poodle_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("poodle_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("poodle_GoldMLI", bm_gold, mats["gold_mli"], col, "cyl", 1.1),
    ]


def build_engine_heavy(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """6. RE-M3 'Mainsail' Heavy Engine (H=1.80, R_top=0.940) — Saturn-V F-1 inspired heavy booster!"""
    H, R = 1.80, 0.940
    hh = H * 0.5
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze = bmesh.new(), bmesh.new(), bmesh.new()

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.115, bolt_cnt=36, segs=64)

    # Heavy thrust cone & 8 forged structural struts anchoring the massive combustion chamber
    add_lathe_profile(bm_ti_dark, [(0.42, hh - 0.34), (0.68, hh - 0.18), (R * 0.88, hh - 0.10)], segs=48)
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0)
        add_strut_between(bm_ti,
                          Vector((math.cos(a) * R * 0.86, math.sin(a) * R * 0.86, hh - 0.11)),
                          Vector((math.cos(a) * 0.38, math.sin(a) * 0.38, hh - 0.52)), 0.028, 0.024, segs=10)

    # Huge brazed copper combustion chamber + heavy bronze injector manifold collar
    add_cylinder_at(bm_copper, Matrix.Translation((0, 0, hh - 0.44)), 0.32, 0.40, 0.36, segs=40)
    add_collar_ring(bm_bronze, 0.44, 0.30, hh - 0.36, hh - 0.27, segs=40, bevel=0.008)

    # Massive F-1 style parabolic regenerative nozzle bell down to Z = -hh!
    add_parabolic_nozzle(bm_bell, bm_throat, bm_ti_dark, bm_bronze,
                         z_throat=hh - 0.62, z_exit=-hh, r_throat=0.285, r_exit=0.775,
                         hoop_fracs=(0.22, 0.46, 0.72, 0.90), wall_t=0.030, segs=64, exponent=0.58)

    # ICONIC ROCKETDYNE F-1 SIGNATURE: Heavy toroidal turbine exhaust manifold wrapping around the lower bell!
    z_mani = -hh + 0.46
    r_mani = 0.69
    mani_pts = [Vector((math.cos(2.0 * math.pi * i / 36.0) * r_mani, math.sin(2.0 * math.pi * i / 36.0) * r_mani, z_mani)) for i in range(37)]
    add_tube_path(bm_ti_dark, mani_pts, 0.072, segs=12)
    # Massive side-mounted dual-scroll turbopump feeding down into the toroidal exhaust manifold!
    add_turbopump_unit(bm_ti, bm_ti_dark, bm_bronze, bm_copper, Vector((0.60, 0.0, hh - 0.42)), scale=1.42, ang=0.0)
    exh_duct = [
        Vector((0.66, 0.0, hh - 0.56)),
        Vector((0.76, 0.0, hh - 0.88)),
        Vector((0.75, 0.0, z_mani + 0.10)),
        Vector((r_mani, 0.0, z_mani)),
    ]
    add_tube_path(bm_ti_dark, exh_duct, 0.088, segs=14)
    # Twin heavy braided cryogenic feedlines on opposite side
    for sy in (-0.18, 0.18):
        add_tube_path(bm_ti, [
            Vector((-0.58, sy, hh - 0.11)),
            Vector((-0.66, sy, hh - 0.38)),
            Vector((-0.38, sy * 0.5, hh - 0.54)),
        ], 0.052, segs=12)
    # 4 heavy hydraulic TVC gimbal actuators
    for ang_g in (math.radians(55.0), math.radians(125.0), math.radians(235.0), math.radians(305.0)):
        add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                            Vector((math.cos(ang_g) * 0.78, math.sin(ang_g) * 0.78, hh - 0.12)),
                            Vector((math.cos(ang_g) * 0.42, math.sin(ang_g) * 0.42, hh - 0.64)), r=0.032)

    return [
        make_obj("heavy_Bell", bm_bell, mats["nozzle"], col, "bell", z_uv_range=(hh - 0.62, -hh)),
        make_obj("heavy_Throat", bm_throat, mats["throat_char"], col, "box", 1.2),
        make_obj("heavy_Copper", bm_copper, mats["copper"], col, "cyl", 1.1),
        make_obj("heavy_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.6),
        make_obj("heavy_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.2),
        make_obj("heavy_Bronze", bm_bronze, mats["bronze"], col, "box", 1.2),
    ]


def build_engine_cluster(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """7. S3 KS-25x4 'Mammoth' Cluster (H=2.20, R_top=1.300) — NASA SLS Quad-RS-25 Boat-Tail!"""
    H, R = 2.20, 1.300
    hh = H * 0.5
    bm_hull, bm_tps = bmesh.new(), bmesh.new()
    bm_bell, bm_throat, bm_copper = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze = bmesh.new(), bmesh.new(), bmesh.new()

    add_engine_top_bulkhead(bm_ti, bm_ti_dark, bm_bronze, R, hh, plate_h=0.125, bolt_cnt=44, segs=64)

    # Glossy white aerospace boat-tail shroud housing the 4 quad-RS-25 powerheads (PAW paintable!)
    z_skirt_bot = hh - 0.92
    shroud_prof = [
        (R * 0.93, z_skirt_bot),
        (R * 0.995, z_skirt_bot + 0.14),
        (R * 1.004, hh - 0.20),
        (R * 0.990, hh - 0.11),
    ]
    add_lathe_profile(bm_hull, shroud_prof, segs=64)
    # Bottom thermal heatshield baseplate + heavy titanium/bronze aft boat-tail rim
    add_collar_ring(bm_ti_dark, R * 0.95, R * 0.20, z_skirt_bot - 0.04, z_skirt_bot + 0.05, segs=64, bevel=0.008)
    add_collar_ring(bm_bronze, R * 0.96, R * 0.90, z_skirt_bot + 0.04, z_skirt_bot + 0.08, segs=64, bevel=0.004)
    add_bolt_ring(bm_ti, R * 0.955, z_skirt_bot + 0.02, 40, bolt_r=0.011, bolt_h=0.012, radial_out=True)

    # 4 Saturn-V style black-TPS aerodynamic fairing pods around the boat-tail
    r_shroud = lambda _z: R * 1.002
    for q in (0, 1, 2, 3):
        ang_c = q * (math.pi * 0.5)
        add_curved_hull_patch(bm_tps, r_shroud, ang_c, math.radians(34.0), z_skirt_bot + 0.10, hh - 0.18, -0.001, 0.010, u_steps=10, v_steps=6)

    # 4 full-detail RS-25 regenerative bell engines arranged in a muscular quad cluster (centered UVs per bell!)
    quad_off = 0.56
    bell_objs = []
    idx_q = 0
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            ex, ey = sx * quad_off, sy * quad_off
            bm_single_bell = bmesh.new()
            add_cylinder_at(bm_copper, Matrix.Translation((ex, ey, z_skirt_bot - 0.08)), 0.18, 0.23, 0.22, segs=28)
            add_collar_ring(bm_bronze, 0.245, 0.16, z_skirt_bot - 0.04, z_skirt_bot + 0.02, segs=28, bevel=0.005, center_xy=(ex, ey))
            add_parabolic_nozzle(bm_single_bell, bm_throat, bm_ti_dark, bm_bronze,
                                 z_throat=z_skirt_bot - 0.16, z_exit=-hh, r_throat=0.165, r_exit=0.455,
                                 hoop_fracs=(0.26, 0.55, 0.84), wall_t=0.022, segs=44, center_xy=(ex, ey), exponent=0.58)
            bell_objs.append(make_obj(f"cluster_Bell_{idx_q}", bm_single_bell, mats["nozzle"], col, "bell",
                                      z_uv_range=(z_skirt_bot - 0.16, -hh), center_xy=(ex, ey)))
            idx_q += 1
            # Visible side turbopump & gimbal actuators peeking under the thermal heatshield
            add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                                Vector((ex + sx * 0.30, ey, z_skirt_bot - 0.02)),
                                Vector((ex + sx * 0.20, ey, z_skirt_bot - 0.34)), r=0.022)
            add_gimbal_actuator(bm_ti, bm_ti_dark, bm_bronze,
                                Vector((ex, ey + sy * 0.30, z_skirt_bot - 0.02)),
                                Vector((ex, ey + sy * 0.20, z_skirt_bot - 0.34)), r=0.022)

    # Central heatshield purge manifold boss
    add_cylinder_at(bm_ti, Matrix.Translation((0, 0, z_skirt_bot - 0.07)), 0.16, 0.19, 0.12, segs=24)
    add_cylinder_at(bm_bronze, Matrix.Translation((0, 0, z_skirt_bot - 0.13)), 0.08, 0.06, 0.06, segs=18)

    bm_bell.free()
    return [
        make_obj("cluster_Hull", bm_hull, mats["hull_white"], col, "cyl", 2.4, cyl_wraps=3.0),
    ] + bell_objs + [
        make_obj("cluster_Throat", bm_throat, mats["throat_char"], col, "box", 1.2),
        make_obj("cluster_Copper", bm_copper, mats["copper"], col, "cyl", 1.0),
        make_obj("cluster_Titanium", bm_ti, mats["titanium"], col, "cyl", 2.0),
        make_obj("cluster_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.2),
        make_obj("cluster_Bronze", bm_bronze, mats["bronze"], col, "box", 1.2),
        make_obj("cluster_TPS", bm_tps, mats["tps"], col, "cyl", 2.0),
    ]


def _build_srb_segmented(prefix: str, H: float, R: float, cx: float, n_segments: int,
                         has_sep_motors: bool, mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """
    Shared Ariane-5 / NASA SLS segmented radial Solid Rocket Booster builder.
    Centerline is at X = +cx (matching PartCatalog `nozzle_offset.x`), with forged attachment
    pylons reaching X = 0.000 cleanly to mate onto TT-38K radial decouplers or tank hulls!
    """
    hh = H * 0.5
    bm_hull, bm_bell, bm_throat = bmesh.new(), bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_tps, bm_orange, bm_yellow = [bmesh.new() for _ in range(7)]

    nozzle_h = max(0.38, R * 1.18)
    aft_skirt_h = max(0.28, R * 0.85)
    nose_h = max(0.82, R * 2.55)
    z_exit = -hh
    z_aft_bot = -hh + nozzle_h * 0.72
    z_body_bot = z_aft_bot + aft_skirt_h
    z_body_top = hh - nose_h

    # Main segmented white ceramic cylindrical SRB body + sleek sculpted ogive aerodynamic nose cap!
    body_prof = [(R * 1.00, z_body_bot), (R * 1.00, z_body_top)]
    nose_steps = 14
    for i in range(1, nose_steps + 1):
        t = i / nose_steps
        z = z_body_top + nose_h * t
        # Smooth Sears-Haack / Ariane ogive curve
        rn = R * math.pow(max(1.0 - t * t, 0.0), 0.62)
        if i == nose_steps:
            rn = 0.015
        body_prof.append((rn, z))
    add_lathe_profile(bm_hull, body_prof, segs=56, cap_bottom=True, cap_top=True, center_xy=(cx, 0.0))

    # Machined dark-titanium nose tip cap + high-contrast safety-orange & black-TPS nose stripes
    tip_z0 = hh - nose_h * 0.24
    tip_prof = []
    for i in range(7):
        t = 0.76 + 0.24 * (i / 6.0)
        z = z_body_top + nose_h * t
        rn = max(R * math.pow(max(1.0 - t * t, 0.0), 0.62) + 0.004, 0.018)
        tip_prof.append((rn, z))
    add_lathe_profile(bm_ti_dark, tip_prof, segs=40, cap_bottom=False, cap_top=True, center_xy=(cx, 0.0))
    add_collar_ring(bm_orange, R * 1.012, R * 0.98, z_body_top - 0.14, z_body_top - 0.04, segs=56, bevel=0.004, center_xy=(cx, 0.0))
    add_collar_ring(bm_yellow, R * 1.012, R * 0.98, z_body_bot + 0.06, z_body_bot + 0.15, segs=56, bevel=0.004, center_xy=(cx, 0.0))

    # Heavy bolted dark-titanium & golden-bronze SRB segment clevis field-joints!
    body_span = z_body_top - z_body_bot
    for si in range(1, n_segments):
        zj = z_body_bot + body_span * (si / n_segments)
        add_collar_ring(bm_ti_dark, R + 0.014, R - 0.006, zj - 0.042, zj + 0.042, segs=56, bevel=0.005, center_xy=(cx, 0.0))
        add_collar_ring(bm_bronze, R + 0.017, R, zj - 0.012, zj + 0.012, segs=56, bevel=0.003, center_xy=(cx, 0.0))
        add_bolt_ring(bm_ti, R + 0.014, zj + 0.025, 24, bolt_r=0.007, bolt_h=0.010, radial_out=True, center_xy=(cx, 0.0))
        add_bolt_ring(bm_ti, R + 0.014, zj - 0.025, 24, bolt_r=0.007, bolt_h=0.010, radial_out=True, center_xy=(cx, 0.0))

    # Forward & Aft curved black-TPS roll/recovery bands (like Shuttle/SLS SRBs!)
    r_body = lambda _z: R
    add_curved_hull_patch(bm_tps, r_body, 0.0, math.radians(82.0), z_body_top - 0.34, z_body_top - 0.16, -0.001, 0.007, u_steps=12, v_steps=4, center_xy=(cx, 0.0))
    add_curved_hull_patch(bm_tps, r_body, math.pi, math.radians(82.0), z_body_top - 0.34, z_body_top - 0.16, -0.001, 0.007, u_steps=12, v_steps=4, center_xy=(cx, 0.0))

    # Forward solid BSM separation retro-rockets (on Thumper & Kickback!)
    if has_sep_motors:
        for sy in (-1.0, 1.0):
            sm_m = Matrix.Translation((cx + R * 0.68, sy * R * 0.45, z_body_top + nose_h * 0.24)) @ Matrix.Rotation(math.radians(-22.0), 4, "Y")
            add_box_at(bm_ti_dark, sm_m, (R * 0.26, R * 0.24, R * 0.56), bevel_w=0.008)
            add_cylinder_at(bm_bronze, sm_m @ Matrix.Translation((0, 0, R * 0.28)), R * 0.08, R * 0.11, R * 0.12, segs=14)

    # Full-height dark-composite external avionics / range-safety cable tunnel on outboard spine (+X)
    tunnel_w = max(0.055, R * 0.18)
    tunnel_d = max(0.022, R * 0.065)
    add_box_at(bm_comp, Matrix.Translation((cx + R + tunnel_d * 0.35, 0.0, 0.5 * (z_body_bot + z_body_top))),
               (tunnel_d, tunnel_w, body_span - 0.08), bevel_w=0.006)
    for ti_i in range(n_segments + 2):
        zt = z_body_bot + 0.15 + (body_span - 0.30) * (ti_i / max(n_segments + 1, 1))
        add_box_at(bm_ti_dark, Matrix.Translation((cx + R + tunnel_d * 0.55, 0.0, zt)),
                   (tunnel_d * 0.9, tunnel_w * 1.25, 0.028), bevel_w=0.003)

    # Forged heavy titanium/bronze core attachment pylons reaching cleanly to X = 0.000!
    pylon_zs = [z_body_bot + body_span * 0.18, z_body_bot + body_span * 0.82]
    if n_segments >= 4:
        pylon_zs.insert(1, z_body_bot + body_span * 0.50)
    span_x = cx - R * 0.92
    for zp in pylon_zs:
        # Horizontal forged pylon beam touching X = 0.000
        add_box_at(bm_ti_dark, Matrix.Translation((span_x * 0.5, 0.0, zp)),
                   (span_x + 0.04, R * 0.36, R * 0.28), bevel_w=0.008)
        # Mounting footplate flush at X = 0.000..0.024
        add_box_at(bm_ti, Matrix.Translation((0.014, 0.0, zp)),
                   (0.028, R * 0.52, R * 0.44), bevel_w=0.005)
        add_box_at(bm_bronze, Matrix.Translation((span_x * 0.55, 0.0, zp)),
                   (span_x * 0.42, R * 0.42, R * 0.12), bevel_w=0.003)
        # Diagonal forged load struts from footplate into booster casing
        add_strut_between(bm_ti, Vector((0.02, 0.0, zp + R * 0.16)), Vector((cx - R * 0.88, 0.0, zp + R * 0.52)), 0.018, 0.018, segs=8)
        add_strut_between(bm_ti, Vector((0.02, 0.0, zp - R * 0.16)), Vector((cx - R * 0.88, 0.0, zp - R * 0.52)), 0.018, 0.018, segs=8)

    # Flared conical aft thrust skirt + hydraulic TVC pod + hollow carbon-phenolic SRB bell nozzle!
    skirt_prof = [
        (R * 1.12, z_aft_bot),
        (R * 1.09, z_aft_bot + 0.05),
        (R * 1.01, z_body_bot),
    ]
    add_lathe_profile(bm_ti_dark, skirt_prof, segs=56, cap_bottom=True, cap_top=False, center_xy=(cx, 0.0))
    add_collar_ring(bm_ti, R * 1.135, R * 0.96, z_aft_bot, z_aft_bot + 0.055, segs=56, bevel=0.006, center_xy=(cx, 0.0))
    add_collar_ring(bm_bronze, R * 1.02, R * 0.96, z_body_bot - 0.02, z_body_bot + 0.03, segs=56, bevel=0.004, center_xy=(cx, 0.0))

    add_parabolic_nozzle(bm_bell, bm_throat, bm_ti_dark, bm_bronze,
                         z_throat=z_aft_bot + 0.08, z_exit=z_exit, r_throat=R * 0.44, r_exit=R * 0.88,
                         hoop_fracs=(0.45, 0.82), wall_t=max(0.018, R * 0.055), segs=48, center_xy=(cx, 0.0), exponent=0.72)

    return [
        make_obj(f"{prefix}_Hull", bm_hull, mats["hull_white"], col, "cyl", 2.0, cyl_wraps=2.0, center_xy=(cx, 0.0)),
        make_obj(f"{prefix}_Bell", bm_bell, mats["nozzle_dark"], col, "bell", z_uv_range=(z_aft_bot + 0.08, z_exit), center_xy=(cx, 0.0)),
        make_obj(f"{prefix}_Throat", bm_throat, mats["throat_char"], col, "box", 0.9),
        make_obj(f"{prefix}_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.5, center_xy=(cx, 0.0)),
        make_obj(f"{prefix}_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj(f"{prefix}_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj(f"{prefix}_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj(f"{prefix}_TPS", bm_tps, mats["tps"], col, "cyl", 1.5, center_xy=(cx, 0.0)),
        make_obj(f"{prefix}_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.2, center_xy=(cx, 0.0)),
        make_obj(f"{prefix}_Yellow", bm_yellow, mats["yellow_hazard"], col, "cyl", 1.2, center_xy=(cx, 0.0)),
    ]


def build_srb_booster(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    return _build_srb_segmented("srb_hammer", 3.25, 0.320, 0.44, 2, False, mats, col)


def build_srb_heavy(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    return _build_srb_segmented("srb_thumper", 4.60, 0.380, 0.50, 3, True, mats, col)


def build_srb_kickback(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    return _build_srb_segmented("srb_kickback", 6.40, 0.440, 0.56, 5, True, mats, col)


# ---------------------------------------------------------------------------
# QA Audit, GLB Export, HDRI Icon Studio & Live Showcase Presentation
# ---------------------------------------------------------------------------

def qa_check_part(part_id: str, objs: list[bpy.types.Object], expected_h: float, expected_r: float) -> dict:
    deps = bpy.context.evaluated_depsgraph_get()
    total_tris, total_verts = 0, 0
    min_b = Vector((1e9, 1e9, 1e9))
    max_b = Vector((-1e9, -1e9, -1e9))
    missing_uv = []
    mats_used = set()

    for ob in objs:
        ev = ob.evaluated_get(deps)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        total_tris += len(me.loop_triangles)
        total_verts += len(me.vertices)
        if len(me.uv_layers) == 0:
            missing_uv.append(ob.name)
        for m in me.materials:
            if m:
                mats_used.add(m.name)
        for v in me.vertices:
            w = ob.matrix_world @ v.co
            min_b.x = min(min_b.x, w.x); max_b.x = max(max_b.x, w.x)
            min_b.y = min(min_b.y, w.y); max_b.y = max(max_b.y, w.y)
            min_b.z = min(min_b.z, w.z); max_b.z = max(max_b.z, w.z)
        ev.to_mesh_clear()

    return {
        "id": part_id,
        "objects": len(objs),
        "tris": total_tris,
        "verts": total_verts,
        "materials": len(mats_used),
        "x_range": [round(min_b.x, 3), round(max_b.x, 3)],
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "h_expected": expected_h,
        "h_actual": round(max_b.z - min_b.z, 3),
        "r_expected": expected_r,
        "missing_uv": missing_uv,
    }


def export_part_glb(part_id: str, objs: list[bpy.types.Object]) -> str:
    for ob in bpy.data.objects:
        ob.select_set(False)
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    out_path = os.path.join(MODELS_DIR, f"part_{part_id}.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
        export_materials="EXPORT",
        export_image_format="NONE",
    )
    return out_path


def setup_studio_lights_and_cam(scene: bpy.types.Scene) -> tuple[bpy.types.Object, bpy.types.Collection]:
    studio_col = bpy.data.collections.new("LookdevStudio")
    scene.collection.children.link(studio_col)

    def add_area(name, loc, target, power, size, color):
        ld = bpy.data.lights.new(name, type="AREA")
        ld.energy = power
        ld.size = size
        ld.color = color
        lo = bpy.data.objects.new(name, ld)
        lo.location = Vector(loc)
        lo.rotation_euler = (Vector(target) - lo.location).to_track_quat("-Z", "Y").to_euler()
        studio_col.objects.link(lo)
        return lo

    add_area("StudioKeyBar",   (7.0, -9.0, 4.5), (0, 0, 1.8), 580.0, 5.0, (1.0, 0.96, 0.90))
    add_area("StudioCoolFill", (-6.8, -5.8, 3.2), (0, 0, 1.8), 280.0, 5.5, (0.72, 0.86, 1.0))
    add_area("StudioRimBar",   (-3.2,  8.0, 5.2), (0, 0, 1.8), 520.0, 5.0, (0.90, 0.95, 1.0))
    # Subtle warm under-fill so engine bells & copper throats catch crisp metallic rim highlights!
    add_area("StudioFloorBounce", (0.0, -5.0, 0.35), (0, 0, 1.2), 140.0, 6.0, (1.0, 0.88, 0.72))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_data.lens = 58.0
    cam_obj = bpy.data.objects.new("StudioCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return cam_obj, studio_col


def render_part_icon(scene: bpy.types.Scene, cam_obj: bpy.types.Object,
                     part_id: str, objs: list[bpy.types.Object], max_dim: float, center_x: float = 0.0) -> str:
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"

    for ob in bpy.data.objects:
        if ob.type == "MESH":
            ob.hide_render = ob not in objs

    dist = max_dim * 2.55
    tgt = Vector((center_x, 0.0, 0.0))
    pos = tgt + Vector((dist * 0.56, -dist * 0.84, dist * 0.24))
    cam_obj.location = pos
    cam_obj.rotation_euler = (tgt - pos).to_track_quat("-Z", "Y").to_euler()

    out_png = os.path.join(ICONS_DIR, f"icon_{part_id}.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


def configure_live_gui_viewport(showcase_center: Vector):
    if bpy.app.background:
        return
    for win in bpy.context.window_manager.windows:
        for area in win.screen.areas:
            if area.type == "VIEW_3D":
                for space in area.spaces:
                    if space.type == "VIEW_3D":
                        space.shading.type = "MATERIAL"
                        space.shading.use_scene_lights = True
                        space.shading.use_scene_world = True
                        if space.region_3d:
                            space.region_3d.view_location = showcase_center
                            space.region_3d.view_distance = 19.0
                            space.region_3d.view_perspective = "PERSP"


def run_live_pipeline(showcase_render_path: str = "") -> dict:
    clear_scene_clean()
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    setup_live_hdri_world(scene, strength=1.20)
    mats = build_materials()

    # (part_id, builder, exp_h, exp_r, icon_dim, icon_cx)
    specs = [
        ("engine_spark",   build_engine_spark,   0.64, 0.340, 0.88, 0.0),
        ("engine_vacuum",  build_engine_vacuum,  0.90, 0.625, 1.48, 0.0),
        ("engine_main",    build_engine_main,    1.30, 0.625, 1.68, 0.0),
        ("engine_nuclear", build_engine_nuclear, 2.40, 0.625, 2.65, 0.0),
        ("engine_poodle",  build_engine_poodle,  1.10, 0.940, 2.10, 0.0),
        ("engine_heavy",   build_engine_heavy,   1.80, 0.940, 2.45, 0.0),
        ("engine_cluster", build_engine_cluster, 2.20, 1.300, 3.10, 0.0),
        ("srb_booster",    build_srb_booster,    3.25, 0.320, 3.45, 0.40),
        ("srb_heavy",      build_srb_heavy,      4.60, 0.380, 4.85, 0.46),
        ("srb_kickback",   build_srb_kickback,   6.40, 0.440, 6.65, 0.52),
    ]

    eng_objs = {}
    qa_reports = []

    for pid, builder, exp_h, exp_r, _idim, _icx in specs:
        col = bpy.data.collections.new(f"Engine_{pid}")
        scene.collection.children.link(col)
        objs = builder(mats, col)
        eng_objs[pid] = objs

        report = qa_check_part(pid, objs, exp_h, exp_r)
        glb_path = export_part_glb(pid, objs)
        report["glb_kb"] = round(os.path.getsize(glb_path) / 1024.0, 1)
        qa_reports.append(report)

    cam_obj, studio_col = setup_studio_lights_and_cam(scene)
    for pid, _b, _eh, _er, idim, icx in specs:
        render_part_icon(scene, cam_obj, pid, eng_objs[pid], idim, center_x=icx)

    # Arrange all 7 liquid/nuclear engines in front row + 3 tall SRB boosters cleanly in back right!
    placements = [
        # Front row: Spark, Terrier, Swivel, Nerv, Poodle, Mainsail, Mammoth!
        (-7.4, -2.0), (-5.8, -2.0), (-4.0, -2.0), (-2.1, -2.0), (0.2, -2.0), (2.8, -2.0), (5.8, -2.0),
        # Back row: Hammer SRB, Thumper SRB, Kickback Mega SRB!
        (-3.6,  2.4), (-1.2,  2.4), (1.4,   2.4),
    ]
    for idx, (pid, _b, exp_h, _er, _id, icx) in enumerate(specs):
        px, py = placements[idx]
        for ob in eng_objs[pid]:
            ob.hide_render = False
            ob.location = Vector((px - icx, py, exp_h * 0.5))

    bm_ped = bmesh.new()
    add_box_at(bm_ped, Matrix.Translation((0.0, 0.2, -0.06)), (22.0, 11.0, 0.12), bevel_w=0.03)
    mat_ped = make_solid_mat("M_Studio_Floor", (0.045, 0.055, 0.070), metallic=0.25, roughness=0.18, coat_weight=0.65, coat_rough=0.10)
    make_obj("Studio_Reflective_Floor", bm_ped, mat_ped, studio_col, "top", 4.0)

    cam_obj.data.lens = 40.0
    cam_pos = Vector((-0.4, -19.8, 5.2))
    cam_target = Vector((-0.4, 0.2, 1.95))
    cam_obj.location = cam_pos
    cam_obj.rotation_euler = (cam_target - cam_pos).to_track_quat("-Z", "Y").to_euler()

    if showcase_render_path:
        scene.render.resolution_x = 1600
        scene.render.resolution_y = 900
        scene.render.film_transparent = False
        scene.render.image_settings.color_mode = "RGB"
        scene.render.filepath = showcase_render_path
        bpy.ops.render.render(write_still=True)

    configure_live_gui_viewport(cam_target)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    return {"qa": qa_reports, "blend": BLEND_OUT, "showcase": showcase_render_path}


if __name__ == "__main__":
    out = run_live_pipeline()
    print("@@JSON@@" + json.dumps(out, indent=2))
