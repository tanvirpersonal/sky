#!/usr/bin/env python3
"""
Live Blender 5.3 MCP Aerospace Fuel Tank & Propellant Adapter Sculptor for Skyward.

Inspired directly by the 6 photorealistic hero capsules (`live_capsules_mcp.py`), sharing the
exact same CC0 2K PBR texture ecosystem (`assets/textures/capsules/T_Cap_*_2K_*.png` +
`T_Tank_CryoFoam_2K_*.png`), Poly Haven `aircraft_workshop_01_2k.hdr` reflection studio,
glossy clearcoated off-white aerospace ceramic lacquer, brushed titanium & golden-bronze
Marman clamp rings, curved black-TPS Saturn roll-pattern panels, crinkled Gold Kapton MLI,
and EXACT-Boolean inward-carved umbilical/inspection bays.

Sculpts ALL 10 existing Fuel-category tanks & adapters with exact PartCatalog mating dimensions:
  1. fuel_tank_oscar  (Oscar-B 0.625m Micro Tank)     H=0.56, R=0.340
  2. fuel_tank_tiny   (FL-T100 Fuel Tank)             H=0.70, R=0.625
  3. fuel_tank_small  (FL-T200 Fuel Tank)             H=1.20, R=0.625
  4. fuel_tank_large  (FL-T800 Core Fuel Tank)        H=2.80, R=0.625
  5. rcs_tank         (FL-R25 Monopropellant Tank)    H=0.56, R=0.625
  6. tank_adapter     (FL-A10 Conical Fuel Adapter)   H=1.10, R_top=0.625, R_bot=0.940
  7. fuel_tank_heavy  (Rockomax X200-32 Heavy Tank)   H=2.60, R=0.940
  8. fuel_tank_jumbo  (Jumbo-64 Cryogenic Core Tank)  H=4.80, R=0.940
  9. adapter_super    (S3-S2 Super-Heavy Adapter)     H=1.40, R_top=0.940, R_bot=1.300
 10. fuel_tank_super  (S3-14400 Super-Heavy Tank)     H=4.60, R=1.300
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
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_fuel_tanks.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene Cleanup, HDRI Lookdev & Shared Capsule-Matched 2K PBR Material Library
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


def setup_live_hdri_world(scene: bpy.types.Scene, strength: float = 1.18) -> bpy.types.World:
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
    scene.view_settings.exposure = -0.06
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
        # Primary paintable surfaces (PAW Paint Variants tint these cleanly!)
        "hull_white": make_pbr_tex_mat(
            "M_Cap_Hull_Paint", "T_Cap_HullWhite_2K",
            normal_strength=0.92, rough_mult=0.84, coat_weight=0.82, coat_rough=0.08,
        ),
        "tank_cryo": make_pbr_tex_mat(
            "M_Cap_Tank_Cryo", "T_Tank_CryoFoam_2K",
            normal_strength=1.08, rough_mult=0.94, coat_weight=0.06, coat_rough=0.42,
        ),
        # Protected metallic, thermal & detail hardware ("Dark" prevents PAW over-tinting!)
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
            normal_strength=1.12, rough_mult=0.76, coat_weight=0.36, coat_rough=0.18,
            uv_scale=(2.0, 2.0),
        ),
        "composite": make_pbr_tex_mat(
            "M_Cap_Dark_Composite", "T_Cap_DarkComposite_2K",
            normal_strength=0.88, rough_mult=0.82, coat_weight=0.45, coat_rough=0.12,
            uv_scale=(3.2, 3.2),
        ),
        "gold_mli": make_pbr_tex_mat(
            "M_Cap_Dark_GoldMLI", "T_Cap_GoldMLI_2K",
            normal_strength=1.38, rough_mult=0.82,
        ),
        "yellow_bottle": make_solid_mat(
            "M_Cap_Dark_YellowHandrail", (0.94, 0.70, 0.12),
            metallic=0.26, roughness=0.24, coat_weight=0.72, coat_rough=0.09,
        ),
        "stripe_orange": make_solid_mat(
            "M_Cap_Dark_SafetyOrange", (0.86, 0.30, 0.07),
            metallic=0.08, roughness=0.26, coat_weight=0.65, coat_rough=0.11,
        ),
        "avionics_glow": make_solid_mat(
            "M_Cap_Dark_Emissive", (0.06, 0.18, 0.28),
            metallic=0.0, roughness=0.20,
            emission=(0.22, 0.78, 1.0), emission_strength=4.0,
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
    }


# ---------------------------------------------------------------------------
# High-Craft BMesh, Curved Hull-Conforming Patch & EXACT Boolean Helpers
# ---------------------------------------------------------------------------

def project_uvs_on_bm(bm: bmesh.types.BMesh, uv_mode: str = "box", uv_scale: float = 1.8, cyl_wraps: float = 2.0):
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        if uv_mode == "cyl" and f.material_index == 0:
            # Cap faces (near-vertical normals) use planar top projection to avoid polar stretching
            if abs(f.normal.z) > 0.88:
                for loop in f.loops:
                    co = loop.vert.co
                    loop[uv_layer].uv = (co.x / max(uv_scale, 0.2) + 0.5, co.y / max(uv_scale, 0.2) + 0.5)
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
             uv_scale: float = 1.8, smooth_angle_deg: float = 31.0,
             cyl_wraps: float = 2.0) -> bpy.types.Object:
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


def make_boolean_carved_obj(name: str, bm_base: bmesh.types.BMesh, mat_base: bpy.types.Material,
                            bm_cutter: bmesh.types.BMesh, mat_pocket: bpy.types.Material,
                            col: bpy.types.Collection, uv_mode: str = "cyl",
                            uv_scale: float = 1.8, smooth_angle_deg: float = 31.0,
                            cyl_wraps: float = 2.0) -> bpy.types.Object:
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

        bm_clean = bmesh.new()
        bm_clean.from_mesh(me_res)
        bmesh.ops.remove_doubles(bm_clean, verts=bm_clean.verts, dist=8e-5)
        bmesh.ops.recalc_face_normals(bm_clean, faces=bm_clean.faces)
        project_uvs_on_bm(bm_clean, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=cyl_wraps)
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
        project_uvs_on_bm(bm_uv, uv_mode=uv_mode, uv_scale=uv_scale, cyl_wraps=cyl_wraps)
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


def add_curved_hull_patch(bm: bmesh.types.BMesh, r_func, ang_center: float, ang_span: float,
                          z_bot: float, z_top: float, r_in_off: float, r_out_off: float,
                          u_steps: int = 16, v_steps: int = 8, pillow: float = 0.0):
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
            # Keep chamfered outer edge strictly outside the 64-gon base hull (zero z-fighting zig-zags!)
            chamfer = 0.72 + 0.28 * min(edge_u, edge_v)
            ro = rb + r_in_off + (r_out_off - r_in_off) * chamfer + bulge
            ri = rb + r_in_off
            ca, sa = math.cos(a), math.sin(a)
            row_o.append(bm.verts.new((ca * ro, sa * ro, z)))
            row_i.append(bm.verts.new((ca * ri, sa * ri, z)))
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


def add_cylinder_at(bm: bmesh.types.BMesh, mat4: Matrix, r_bot: float, r_top: float,
                    height: float, segs: int = 20, cap: bool = True):
    bmesh.ops.create_cone(
        bm, cap_ends=cap, cap_tris=False, segments=segs,
        radius1=r_bot, radius2=r_top, depth=height, matrix=mat4,
    )


def add_uv_sphere_at(bm: bmesh.types.BMesh, mat4: Matrix, radius: float, u_segs: int = 22, v_segs: int = 14):
    bmesh.ops.create_uvsphere(
        bm, u_segments=u_segs, v_segments=v_segs, radius=radius, matrix=mat4,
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


def add_collar_ring(bm: bmesh.types.BMesh, r_outer: float, r_inner: float,
                    z_bot: float, z_top: float, segs: int = 64, bevel: float = 0.008):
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
    add_lathe_profile(bm, profile, segs=segs, cap_bottom=False, cap_top=False)


# ---------------------------------------------------------------------------
# Capsule-Inspired Reusable Tank Hardware Assemblies
# ---------------------------------------------------------------------------

def add_tank_marman_ends(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                         bm_bronze: bmesh.types.BMesh, r_top: float, r_bot: float,
                         h: float, ring_h: float = 0.055, bolt_cnt: int = 24, segs: int = 64):
    """
    Signature KSP2/Capsule machined Marman clamp flanges + golden-bronze inner torque collars +
    recessed bulkhead domes + hex bolt rows flush at Z = +-H/2 with EXACT mating radii!
    """
    hh = h * 0.5
    # Bottom end ring (exact mating plane at Z = -hh, radius r_bot)
    add_collar_ring(bm_ti_dark, r_bot + 0.008, r_bot * 0.80, -hh, -hh + ring_h * 0.52, segs=segs, bevel=0.006)
    add_collar_ring(bm_ti, r_bot + 0.012, r_bot * 0.84, -hh + ring_h * 0.50, -hh + ring_h * 1.15, segs=segs, bevel=0.006)
    add_collar_ring(bm_bronze, r_bot + 0.005, r_bot * 0.90, -hh + ring_h * 1.13, -hh + ring_h * 1.38, segs=segs, bevel=0.004)
    add_bolt_ring(bm_ti_dark, r_bot + 0.011, -hh + ring_h * 0.82, bolt_cnt,
                  bolt_r=max(0.007, r_bot * 0.011), bolt_h=0.011, radial_out=True)
    # Recessed lower cryo pressure bulkhead dome (visible when tank is bottom of stage!)
    dome_bot = [
        (r_bot * 0.82, -hh + 0.002),
        (r_bot * 0.72, -hh + ring_h * 0.65),
        (r_bot * 0.45, -hh + ring_h * 1.15),
        (r_bot * 0.14, -hh + ring_h * 1.30),
    ]
    add_lathe_profile(bm_ti_dark, dome_bot, segs=36, cap_bottom=False, cap_top=True)
    add_cylinder_at(bm_bronze, Matrix.Translation((0, 0, -hh + ring_h * 0.95)),
                    r_bot * 0.11, r_bot * 0.09, ring_h * 0.8, segs=18)

    # Top end ring (exact mating plane at Z = +hh, radius r_top)
    add_collar_ring(bm_ti_dark, r_top + 0.008, r_top * 0.80, hh - ring_h * 0.52, hh, segs=segs, bevel=0.006)
    add_collar_ring(bm_ti, r_top + 0.012, r_top * 0.84, hh - ring_h * 1.15, hh - ring_h * 0.50, segs=segs, bevel=0.006)
    add_collar_ring(bm_bronze, r_top + 0.005, r_top * 0.90, hh - ring_h * 1.38, hh - ring_h * 1.13, segs=segs, bevel=0.004)
    add_bolt_ring(bm_ti_dark, r_top + 0.011, hh - ring_h * 0.82, bolt_cnt,
                  bolt_r=max(0.007, r_top * 0.011), bolt_h=0.011, radial_out=True)
    # Recessed upper dome bulkhead
    dome_top = [
        (r_top * 0.14, hh - ring_h * 1.30),
        (r_top * 0.45, hh - ring_h * 1.15),
        (r_top * 0.72, hh - ring_h * 0.65),
        (r_top * 0.82, hh - 0.002),
    ]
    add_lathe_profile(bm_ti_dark, dome_top, segs=36, cap_bottom=True, cap_top=False)
    add_cylinder_at(bm_bronze, Matrix.Translation((0, 0, hh - ring_h * 0.95)),
                    r_top * 0.09, r_top * 0.11, ring_h * 0.8, segs=18)


def add_girth_band(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                   bm_bronze: bmesh.types.BMesh, r: float, z_c: float, band_h: float = 0.070,
                   bolt_cnt: int = 24, segs: int = 64):
    add_collar_ring(bm_ti, r + 0.013, r - 0.015, z_c - band_h * 0.5, z_c + band_h * 0.5, segs=segs, bevel=0.006)
    add_collar_ring(bm_bronze, r + 0.016, r, z_c - band_h * 0.16, z_c + band_h * 0.16, segs=segs, bevel=0.003)
    add_bolt_ring(bm_ti_dark, r + 0.012, z_c + band_h * 0.30, bolt_cnt, bolt_r=max(0.006, r * 0.009), bolt_h=0.010, radial_out=True)
    add_bolt_ring(bm_ti_dark, r + 0.012, z_c - band_h * 0.30, bolt_cnt, bolt_r=max(0.006, r * 0.009), bolt_h=0.010, radial_out=True, phase=math.pi / bolt_cnt)


def add_lox_feedline(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                     bm_bronze: bmesh.types.BMesh, r_func, ang: float,
                     z0: float, z1: float, pipe_r: float = 0.022, num_clamps: int = 4, slope: float = 0.0):
    ca, sa = math.cos(ang), math.sin(ang)
    standoff = pipe_r + 0.012
    steps = max(4, num_clamps * 2)
    pts = [Vector((ca * (r_func(z0) - 0.025), sa * (r_func(z0) - 0.025), z0))]
    for i in range(steps + 1):
        t = i / steps
        z = z0 + (z1 - z0) * t
        r = r_func(z) + standoff
        pts.append(Vector((ca * r, sa * r, z)))
    pts.append(Vector((ca * (r_func(z1) - 0.025), sa * (r_func(z1) - 0.025), z1)))
    add_tube_path(bm_ti, pts, pipe_r, segs=10)

    # Golden-bronze end bulkhead sockets & dark titanium saddle clamps
    for z_end in (z0, z1):
        f_end = surface_frame(ang, r_func(z_end) + 0.004, z_end, slope)
        add_cylinder_at(bm_bronze, f_end, pipe_r * 1.55, pipe_r * 1.30, 0.036, segs=12)
    for ci in range(num_clamps):
        tc = (ci + 0.5) / num_clamps
        zc = z0 + (z1 - z0) * tc
        fc = surface_frame(ang, r_func(zc) + standoff * 0.55, zc, slope)
        add_box_at(bm_ti_dark, fc, (pipe_r * 3.4, pipe_r * 1.5, standoff * 1.55), bevel_w=0.003)
        # Bronze clamp strap over pipe
        fc_top = surface_frame(ang, r_func(zc) + standoff + pipe_r * 0.55, zc, slope)
        add_box_at(bm_bronze, fc_top, (pipe_r * 2.5, pipe_r * 0.9, pipe_r * 0.7), bevel_w=0.002)


def add_cable_raceway(bm_comp: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                      bm_bronze: bmesh.types.BMesh, r_func, ang: float,
                      z0: float, z1: float, width: float = 0.085, depth: float = 0.026,
                      num_straps: int = 4, slope: float = 0.0):
    zm = 0.5 * (z0 + z1)
    span_h = z1 - z0
    if abs(slope) < 1e-4:
        f_mid = surface_frame(ang, r_func(zm) + depth * 0.35, zm, 0.0)
        add_box_at(bm_comp, f_mid, (width, span_h, depth), bevel_w=min(0.007, depth * 0.28))
    else:
        # Build tapered curved raceway patch hugging the cone seamlessly
        ang_span = width / max(r_func(zm), 0.25)
        add_curved_hull_patch(bm_comp, r_func, ang, ang_span, z0, z1, -0.004, depth, u_steps=4, v_steps=6)
    for si in range(num_straps):
        ts = (si + 0.5) / num_straps
        zs = z0 + span_h * ts
        fs = surface_frame(ang, r_func(zs) + depth * 0.55, zs, slope)
        add_box_at(bm_ti_dark, fs, (width * 1.18, 0.028, depth * 0.95), bevel_w=0.003)
    for z_end in (z0 + 0.03, z1 - 0.03):
        fe = surface_frame(ang, r_func(z_end) + depth * 0.65, z_end, slope)
        add_box_at(bm_bronze, fe, (width * 0.68, 0.044, depth * 0.65), bevel_w=0.003)


def add_recessed_umbilical_bay(bm_cut: bmesh.types.BMesh, bm_ti: bmesh.types.BMesh,
                               bm_ti_dark: bmesh.types.BMesh, bm_bronze: bmesh.types.BMesh,
                               bm_led: bmesh.types.BMesh, r_func, ang: float, z_c: float,
                               w: float = 0.20, h: float = 0.22, cut_depth: float = 0.048,
                               slope: float = 0.0):
    f = surface_frame(ang, r_func(z_c), z_c, slope)
    # Inward Boolean pocket cavity
    add_box_at(bm_cut, f @ Matrix.Translation((0.0, 0.0, -cut_depth * 0.22)),
               (w, h, cut_depth * 1.45), bevel_w=min(0.010, w * 0.08))
    # Beveled titanium frame rails around recess opening
    t = max(0.012, w * 0.075)
    for sy in (-h * 0.5, h * 0.5):
        add_box_at(bm_ti_dark, f @ Matrix.Translation((0.0, sy, 0.002)), (w + t * 1.6, t, 0.018), bevel_w=0.003)
    for sx in (-w * 0.5, w * 0.5):
        add_box_at(bm_ti_dark, f @ Matrix.Translation((sx, 0.0, 0.002)), (t, h + t * 1.6, 0.018), bevel_w=0.003)
    # Recessed backplate & twin golden-bronze cryogenic quick-disconnect sockets
    z_in = -cut_depth * 0.42
    add_box_at(bm_ti_dark, f @ Matrix.Translation((0.0, 0.0, z_in - 0.006)), (w * 0.90, h * 0.90, 0.014), bevel_w=0.002)
    add_cylinder_at(bm_bronze, f @ Matrix.Translation((-w * 0.20, h * 0.14, z_in + 0.010)),
                    w * 0.14, w * 0.12, 0.026, segs=16)
    add_cylinder_at(bm_bronze, f @ Matrix.Translation((w * 0.20, h * 0.14, z_in + 0.010)),
                    w * 0.12, w * 0.10, 0.026, segs=16)
    add_box_at(bm_ti, f @ Matrix.Translation((0.0, -h * 0.20, z_in + 0.008)), (w * 0.68, h * 0.18, 0.018), bevel_w=0.003)
    add_box_at(bm_led, f @ Matrix.Translation((w * 0.28, -h * 0.34, z_in + 0.006)), (w * 0.18, h * 0.08, 0.010), bevel_w=0.002)


def add_intertank_stringer_belt(bm_ti: bmesh.types.BMesh, bm_ti_dark: bmesh.types.BMesh,
                                bm_bronze: bmesh.types.BMesh, r_func, z_bot: float, z_top: float,
                                rib_count: int = 24, rib_w: float = 0.024, rib_d: float = 0.022,
                                segs: int = 64, slope: float = 0.0):
    """NASA SLS / Saturn-V machined corrugated intertank barrel with external vertical stringers!"""
    rb = r_func(z_bot)
    rt = r_func(z_top)
    # Brushed-titanium base shell cleanly proud of the cryo foam / white hull behind it!
    prof = [(rb + 0.005, z_bot), (rt + 0.005, z_top)]
    add_lathe_profile(bm_ti, prof, segs=segs, cap_bottom=False, cap_top=False)
    # Border collar bands
    add_collar_ring(bm_ti_dark, rb + rib_d * 0.92, rb - 0.010, z_bot, z_bot + 0.044, segs=segs, bevel=0.005)
    add_collar_ring(bm_ti_dark, rt + rib_d * 0.92, rt - 0.010, z_top - 0.044, z_top, segs=segs, bevel=0.005)
    add_collar_ring(bm_bronze, rb + rib_d * 1.02, rb, z_bot + 0.042, z_bot + 0.060, segs=segs, bevel=0.003)
    add_collar_ring(bm_bronze, rt + rib_d * 1.02, rt, z_top - 0.060, z_top - 0.042, segs=segs, bevel=0.003)
    # Sculpted vertical/tapered stringer ribs
    zm = 0.5 * (z_bot + z_top)
    rh = (z_top - z_bot) - 0.06
    for i in range(rib_count):
        a = 2.0 * math.pi * i / rib_count
        fr = surface_frame(a, r_func(zm) + 0.005 + rib_d * 0.40, zm, slope)
        add_box_at(bm_ti, fr, (rib_w, rh, rib_d), bevel_w=min(0.004, rib_w * 0.22))


def add_saturn_roll_panels(bm_tps: bmesh.types.BMesh, r_func, z_bot: float, z_top: float,
                           quadrants: tuple = (0, 2), r_out: float = 0.0075):
    """Curved hull-conforming glossy black Saturn-V roll-pattern panels (exact 64-gon matching, zero zig-zag!)."""
    for q in quadrants:
        ang_c = q * (math.pi * 0.5) + math.pi * 0.25
        add_curved_hull_patch(bm_tps, r_func, ang_c, math.pi * 0.47, z_bot, z_top, -0.001, max(r_out, 0.0075), u_steps=16, v_steps=6)


# ---------------------------------------------------------------------------
# 10 Individual Photorealistic Fuel Tank & Propellant Adapter Builders
# ---------------------------------------------------------------------------

def build_fuel_tank_oscar(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """1. Oscar-B 0.625m Micro Tank (H=0.56, R=0.340) — Deep-space probe bus with Gold MLI bays."""
    H, R = 0.56, 0.340
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_gold, bm_comp, bm_led = [bmesh.new() for _ in range(6)]

    # Smooth slightly-crowned micro tank body
    prof = [
        (R * 0.96, -hh + 0.042), (R * 1.01, -hh + 0.085),
        (R * 1.015, 0.0),
        (R * 1.01, hh - 0.085), (R * 0.96, hh - 0.042),
    ]
    add_lathe_profile(bm_hull, prof, segs=48)
    r_fn = lambda _z: R * 1.012

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.044, bolt_cnt=16, segs=48)

    # 4 pillowed Gold Kapton MLI thermal blankets recessed between structural ribs
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        add_curved_hull_patch(bm_gold, r_fn, a, math.radians(52.0), -hh + 0.10, hh - 0.10, -0.004, 0.009, u_steps=8, v_steps=6, pillow=0.010)
        fa = surface_frame(i * math.pi * 0.5, R * 1.015, 0.0, 0.0)
        add_box_at(bm_ti_dark, fa, (0.028, H - 0.13, 0.016), bevel_w=0.003)

    # Dual braided micro propellant feedline loops & telemetry LED
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.10, hh - 0.10, pipe_r=0.012, num_clamps=2)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.10, hh - 0.10, width=0.052, depth=0.016, num_straps=2)
    f_led = surface_frame(math.pi * 0.5, R * 1.018, 0.0, 0.0)
    add_box_at(bm_bronze, f_led, (0.070, 0.070, 0.014), bevel_w=0.002)
    add_box_at(bm_led, f_led @ Matrix.Translation((0.0, 0.022, 0.008)), (0.036, 0.012, 0.006), bevel_w=0.001)

    return [
        make_boolean_carved_obj("oscar_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 1.2),
        make_obj("oscar_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.0),
        make_obj("oscar_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.8),
        make_obj("oscar_Bronze", bm_bronze, mats["bronze"], col, "box", 0.8),
        make_obj("oscar_GoldMLI", bm_gold, mats["gold_mli"], col, "cyl", 0.8),
        make_obj("oscar_Composite", bm_comp, mats["composite"], col, "box", 0.8),
        make_obj("oscar_Led", bm_led, mats["avionics_glow"], col, "box", 0.5),
    ]


def build_fuel_tank_tiny(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """2. FL-T100 Fuel Tank (H=0.70, R=0.625) — Compact upper-stage tank matching Mk1 capsule."""
    H, R = 0.70, 0.625
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_orange, bm_led = [bmesh.new() for _ in range(6)]

    prof = [
        (R * 0.985, -hh + 0.055), (R * 1.008, -hh + 0.10),
        (R * 1.012, 0.0),
        (R * 1.008, hh - 0.10), (R * 0.985, hh - 0.055),
    ]
    add_lathe_profile(bm_hull, prof, segs=64)
    r_fn = lambda _z: R * 1.010

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.052, bolt_cnt=24, segs=64)
    # Crisp aerospace safety-orange accent ring
    add_collar_ring(bm_orange, R * 1.015, R * 0.995, hh - 0.145, hh - 0.105, segs=64, bevel=0.003)

    # 2 EXACT-Boolean recessed fueling/umbilical bays + LOX transfer loop + cable raceway
    for ang in (-math.pi * 0.5, math.pi * 0.5):
        add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, ang, -0.02, w=0.22, h=0.22, cut_depth=0.050)
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.12, hh - 0.12, pipe_r=0.018, num_clamps=2)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.12, hh - 0.12, width=0.072, depth=0.022, num_straps=2)

    return [
        make_boolean_carved_obj("tiny_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 1.6),
        make_obj("tiny_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("tiny_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("tiny_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("tiny_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("tiny_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.2),
        make_obj("tiny_Led", bm_led, mats["amber_glow"], col, "box", 0.5),
    ]


def build_fuel_tank_small(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """3. FL-T200 Fuel Tank (H=1.20, R=0.625) — Versatile orbital transfer & lander cryogenic tank."""
    H, R = 1.20, 0.625
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_tps, bm_orange, bm_led = [bmesh.new() for _ in range(7)]

    prof = [
        (R * 0.985, -hh + 0.058), (R * 1.008, -hh + 0.11),
        (R * 1.010, -0.05), (R * 0.996, -0.03), (R * 0.996, 0.03), (R * 1.010, 0.05),
        (R * 1.008, hh - 0.11), (R * 0.985, hh - 0.058),
    ]
    add_lathe_profile(bm_hull, prof, segs=64)
    r_fn = lambda _z: R * 1.009

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.054, bolt_cnt=24, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.006, 0.0, band_h=0.064, bolt_cnt=24, segs=64)

    # Curved dark-TPS accent band & crisp safety-orange stripe
    add_saturn_roll_panels(bm_tps, r_fn, -hh + 0.12, -0.08, quadrants=(0, 2), r_out=0.004)
    add_collar_ring(bm_orange, R * 1.014, R * 0.995, hh - 0.165, hh - 0.120, segs=64, bevel=0.003)

    # Recessed fueling bays + external LOX feedline + dark-composite cable raceway
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, -math.pi * 0.5, 0.28, w=0.22, h=0.24, cut_depth=0.052)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, math.pi * 0.5, -0.28, w=0.22, h=0.24, cut_depth=0.052)
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.14, hh - 0.14, pipe_r=0.020, num_clamps=3)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.14, hh - 0.14, width=0.078, depth=0.024, num_straps=3)

    return [
        make_boolean_carved_obj("small_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 1.8),
        make_obj("small_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.5),
        make_obj("small_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("small_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("small_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("small_TPS", bm_tps, mats["tps"], col, "cyl", 1.4),
        make_obj("small_Orange", bm_orange, mats["stripe_orange"], col, "cyl", 1.2),
        make_obj("small_Led", bm_led, mats["avionics_glow"], col, "box", 0.5),
    ]


def build_fuel_tank_large(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """4. FL-T800 Core Fuel Tank (H=2.80, R=0.625) — Saturn-patterned 1.25m main stage tank."""
    H, R = 2.80, 0.625
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_tps, bm_led = [bmesh.new() for _ in range(6)]

    prof = [
        (R * 0.985, -hh + 0.06), (R * 1.006, -hh + 0.12),
        (R * 1.006, hh - 0.12), (R * 0.985, hh - 0.06),
    ]
    add_lathe_profile(bm_hull, prof, segs=64)
    r_fn = lambda _z: R * 1.006

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.058, bolt_cnt=24, segs=64)
    # Central machined intertank band + upper/lower girth rings
    add_intertank_stringer_belt(bm_ti, bm_ti_dark, bm_bronze, r_fn, -0.22, 0.22, rib_count=18, rib_w=0.018, rib_d=0.016, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.004, 0.85, band_h=0.055, bolt_cnt=24, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.004, -0.85, band_h=0.055, bolt_cnt=24, segs=64)

    # Iconic Saturn alternating checkerboard black-TPS roll pattern panels!
    add_saturn_roll_panels(bm_tps, r_fn, 0.89, hh - 0.11, quadrants=(0, 2), r_out=0.004)
    add_saturn_roll_panels(bm_tps, r_fn, -hh + 0.11, -0.89, quadrants=(1, 3), r_out=0.004)

    # Full-height external LOX feedline + opposite dark-composite cable raceway + 2 Boolean umbilical bays
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.16, hh - 0.16, pipe_r=0.022, num_clamps=6)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.16, hh - 0.16, width=0.084, depth=0.026, num_straps=6)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, -math.pi * 0.5, 0.54, w=0.22, h=0.26, cut_depth=0.052)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, math.pi * 0.5, -0.54, w=0.22, h=0.26, cut_depth=0.052)

    return [
        make_boolean_carved_obj("large_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 1.8),
        make_obj("large_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.6),
        make_obj("large_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("large_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("large_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("large_TPS", bm_tps, mats["tps"], col, "cyl", 1.6),
        make_obj("large_Led", bm_led, mats["amber_glow"], col, "box", 0.5),
    ]


def build_rcs_tank(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """5. FL-R25 Monopropellant Tank (H=0.56, R=0.625) — Exposed pressurized hydrazine bottle ring!"""
    H, R = 0.56, 0.625
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_yellow, bm_comp, bm_led = [bmesh.new() for _ in range(6)]

    # Inner recessed structural drum + 4 outer curved aerodynamic white corner pylons (PAW paintable!)
    add_lathe_profile(bm_comp, [(R * 0.72, -hh + 0.05), (R * 0.72, hh - 0.05)], segs=48)
    r_fn = lambda _z: R * 1.004
    for i in range(4):
        a = i * math.pi * 0.5
        add_curved_hull_patch(bm_hull, r_fn, a, math.radians(24.0), -hh + 0.055, hh - 0.055, -0.055, 0.008, u_steps=6, v_steps=4)
        # Beveled dark titanium pillar guard & bronze clamp
        fp = surface_frame(a, R * 0.96, 0.0, 0.0)
        add_box_at(bm_ti_dark, fp, (0.045, H - 0.12, 0.070), bevel_w=0.005)
        add_box_at(bm_bronze, fp @ Matrix.Translation((0.0, 0.0, 0.036)), (0.068, 0.060, 0.016), bevel_w=0.003)

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.050, bolt_cnt=24, segs=64)

    # 8 glossy safety-yellow pressurized hydrazine spheres inside the 4 open bays + golden-bronze manifold ring!
    for i in range(8):
        a = (i + 0.5) * (2.0 * math.pi / 8.0)
        if abs(math.sin(2.0 * a)) < 0.25:
            continue
        br = R * 0.845
        pos = Vector((math.cos(a) * br, math.sin(a) * br, 0.0))
        add_uv_sphere_at(bm_yellow, Matrix.Translation(pos) @ Matrix.Diagonal((1.0, 1.0, 1.15, 1.0)), 0.145, u_segs=20, v_segs=14)
        # Titanium equatorial clamping band & bronze top/bottom manifold stem on each hydrazine sphere
        add_cylinder_at(bm_ti, Matrix.Translation(pos), 0.150, 0.150, 0.022, segs=20)
        add_cylinder_at(bm_bronze, Matrix.Translation(pos + Vector((0, 0, 0.165))), 0.026, 0.022, 0.055, segs=12)
        add_cylinder_at(bm_bronze, Matrix.Translation(pos - Vector((0, 0, 0.165))), 0.022, 0.026, 0.055, segs=12)

    # Continuous brushed-titanium circumferential propellant manifold tube connecting all bottles!
    for z_pipe in (-0.175, 0.175):
        ring_pts = []
        for s in range(33):
            a = 2.0 * math.pi * s / 32.0
            ring_pts.append(Vector((math.cos(a) * R * 0.85, math.sin(a) * R * 0.85, z_pipe)))
        add_tube_path(bm_ti, ring_pts, 0.015, segs=8)

    # Status LED strip on front pylon
    fl = surface_frame(-math.pi * 0.5, R * 1.01, 0.0, 0.0)
    add_box_at(bm_led, fl @ Matrix.Translation((0.0, 0.0, 0.010)), (0.045, 0.016, 0.008), bevel_w=0.002)

    return [
        make_boolean_carved_obj("rcs_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "box", 1.2),
        make_obj("rcs_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("rcs_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.9),
        make_obj("rcs_Bronze", bm_bronze, mats["bronze"], col, "box", 0.9),
        make_obj("rcs_Yellow", bm_yellow, mats["yellow_bottle"], col, "box", 0.8),
        make_obj("rcs_Composite", bm_comp, mats["composite"], col, "cyl", 1.0),
        make_obj("rcs_Led", bm_led, mats["green_glow"], col, "box", 0.5),
    ]


def build_tank_adapter(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """6. FL-A10 Conical Fuel Adapter (H=1.10, R_top=0.625, R_bot=0.940) — Tapered 1.875m->1.25m tank."""
    H, R_TOP, R_BOT = 1.10, 0.625, 0.940
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_tps, bm_led = [bmesh.new() for _ in range(6)]

    # Smooth aerospace frustum shell matching exact top/bottom radii
    def r_fn(z: float) -> float:
        t = max(0.0, min(1.0, (z + hh) / H))
        # Subtle muscular convex crown (+1.4% mid-belly) matching our Mk1-3 capsule aesthetic!
        return R_BOT + (R_TOP - R_BOT) * t + 0.012 * math.sin(math.pi * t)

    slope = (R_TOP - R_BOT) / H
    prof = [(r_fn(-hh + 0.055 + (H - 0.11) * (i / 18.0)), -hh + 0.055 + (H - 0.11) * (i / 18.0)) for i in range(19)]
    add_lathe_profile(bm_hull, prof, segs=64)

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R_TOP, R_BOT, H, ring_h=0.056, bolt_cnt=28, segs=64)

    # 8 tapered external structural stringer ribs + 2 bold curved black-TPS alignment quadrants
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0) + math.pi / 8.0
        fr = surface_frame(a, r_fn(0.0) + 0.006, 0.0, slope)
        add_box_at(bm_ti, fr, (0.022, H - 0.22, 0.018), bevel_w=0.004)
    add_saturn_roll_panels(bm_tps, r_fn, -hh + 0.12, hh - 0.12, quadrants=(0, 2), r_out=0.004)

    # Tapered LOX transfer feedline, cable raceway & 2 Boolean-carved umbilical bays
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.14, hh - 0.14, pipe_r=0.022, num_clamps=3, slope=slope)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.14, hh - 0.14, width=0.088, depth=0.024, num_straps=3, slope=slope)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, -math.pi * 0.5, 0.0, w=0.24, h=0.24, cut_depth=0.052, slope=slope)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, math.pi * 0.5, 0.0, w=0.24, h=0.24, cut_depth=0.052, slope=slope)

    return [
        make_boolean_carved_obj("adapter_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 1.8),
        make_obj("adapter_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.6),
        make_obj("adapter_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("adapter_Bronze", bm_bronze, mats["bronze"], col, "box", 1.0),
        make_obj("adapter_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("adapter_TPS", bm_tps, mats["tps"], col, "cyl", 1.6),
        make_obj("adapter_Led", bm_led, mats["avionics_glow"], col, "box", 0.5),
    ]


def build_fuel_tank_heavy(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """7. Rockomax X200-32 Heavy Tank (H=2.60, R=0.940) — 1.875m SLS Cryogenic SOFI Core Tank."""
    H, R = 2.60, 0.940
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_led = [bmesh.new() for _ in range(5)]

    prof = [
        (R * 0.985, -hh + 0.075), (R * 1.004, -hh + 0.14),
        (R * 1.004, hh - 0.14), (R * 0.985, hh - 0.075),
    ]
    add_lathe_profile(bm_hull, prof, segs=64)
    r_fn = lambda _z: R * 1.004

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.072, bolt_cnt=32, segs=64)
    # NASA SLS corrugated brushed-titanium central intertank thrust structure!
    add_intertank_stringer_belt(bm_ti, bm_ti_dark, bm_bronze, r_fn, -0.26, 0.26, rib_count=24, rib_w=0.024, rib_d=0.022, segs=64)

    # Heavy external LOX feedline + pressurization line + opposite dark-composite avionics tunnel
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.18, hh - 0.18, pipe_r=0.032, num_clamps=5)
    add_lox_feedline(bm_bronze, bm_ti_dark, bm_ti, r_fn, math.radians(14.0), -hh + 0.20, hh - 0.20, pipe_r=0.015, num_clamps=5)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.18, hh - 0.18, width=0.115, depth=0.032, num_straps=5)

    # 2 EXACT-Boolean recessed ground-umbilical T-0 disconnect bays
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, -math.pi * 0.5, 0.68, w=0.28, h=0.30, cut_depth=0.060)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, math.pi * 0.5, -0.68, w=0.28, h=0.30, cut_depth=0.060)

    return [
        make_boolean_carved_obj("heavy_Hull", bm_hull, mats["tank_cryo"], bm_cut, mats["composite"], col, "cyl", 2.4, cyl_wraps=2.0),
        make_obj("heavy_Titanium", bm_ti, mats["titanium"], col, "cyl", 2.0),
        make_obj("heavy_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.2),
        make_obj("heavy_Bronze", bm_bronze, mats["bronze"], col, "box", 1.2),
        make_obj("heavy_Composite", bm_comp, mats["composite"], col, "box", 1.2),
        make_obj("heavy_Led", bm_led, mats["amber_glow"], col, "box", 0.5),
    ]


def build_fuel_tank_jumbo(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """8. Jumbo-64 Cryogenic Core Tank (H=4.80, R=0.940) — Flagship SLS External-Tank Cryo Core!"""
    H, R = 4.80, 0.940
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_led = [bmesh.new() for _ in range(5)]

    prof = [
        (R * 0.985, -hh + 0.08), (R * 1.004, -hh + 0.16),
        (R * 1.004, hh - 0.16), (R * 0.985, hh - 0.08),
    ]
    add_lathe_profile(bm_hull, prof, segs=64)
    r_fn = lambda _z: R * 1.004

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.078, bolt_cnt=32, segs=64)
    # Prominent NASA-SLS corrugated titanium central intertank thrust structure + upper/lower circumferential weld collars!
    add_intertank_stringer_belt(bm_ti, bm_ti_dark, bm_bronze, r_fn, -0.34, 0.34, rib_count=28, rib_w=0.025, rib_d=0.024, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.003, 1.38, band_h=0.068, bolt_cnt=32, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.003, -1.38, band_h=0.068, bolt_cnt=32, segs=64)

    # Twin heavy LOX + LH2 external cryogenic feedlines & opposite avionics raceway
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.22, hh - 0.22, pipe_r=0.036, num_clamps=8)
    add_lox_feedline(bm_bronze, bm_ti_dark, bm_ti, r_fn, math.radians(15.0), -hh + 0.24, hh - 0.24, pipe_r=0.017, num_clamps=8)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.22, hh - 0.22, width=0.125, depth=0.034, num_straps=8)

    # 4 recessed T-0 cryogenic umbilical & instrumentation bays
    for ang, zc in ((-math.pi * 0.5, 0.88), (-math.pi * 0.5, -0.88), (math.pi * 0.5, 0.88), (math.pi * 0.5, -0.88)):
        add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, ang, zc, w=0.28, h=0.32, cut_depth=0.062)

    return [
        make_boolean_carved_obj("jumbo_Hull", bm_hull, mats["tank_cryo"], bm_cut, mats["composite"], col, "cyl", 2.4, cyl_wraps=2.0),
        make_obj("jumbo_Titanium", bm_ti, mats["titanium"], col, "cyl", 2.0),
        make_obj("jumbo_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.2),
        make_obj("jumbo_Bronze", bm_bronze, mats["bronze"], col, "box", 1.2),
        make_obj("jumbo_Composite", bm_comp, mats["composite"], col, "box", 1.2),
        make_obj("jumbo_Led", bm_led, mats["amber_glow"], col, "box", 0.5),
    ]


def build_adapter_super(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """9. S3-S2 Super-Heavy Adapter (H=1.40, R_top=0.940, R_bot=1.300) — Saturn-V S-IVB/S-II Tapered Interstage."""
    H, R_TOP, R_BOT = 1.40, 0.940, 1.300
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_tps, bm_led = [bmesh.new() for _ in range(6)]

    def r_fn(z: float) -> float:
        t = max(0.0, min(1.0, (z + hh) / H))
        return R_BOT + (R_TOP - R_BOT) * t + 0.015 * math.sin(math.pi * t)

    slope = (R_TOP - R_BOT) / H
    prof = [(r_fn(-hh + 0.07 + (H - 0.14) * (i / 20.0)), -hh + 0.07 + (H - 0.14) * (i / 20.0)) for i in range(21)]
    add_lathe_profile(bm_hull, prof, segs=64)

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R_TOP, R_BOT, H, ring_h=0.074, bolt_cnt=36, segs=64)
    # 16 sculpted tapered external stringer ribs + Saturn black-TPS roll pattern quadrants
    for i in range(16):
        a = i * (2.0 * math.pi / 16.0)
        fr = surface_frame(a, r_fn(0.0) + 0.008, 0.0, slope)
        add_box_at(bm_ti, fr, (0.026, H - 0.28, 0.022), bevel_w=0.004)
    add_saturn_roll_panels(bm_tps, r_fn, -hh + 0.16, hh - 0.16, quadrants=(0, 2), r_out=0.004)

    # Dual tapered cryogenic feedlines + cable raceway + 2 Boolean-carved service doors
    add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, 0.0, -hh + 0.18, hh - 0.18, pipe_r=0.030, num_clamps=4, slope=slope)
    add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, math.pi, -hh + 0.18, hh - 0.18, width=0.120, depth=0.030, num_straps=4, slope=slope)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, -math.pi * 0.5, 0.0, w=0.30, h=0.32, cut_depth=0.062, slope=slope)
    add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, math.pi * 0.5, 0.0, w=0.30, h=0.32, cut_depth=0.062, slope=slope)

    return [
        make_boolean_carved_obj("adapter_super_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 2.2),
        make_obj("adapter_super_Titanium", bm_ti, mats["titanium"], col, "cyl", 2.0),
        make_obj("adapter_super_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.2),
        make_obj("adapter_super_Bronze", bm_bronze, mats["bronze"], col, "box", 1.2),
        make_obj("adapter_super_Composite", bm_comp, mats["composite"], col, "box", 1.2),
        make_obj("adapter_super_TPS", bm_tps, mats["tps"], col, "cyl", 2.0),
        make_obj("adapter_super_Led", bm_led, mats["avionics_glow"], col, "box", 0.5),
    ]


def build_fuel_tank_super(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    """10. S3-14400 Super-Heavy Tank (H=4.60, R=1.300) — Colossal 2.60m Saturn-V S-IC First Stage!"""
    H, R = 4.60, 1.300
    hh = H * 0.5
    bm_hull, bm_cut = bmesh.new(), bmesh.new()
    bm_ti, bm_ti_dark, bm_bronze, bm_comp, bm_tps, bm_led = [bmesh.new() for _ in range(6)]

    prof = [
        (R * 0.985, -hh + 0.09), (R * 1.003, -hh + 0.18),
        (R * 1.003, hh - 0.18), (R * 0.985, hh - 0.09),
    ]
    add_lathe_profile(bm_hull, prof, segs=64)
    r_fn = lambda _z: R * 1.003

    add_tank_marman_ends(bm_ti, bm_ti_dark, bm_bronze, R, R, H, ring_h=0.088, bolt_cnt=40, segs=64)
    # Massive central 32-rib corrugated Saturn-V intertank ring + upper & lower bolted girth rings!
    add_intertank_stringer_belt(bm_ti, bm_ti_dark, bm_bronze, r_fn, -0.36, 0.36, rib_count=32, rib_w=0.030, rib_d=0.028, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.002, 1.32, band_h=0.082, bolt_cnt=40, segs=64)
    add_girth_band(bm_ti, bm_ti_dark, bm_bronze, R * 1.002, -1.32, band_h=0.082, bolt_cnt=40, segs=64)

    # Iconic Saturn-V alternating black-TPS roll pattern quadrants!
    add_saturn_roll_panels(bm_tps, r_fn, 1.38, hh - 0.16, quadrants=(0, 2), r_out=0.005)
    add_saturn_roll_panels(bm_tps, r_fn, -hh + 0.16, -1.38, quadrants=(1, 3), r_out=0.005)

    # Twin heavy LOX downcomer conduits + twin dark-composite cable raceways + 4 Boolean ground umbilical doors
    for ang_p in (0.0, math.pi):
        add_lox_feedline(bm_ti, bm_ti_dark, bm_bronze, r_fn, ang_p, -hh + 0.24, hh - 0.24, pipe_r=0.044, num_clamps=8)
        add_cable_raceway(bm_comp, bm_ti_dark, bm_bronze, r_fn, ang_p + math.radians(16.0), -hh + 0.24, hh - 0.24, width=0.140, depth=0.038, num_straps=8)
    for ang_u, zc in ((-math.pi * 0.5, 0.85), (-math.pi * 0.5, -0.85), (math.pi * 0.5, 0.85), (math.pi * 0.5, -0.85)):
        add_recessed_umbilical_bay(bm_cut, bm_ti, bm_ti_dark, bm_bronze, bm_led, r_fn, ang_u, zc, w=0.34, h=0.36, cut_depth=0.068)

    return [
        make_boolean_carved_obj("super_Hull", bm_hull, mats["hull_white"], bm_cut, mats["composite"], col, "cyl", 2.6, cyl_wraps=3.0),
        make_obj("super_Titanium", bm_ti, mats["titanium"], col, "cyl", 2.2),
        make_obj("super_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.4),
        make_obj("super_Bronze", bm_bronze, mats["bronze"], col, "box", 1.4),
        make_obj("super_Composite", bm_comp, mats["composite"], col, "box", 1.4),
        make_obj("super_TPS", bm_tps, mats["tps"], col, "cyl", 2.2),
        make_obj("super_Led", bm_led, mats["amber_glow"], col, "box", 0.5),
    ]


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
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "h_expected": expected_h,
        "h_actual": round(max_b.z - min_b.z, 3),
        "r_mating": expected_r,
        "r_max": round(max(abs(min_b.x), abs(max_b.x), abs(min_b.y), abs(max_b.y)), 3),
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

    add_area("StudioKeyBar",   (6.5, -8.5, 4.2), (0, 0, 1.4), 520.0, 4.5, (1.0, 0.96, 0.90))
    add_area("StudioCoolFill", (-6.2, -5.5, 3.0), (0, 0, 1.4), 240.0, 5.0, (0.72, 0.86, 1.0))
    add_area("StudioRimBar",   (-3.0,  7.5, 4.8), (0, 0, 1.4), 480.0, 4.5, (0.90, 0.95, 1.0))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_data.lens = 58.0
    cam_obj = bpy.data.objects.new("StudioCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return cam_obj, studio_col


def render_part_icon(scene: bpy.types.Scene, cam_obj: bpy.types.Object,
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

    dist = max_dim * 2.55
    pos = Vector((dist * 0.56, -dist * 0.84, dist * 0.36))
    cam_obj.location = pos
    cam_obj.rotation_euler = (Vector((0.0, 0.0, 0.0)) - pos).to_track_quat("-Z", "Y").to_euler()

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
                            space.region_3d.view_distance = 17.5
                            space.region_3d.view_perspective = "PERSP"


def run_live_pipeline(showcase_render_path: str = "") -> dict:
    clear_scene_clean()
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    setup_live_hdri_world(scene, strength=1.18)
    mats = build_materials()

    specs = [
        ("fuel_tank_oscar", build_fuel_tank_oscar, 0.56, 0.340, 0.86),
        ("fuel_tank_tiny",  build_fuel_tank_tiny,  0.70, 0.625, 1.48),
        ("fuel_tank_small", build_fuel_tank_small, 1.20, 0.625, 1.72),
        ("rcs_tank",        build_rcs_tank,        0.56, 0.625, 1.46),
        ("fuel_tank_large", build_fuel_tank_large, 2.80, 0.625, 3.05),
        ("tank_adapter",    build_tank_adapter,    1.10, 0.940, 2.15),
        ("fuel_tank_heavy", build_fuel_tank_heavy, 2.60, 0.940, 3.15),
        ("fuel_tank_jumbo", build_fuel_tank_jumbo, 4.80, 0.940, 5.05),
        ("adapter_super",   build_adapter_super,   1.40, 1.300, 2.88),
        ("fuel_tank_super", build_fuel_tank_super, 4.60, 1.300, 5.15),
    ]

    tank_objs = {}
    qa_reports = []

    for pid, builder, exp_h, exp_r, _icon_dim in specs:
        col = bpy.data.collections.new(f"Tank_{pid}")
        scene.collection.children.link(col)
        objs = builder(mats, col)
        tank_objs[pid] = objs

        report = qa_check_part(pid, objs, exp_h, exp_r)
        glb_path = export_part_glb(pid, objs)
        report["glb_kb"] = round(os.path.getsize(glb_path) / 1024.0, 1)
        qa_reports.append(report)

    cam_obj, studio_col = setup_studio_lights_and_cam(scene)
    for pid, _b, _eh, _er, icon_dim in specs:
        render_part_icon(scene, cam_obj, pid, tank_objs[pid], icon_dim)

    # Arrange all 10 fuel tanks cleanly unoccluded in 2 staggered rows on a dark reflective studio floor!
    placements = [
        # Front row: Oscar, Tiny, Small, RCS, FL-T800, FL-A10 Adapter
        (-6.8, -2.0), (-5.0, -2.0), (-3.1, -2.0), (-1.2, -2.0), (0.8, -2.0), (3.2, -2.0),
        # Back row: X200-32 Heavy, Jumbo-64 Cryo, S3-S2 Super Adapter, S3-14400 Super-Heavy!
        (-4.8,  2.2), (-1.8,  2.2), (2.2,   2.2), (5.8,   2.2),
    ]
    for idx, (pid, _b, exp_h, _er, _id) in enumerate(specs):
        px, py = placements[idx]
        for ob in tank_objs[pid]:
            ob.hide_render = False
            ob.location = Vector((px, py, exp_h * 0.5))

    bm_ped = bmesh.new()
    add_box_at(bm_ped, Matrix.Translation((0.0, 0.2, -0.06)), (20.0, 10.0, 0.12), bevel_w=0.03)
    mat_ped = make_solid_mat("M_Studio_Floor", (0.045, 0.055, 0.070), metallic=0.25, roughness=0.18, coat_weight=0.65, coat_rough=0.10)
    make_obj("Studio_Reflective_Floor", bm_ped, mat_ped, studio_col, "top", 4.0)

    cam_obj.data.lens = 40.0
    cam_pos = Vector((0.3, -17.5, 4.8))
    cam_target = Vector((0.2, 0.3, 1.55))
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
