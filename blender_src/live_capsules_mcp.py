#!/usr/bin/env python3
"""
Live Blender 5.3 MCP Aerospace Capsule & Command Pod Sculptor for Skyward.

Designed to run LIVE inside an open windowed Blender 5.3 GUI session via Blender MCP
(`execute_blender_code`), using real CC0 Poly Haven workshop HDRI (`aircraft_workshop_01_2k.hdr`)
and CC0 ambientCG 3D-scanned 2K PBR maps (`assets/textures/capsules/T_Cap_*_2K_*.png`).

Sculpts ALL 6 existing Pods-category spacecraft modules with KSP2-grade muscular proportions,
convex ogive/bell silhouettes, sculpted lower aerodynamic chines, true EXACT-Boolean inward-carved
recessed windows/ladders/hatches/ports, 3D interior cockpit seats & glowing MFD displays behind
curved flush mirror-clearcoat glass, and gleaming golden-bronze recessed top docking wells:
  1. command_pod       (Mk1 Command Pod, 1-crew, H=1.50, R_top=0.34, R_bot=0.625, R_chine=0.695)
  2. command_pod_heavy (Mk1-3 'Apollo' Command Pod, 3-crew, H=1.70, R_top=0.34, R_bot=0.94, R_chine=1.045)
  3. lander_can        (Mk2 Octagonal Lander Can, 2-crew, H=1.40, R_top=0.94, R_bot=0.94, R_body=1.005)
  4. cupola_module     (PPD-12 Cupola Observatory, 1-crew, H=1.10, R_top=0.625, R_bot=0.94, R_body=0.995)
  5. crew_hitchhiker   (PPD-10 Crew Habitat Module, 4-crew, H=2.10, R_top=0.94, R_bot=0.94, R_body=0.990)
  6. probe_core        (Probodobodyne OKTO Core, 0-crew, H=0.44, R_top=0.625, R_bot=0.625, R_body=0.670)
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
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_capsules.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Live HDRI Studio & Material Library (2K Scanned CC0 PBR + Clearcoat + Anisotropy)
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


def setup_live_hdri_world(scene: bpy.types.Scene, strength: float = 1.15) -> bpy.types.World:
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
        img = bpy.data.images.load(HDRI_PATH, check_existing=True)
        env.image = img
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
    scene.view_settings.exposure = -0.08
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
        raise FileNotFoundError(f"Missing 2K capsule texture: {path}")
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
                   coat_weight: float = 0.0, coat_rough: float = 0.03,
                   emission=None, emission_strength: float = 0.0,
                   ior: float = 1.52, alpha: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["IOR"].default_value = ior
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = coat_rough
    if alpha < 0.999:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "BLENDED"
        elif hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def build_materials() -> dict:
    return {
        # Glossy clearcoated ceramic off-white hull lacquer (surface 0 for PAW paint tinting!)
        "hull_white": make_pbr_tex_mat(
            "M_Cap_Hull_Paint", "T_Cap_HullWhite_2K",
            normal_strength=0.92, rough_mult=0.84, coat_weight=0.82, coat_rough=0.08,
        ),
        "hull_ti": make_pbr_tex_mat(
            "M_Cap_Hull_Paint_Ti", "T_Cap_Titanium_2K",
            tint=(0.94, 0.96, 0.99), normal_strength=0.85, rough_mult=0.80, anisotropic=0.55,
        ),
        "titanium": make_pbr_tex_mat(
            "M_Cap_Dark_Titanium", "T_Cap_Titanium_2K",
            tint=(0.93, 0.96, 0.99), normal_strength=0.90, rough_mult=0.78, anisotropic=0.58,
        ),
        "titanium_dark": make_pbr_tex_mat(
            "M_Cap_Dark_TitaniumTrim", "T_Cap_Titanium_2K",
            tint=(0.36, 0.40, 0.46), normal_strength=0.92, rough_mult=0.88, anisotropic=0.50,
        ),
        "bronze": make_pbr_tex_mat(
            "M_Cap_Dark_Bronze", "T_Cap_Titanium_2K",
            tint=(0.98, 0.74, 0.28), normal_strength=0.72, rough_mult=0.72,
            coat_weight=0.35, coat_rough=0.10, anisotropic=0.55,
        ),
        "tps": make_pbr_tex_mat(
            "M_Cap_Dark_TPS", "T_Cap_DarkTPS_2K",
            normal_strength=1.18, rough_mult=0.78, coat_weight=0.32, coat_rough=0.22,
            uv_scale=(2.2, 2.2),
        ),
        "ablator": make_pbr_tex_mat(
            "M_Cap_Dark_Ablator", "T_Cap_DarkTPS_2K",
            tint=(0.52, 0.42, 0.35), normal_strength=1.15, rough_mult=0.88,
            coat_weight=0.22, coat_rough=0.28, uv_scale=(2.6, 2.6),
        ),
        "composite": make_pbr_tex_mat(
            "M_Cap_Dark_Composite", "T_Cap_DarkComposite_2K",
            normal_strength=0.88, rough_mult=0.82, coat_weight=0.45, coat_rough=0.12,
            uv_scale=(3.6, 3.6),
        ),
        "gold_mli": make_pbr_tex_mat(
            "M_Cap_Dark_GoldMLI", "T_Cap_GoldMLI_2K",
            normal_strength=1.38, rough_mult=0.82,
        ),
        "glass": make_solid_mat(
            "M_Cap_Glass_Window", (0.015, 0.038, 0.072),
            metallic=0.28, roughness=0.02, coat_weight=1.0, coat_rough=0.012,
            ior=1.56, alpha=0.76,
        ),
        "interior": make_solid_mat(
            "M_Cap_Dark_Interior", (0.035, 0.042, 0.055),
            metallic=0.15, roughness=0.65,
        ),
        "seat": make_solid_mat(
            "M_Cap_Dark_Seat", (0.12, 0.14, 0.18),
            metallic=0.08, roughness=0.58,
        ),
        "avionics_glow": make_solid_mat(
            "M_Cap_Dark_Emissive", (0.06, 0.18, 0.28),
            metallic=0.0, roughness=0.20,
            emission=(0.22, 0.78, 1.0), emission_strength=4.2,
        ),
        "amber_glow": make_solid_mat(
            "M_Cap_Dark_AmberGlow", (0.30, 0.18, 0.04),
            metallic=0.0, roughness=0.20,
            emission=(1.0, 0.64, 0.16), emission_strength=4.0,
        ),
        "green_glow": make_solid_mat(
            "M_Cap_Dark_GreenGlow", (0.05, 0.24, 0.10),
            metallic=0.0, roughness=0.20,
            emission=(0.25, 1.0, 0.46), emission_strength=3.8,
        ),
        "handrail": make_solid_mat(
            "M_Cap_Dark_YellowHandrail", (0.92, 0.68, 0.10),
            metallic=0.22, roughness=0.28, coat_weight=0.55, coat_rough=0.14,
        ),
        "stripe_orange": make_solid_mat(
            "M_Cap_Dark_SafetyOrange", (0.86, 0.30, 0.07),
            metallic=0.08, roughness=0.28, coat_weight=0.60, coat_rough=0.12,
        ),
    }


# ---------------------------------------------------------------------------
# High-Craft BMesh, Curved Hull-Conforming Patch & EXACT Boolean Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box", uv_scale: float = 1.8):
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        if uv_mode == "cyl" and f.material_index == 0:
            us, vs = [], []
            for loop in f.loops:
                co = loop.vert.co
                ang = math.atan2(co.y, co.x)
                us.append((ang / (2.0 * math.pi)) + 0.5)
                vs.append(co.z / max(uv_scale, 0.1) + 0.5)
            if max(us) - min(us) > 0.5:
                us = [u + 1.0 if u < 0.5 else u for u in us]
            for loop, u, v in zip(f.loops, us, vs):
                loop[uv_layer].uv = (u * 2.0, v)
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


def apply_sharp_edges_and_modifiers(ob: bpy.types.Object, smooth_angle_deg: float = 31.0):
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
            # Also sharpen material boundary seams (e.g. Boolean pocket rims!)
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
             uv_scale: float = 1.8, smooth_angle_deg: float = 31.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    project_uvs_on_bm(bm, uv_mode=uv_mode, uv_scale=uv_scale)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)
    apply_sharp_edges_and_modifiers(ob, smooth_angle_deg=smooth_angle_deg)
    return ob


def make_boolean_carved_obj(name: str, bm_base: bmesh.types.BMesh, mat_base: bpy.types.Material,
                            bm_cutter: bmesh.types.BMesh, mat_pocket: bpy.types.Material,
                            col: bpy.types.Collection, uv_mode: str = "cyl",
                            uv_scale: float = 1.8, smooth_angle_deg: float = 31.0) -> bpy.types.Object:
    """Evaluates Blender 5.3 EXACT Boolean difference with material transfer onto recessed pocket walls."""
    bmesh.ops.recalc_face_normals(bm_base, faces=bm_base.faces)
    me_base = bpy.data.meshes.new(name + "_raw")
    bm_base.to_mesh(me_base)
    bm_base.free()
    me_base.materials.append(mat_base)
    ob_base = bpy.data.objects.new(name, me_base)
    col.objects.link(ob_base)

    if len(bm_cutter.faces) > 0:
        bmesh.ops.recalc_face_normals(bm_cutter, faces=bm_cutter.faces)
        me_cut = bpy.data.meshes.new(name + "_cutter_me")
        bm_cutter.to_mesh(me_cut)
        bm_cutter.free()
        me_cut.materials.append(mat_pocket)
        ob_cut = bpy.data.objects.new(name + "_cutter", me_cut)
        col.objects.link(ob_cut)

        mod = ob_base.modifiers.new("ExactCarve", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.solver = "EXACT"
        mod.material_mode = "TRANSFER"
        mod.object = ob_cut

        deps = bpy.context.evaluated_depsgraph_get()
        ev = ob_base.evaluated_get(deps)
        me_res = bpy.data.meshes.new_from_object(ev)
        me_res.name = name

        # Cleanup tiny Boolean sliver vertices & re-project clean UVs
        bm_clean = bmesh.new()
        bm_clean.from_mesh(me_res)
        bmesh.ops.remove_doubles(bm_clean, verts=bm_clean.verts, dist=8e-5)
        bmesh.ops.recalc_face_normals(bm_clean, faces=bm_clean.faces)
        project_uvs_on_bm(bm_clean, uv_mode=uv_mode, uv_scale=uv_scale)
        bm_clean.to_mesh(me_res)
        bm_clean.free()

        ob_base.modifiers.clear()
        old_me = ob_base.data
        ob_base.data = me_res
        bpy.data.objects.remove(ob_cut, do_unlink=True)
        bpy.data.meshes.remove(me_cut)
        bpy.data.meshes.remove(old_me)
    else:
        bm_cutter.free()
        bm_uv = bmesh.new()
        bm_uv.from_mesh(ob_base.data)
        project_uvs_on_bm(bm_uv, uv_mode=uv_mode, uv_scale=uv_scale)
        bm_uv.to_mesh(ob_base.data)
        bm_uv.free()

    apply_sharp_edges_and_modifiers(ob_base, smooth_angle_deg=smooth_angle_deg)
    return ob_base


def add_lathe_profile(bm: bmesh.types.BMesh, profile: list[tuple[float, float]],
                      segs: int = 64, cap_bottom: bool = True, cap_top: bool = True,
                      phase: float = 0.0):
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segs):
            a = phase + (2.0 * math.pi * i / segs)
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


def sample_dense_profile(r_func, z0: float, z1: float, steps: int = 28) -> list[tuple[float, float]]:
    return [(r_func(z0 + (z1 - z0) * (i / steps)), z0 + (z1 - z0) * (i / steps)) for i in range(steps + 1)]


def add_curved_hull_patch(bm: bmesh.types.BMesh, r_func, ang_center: float, ang_span: float,
                          z_bot: float, z_top: float, r_in_off: float, r_out_off: float,
                          u_steps: int = 12, v_steps: int = 10, pillow: float = 0.0,
                          taper_top: float = 1.0):
    """
    Generates a watertight 3D curved shell patch hugging r_func(z) across [ang_center +- ang_span/2]
    and [z_bot..z_top]. Eliminates flat protruding corners on curved conical/cylindrical capsules!
    """
    outer_grid = []
    inner_grid = []
    for iv in range(v_steps + 1):
        tv = iv / v_steps
        z = z_bot + (z_top - z_bot) * tv
        rb = r_func(z)
        span_here = ang_span * (1.0 + (taper_top - 1.0) * tv)
        row_o, row_i = [], []
        for iu in range(u_steps + 1):
            tu = iu / u_steps
            a = ang_center + (tu - 0.5) * span_here
            bulge = pillow * math.sin(math.pi * tu) * math.sin(math.pi * tv)
            # Soft edge chamfer at patch borders
            edge_u = min(tu * u_steps, (1.0 - tu) * u_steps, 1.0)
            edge_v = min(tv * v_steps, (1.0 - tv) * v_steps, 1.0)
            chamfer = 0.35 + 0.65 * min(edge_u, edge_v)
            ro = rb + r_in_off + (r_out_off - r_in_off) * chamfer + bulge
            ri = rb + r_in_off
            ca, sa = math.cos(a), math.sin(a)
            row_o.append(bm.verts.new((ca * ro, sa * ro, z)))
            row_i.append(bm.verts.new((ca * ri, sa * ri, z)))
        outer_grid.append(row_o)
        inner_grid.append(row_i)

    for iv in range(v_steps):
        for iu in range(u_steps):
            # Outer surface (outward normal)
            bm.faces.new((outer_grid[iv][iu], outer_grid[iv][iu + 1],
                          outer_grid[iv + 1][iu + 1], outer_grid[iv + 1][iu]))
            # Inner surface (inward normal)
            bm.faces.new((inner_grid[iv][iu], inner_grid[iv + 1][iu],
                          inner_grid[iv + 1][iu + 1], inner_grid[iv][iu + 1]))

    # Perimeter walls
    for iu in range(u_steps):
        # Bottom rim
        bm.faces.new((inner_grid[0][iu], outer_grid[0][iu],
                      outer_grid[0][iu + 1], inner_grid[0][iu + 1]))
        # Top rim
        bm.faces.new((outer_grid[v_steps][iu], inner_grid[v_steps][iu],
                      inner_grid[v_steps][iu + 1], outer_grid[v_steps][iu + 1]))
    for iv in range(v_steps):
        # Left rim
        bm.faces.new((outer_grid[iv][0], inner_grid[iv][0],
                      inner_grid[iv + 1][0], outer_grid[iv + 1][0]))
        # Right rim
        bm.faces.new((inner_grid[iv][u_steps], outer_grid[iv][u_steps],
                      outer_grid[iv + 1][u_steps], inner_grid[iv + 1][u_steps]))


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
            n = (ref_n - t * ref_n.dot(t))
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


def add_cylinder_at(bm: bmesh.types.BMesh, mat4: Matrix, r_bot: float, r_top: float,
                    height: float, segs: int = 20, cap: bool = True):
    bmesh.ops.create_cone(
        bm, cap_ends=cap, cap_tris=False, segments=segs,
        radius1=r_bot, radius2=r_top, depth=height, matrix=mat4,
    )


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


def add_trapezoid_prism_at(bm: bmesh.types.BMesh, mat4: Matrix,
                           w_bot: float, w_top: float, h: float, depth_z: float,
                           bevel_w: float = 0.014, bevel_segs: int = 2):
    """Creates a beveled trapezoidal cutter/solid centered at mat4 (Z from -depth_z/2 to +depth_z/2)."""
    tmp = bmesh.new()
    hwb, hwt, hh, hz = w_bot * 0.5, w_top * 0.5, h * 0.5, depth_z * 0.5
    pts = [
        (-hwb, -hh, -hz), (hwb, -hh, -hz), (hwt, hh, -hz), (-hwt, hh, -hz),
        (-hwb, -hh,  hz), (hwb, -hh,  hz), (hwt, hh,  hz), (-hwt, hh,  hz),
    ]
    vs = [tmp.verts.new(p) for p in pts]
    tmp.faces.new((vs[3], vs[2], vs[1], vs[0]))
    tmp.faces.new((vs[4], vs[5], vs[6], vs[7]))
    for i in range(4):
        j = (i + 1) % 4
        tmp.faces.new((vs[i], vs[j], vs[j + 4], vs[i + 4]))
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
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


def add_bolt_ring(bm: bmesh.types.BMesh, radius: float, z: float, count: int,
                  bolt_r: float = 0.010, bolt_h: float = 0.012,
                  radial_out: bool = False, phase: float = 0.0):
    for i in range(count):
        a = phase + 2.0 * math.pi * i / count
        pos = Vector((math.cos(a) * radius, math.sin(a) * radius, z))
        if radial_out:
            quat = Vector((0, 0, 1)).rotation_difference(Vector((math.cos(a), math.sin(a), 0.0)))
            m = Matrix.Translation(pos) @ quat.to_matrix().to_4x4()
        else:
            m = Matrix.Translation(pos)
        add_cylinder_at(bm, m, bolt_r, bolt_r * 0.90, bolt_h, segs=6, cap=True)


def surface_frame(angle_rad: float, r: float, z: float, slope_dr_dz: float) -> Matrix:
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


def add_collar_ring(bm: bmesh.types.BMesh, r_outer: float, r_inner: float,
                    z_bot: float, z_top: float, segs: int = 56, bevel: float = 0.008):
    b = min(bevel, (z_top - z_bot) * 0.25, (r_outer - r_inner) * 0.35)
    profile = [
        (r_inner, z_bot),
        (r_outer - b, z_bot),
        (r_outer, z_bot + b),
        (r_outer, z_top - b),
        (r_outer - b, z_top),
        (r_inner, z_top),
        (r_inner, z_bot),
    ]
    add_lathe_profile(bm, profile, segs=segs, cap_bottom=False, cap_top=False)


def add_solid_flange(bm: bmesh.types.BMesh, r_outer: float, z_bot: float, z_top: float,
                     segs: int = 56, bevel: float = 0.009):
    b = min(bevel, (z_top - z_bot) * 0.28)
    profile = [
        (r_outer - b, z_bot),
        (r_outer, z_bot + b),
        (r_outer, z_top - b),
        (r_outer - b, z_top),
    ]
    add_lathe_profile(bm, profile, segs=segs, cap_bottom=True, cap_top=True)


def add_golden_docking_well(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                            bm_bronze: bmesh.types.BMesh, bm_comp: bmesh.types.BMesh,
                            r_mating: float, z_top: float, well_depth: float = 0.075):
    """
    Sculpts the signature KSP2 top docking/parachute cavity:
    Precision-machined brushed titanium outer capture ring at EXACT (r_mating, z_top),
    stepping inward to a gleaming concave warm golden-bronze dish & central umbilical receptacle!
    """
    r_lip_in = r_mating * 0.78
    r_dish_in = r_mating * 0.30
    # Outer titanium capture ring flush at z_top, r_mating (bolts countersunk below z_top!)
    add_collar_ring(bm_ti, r_mating, r_lip_in, z_top - well_depth * 0.85, z_top, segs=56, bevel=0.008)
    # Concave gleaming golden-bronze parabolic dish inside the top cavity!
    dish_prof = [
        (0.001, z_top - well_depth),
        (r_dish_in, z_top - well_depth * 0.94),
        (r_mating * 0.56, z_top - well_depth * 0.72),
        (r_lip_in + 0.006, z_top - well_depth * 0.22),
        (r_lip_in + 0.006, z_top - well_depth * 0.95),
        (0.001, z_top - well_depth * 1.05),
    ]
    add_lathe_profile(bm_bronze, dish_prof, segs=56, cap_bottom=False, cap_top=False)
    # Central dark carbon/titanium docking drogue receptacle pin + 3 alignment petals
    add_solid_flange(bm_comp, r_mating * 0.24, z_top - well_depth * 0.96, z_top - well_depth * 0.58, segs=32, bevel=0.004)
    add_collar_ring(bm_ti, r_mating * 0.16, r_mating * 0.08, z_top - well_depth * 0.60, z_top - well_depth * 0.38, segs=28, bevel=0.003)
    for k in range(3):
        a = math.radians(120.0 * k + 30.0)
        pm = Matrix.Translation((math.cos(a) * r_lip_in * 0.92, math.sin(a) * r_lip_in * 0.92, z_top - 0.012)) @ Matrix.Rotation(a, 4, "Z")
        add_box_at(bm_ti_dark, pm, (0.022, 0.048, 0.016), bevel_w=0.003)
    add_bolt_ring(bm_ti_dark, (r_mating + r_lip_in) * 0.5, z_top - 0.005, count=16, bolt_r=0.0075, bolt_h=0.008)


def add_recessed_window(bm_cutter: bmesh.types.BMesh, bm_gasket: bmesh.types.BMesh,
                        bm_glass: bmesh.types.BMesh, bm_int: bmesh.types.BMesh,
                        bm_seat: bmesh.types.BMesh, bm_glow_c: bmesh.types.BMesh,
                        bm_glow_a: bmesh.types.BMesh, r_func, slope_func,
                        ang: float, z_center: float, w_bot: float, w_top: float, h: float,
                        depth: float = 0.085, add_seat_inside: bool = True):
    """
    Carves a TRUE inward-recessed window cavity into the curved hull via EXACT Boolean,
    places a sleek low-profile flush dark gasket lip, curved flush spacecraft mirror glass,
    and a real 3D cockpit dashboard + glowing MFD screens + astronaut seat headrest behind the glass!
    """
    rc = r_func(z_center)
    sl = slope_func(z_center)
    f_win = surface_frame(ang, rc, z_center, sl)

    # 1. Boolean cutter extending from +0.08m outside hull to -depth inside hull
    cut_m = f_win @ Matrix.Translation((0.0, 0.0, 0.04 - depth * 0.5))
    add_trapezoid_prism_at(bm_cutter, cut_m, w_bot, w_top, h, depth + 0.08, bevel_w=0.018, bevel_segs=3)

    # 2. Sleek curved flush dark gasket collar (only 3.5 mm proud of outer mold line!)
    ang_span_b = (w_bot + 0.046) / max(rc, 0.25)
    taper = (w_top + 0.046) / max(w_bot + 0.046, 0.05)
    # Build gasket ring via Boolean or 4 curved strips around window opening; simpler & super clean:
    # recessed inner dark reveal liner + curved flush glass!
    liner_m = f_win @ Matrix.Translation((0.0, 0.0, -depth + 0.008))
    add_trapezoid_prism_at(bm_int, liner_m, w_bot * 1.02, w_top * 1.02, h * 1.02, 0.016, bevel_w=0.008)

    # 3. Curved flush mirror-reflective spacecraft glass recessed just 1.4 cm inside the aero mold line!
    glass_span = (w_bot * 0.98) / max(rc, 0.25)
    glass_taper = (w_top * 0.98) / max(w_bot * 0.98, 0.04)
    add_curved_hull_patch(
        bm_glass, r_func, ang, glass_span,
        z_center - h * 0.49, z_center + h * 0.49,
        r_in_off=-0.020, r_out_off=-0.012,
        u_steps=10, v_steps=6, pillow=0.003, taper_top=glass_taper,
    )

    # 4. 3D Cockpit Glare-Shield Dashboard & Glowing MFD Flight Displays behind the glass!
    dash_m = f_win @ Matrix.Translation((0.0, -h * 0.28, -depth * 0.56)) @ Matrix.Rotation(math.radians(22.0), 4, "X")
    add_box_at(bm_int, dash_m, (w_bot * 0.86, h * 0.30, 0.026), bevel_w=0.004)
    # Left cyan nav MFD & right amber propulsion MFD
    add_box_at(bm_glow_c, dash_m @ Matrix.Translation((-w_bot * 0.20, 0.01, 0.014)),
               (w_bot * 0.28, h * 0.16, 0.006), bevel_w=0.001)
    add_box_at(bm_glow_a, dash_m @ Matrix.Translation((w_bot * 0.20, 0.01, 0.014)),
               (w_bot * 0.24, h * 0.14, 0.006), bevel_w=0.001)

    if add_seat_inside and bm_seat is not None:
        seat_m = f_win @ Matrix.Translation((0.0, -0.03, -depth * 0.82))
        add_box_at(bm_seat, seat_m, (w_top * 0.64, h * 0.66, 0.028), bevel_w=0.008)
        add_box_at(bm_gasket, seat_m @ Matrix.Translation((0.0, h * 0.24, 0.012)),
                   (w_top * 0.44, h * 0.20, 0.018), bevel_w=0.005)


def add_recessed_porthole(bm_cutter: bmesh.types.BMesh, bm_rim: bmesh.types.BMesh,
                          bm_glass: bmesh.types.BMesh, bm_int: bmesh.types.BMesh,
                          bm_glow: bmesh.types.BMesh, mat4: Matrix,
                          radius: float, depth: float = 0.065):
    """Carves a circular observation porthole inward via EXACT Boolean with flush titanium bezel & interior cabin glow."""
    add_cylinder_at(bm_cutter, mat4 @ Matrix.Translation((0, 0, 0.03 - depth * 0.5)),
                    radius, radius, depth + 0.06, segs=28, cap=True)
    # Flush machined inner bezel ring (protrudes only 4 mm!)
    ring_tmp = bmesh.new()
    add_collar_ring(ring_tmp, radius + 0.018, radius - 0.008, -depth * 0.65, 0.004, segs=28, bevel=0.004)
    bmesh.ops.transform(ring_tmp, matrix=mat4, verts=ring_tmp.verts)
    vmap = [bm_rim.verts.new(v.co) for v in ring_tmp.verts]
    ring_tmp.verts.index_update()
    for f in ring_tmp.faces:
        bm_rim.faces.new([vmap[v.index] for v in f.verts])
    ring_tmp.free()

    # Recessed cabin backing + subtle warm/cyan cabin light strip + reflective dual-pane glass
    add_cylinder_at(bm_int, mat4 @ Matrix.Translation((0, 0, -depth * 0.85)), radius * 0.98, radius * 0.98, 0.012, segs=24)
    if bm_glow is not None:
        add_box_at(bm_glow, mat4 @ Matrix.Translation((0, radius * 0.35, -depth * 0.72)),
                   (radius * 0.95, 0.022, 0.008), bevel_w=0.002)
    add_cylinder_at(bm_glass, mat4 @ Matrix.Translation((0, 0, -0.014)), radius * 0.96, radius * 0.96, 0.008, segs=28)


def add_recessed_ladder_pocket(bm_cutter: bmesh.types.BMesh, bm_rung: bmesh.types.BMesh,
                               mat4: Matrix, width: float = 0.22, height: float = 0.062,
                               depth: float = 0.042):
    """
    Carves an authentic KSP2 inward-recessed EVA foothold/handhold pocket directly into the curved white hull,
    with a gleaming brushed-titanium cylindrical grab rung recessed flush inside the pocket!
    """
    add_box_at(bm_cutter, mat4 @ Matrix.Translation((0, 0, 0.025 - depth * 0.5)),
               (width, height, depth + 0.05), bevel_w=0.012, bevel_segs=2)
    rung_m = mat4 @ Matrix.Translation((0, 0, -depth * 0.36)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
    add_cylinder_at(bm_rung, rung_m, 0.0095, 0.0095, width * 0.92, segs=12, cap=True)


def add_flush_curved_hatch(bm_cutter: bmesh.types.BMesh, bm_door: bmesh.types.BMesh,
                           bm_gasket: bmesh.types.BMesh, bm_hw: bmesh.types.BMesh,
                           bm_glass: bmesh.types.BMesh, r_func, slope_func,
                           ang: float, z_center: float, width: float, height: float):
    """
    Carves a recessed hatch well into the hull and sets a hull-curvature-conforming pressurized crew hatch
    FLUSH inside the well (zero ugly protruding slab!).
    """
    rc = r_func(z_center)
    sl = slope_func(z_center)
    fh = surface_frame(ang, rc, z_center, sl)

    # Carve flush 2.4 cm deep hatch well
    add_box_at(bm_cutter, fh @ Matrix.Translation((0, 0, 0.025 - 0.012)),
               (width + 0.036, height + 0.036, 0.074), bevel_w=0.024, bevel_segs=3)

    # Curved flush hatch door conforming to r_func(z) (sits 2 mm inside outer hull for crisp shadow seam!)
    ang_span = width / max(rc, 0.30)
    add_curved_hull_patch(
        bm_door, r_func, ang, ang_span,
        z_center - height * 0.5, z_center + height * 0.5,
        r_in_off=-0.024, r_out_off=-0.002,
        u_steps=10, v_steps=8, pillow=0.002,
    )

    # Recessed rotary pressure latch dogging wheel & flush hinge knuckles
    for hy in (-height * 0.28, height * 0.28):
        add_box_at(bm_hw, fh @ Matrix.Translation((-width * 0.48, hy, 0.004)),
                   (0.026, 0.056, 0.014), bevel_w=0.004)
    add_cylinder_at(bm_gasket, fh @ Matrix.Translation((width * 0.26, -0.04, 0.003)),
                    0.034, 0.032, 0.012, segs=16)
    add_box_at(bm_hw, fh @ Matrix.Translation((width * 0.26, -0.04, 0.011)),
               (0.068, 0.015, 0.010), bevel_w=0.002)
    # Flush mini circular hatch inspection viewport
    add_cylinder_at(bm_gasket, fh @ Matrix.Translation((0.0, height * 0.20, 0.003)),
                    0.056, 0.052, 0.012, segs=20)
    add_cylinder_at(bm_glass, fh @ Matrix.Translation((0.0, height * 0.20, 0.007)),
                    0.040, 0.040, 0.006, segs=20)


def add_grab_handle(bm: bmesh.types.BMesh, mat4: Matrix, span: float = 0.20,
                    standoff: float = 0.034, radius: float = 0.0085):
    hs = span * 0.5
    pts = [
        mat4 @ Vector((-hs, 0.0, -0.008)),
        mat4 @ Vector((-hs * 0.92, 0.0, standoff * 0.72)),
        mat4 @ Vector((-hs * 0.66, 0.0, standoff)),
        mat4 @ Vector(( hs * 0.66, 0.0, standoff)),
        mat4 @ Vector(( hs * 0.92, 0.0, standoff * 0.72)),
        mat4 @ Vector(( hs, 0.0, -0.008)),
    ]
    add_tube_path(bm, pts, radius=radius, segs=10)


def add_recessed_rcs_cluster(bm_cutter: bmesh.types.BMesh, bm_shroud: bmesh.types.BMesh,
                             bm_noz: bmesh.types.BMesh, mat4: Matrix, scale: float = 1.0):
    """Carves a sleek aerodynamic RCS attitude-control pocket with 4 recessed titanium micro-thrusters."""
    s = scale
    add_box_at(bm_cutter, mat4 @ Matrix.Translation((0, 0, 0.012)),
               (0.088 * s, 0.118 * s, 0.055 * s), bevel_w=0.016 * s, bevel_segs=2)
    add_box_at(bm_shroud, mat4 @ Matrix.Translation((0, 0, 0.004 * s)),
               (0.105 * s, 0.136 * s, 0.022 * s), bevel_w=0.008 * s, bevel_segs=2)
    dirs = [
        Vector(( 0.85,  0.0, 0.52)).normalized(),
        Vector((-0.85,  0.0, 0.52)).normalized(),
        Vector(( 0.0,  0.85, 0.52)).normalized(),
        Vector(( 0.0, -0.85, 0.52)).normalized(),
    ]
    for d in dirs:
        q = Vector((0, 0, 1)).rotation_difference(d)
        nm = mat4 @ Matrix.Translation(Vector((0, 0, 0.006 * s)) + d * 0.026 * s) @ q.to_matrix().to_4x4()
        add_cylinder_at(bm_noz, nm, 0.011 * s, 0.019 * s, 0.024 * s, segs=12)


# ---------------------------------------------------------------------------
# 1. Mk1 Command Pod (H=1.50, R_top=0.34, R_bot=0.625)
# Muscular convex ogive orbital capsule with lower aero chine (R=0.695m),
# alternating flush KSP2 black-TPS panels, recessed cockpit & golden top well!
# ---------------------------------------------------------------------------
def build_command_pod(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    Z_BOT, Z_TOP = -0.75, 0.75
    R_TOP, R_BOT = 0.340, 0.625
    R_CHINE = 0.695  # Muscular flared lower aero chine!

    def hull_r(z: float) -> float:
        if z <= -0.50:
            # Smooth convex heat-shield & chine curve from EXACT 0.625 at -0.75 up to 0.695 at -0.50
            u = max(0.0, min(1.0, (z - Z_BOT) / 0.25))
            return R_BOT + (R_CHINE - R_BOT) * math.sin(u * math.pi * 0.5)
        elif z <= 0.56:
            # Full convex aerospace ogive bell (R(0) = 0.614m -> +28% fuller than straight cone!)
            u = (z - (-0.50)) / 1.06
            return 0.430 + (R_CHINE - 0.430) * ((1.0 - u ** 1.48) ** 0.88)
        else:
            # Sculpted upper recovery neck tapering to EXACT 0.340 at +0.75
            u = min(1.0, (z - 0.56) / 0.19)
            return 0.430 + (R_TOP - 0.430) * (u ** 0.92)

    def slope(z: float) -> float:
        return (hull_r(z + 0.015) - hull_r(z - 0.015)) / 0.030

    bm_hull = bmesh.new()
    add_lathe_profile(bm_hull, sample_dense_profile(hull_r, -0.52, 0.54, steps=30), segs=72, cap_bottom=True, cap_top=True)

    bm_cut = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_tps = bmesh.new()
    bm_abl = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_seat = bmesh.new()
    bm_glow_c = bmesh.new()
    bm_glow_a = bmesh.new()
    bm_rail = bmesh.new()

    # Upper machined titanium recovery shroud + KSP2 gleaming golden-bronze docking well at EXACT R_TOP=0.34, Z=+0.75!
    add_lathe_profile(bm_ti, sample_dense_profile(lambda z: hull_r(z) + 0.004, 0.53, 0.675, steps=10), segs=72, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_bronze, [(hull_r(0.675) + 0.010, 0.670), (R_TOP + 0.014, 0.704)], segs=64, cap_bottom=True, cap_top=True)
    add_solid_flange(bm_ti, R_TOP, 0.702, Z_TOP - 0.062, segs=56, bevel=0.006)
    add_golden_docking_well(bm_ti, bm_ti_dark, bm_bronze, bm_comp, R_TOP, Z_TOP, well_depth=0.066)

    # Flush KSP2-style alternating vertical dark-TPS thermal protection blocks around upper/mid hull
    # (flanking the front window without covering it!)
    for deg in (-146, -42, 42, 146):
        add_curved_hull_patch(
            bm_tps, hull_r, math.radians(deg - 90.0), math.radians(20.0),
            -0.02, 0.44, r_in_off=-0.010, r_out_off=0.0045,
            u_steps=8, v_steps=8, taper_top=0.86,
        )
    # Sleek black-TPS eyebrow strip strictly ABOVE the forward pilot window
    add_curved_hull_patch(
        bm_tps, hull_r, -math.pi * 0.5, math.radians(34.0),
        0.37, 0.48, r_in_off=-0.010, r_out_off=0.0045,
        u_steps=10, v_steps=5, taper_top=0.86,
    )

    # Lower muscular chine dark-TPS thermal skirt + golden-bronze clamp ring + curved ablative heat shield
    # Mates at EXACT R_BOT = 0.625m at Z = -0.75m!
    add_lathe_profile(bm_tps, sample_dense_profile(lambda z: hull_r(z) + 0.004, -0.63, -0.505, steps=8), segs=72, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_bronze, [(hull_r(-0.51) + 0.012, -0.525), (hull_r(-0.51) + 0.012, -0.495)], segs=72, cap_bottom=True, cap_top=True)
    add_bolt_ring(bm_ti_dark, hull_r(-0.51) + 0.013, -0.510, count=28, bolt_r=0.0065, bolt_h=0.009, radial_out=True)
    hs_prof = [
        (0.54, Z_BOT),
        (R_BOT - 0.010, Z_BOT),
        (R_BOT, Z_BOT + 0.018),
        (hull_r(-0.69) + 0.004, -0.69),
        (hull_r(-0.625) + 0.004, -0.625),
    ]
    add_lathe_profile(bm_abl, hs_prof, segs=72, cap_bottom=True, cap_top=True)

    # Forward pilot Boolean-recessed panoramic window (-Y = Godot +Z front!)
    add_recessed_window(
        bm_cut, bm_ti_dark, bm_glass, bm_int, bm_seat, bm_glow_c, bm_glow_a,
        hull_r, slope, -math.pi * 0.5, 0.21,
        w_bot=0.31, w_top=0.22, h=0.25, depth=0.088, add_seat_inside=True,
    )

    # Two Boolean-recessed side navigation portholes
    for side in (-1.0, 1.0):
        ang = -math.pi * 0.5 + side * math.radians(68.0)
        fp = surface_frame(ang, hull_r(0.22), 0.22, slope(0.22))
        add_recessed_porthole(bm_cut, bm_ti, bm_glass, bm_int, bm_glow_c, fp, radius=0.062, depth=0.060)

    # 3 Boolean-recessed EVA ladder step pockets carved inward below front window!
    for z_step in (-0.38, -0.22, -0.06):
        fl = surface_frame(-math.pi * 0.5, hull_r(z_step), z_step, slope(z_step))
        add_recessed_ladder_pocket(bm_cut, bm_ti, fl, width=0.19, height=0.054, depth=0.038)

    # Hull-conforming FLUSH crew ingress hatch on front-right (+X/-Y) slope
    add_flush_curved_hatch(
        bm_cut, bm_ti, bm_comp, bm_ti_dark, bm_glass,
        hull_r, slope, -math.pi * 0.5 + math.radians(105.0), -0.14,
        width=0.36, height=0.45,
    )

    # 4 recessed aerodynamic RCS thruster pockets + rear curved umbilical raceway + grab handles
    for deg in (-90 + 42, -90 - 42, -90 + 146, -90 - 146):
        fr = surface_frame(math.radians(deg), hull_r(-0.34), -0.34, slope(-0.34))
        add_recessed_rcs_cluster(bm_cut, bm_comp, bm_ti_dark, fr, scale=0.88)

    add_curved_hull_patch(
        bm_comp, hull_r, math.pi * 0.5, math.radians(14.0),
        -0.46, 0.46, r_in_off=-0.008, r_out_off=0.024,
        u_steps=6, v_steps=10, pillow=0.006,
    )
    for deg, zz in [(-90 + 105, 0.16), (-90 - 102, -0.04)]:
        fh = surface_frame(math.radians(deg), hull_r(zz), zz, slope(zz))
        add_grab_handle(bm_rail, fh, span=0.19, standoff=0.030, radius=0.008)

    ob_hull = make_boolean_carved_obj(
        "command_pod_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"],
        col, uv_mode="cyl", uv_scale=1.55,
    )
    return [
        ob_hull,
        make_obj("command_pod_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.3),
        make_obj("command_pod_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.9),
        make_obj("command_pod_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.0),
        make_obj("command_pod_TPS", bm_tps, mats["tps"], col, "cyl", 1.3),
        make_obj("command_pod_Ablator", bm_abl, mats["ablator"], col, "cyl", 1.3),
        make_obj("command_pod_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("command_pod_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("command_pod_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("command_pod_Seat", bm_seat, mats["seat"], col, "box", 0.8),
        make_obj("command_pod_GlowCyan", bm_glow_c, mats["avionics_glow"], col, "box", 0.6),
        make_obj("command_pod_GlowAmber", bm_glow_a, mats["amber_glow"], col, "box", 0.6),
        make_obj("command_pod_Handrails", bm_rail, mats["handrail"], col, "box", 0.8),
    ]


# ---------------------------------------------------------------------------
# 2. Mk1-3 'Apollo' Command Pod (H=1.70, R_top=0.34, R_bot=0.94)
# Direct hero design inspired by KSP2 VAB close-up screenshot:
# Broad muscular convex pressure bell swelling to R=1.045m aero chine,
# golden-bronze lower heat-shield collar, 5 recessed front EVA ladder pockets,
# wrap-around black-TPS cheek visors, 3 recessed windows + 3-crew 3D cockpit!
# ---------------------------------------------------------------------------
def build_command_pod_heavy(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    Z_BOT, Z_TOP = -0.85, 0.85
    R_TOP, R_BOT = 0.340, 0.940
    R_CHINE = 1.045  # Broad muscular Crew-Dragon / KSP2 Mk1-3 aero chine!

    def hull_r(z: float) -> float:
        if z <= -0.52:
            # Thick curved ablator shield + golden collar flaring smoothly from EXACT 0.940 at -0.85 to 1.045 at -0.52
            u = max(0.0, min(1.0, (z - Z_BOT) / 0.33))
            return R_BOT + (R_CHINE - R_BOT) * math.sin(u * math.pi * 0.5)
        elif z <= 0.60:
            # Muscular convex ogive pressure shell (R(0) = 0.848m -> 1.70m mid-diameter, +32% wider than cone!)
            u = (z - (-0.52)) / 1.12
            return 0.485 + (R_CHINE - 0.485) * ((1.0 - u ** 1.44) ** 0.90)
        else:
            # Upper dark-TPS nose collar & docking ring tapering cleanly to EXACT 0.340 at +0.85
            u = min(1.0, (z - 0.60) / 0.25)
            return 0.485 + (R_TOP - 0.485) * (u ** 0.92)

    def slope(z: float) -> float:
        return (hull_r(z + 0.015) - hull_r(z - 0.015)) / 0.030

    bm_hull = bmesh.new()
    add_lathe_profile(bm_hull, sample_dense_profile(hull_r, -0.56, 0.60, steps=36), segs=72, cap_bottom=True, cap_top=True)

    bm_cut = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_tps = bmesh.new()
    bm_abl = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_seat = bmesh.new()
    bm_glow_c = bmesh.new()
    bm_glow_a = bmesh.new()
    bm_rail = bmesh.new()

    # Upper dark-TPS nose recovery collar with recessed vertical black vent slots + golden top docking well!
    add_lathe_profile(bm_tps, sample_dense_profile(lambda z: hull_r(z) + 0.005, 0.59, 0.74, steps=8), segs=72, cap_bottom=True, cap_top=True)
    for k in range(12):
        a = math.radians(30.0 * k + 15.0)
        fv = surface_frame(a, hull_r(0.665) + 0.004, 0.665, slope(0.665))
        add_box_at(bm_int, fv, (0.024, 0.082, 0.012), bevel_w=0.003)
    add_lathe_profile(bm_ti, [(hull_r(0.74) + 0.008, 0.735), (R_TOP + 0.012, 0.785)], segs=64, cap_bottom=True, cap_top=True)
    add_solid_flange(bm_ti, R_TOP, 0.782, Z_TOP - 0.068, segs=56, bevel=0.006)
    add_golden_docking_well(bm_ti, bm_ti_dark, bm_bronze, bm_comp, R_TOP, Z_TOP, well_depth=0.074)

    # Lower chine recessed dark-TPS band + gleaming golden-bronze heat-shield adapter ring (exact KSP2 detail!)
    add_lathe_profile(bm_tps, sample_dense_profile(lambda z: hull_r(z) + 0.005, -0.66, -0.545, steps=8), segs=72, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_bronze, [
        (hull_r(-0.72) + 0.010, -0.735),
        (hull_r(-0.68) + 0.014, -0.695),
        (hull_r(-0.65) + 0.012, -0.648),
    ], segs=72, cap_bottom=True, cap_top=True)
    add_bolt_ring(bm_ti_dark, hull_r(-0.69) + 0.014, -0.692, count=36, bolt_r=0.0075, bolt_h=0.010, radial_out=True)

    # Toroidal tiled ablative heat shield mating at EXACT R_BOT = 0.940m at Z = -0.85m!
    hs_prof = [
        (0.80, Z_BOT),
        (R_BOT - 0.014, Z_BOT),
        (R_BOT, Z_BOT + 0.022),
        (hull_r(-0.78) + 0.005, -0.78),
        (hull_r(-0.725) + 0.005, -0.725),
    ]
    add_lathe_profile(bm_abl, hs_prof, segs=72, cap_bottom=True, cap_top=True)

    # Signature KSP2 wrap-around black-TPS cheek/visor accents curving around left & right windows!
    for side in (-1.0, 1.0):
        add_curved_hull_patch(
            bm_tps, hull_r, -math.pi * 0.5 + side * math.radians(48.0), math.radians(48.0),
            -0.36, 0.06, r_in_off=-0.012, r_out_off=0.005,
            u_steps=14, v_steps=8, taper_top=0.84,
        )
        # Sleek upper black brow accent above side window
        add_curved_hull_patch(
            bm_tps, hull_r, -math.pi * 0.5 + side * math.radians(44.0), math.radians(34.0),
            0.34, 0.48, r_in_off=-0.010, r_out_off=0.004,
            u_steps=10, v_steps=5, taper_top=0.86,
        )

    # 3 Deeply Boolean-recessed panoramic crew windows + 3-seat 3D lit cockpit interior!
    add_recessed_window(
        bm_cut, bm_ti_dark, bm_glass, bm_int, bm_seat, bm_glow_c, bm_glow_a,
        hull_r, slope, -math.pi * 0.5, 0.34,
        w_bot=0.30, w_top=0.21, h=0.23, depth=0.095, add_seat_inside=True,
    )
    for side in (-1.0, 1.0):
        add_recessed_window(
            bm_cut, bm_ti_dark, bm_glass, bm_int, bm_seat, bm_glow_c, bm_glow_a,
            hull_r, slope, -math.pi * 0.5 + side * math.radians(42.0), 0.17,
            w_bot=0.34, w_top=0.23, h=0.24, depth=0.095, add_seat_inside=True,
        )

    # 5 Authentic KSP2 inward-recessed EVA ladder step pockets carved right down the front ceramic slope!
    for idx, z_step in enumerate((-0.44, -0.28, -0.12, 0.04, 0.17)):
        w_pock = 0.24 - idx * 0.014
        fl = surface_frame(-math.pi * 0.5, hull_r(z_step), z_step, slope(z_step))
        add_recessed_ladder_pocket(bm_cut, bm_ti, fl, width=w_pock, height=0.058, depth=0.044)

    # Hull-conforming FLUSH crew ingress hatch on right-rear/side (+X) + dorsal black TPS panels
    add_flush_curved_hatch(
        bm_cut, bm_hull if False else bm_ti, bm_comp, bm_ti_dark, bm_glass,
        hull_r, slope, -math.pi * 0.5 + math.radians(96.0), -0.06,
        width=0.46, height=0.54,
    )
    for deg in (152, -152):
        add_curved_hull_patch(
            bm_tps, hull_r, math.radians(deg - 90.0), math.radians(26.0),
            -0.30, 0.36, r_in_off=-0.010, r_out_off=0.005,
            u_steps=10, v_steps=10, taper_top=0.82,
        )

    # 4 Recessed aerodynamic RCS thruster quad clusters + EVA handrails
    for deg in (-90 + 28, -90 - 28, -90 + 132, -90 - 132):
        fr = surface_frame(math.radians(deg), hull_r(-0.38), -0.38, slope(-0.38))
        add_recessed_rcs_cluster(bm_cut, bm_comp, bm_ti_dark, fr, scale=1.08)

    for deg, zz in [(-90 + 96, 0.28), (-90 - 88, 0.02), (90, 0.18)]:
        fh = surface_frame(math.radians(deg), hull_r(zz), zz, slope(zz))
        add_grab_handle(bm_rail, fh, span=0.24, standoff=0.036, radius=0.0095)

    ob_hull = make_boolean_carved_obj(
        "command_pod_heavy_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"],
        col, uv_mode="cyl", uv_scale=1.95,
    )
    return [
        ob_hull,
        make_obj("command_pod_heavy_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.5),
        make_obj("command_pod_heavy_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("command_pod_heavy_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.2),
        make_obj("command_pod_heavy_TPS", bm_tps, mats["tps"], col, "cyl", 1.5),
        make_obj("command_pod_heavy_Ablator", bm_abl, mats["ablator"], col, "cyl", 1.5),
        make_obj("command_pod_heavy_Composite", bm_comp, mats["composite"], col, "box", 1.1),
        make_obj("command_pod_heavy_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("command_pod_heavy_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("command_pod_heavy_Seat", bm_seat, mats["seat"], col, "box", 0.9),
        make_obj("command_pod_heavy_GlowCyan", bm_glow_c, mats["avionics_glow"], col, "box", 0.7),
        make_obj("command_pod_heavy_GlowAmber", bm_glow_a, mats["amber_glow"], col, "box", 0.7),
        make_obj("command_pod_heavy_Handrails", bm_rail, mats["handrail"], col, "box", 0.9),
    ]


# ---------------------------------------------------------------------------
# 3. Mk2 Octagonal Lander Can (H=1.40, R_top=0.94, R_bot=0.94)
# Wide R=1.005m armored lunar excursion cabin with Boolean-recessed downward
# landing windows, pillowed scanned Foil002 gold Kapton MLI bays & CBM top well!
# ---------------------------------------------------------------------------
def build_lander_can(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    Z_BOT, Z_TOP = -0.70, 0.70
    R = 0.940
    R_OCT = 1.005  # Muscular armored octagonal cabin shoulders!

    bm_hull = bmesh.new()
    prof = [
        (0.90, -0.57),
        (R_OCT, -0.46),
        (R_OCT,  0.46),
        (0.90,  0.57),
    ]
    add_lathe_profile(bm_hull, prof, segs=8, cap_bottom=True, cap_top=True, phase=math.pi / 8.0)

    bm_cut = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_gold = bmesh.new()
    bm_tps = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_seat = bmesh.new()
    bm_glow_c = bmesh.new()
    bm_glow_a = bmesh.new()
    bm_rail = bmesh.new()

    # Exact R=0.940m machined circular adapter flanges at Z=+-0.70 + recessed golden CBM crew hatch well!
    add_solid_flange(bm_ti, R, 0.565, Z_TOP - 0.055, segs=64, bevel=0.010)
    add_collar_ring(bm_ti, R, 0.82, Z_TOP - 0.058, Z_TOP, segs=64, bevel=0.008)
    add_collar_ring(bm_comp, 0.82, 0.70, Z_TOP - 0.058, Z_TOP - 0.006, segs=64, bevel=0.004)
    add_bolt_ring(bm_ti_dark, 0.76, Z_TOP - 0.004, count=24, bolt_r=0.010, bolt_h=0.008)
    add_golden_docking_well(bm_ti, bm_ti_dark, bm_bronze, bm_comp, 0.70, Z_TOP - 0.002, well_depth=0.072)

    add_solid_flange(bm_ti, R, Z_BOT, -0.565, segs=64, bevel=0.012)
    add_solid_flange(bm_tps, 0.84, Z_BOT + 0.001, -0.57, segs=48, bevel=0.008)
    add_bolt_ring(bm_ti_dark, R - 0.001, 0.625, count=32, bolt_r=0.0085, bolt_h=0.011, radial_out=True)
    add_bolt_ring(bm_ti_dark, R - 0.001, -0.625, count=32, bolt_r=0.0085, bolt_h=0.011, radial_out=True)

    apothem = R_OCT * math.cos(math.pi / 8.0)  # ~0.9285m!

    # 8 Machined dark-titanium corner longerons framing the octagonal cabin
    for i in range(8):
        ang = math.radians(45.0 * i + 22.5)
        fl = surface_frame(ang, R_OCT - 0.008, 0.0, 0.0)
        add_box_at(bm_ti_dark, fl, (0.068, 0.96, 0.036), bevel_w=0.010)

    # 4 Diagonal recessed thermal bays packed with 3D pillowed Gold Kapton MLI blankets!
    for k in (0, 2, 4, 6):
        ang = -math.pi * 0.5 + math.radians(45.0 * k + 45.0)
        fc = surface_frame(ang, apothem, 0.0, 0.0)
        # Carve recessed MLI equipment bay
        add_box_at(bm_cut, fc @ Matrix.Translation((0, 0, 0.01)), (0.58, 0.84, 0.095), bevel_w=0.020)
        # Pillowed crinkled gold foil blanket bulging naturally inside the bay!
        add_curved_hull_patch(
            bm_gold, lambda _z: apothem - 0.028, ang, math.radians(33.0),
            -0.40, 0.40, r_in_off=-0.012, r_out_off=0.018,
            u_steps=10, v_steps=10, pillow=0.024,
        )
        for sy in (-0.24, 0.24):
            add_box_at(bm_comp, fc @ Matrix.Translation((0, sy, 0.002)), (0.58, 0.032, 0.016), bevel_w=0.004)

    # Front face (-Y -> Godot +Z): Armored overhanging brow + Twin Boolean-recessed downward landing windows!
    f_front = surface_frame(-math.pi * 0.5, apothem, 0.25, 0.0)
    add_box_at(bm_tps, f_front @ Matrix.Translation((0, 0.20, 0.024)), (0.68, 0.08, 0.065), bevel_w=0.012)
    for sx in (-0.175, 0.175):
        wm = f_front @ Matrix.Translation((sx, 0.0, 0.0)) @ Matrix.Rotation(math.radians(-14.0), 4, "X")
        add_trapezoid_prism_at(bm_cut, wm @ Matrix.Translation((0, 0, -0.025)), 0.28, 0.22, 0.28, 0.13, bevel_w=0.016)
        add_trapezoid_prism_at(bm_int, wm @ Matrix.Translation((0, 0, -0.085)), 0.29, 0.23, 0.29, 0.018, bevel_w=0.008)
        add_trapezoid_prism_at(bm_glass, wm @ Matrix.Translation((0, 0, -0.014)), 0.275, 0.215, 0.275, 0.008, bevel_w=0.004)
        # Standing lunar pilot console + glowing radar altimeter MFD inside each window
        dm = wm @ Matrix.Translation((0, -0.07, -0.055)) @ Matrix.Rotation(math.radians(24.0), 4, "X")
        add_box_at(bm_int, dm, (0.22, 0.10, 0.024), bevel_w=0.004)
        add_box_at(bm_glow_c if sx < 0 else bm_glow_a, dm @ Matrix.Translation((0, 0.01, 0.014)),
                   (0.14, 0.055, 0.006), bevel_w=0.001)
        add_box_at(bm_seat, wm @ Matrix.Translation((0, 0.02, -0.078)), (0.16, 0.18, 0.020), bevel_w=0.005)

    # Front lower Boolean-recessed EVA egress airlock door + yellow EVA handrails & boarding step
    f_door = surface_frame(-math.pi * 0.5, apothem, -0.22, 0.0)
    add_box_at(bm_cut, f_door @ Matrix.Translation((0, 0, -0.005)), (0.44, 0.48, 0.065), bevel_w=0.022)
    add_box_at(bm_ti, f_door @ Matrix.Translation((0, 0, -0.014)), (0.40, 0.44, 0.024), bevel_w=0.014)
    add_cylinder_at(bm_comp, f_door @ Matrix.Translation((0, 0.10, 0.001)), 0.058, 0.055, 0.012, segs=20)
    add_cylinder_at(bm_glass, f_door @ Matrix.Translation((0, 0.10, 0.005)), 0.042, 0.042, 0.006, segs=20)
    add_cylinder_at(bm_bronze, f_door @ Matrix.Translation((0.12, -0.05, 0.002)), 0.032, 0.030, 0.012, segs=16)
    add_box_at(bm_ti_dark, f_door @ Matrix.Translation((0.12, -0.05, 0.010)), (0.065, 0.014, 0.010), bevel_w=0.002)
    for sx in (-0.27, 0.27):
        hm = f_door @ Matrix.Translation((sx, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Z")
        add_grab_handle(bm_rail, hm, span=0.36, standoff=0.042, radius=0.010)
    add_grab_handle(bm_rail, f_door @ Matrix.Translation((0, -0.28, 0.0)), span=0.46, standoff=0.058, radius=0.011)

    # Left & Right recessed propellant bays with gleaming titanium spherical O2/RCS tanks!
    for side_ang in (0.0, math.pi):
        fs = surface_frame(side_ang, apothem, -0.02, 0.0)
        add_box_at(bm_cut, fs @ Matrix.Translation((0, 0, -0.01)), (0.58, 0.56, 0.11), bevel_w=0.020)
        for sx in (-0.155, 0.155):
            tm = fs @ Matrix.Translation((sx, 0.0, 0.015))
            bmesh.ops.create_uvsphere(bm_ti, u_segments=24, v_segments=14, radius=0.122, matrix=tm)
            add_box_at(bm_bronze, fs @ Matrix.Translation((sx, 0.0, 0.015)), (0.25, 0.032, 0.25), bevel_w=0.006)
        add_grab_handle(bm_rail, fs @ Matrix.Translation((0, 0.33, 0.0)), span=0.48, standoff=0.048, radius=0.0095)

    # Rear recessed avionics & radiator bay + 4 corner RCS clusters
    f_rear = surface_frame(math.pi * 0.5, apothem, 0.0, 0.0)
    add_box_at(bm_cut, f_rear @ Matrix.Translation((0, 0, -0.005)), (0.56, 0.76, 0.075), bevel_w=0.018)
    for ry in (-0.24, 0.0, 0.24):
        add_box_at(bm_ti, f_rear @ Matrix.Translation((0, ry, -0.012)), (0.48, 0.16, 0.026), bevel_w=0.006)
    for k in (0, 2, 4, 6):
        ang = -math.pi * 0.5 + math.radians(45.0 * k + 45.0)
        frcs = surface_frame(ang, apothem + 0.005, 0.48, 0.0)
        add_recessed_rcs_cluster(bm_cut, bm_comp, bm_ti_dark, frcs, scale=0.95)

    ob_hull = make_boolean_carved_obj(
        "lander_can_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"],
        col, uv_mode="box", uv_scale=1.7, smooth_angle_deg=26.0,
    )
    return [
        ob_hull,
        make_obj("lander_can_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.5),
        make_obj("lander_can_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("lander_can_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("lander_can_GoldMLI", bm_gold, mats["gold_mli"], col, "box", 0.9),
        make_obj("lander_can_TPS", bm_tps, mats["tps"], col, "top", 1.4),
        make_obj("lander_can_Composite", bm_comp, mats["composite"], col, "box", 1.1),
        make_obj("lander_can_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("lander_can_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("lander_can_Seat", bm_seat, mats["seat"], col, "box", 0.8),
        make_obj("lander_can_GlowCyan", bm_glow_c, mats["avionics_glow"], col, "box", 0.6),
        make_obj("lander_can_GlowAmber", bm_glow_a, mats["amber_glow"], col, "box", 0.6),
        make_obj("lander_can_Handrails", bm_rail, mats["handrail"], col, "box", 0.8),
    ]


# ---------------------------------------------------------------------------
# 4. PPD-12 Cupola Observatory (H=1.10, R_top=0.625, R_bot=0.94)
# Broad R=0.995m shouldered orbital turret with hollow 3D workstation interior
# visible through ALL 7 Boolean-carved panoramic windows!
# ---------------------------------------------------------------------------
def build_cupola_module(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    Z_BOT, Z_TOP = -0.55, 0.55
    R_TOP, R_BOT = 0.625, 0.940

    def turret_r(z: float) -> float:
        if z <= -0.16:
            # Muscular cushioned Whipple base shoulder swelling to R=0.995m
            u = max(0.0, min(1.0, (z - (-0.45)) / 0.29))
            return 0.945 + 0.050 * math.sin(u * math.pi)
        else:
            # Convex forged observation turret dome tapering smoothly to R_TOP=0.625
            u = max(0.0, min(1.0, (z - (-0.16)) / (0.48 - (-0.16))))
            return 0.915 + (0.635 - 0.915) * (u ** 1.12)

    def slope(z: float) -> float:
        return (turret_r(z + 0.015) - turret_r(z - 0.015)) / 0.030

    bm_hull = bmesh.new()
    add_lathe_profile(bm_hull, sample_dense_profile(turret_r, -0.45, 0.47, steps=26), segs=72, cap_bottom=True, cap_top=True)

    bm_cut = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_tps = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_seat = bmesh.new()
    bm_glow_c = bmesh.new()
    bm_glow_a = bmesh.new()
    bm_rail = bmesh.new()

    # Exact bottom R_BOT=0.940m berthing flange & top R_TOP=0.625m zenith bezel collar!
    add_solid_flange(bm_ti, R_BOT, Z_BOT, -0.44, segs=64, bevel=0.011)
    add_bolt_ring(bm_ti_dark, R_BOT - 0.001, -0.495, count=36, bolt_r=0.0085, bolt_h=0.011, radial_out=True)
    add_lathe_profile(bm_bronze, [(turret_r(-0.16) + 0.010, -0.178), (turret_r(-0.16) + 0.010, -0.145)], segs=72, cap_bottom=True, cap_top=True)
    add_collar_ring(bm_ti, R_TOP, 0.46, 0.45, Z_TOP, segs=64, bevel=0.010)
    add_bolt_ring(bm_ti_dark, 0.545, Z_TOP - 0.004, count=18, bolt_r=0.009, bolt_h=0.008)

    # Carve hollow cylindrical interior observatory chamber so ALL 7 windows look into one real 3D room!
    add_cylinder_at(bm_cut, Matrix.Translation((0, 0, 0.08)), 0.55, 0.46, 0.86, segs=36, cap=True)
    # Carve top zenith circular window opening straight into chamber
    add_cylinder_at(bm_cut, Matrix.Translation((0, 0, 0.47)), 0.455, 0.455, 0.24, segs=48, cap=True)
    # Recessed dark observatory tub liner + 360-degree robotic control console + central seat + glowing MFDs!
    add_collar_ring(bm_int, 0.555, 0.52, -0.34, 0.28, segs=36, bevel=0.004)
    add_solid_flange(bm_int, 0.55, -0.36, -0.32, segs=36, bevel=0.004)
    add_collar_ring(bm_comp, 0.50, 0.34, -0.06, 0.02, segs=24, bevel=0.006)
    for k in range(6):
        ca = -math.pi * 0.5 + math.radians(60.0 * k)
        cm = Matrix.Rotation(ca + math.pi * 0.5, 4, "Z") @ Matrix.Translation((0, -0.41, 0.04)) @ Matrix.Rotation(math.radians(28.0), 4, "X")
        add_box_at(bm_glow_c if k % 2 == 0 else bm_glow_a, cm, (0.15, 0.085, 0.008), bevel_w=0.002)
    add_box_at(bm_seat, Matrix.Translation((0, 0.06, -0.14)), (0.28, 0.26, 0.32), bevel_w=0.020)

    # Top Zenith cambered reflective glass dome pane (subtle dome curvature avoids flat mirror glare!)
    zen_prof = [
        (0.458, Z_TOP - 0.032),
        (0.458, Z_TOP - 0.024),
        (0.320, Z_TOP - 0.012),
        (0.160, Z_TOP - 0.006),
        (0.002, Z_TOP - 0.004),
    ]
    add_lathe_profile(bm_glass, zen_prof, segs=48, cap_bottom=True, cap_top=True)

    # 6 Boolean-carved perimeter trapezoidal windows + curved flush glass + open armored shutter petals!
    for i in range(6):
        ang = -math.pi * 0.5 + math.radians(60.0 * i)
        wz = 0.145
        wr = turret_r(wz)
        sl = slope(wz)
        fw = surface_frame(ang, wr, wz, sl)
        add_trapezoid_prism_at(bm_cut, fw @ Matrix.Translation((0, 0, -0.10)),
                               0.50, 0.35, 0.42, 0.32, bevel_w=0.022, bevel_segs=3)
        # Curved flush mirror glass sitting inside the carved mullion frame!
        add_curved_hull_patch(
            bm_glass, turret_r, ang, 0.50 / wr,
            wz - 0.205, wz + 0.205, r_in_off=-0.024, r_out_off=-0.014,
            u_steps=8, v_steps=6, pillow=0.003, taper_top=0.35 / 0.50,
        )
        # Articulated outward-open dark TPS/titanium micrometeoroid shutter flap + twin actuators
        sh_m = fw @ Matrix.Translation((0.0, -0.225, 0.072)) @ Matrix.Rotation(math.radians(-64.0), 4, "X")
        add_box_at(bm_tps, sh_m, (0.46, 0.14, 0.018), bevel_w=0.005)
        add_box_at(bm_ti, sh_m @ Matrix.Translation((0, 0, -0.008)), (0.44, 0.12, 0.008), bevel_w=0.002)
        for sx in (-0.17, 0.17):
            add_box_at(bm_ti_dark, fw @ Matrix.Translation((sx, -0.215, 0.032)), (0.022, 0.032, 0.048), bevel_w=0.003)

    # Between mullions: forged titanium rib caps & lower perimeter EVA handrails
    for i in range(6):
        ang = -math.pi * 0.5 + math.radians(60.0 * i + 30.0)
        fm = surface_frame(ang, turret_r(0.14), 0.14, slope(0.14))
        add_box_at(bm_ti, fm @ Matrix.Translation((0, 0, 0.004)), (0.11, 0.48, 0.020), bevel_w=0.006)
        fh = surface_frame(ang, turret_r(-0.30), -0.30, slope(-0.30))
        add_grab_handle(bm_rail, fh, span=0.36, standoff=0.044, radius=0.0095)

    ob_hull = make_boolean_carved_obj(
        "cupola_module_Hull", bm_hull, mats["hull_white"], bm_cut, mats["interior"],
        col, uv_mode="cyl", uv_scale=1.8,
    )
    return [
        ob_hull,
        make_obj("cupola_module_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("cupola_module_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("cupola_module_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.1),
        make_obj("cupola_module_TPS", bm_tps, mats["tps"], col, "box", 1.1),
        make_obj("cupola_module_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("cupola_module_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("cupola_module_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("cupola_module_Seat", bm_seat, mats["seat"], col, "box", 0.8),
        make_obj("cupola_module_GlowCyan", bm_glow_c, mats["avionics_glow"], col, "box", 0.6),
        make_obj("cupola_module_GlowAmber", bm_glow_a, mats["amber_glow"], col, "box", 0.6),
        make_obj("cupola_module_Handrails", bm_rail, mats["handrail"], col, "box", 0.8),
    ]


# ---------------------------------------------------------------------------
# 5. PPD-10 Crew Habitat Module (H=2.10, R_top=0.94, R_bot=0.94)
# Cushioned R=0.990m twin Whipple micrometeoroid barrels, golden CBM top well,
# 4 deeply Boolean-recessed lit cabin portholes & 2 flush curved airlocks!
# ---------------------------------------------------------------------------
def build_crew_hitchhiker(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    Z_BOT, Z_TOP = -1.05, 1.05
    R = 0.940

    def hab_r(z: float) -> float:
        az = abs(z)
        if az >= 0.90:
            return 0.935
        elif az <= 0.075:
            # Recessed central structural girth waist
            return 0.938
        else:
            # Two muscular cushioned Whipple micrometeoroid barrels swelling smoothly to R=0.990m!
            u = (az - 0.075) / (0.90 - 0.075)
            return 0.938 + 0.052 * (math.sin(u * math.pi) ** 0.62)

    def slope(z: float) -> float:
        return (hab_r(z + 0.015) - hab_r(z - 0.015)) / 0.030

    bm_hull = bmesh.new()
    add_lathe_profile(bm_hull, sample_dense_profile(hab_r, -0.91, 0.91, steps=44), segs=72, cap_bottom=True, cap_top=True)

    bm_cut = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_tps = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_glow_a = bmesh.new()
    bm_rail = bmesh.new()
    bm_orange = bmesh.new()

    # Exact R=0.940m top & bottom berthing collars + deep sculpted golden CBM docking hatch well on top!
    add_solid_flange(bm_ti, R, 0.90, Z_TOP - 0.060, segs=64, bevel=0.012)
    add_collar_ring(bm_ti, R, 0.82, Z_TOP - 0.064, Z_TOP, segs=64, bevel=0.008)
    add_collar_ring(bm_comp, 0.82, 0.70, Z_TOP - 0.064, Z_TOP - 0.006, segs=64, bevel=0.004)
    add_bolt_ring(bm_ti_dark, 0.76, Z_TOP - 0.004, count=28, bolt_r=0.010, bolt_h=0.008)
    add_golden_docking_well(bm_ti, bm_ti_dark, bm_bronze, bm_comp, 0.70, Z_TOP - 0.002, well_depth=0.076)

    add_solid_flange(bm_ti, R, Z_BOT, -0.90, segs=64, bevel=0.012)
    add_solid_flange(bm_tps, 0.84, Z_BOT + 0.001, -0.905, segs=48, bevel=0.008)
    add_bolt_ring(bm_ti_dark, R - 0.001, 0.975, count=36, bolt_r=0.0085, bolt_h=0.012, radial_out=True)
    add_bolt_ring(bm_ti_dark, R - 0.001, -0.975, count=36, bolt_r=0.0085, bolt_h=0.012, radial_out=True)

    # Central forged titanium & bronze structural girth clamp + crisp safety-orange orbital ID bands
    add_lathe_profile(bm_ti, [(0.962, -0.068), (0.962, 0.068)], segs=72, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_bronze, [(0.966, -0.022), (0.966, 0.022)], segs=72, cap_bottom=True, cap_top=True)
    add_bolt_ring(bm_ti_dark, 0.964, 0.044, count=32, bolt_r=0.0075, bolt_h=0.010, radial_out=True)
    add_bolt_ring(bm_ti_dark, 0.964, -0.044, count=32, bolt_r=0.0075, bolt_h=0.010, radial_out=True)
    for sz in (-1.0, 1.0):
        add_lathe_profile(bm_orange, sample_dense_profile(lambda z: hab_r(z) + 0.004, sz * 0.78 - 0.022, sz * 0.78 + 0.022, steps=3), segs=72, cap_bottom=True, cap_top=True)

    # 8 Longitudinal machined structural stringers hugging the curved Whipple barrels
    for i in range(8):
        ang = math.radians(45.0 * i + 22.5)
        for z0, z1 in [(-0.88, -0.08), (0.08, 0.88)]:
            add_curved_hull_patch(
                bm_ti_dark, hab_r, ang, math.radians(3.2),
                z0, z1, r_in_off=-0.006, r_out_off=0.012, u_steps=3, v_steps=10,
            )

    # 4 Deeply Boolean-recessed circular observation portholes with warm 3D cabin glow inside!
    for ang_deg in (-90 - 45, -90 + 45, 90 - 45, 90 + 45):
        fp = surface_frame(math.radians(ang_deg), hab_r(0.48), 0.48, slope(0.48))
        add_recessed_porthole(bm_cut, bm_ti, bm_glass, bm_int, bm_glow_a, fp, radius=0.135, depth=0.080)

    # 2 Flush hull-conforming curved crew airlock hatches (front -Y & rear +Y lower barrel)
    for ang_deg in (-90.0, 90.0):
        add_flush_curved_hatch(
            bm_cut, bm_ti, bm_comp, bm_ti_dark, bm_glass,
            hab_r, slope, math.radians(ang_deg), -0.48,
            width=0.46, height=0.58,
        )

    # Left & Right (+-X) Boolean-recessed active-thermal radiator louvre bays & dark TPS armor blocks
    for ang_deg in (0.0, 180.0):
        frad = surface_frame(math.radians(ang_deg), hab_r(0.48), 0.48, 0.0)
        add_box_at(bm_cut, frad @ Matrix.Translation((0, 0, -0.006)), (0.44, 0.56, 0.068), bevel_w=0.018)
        for ry in (-0.20, -0.10, 0.0, 0.10, 0.20):
            add_box_at(bm_ti, frad @ Matrix.Translation((0, ry, -0.010)), (0.38, 0.028, 0.022), bevel_w=0.004)
        add_curved_hull_patch(
            bm_tps, hab_r, math.radians(ang_deg), math.radians(24.0),
            -0.74, -0.22, r_in_off=-0.010, r_out_off=0.006, u_steps=8, v_steps=8,
        )
        fr_lo = surface_frame(math.radians(ang_deg), hab_r(-0.14), -0.14, slope(-0.14))
        add_grab_handle(bm_rail, fr_lo, span=0.38, standoff=0.046, radius=0.010)

    # Vertical EVA translation handrails flanking hatches & portholes
    for ang_deg in (-90 + 18, -90 - 18, 90 + 18, 90 - 18):
        for zz in (-0.48, 0.48):
            fr = surface_frame(math.radians(ang_deg), hab_r(zz), zz, slope(zz)) @ Matrix.Rotation(math.pi * 0.5, 4, "Z")
            add_grab_handle(bm_rail, fr, span=0.46, standoff=0.046, radius=0.010)

    ob_hull = make_boolean_carved_obj(
        "crew_hitchhiker_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"],
        col, uv_mode="cyl", uv_scale=2.05,
    )
    return [
        ob_hull,
        make_obj("crew_hitchhiker_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.8),
        make_obj("crew_hitchhiker_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.1),
        make_obj("crew_hitchhiker_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.2),
        make_obj("crew_hitchhiker_TPS", bm_tps, mats["tps"], col, "cyl", 1.5),
        make_obj("crew_hitchhiker_Composite", bm_comp, mats["composite"], col, "box", 1.1),
        make_obj("crew_hitchhiker_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("crew_hitchhiker_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("crew_hitchhiker_GlowAmber", bm_glow_a, mats["amber_glow"], col, "box", 0.6),
        make_obj("crew_hitchhiker_Handrails", bm_rail, mats["handrail"], col, "box", 0.9),
        make_obj("crew_hitchhiker_OrangeStripe", bm_orange, mats["stripe_orange"], col, "cyl", 1.0),
    ]


# ---------------------------------------------------------------------------
# 6. Probodobodyne OKTO Core (H=0.44, R_top=0.625, R_bot=0.625)
# Wide R=0.670m precision-machined octagonal titanium spacecraft bus with
# recessed scanned Foil002 gold Kapton MLI bays, star-trackers & golden top well!
# ---------------------------------------------------------------------------
def build_probe_core(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    Z_BOT, Z_TOP = -0.22, 0.22
    R = 0.625
    R_OCT = 0.670  # Muscular spacecraft avionics bus shoulders!

    bm_hull = bmesh.new()
    prof = [
        (0.610, -0.155),
        (R_OCT, -0.125),
        (R_OCT,  0.125),
        (0.610,  0.155),
    ]
    add_lathe_profile(bm_hull, prof, segs=8, cap_bottom=True, cap_top=True, phase=math.pi / 8.0)

    bm_cut = bmesh.new()
    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_gold = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_led_cyan = bmesh.new()
    bm_led_green = bmesh.new()

    # Exact R=0.625m circular top & bottom payload adapter collars + golden coaxial top avionics well!
    add_solid_flange(bm_ti, R, 0.150, Z_TOP - 0.038, segs=56, bevel=0.007)
    add_collar_ring(bm_ti, R, 0.54, Z_TOP - 0.040, Z_TOP, segs=56, bevel=0.006)
    add_collar_ring(bm_comp, 0.54, 0.45, Z_TOP - 0.040, Z_TOP - 0.005, segs=56, bevel=0.003)
    add_bolt_ring(bm_ti_dark, 0.495, Z_TOP - 0.004, count=16, bolt_r=0.0075, bolt_h=0.007)
    add_golden_docking_well(bm_ti, bm_ti_dark, bm_bronze, bm_comp, 0.45, Z_TOP - 0.002, well_depth=0.052)

    add_solid_flange(bm_ti, R, Z_BOT, -0.150, segs=56, bevel=0.008)
    add_bolt_ring(bm_ti_dark, R - 0.001, 0.186, count=24, bolt_r=0.0065, bolt_h=0.008, radial_out=True)
    add_bolt_ring(bm_ti_dark, R - 0.001, -0.186, count=24, bolt_r=0.0065, bolt_h=0.008, radial_out=True)

    apothem = R_OCT * math.cos(math.pi / 8.0)  # ~0.619m

    # 4 Recessed diagonal bays with pillowed scanned crinkled Gold Kapton MLI foil blankets!
    for k in (0, 2, 4, 6):
        ang = -math.pi * 0.5 + math.radians(45.0 * k + 45.0)
        fg = surface_frame(ang, apothem, 0.0, 0.0)
        add_box_at(bm_cut, fg @ Matrix.Translation((0, 0, -0.004)), (0.38, 0.23, 0.055), bevel_w=0.012)
        add_curved_hull_patch(
            bm_gold, lambda _z: apothem - 0.018, ang, math.radians(32.0),
            -0.105, 0.105, r_in_off=-0.010, r_out_off=0.014,
            u_steps=8, v_steps=6, pillow=0.018,
        )
        add_box_at(bm_comp, fg @ Matrix.Translation((0, 0, 0.002)), (0.39, 0.020, 0.012), bevel_w=0.002)

    # Front face (-Y): Recessed S-band phased-array patch antenna + glowing status LEDs!
    f_front = surface_frame(-math.pi * 0.5, apothem, 0.0, 0.0)
    add_box_at(bm_cut, f_front @ Matrix.Translation((0, 0, -0.005)), (0.36, 0.22, 0.048), bevel_w=0.012)
    add_box_at(bm_bronze, f_front @ Matrix.Translation((-0.055, 0.0, -0.010)), (0.16, 0.16, 0.014), bevel_w=0.003)
    for idx, ly in enumerate((-0.055, 0.0, 0.055)):
        add_box_at(bm_led_green if idx == 0 else bm_led_cyan,
                   f_front @ Matrix.Translation((0.105, ly, -0.008)), (0.050, 0.018, 0.010), bevel_w=0.002)

    # Left & Right faces (+-X): Recessed optical star-tracker telescopes with sun baffles & glass optics!
    for ang_deg in (0.0, 180.0):
        fs = surface_frame(math.radians(ang_deg), apothem, 0.0, 0.0)
        add_box_at(bm_cut, fs @ Matrix.Translation((0, 0, -0.010)), (0.34, 0.21, 0.068), bevel_w=0.012)
        st_m = fs @ Matrix.Translation((0.0, 0.0, 0.012)) @ Matrix.Rotation(math.radians(12.0), 4, "X")
        add_cylinder_at(bm_ti_dark, st_m, 0.048, 0.066, 0.068, segs=20)
        add_cylinder_at(bm_bronze, st_m @ Matrix.Translation((0, 0, -0.016)), 0.055, 0.055, 0.020, segs=20)
        add_cylinder_at(bm_glass, st_m @ Matrix.Translation((0, 0, 0.014)), 0.040, 0.040, 0.008, segs=20)
        add_cylinder_at(bm_led_cyan, st_m @ Matrix.Translation((0, 0, 0.004)), 0.022, 0.022, 0.006, segs=16)

    # Rear face (+Y): Recessed radiator fins & golden flight-umbilical socket
    f_rear = surface_frame(math.pi * 0.5, apothem, 0.0, 0.0)
    add_box_at(bm_cut, f_rear @ Matrix.Translation((0, 0, -0.005)), (0.36, 0.22, 0.048), bevel_w=0.012)
    for ry in (-0.065, -0.020, 0.025, 0.070):
        add_box_at(bm_ti, f_rear @ Matrix.Translation((-0.04, ry, -0.008)), (0.22, 0.016, 0.014), bevel_w=0.002)
    add_cylinder_at(bm_bronze, f_rear @ Matrix.Translation((0.115, 0.0, -0.006)), 0.036, 0.034, 0.018, segs=16)

    ob_hull = make_boolean_carved_obj(
        "probe_core_Hull", bm_hull, mats["hull_ti"], bm_cut, mats["composite"],
        col, uv_mode="box", uv_scale=1.0, smooth_angle_deg=25.0,
    )
    return [
        ob_hull,
        make_obj("probe_core_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("probe_core_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.9),
        make_obj("probe_core_Bronze", bm_bronze, mats["bronze"], col, "box", 0.9),
        make_obj("probe_core_GoldMLI", bm_gold, mats["gold_mli"], col, "box", 0.8),
        make_obj("probe_core_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj("probe_core_Glass", bm_glass, mats["glass"], col, "box", 0.6),
        make_obj("probe_core_LedCyan", bm_led_cyan, mats["avionics_glow"], col, "box", 0.5),
        make_obj("probe_core_LedGreen", bm_led_green, mats["green_glow"], col, "box", 0.5),
    ]


# ---------------------------------------------------------------------------
# QA Audit, GLB Export, HDRI Icon Studio & Live Showcase Presentation
# ---------------------------------------------------------------------------

def qa_check_capsule(part_id: str, objs: list[bpy.types.Object], expected_h: float, expected_r: float) -> dict:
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
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "h_expected": expected_h,
        "h_actual": round(max_b.z - min_b.z, 3),
        "r_mating": expected_r,
        "r_max_chine": round(max(abs(min_b.x), abs(max_b.x), abs(min_b.y), abs(max_b.y)), 3),
        "missing_uv": missing_uv,
    }


def export_capsule_glb(part_id: str, objs: list[bpy.types.Object]) -> str:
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

    add_area("StudioKeyBar",  (4.6, -5.2, 2.0), (0, 0, 0), 255.0, 3.2, (1.0, 0.96, 0.90))
    add_area("StudioCoolFill", (-4.4, -3.5, 1.6), (0, 0, 0), 130.0, 4.0, (0.70, 0.85, 1.0))
    add_area("StudioRimBar",  (-2.5,  4.8, 2.8), (0, 0, 0), 265.0, 3.0, (0.90, 0.95, 1.0))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_data.lens = 58.0  # Telephoto studio lens — zero wide-angle distortion!
    cam_obj = bpy.data.objects.new("StudioCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return cam_obj, studio_col


def render_capsule_icon(scene: bpy.types.Scene, cam_obj: bpy.types.Object,
                        part_id: str, objs: list[bpy.types.Object], max_dim: float) -> str:
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"

    for ob in bpy.data.objects:
        if ob.type == "MESH":
            ob.hide_render = ob not in objs

    dist = max_dim * 2.75
    pos = Vector((dist * 0.54, -dist * 0.84, dist * 0.44))
    cam_obj.location = pos
    cam_obj.rotation_euler = (Vector((0.0, 0.0, 0.0)) - pos).to_track_quat("-Z", "Y").to_euler()

    out_png = os.path.join(ICONS_DIR, f"icon_{part_id}.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


def configure_live_gui_viewport(showcase_center: Vector):
    """Configures any open Blender 3D Viewport on DISPLAY=:0 to Material/HDRI Lookdev framing all 6 capsules!"""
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
                            space.region_3d.view_distance = 11.2
                            space.region_3d.view_perspective = "PERSP"


def run_live_pipeline(showcase_render_path: str = "") -> dict:
    clear_scene_clean()
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    setup_live_hdri_world(scene, strength=1.18)
    mats = build_materials()

    specs = [
        ("command_pod",       build_command_pod,       1.50, 0.625, 1.72),
        ("command_pod_heavy", build_command_pod_heavy, 1.70, 0.940, 2.18),
        ("lander_can",        build_lander_can,        1.40, 0.940, 2.08),
        ("cupola_module",     build_cupola_module,     1.10, 0.940, 2.02),
        ("crew_hitchhiker",   build_crew_hitchhiker,   2.10, 0.940, 2.45),
        ("probe_core",        build_probe_core,        0.44, 0.625, 1.44),
    ]

    capsule_objs = {}
    qa_reports = []

    for pid, builder, exp_h, exp_r, _icon_dim in specs:
        col = bpy.data.collections.new(f"Capsule_{pid}")
        scene.collection.children.link(col)
        objs = builder(mats, col)
        capsule_objs[pid] = objs

        report = qa_check_capsule(pid, objs, exp_h, exp_r)
        glb_path = export_capsule_glb(pid, objs)
        report["glb_kb"] = round(os.path.getsize(glb_path) / 1024.0, 1)
        qa_reports.append(report)

    cam_obj, studio_col = setup_studio_lights_and_cam(scene)
    for pid, _b, _eh, _er, icon_dim in specs:
        render_capsule_icon(scene, cam_obj, pid, capsule_objs[pid], icon_dim)

    # Arrange all 6 capsules side-by-side on a dark reflective lookdev pedestal in live Blender!
    xs = [-6.2, -3.7, -1.2, 1.3, 3.8, 6.1]
    for idx, (pid, _b, exp_h, _er, _id) in enumerate(specs):
        for ob in capsule_objs[pid]:
            ob.hide_render = False
            ob.location = Vector((xs[idx], 0.0, exp_h * 0.5))

    # Add a sleek dark reflective studio floor slab (solely in .blend showcase, NOT exported into GLBs!)
    bm_ped = bmesh.new()
    add_box_at(bm_ped, Matrix.Translation((0.0, 0.2, -0.06)), (16.5, 6.5, 0.12), bevel_w=0.03)
    mat_ped = make_solid_mat("M_Studio_Floor", (0.045, 0.055, 0.070), metallic=0.25, roughness=0.18, coat_weight=0.65, coat_rough=0.10)
    make_obj("Studio_Reflective_Floor", bm_ped, mat_ped, studio_col, "top", 4.0)

    # Frame camera for high-res HDRI showcase render of ALL 6 capsules edge-to-edge!
    cam_obj.data.lens = 42.0
    cam_pos = Vector((0.1, -15.4, 3.95))
    cam_target = Vector((0.0, 0.0, 0.88))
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


def export_only_all_glbs() -> list[dict]:
    """Fast 2-second live MCP re-export of all 6 capsule GLBs at origin without re-rendering showcase."""
    reports = []
    specs = [
        ("command_pod",       1.50, 0.625),
        ("command_pod_heavy", 1.70, 0.940),
        ("lander_can",        1.40, 0.940),
        ("cupola_module",     1.10, 0.940),
        ("crew_hitchhiker",   2.10, 0.940),
        ("probe_core",        0.44, 0.625),
    ]
    for pid, eh, er in specs:
        col = bpy.data.collections.get(f"Capsule_{pid}")
        if not col:
            continue
        objs = list(col.objects)
        saved_locs = [ob.location.copy() for ob in objs]
        for ob in objs:
            ob.location = Vector((0.0, 0.0, 0.0))
        bpy.context.view_layer.update()
        rep = qa_check_capsule(pid, objs, eh, er)
        glb_path = export_capsule_glb(pid, objs)
        rep["glb_kb"] = round(os.path.getsize(glb_path) / 1024.0, 1)
        reports.append(rep)
        for ob, loc in zip(objs, saved_locs):
            ob.location = loc
    bpy.context.view_layer.update()
    return reports


if __name__ == "__main__":
    out = run_live_pipeline()
    print("@@JSON@@" + json.dumps(out, indent=2))
