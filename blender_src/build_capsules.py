#!/usr/bin/env python3
"""
High-Craft Aerospace Capsule & Command Pod Generator for Skyward (Blender 5.3 -> Godot 4.8 GLB)

Rebuilds ALL 6 existing Pods-category spacecraft modules to KSP2-inspired commercial quality:
  1. command_pod       (Mk1 Command Pod, 1-crew, H=1.50, R_top=0.34, R_bot=0.625)
  2. command_pod_heavy (Mk1-3 'Apollo' Command Pod, 3-crew, H=1.70, R_top=0.34, R_bot=0.94)
  3. lander_can        (Mk2 Octagonal Lander Can, 2-crew, H=1.40, R_top=0.94, R_bot=0.94)
  4. cupola_module     (PPD-12 Cupola Observatory, 1-crew, H=1.10, R_top=0.625, R_bot=0.94)
  5. crew_hitchhiker   (PPD-10 Crew Habitat Module, 4-crew, H=2.10, R_top=0.94, R_bot=0.94)
  6. probe_core        (Probodobodyne OKTO Core, 0-crew, H=0.44, R_top=0.625, R_bot=0.625)

STRICT CONTRACT:
  - Preserves exact height, top_radius, bottom_radius, origin (0,0,0), Z in [-H/2, +H/2] (Y in Godot).
  - Front faces -Y in Blender -> +Z in Godot (toward VAB camera at yaw=0).
  - Material names intentionally avoid HullDetail.LOOKS keys and encode 'dark'/'glass' on trim so
    PartCatalog.apply_part_variant() tints ONLY the primary painted hull surface while preserving
    titanium, bronze, TPS heat shields, carbon composite, gold MLI foil, windows, and handrails.
  - Uses the 2K (2048x2048) PBR texture sets in assets/textures/capsules/.
  - Exports GLBs to assets/models/parts/part_<id>.glb and 256x256 RGBA icons to
    assets/icons/parts/icon_<id>.png, and saves blender_src/sky_capsules.blend.
"""

import os
import sys
import math
import json
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "capsules")
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ICONS_DIR = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_capsules.blend")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(ICONS_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Material Library (glTF 2.0 PBR + 2K Albedo/Normal/ORM + AO Output)
# ---------------------------------------------------------------------------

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
                     coat_rough: float = 0.18, uv_scale=(1.0, 1.0)) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (650, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (320, 0)
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Optional UV mapping node if scaled
    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    texcoord.location = (-950, 0)
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.location = (-740, 0)
    mapping.inputs["Scale"].default_value = (uv_scale[0], uv_scale[1], 1.0)
    nt.links.new(texcoord.outputs["UV"], mapping.inputs["Vector"])

    # Albedo (sRGB)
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

    # ORM (Non-Color: R=AO, G=Roughness, B=Metallic)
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

    # glTF AO output socket
    gltf_out = nt.nodes.new("ShaderNodeGroup")
    gltf_out.node_tree = _get_or_create_gltf_output_group()
    gltf_out.location = (320, -280)
    nt.links.new(sep.outputs["Red"], gltf_out.inputs["Occlusion"])

    # Normal (Non-Color OpenGL Y+)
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
    return mat


def make_solid_mat(name: str, color, metallic: float = 0.0, roughness: float = 0.4,
                   coat_weight: float = 0.0, coat_rough: float = 0.04,
                   emission=None, emission_strength: float = 0.0,
                   ior: float = 1.50) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["IOR"].default_value = ior
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = coat_rough
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def build_materials() -> dict:
    # Note: Names avoid HullDetail.LOOKS keys and include 'dark' or 'glass' on non-primary-hull mats
    # so PartCatalog.apply_part_variant() tints ONLY M_Cap_Hull_Paint (surface 0 of *_Hull mesh)!
    return {
        "hull_white": make_pbr_tex_mat(
            "M_Cap_Hull_Paint", "T_Cap_HullWhite_2K",
            normal_strength=0.95, coat_weight=0.14, coat_rough=0.28,
        ),
        "hull_ti": make_pbr_tex_mat(
            "M_Cap_Hull_Paint_Ti", "T_Cap_Titanium_2K",
            tint=(0.94, 0.95, 0.97), normal_strength=0.85,
        ),
        "titanium": make_pbr_tex_mat(
            "M_Cap_Dark_Titanium", "T_Cap_Titanium_2K",
            tint=(0.92, 0.94, 0.97), normal_strength=0.95,
        ),
        "titanium_dark": make_pbr_tex_mat(
            "M_Cap_Dark_TitaniumTrim", "T_Cap_Titanium_2K",
            tint=(0.46, 0.50, 0.55), normal_strength=0.95, rough_mult=1.12,
        ),
        "bronze": make_pbr_tex_mat(
            "M_Cap_Dark_Bronze", "T_Cap_Titanium_2K",
            tint=(0.86, 0.67, 0.34), normal_strength=0.75, rough_mult=0.92,
        ),
        "tps": make_pbr_tex_mat(
            "M_Cap_Dark_TPS", "T_Cap_DarkTPS_2K",
            normal_strength=1.15,
        ),
        "ablator": make_pbr_tex_mat(
            "M_Cap_Dark_Ablator", "T_Cap_DarkTPS_2K",
            tint=(0.76, 0.62, 0.50), normal_strength=1.05, rough_mult=1.06,
        ),
        "composite": make_pbr_tex_mat(
            "M_Cap_Dark_Composite", "T_Cap_DarkComposite_2K",
            normal_strength=0.95,
        ),
        "gold_mli": make_pbr_tex_mat(
            "M_Cap_Dark_GoldMLI", "T_Cap_GoldMLI_2K",
            normal_strength=1.20,
        ),
        "glass": make_solid_mat(
            "M_Cap_Glass_Window", (0.025, 0.055, 0.105),
            metallic=0.22, roughness=0.04, coat_weight=1.0, coat_rough=0.02, ior=1.54,
        ),
        "interior": make_solid_mat(
            "M_Cap_Dark_Interior", (0.04, 0.05, 0.065),
            metallic=0.10, roughness=0.72,
        ),
        "avionics_glow": make_solid_mat(
            "M_Cap_Dark_Emissive", (0.05, 0.14, 0.22),
            metallic=0.0, roughness=0.25,
            emission=(0.24, 0.72, 1.0), emission_strength=3.2,
        ),
        "amber_glow": make_solid_mat(
            "M_Cap_Dark_AmberGlow", (0.28, 0.16, 0.04),
            metallic=0.0, roughness=0.25,
            emission=(1.0, 0.62, 0.14), emission_strength=3.5,
        ),
        "green_glow": make_solid_mat(
            "M_Cap_Dark_GreenGlow", (0.06, 0.22, 0.10),
            metallic=0.0, roughness=0.25,
            emission=(0.28, 1.0, 0.45), emission_strength=3.0,
        ),
        "handrail": make_solid_mat(
            "M_Cap_Dark_YellowHandrail", (0.86, 0.64, 0.12),
            metallic=0.18, roughness=0.42, coat_weight=0.25, coat_rough=0.28,
        ),
        "stripe_dark": make_solid_mat(
            "M_Cap_Dark_AccentStripe", (0.09, 0.10, 0.12),
            metallic=0.08, roughness=0.48,
        ),
        "stripe_orange": make_solid_mat(
            "M_Cap_Dark_SafetyOrange", (0.82, 0.30, 0.08),
            metallic=0.05, roughness=0.46,
        ),
    }


# ---------------------------------------------------------------------------
# Clean BMesh & UV Helpers
# ---------------------------------------------------------------------------

def make_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material,
             col: bpy.types.Collection, uv_mode: str = "box",
             uv_scale: float = 2.0, smooth_angle_deg: float = 34.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Proper meter-scaled UV projection (zero missing UVs, minimal stretching)
    uv_layer = bm.loops.layers.uv.verify()
    if uv_mode == "cyl":
        # Compute seam-safe cylindrical UV
        for f in bm.faces:
            us = []
            vs = []
            for loop in f.loops:
                co = loop.vert.co
                ang = math.atan2(co.y, co.x)
                u = (ang / (2.0 * math.pi)) + 0.5
                v = co.z / max(uv_scale, 0.1) + 0.5
                us.append(u)
                vs.append(v)
            # Fix seam wrap across +-pi so no face stretches across the whole texture
            if max(us) - min(us) > 0.5:
                us = [u + 1.0 if u < 0.5 else u for u in us]
            for loop, u, v in zip(f.loops, us, vs):
                loop[uv_layer].uv = (u * 2.0, v)
    elif uv_mode == "top":
        for f in bm.faces:
            for loop in f.loops:
                co = loop.vert.co
                loop[uv_layer].uv = (co.x / uv_scale + 0.5, co.y / uv_scale + 0.5)
    else:
        # Triplanar box UV projection in meters
        for f in bm.faces:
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

    # Smooth shading + sharp edges above angle threshold
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    if smooth_angle_deg < 179.0:
        bm2 = bmesh.new()
        bm2.from_mesh(mesh)
        thresh = math.radians(smooth_angle_deg)
        for e in bm2.edges:
            if len(e.link_faces) == 2:
                ang = e.calc_face_angle(0.0)
                if ang > thresh:
                    e.smooth = False
                else:
                    e.smooth = True
            else:
                e.smooth = False
        bm2.to_mesh(mesh)
        bm2.free()

    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)

    # Weighted normals modifier if mesh has smooth & sharp faces
    if len(mesh.polygons) > 0:
        wn = ob.modifiers.new(name="WeightedNormal", type="WEIGHTED_NORMAL")
        wn.mode = "FACE_AREA"
        wn.keep_sharp = True
        wn.weight = 50
        tri = ob.modifiers.new(name="Triangulate", type="TRIANGULATE")
        tri.quad_method = "BEAUTY"
        tri.ngon_method = "BEAUTY"
        tri.keep_custom_normals = True
    return ob


def add_lathe_profile(bm: bmesh.types.BMesh, profile: list[tuple[float, float]],
                      segs: int = 48, cap_bottom: bool = True, cap_top: bool = True,
                      phase: float = 0.0):
    """Builds a closed/open revolved shell from [(radius, z), ...] points."""
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segs):
            a = phase + (2.0 * math.pi * i / segs)
            v = bm.verts.new((math.cos(a) * r, math.sin(a) * r, z))
            ring.append(v)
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


def add_tube_path(bm: bmesh.types.BMesh, pts: list[Vector], radius: float, segs: int = 10):
    """Sweeps a smooth round tube along a polyline (for EVA grab handles & handrails)."""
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
            co = p + (n * math.cos(a) + b * math.sin(a)) * radius
            ring.append(bm.verts.new(co))
        rings.append(ring)

    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for s in range(segs):
            sn = (s + 1) % segs
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


def add_cylinder_at(bm: bmesh.types.BMesh, mat4: Matrix, r_bot: float, r_top: float,
                    height: float, segs: int = 16, cap: bool = True):
    bmesh.ops.create_cone(
        bm, cap_ends=cap, cap_tris=False, segments=segs,
        radius1=r_bot, radius2=r_top, depth=height, matrix=mat4,
    )


def add_box_at(bm: bmesh.types.BMesh, mat4: Matrix, size: tuple[float, float, float],
               bevel_w: float = 0.0, bevel_segs: int = 1):
    tmp = bmesh.new()
    res = bmesh.ops.create_cube(tmp, size=1.0)
    scale_m = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.transform(tmp, matrix=scale_m, verts=tmp.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(
            tmp, geom=list(tmp.edges), offset=bevel_w, segments=bevel_segs,
            profile=0.5, affect="EDGES", clamp_overlap=True,
        )
    bmesh.ops.transform(tmp, matrix=mat4, verts=tmp.verts)
    # Copy tmp vertices & faces into target bm cleanly
    vmap = [bm.verts.new(v.co) for v in tmp.verts]
    tmp.verts.index_update()
    for f in tmp.faces:
        bm.faces.new([vmap[v.index] for v in f.verts])
    tmp.free()


def add_bolt_ring(bm: bmesh.types.BMesh, radius: float, z: float, count: int,
                  bolt_r: float = 0.011, bolt_h: float = 0.014,
                  radial_out: bool = False, phase: float = 0.0):
    """Adds crisp hex flange bolts around a docking collar or adapter ring."""
    for i in range(count):
        a = phase + 2.0 * math.pi * i / count
        if radial_out:
            pos = Vector((math.cos(a) * radius, math.sin(a) * radius, z))
            # Align cylinder Z axis with radial outward direction
            quat = Vector((0, 0, 1)).rotation_difference(Vector((math.cos(a), math.sin(a), 0.0)))
            m = Matrix.Translation(pos) @ quat.to_matrix().to_4x4()
        else:
            pos = Vector((math.cos(a) * radius, math.sin(a) * radius, z))
            m = Matrix.Translation(pos)
        add_cylinder_at(bm, m, bolt_r, bolt_r * 0.92, bolt_h, segs=6, cap=True)


def surface_frame(angle_rad: float, r: float, z: float, slope_dr_dz: float) -> Matrix:
    """
    Returns 4x4 transform positioned on a conical/cylindrical hull at (angle, r, z):
      +X = horizontal tangent (right when looking straight at surface from outside)
      +Y = up along the hull slope
      +Z = outward normal perpendicular to the hull slope
    """
    rad = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    right = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    # Tangent moving upward along cone: (dr/dz * rad + 1 * Z)
    up = (rad * slope_dr_dz + Vector((0.0, 0.0, 1.0))).normalized()
    normal = right.cross(up).normalized()
    # Ensure normal points outward
    if normal.dot(rad) < 0.0:
        normal = -normal
        right = -right
    m = Matrix((
        (right.x, up.x, normal.x, math.cos(angle_rad) * r),
        (right.y, up.y, normal.y, math.sin(angle_rad) * r),
        (right.z, up.z, normal.z, z),
        (0.0, 0.0, 0.0, 1.0),
    ))
    return m


def add_trapezoid_frame(bm_frame: bmesh.types.BMesh, bm_inner: bmesh.types.BMesh,
                        bm_glass: bmesh.types.BMesh, bm_glow: bmesh.types.BMesh,
                        mat4: Matrix, w_bot: float, w_top: float, h: float,
                        border: float = 0.032, depth: float = 0.048,
                        add_glow: bool = False):
    """Builds a sculpted beveled trapezoidal spacecraft viewport with recessed dark cavity & reflective glass."""
    hw_b, hw_t, hh = w_bot * 0.5, w_top * 0.5, h * 0.5
    # Outer bezel box
    outer = [
        (-hw_b, -hh, 0.0), (hw_b, -hh, 0.0), (hw_t, hh, 0.0), (-hw_t, hh, 0.0),
        (-hw_b * 0.90, -hh * 0.90, depth), (hw_b * 0.90, -hh * 0.90, depth),
        (hw_t * 0.90, hh * 0.90, depth), (-hw_t * 0.90, hh * 0.90, depth),
    ]
    ihw_b = max(hw_b - border, 0.025)
    ihw_t = max(hw_t - border, 0.022)
    ihh = max(hh - border, 0.025)
    inner = [
        (-ihw_b, -ihh, depth), (ihw_b, -ihh, depth), (ihw_t, ihh, depth), (-ihw_t, ihh, depth),
        (-ihw_b * 0.92, -ihh * 0.92, -0.015), (ihw_b * 0.92, -ihh * 0.92, -0.015),
        (ihw_t * 0.92, ihh * 0.92, -0.015), (-ihw_t * 0.92, ihh * 0.92, -0.015),
    ]

    # Build thick bezel collar (frame) with hollow recessed center
    ov = [bm_frame.verts.new(mat4 @ Vector(p)) for p in outer]
    iv = [bm_frame.verts.new(mat4 @ Vector(p)) for p in inner]
    for i in range(4):
        j = (i + 1) % 4
        # Outer sloped wall
        bm_frame.faces.new((ov[i], ov[j], ov[j + 4], ov[i + 4]))
        # Front bezel lip
        bm_frame.faces.new((ov[i + 4], ov[j + 4], iv[j], iv[i]))
        # Inner recessed reveal wall
        bm_frame.faces.new((iv[i], iv[j], iv[j + 4], iv[i + 4]))
    # Rear cap for watertightness
    bm_frame.faces.new((ov[3], ov[2], ov[1], ov[0]))

    # Dark interior backing plate sitting deep in the recess
    bv = [bm_inner.verts.new(mat4 @ Vector((p[0] * 0.94, p[1] * 0.94, depth * 0.25))) for p in inner[:4]]
    bm_inner.faces.new((bv[0], bv[1], bv[2], bv[3]))
    # Subtle cockpit console backlight bar inside window bottom
    if add_glow and bm_glow is not None:
        gv = [
            bm_glow.verts.new(mat4 @ Vector((-ihw_b * 0.62, -ihh * 0.56, depth * 0.34))),
            bm_glow.verts.new(mat4 @ Vector(( ihw_b * 0.62, -ihh * 0.56, depth * 0.34))),
            bm_glow.verts.new(mat4 @ Vector(( ihw_b * 0.55, -ihh * 0.24, depth * 0.34))),
            bm_glow.verts.new(mat4 @ Vector((-ihw_b * 0.55, -ihh * 0.24, depth * 0.34))),
        ]
        bm_glow.faces.new((gv[0], gv[1], gv[2], gv[3]))

    # Reflective tilted glass pane recessed slightly behind the front bezel lip
    gv_p = [bm_glass.verts.new(mat4 @ Vector((p[0] * 0.98, p[1] * 0.98, depth * 0.68))) for p in inner[:4]]
    bm_glass.faces.new((gv_p[0], gv_p[1], gv_p[2], gv_p[3]))


def add_porthole(bm_frame: bmesh.types.BMesh, bm_inner: bmesh.types.BMesh,
                 bm_glass: bmesh.types.BMesh, bm_bolts: bmesh.types.BMesh,
                 mat4: Matrix, outer_r: float, inner_r: float, depth: float = 0.042,
                 segs: int = 24, n_bolts: int = 10):
    """Builds a recessed circular spacecraft porthole with bolted bezel & reflective glass."""
    ring_o_b = []
    ring_o_f = []
    ring_i_f = []
    ring_i_b = []
    for i in range(segs):
        a = 2.0 * math.pi * i / segs
        ca, sa = math.cos(a), math.sin(a)
        ring_o_b.append(bm_frame.verts.new(mat4 @ Vector((ca * outer_r, sa * outer_r, -0.012))))
        ring_o_f.append(bm_frame.verts.new(mat4 @ Vector((ca * outer_r * 0.94, sa * outer_r * 0.94, depth))))
        ring_i_f.append(bm_frame.verts.new(mat4 @ Vector((ca * inner_r, sa * inner_r, depth))))
        ring_i_b.append(bm_frame.verts.new(mat4 @ Vector((ca * inner_r * 0.94, sa * inner_r * 0.94, -0.012))))
    for i in range(segs):
        j = (i + 1) % segs
        bm_frame.faces.new((ring_o_b[i], ring_o_b[j], ring_o_f[j], ring_o_f[i]))
        bm_frame.faces.new((ring_o_f[i], ring_o_f[j], ring_i_f[j], ring_i_f[i]))
        bm_frame.faces.new((ring_i_f[i], ring_i_f[j], ring_i_b[j], ring_i_b[i]))

    # Dark backing & reflective glass disc
    bv = [bm_inner.verts.new(mat4 @ Vector((math.cos(2.0 * math.pi * i / segs) * inner_r * 0.95,
                                            math.sin(2.0 * math.pi * i / segs) * inner_r * 0.95, depth * 0.25)))
          for i in range(segs)]
    bm_inner.faces.new(bv)
    gv = [bm_glass.verts.new(mat4 @ Vector((math.cos(2.0 * math.pi * i / segs) * inner_r * 0.98,
                                            math.sin(2.0 * math.pi * i / segs) * inner_r * 0.98, depth * 0.72)))
          for i in range(segs)]
    bm_glass.faces.new(gv)

    # Perimeter bezel bolts
    br = (outer_r * 0.94 + inner_r) * 0.5
    for i in range(n_bolts):
        a = 2.0 * math.pi * i / n_bolts
        bm_m = mat4 @ Matrix.Translation((math.cos(a) * br, math.sin(a) * br, depth + 0.004))
        add_cylinder_at(bm_bolts, bm_m, 0.007, 0.006, 0.009, segs=6)


def add_crew_hatch(bm_door: bmesh.types.BMesh, bm_gasket: bmesh.types.BMesh,
                   bm_hw: bmesh.types.BMesh, mat4: Matrix,
                   width: float = 0.42, height: float = 0.52, depth: float = 0.036):
    """Builds a raised spacecraft crew ingress/EVA hatch with gasket bezel, hinges, and flush rotary latch."""
    # Outer composite gasket collar
    add_box_at(bm_gasket, mat4 @ Matrix.Translation((0, 0, depth * 0.25)),
               (width + 0.055, height + 0.055, depth * 0.75), bevel_w=0.014, bevel_segs=2)
    # Recessed metallic hatch door panel
    add_box_at(bm_door, mat4 @ Matrix.Translation((0, 0, depth * 0.62)),
               (width, height, depth * 0.65), bevel_w=0.012, bevel_segs=2)
    # Hinges (left edge)
    for hy in (-height * 0.28, height * 0.28):
        add_box_at(bm_hw, mat4 @ Matrix.Translation((-width * 0.49, hy, depth * 0.85)),
                   (0.032, 0.058, 0.026), bevel_w=0.004)
    # Flush rotary latch handle (right side)
    add_cylinder_at(bm_hw, mat4 @ Matrix.Translation((width * 0.30, 0.0, depth * 0.96)),
                    0.026, 0.024, 0.016, segs=12)
    add_box_at(bm_hw, mat4 @ Matrix.Translation((width * 0.30, 0.0, depth * 1.07)),
               (0.072, 0.016, 0.012), bevel_w=0.002)
    # Small hatch porthole recess cap ring
    add_cylinder_at(bm_gasket, mat4 @ Matrix.Translation((0.0, height * 0.20, depth * 0.95)),
                    width * 0.16, width * 0.15, 0.016, segs=16)


def add_grab_handle(bm: bmesh.types.BMesh, mat4: Matrix, span: float = 0.20,
                    standoff: float = 0.038, radius: float = 0.009):
    """Builds a U-shaped tubular EVA grab handle anchored onto the hull frame."""
    hs = span * 0.5
    pts = [
        mat4 @ Vector((-hs, 0.0, -0.008)),
        mat4 @ Vector((-hs * 0.92, 0.0, standoff * 0.72)),
        mat4 @ Vector((-hs * 0.66, 0.0, standoff)),
        mat4 @ Vector(( hs * 0.66, 0.0, standoff)),
        mat4 @ Vector(( hs * 0.92, 0.0, standoff * 0.72)),
        mat4 @ Vector(( hs, 0.0, -0.008)),
    ]
    add_tube_path(bm, pts, radius=radius, segs=8)


def add_rcs_pod(bm_body: bmesh.types.BMesh, bm_noz: bmesh.types.BMesh,
                mat4: Matrix, scale: float = 1.0):
    """Builds a sleek sculpted RCS attitude thruster blister with 4 directional micro-nozzles."""
    s = scale
    add_box_at(bm_body, mat4 @ Matrix.Translation((0, 0, 0.022 * s)),
               (0.095 * s, 0.120 * s, 0.056 * s), bevel_w=0.012 * s, bevel_segs=2)
    dirs = [
        Vector(( 1,  0, 0.25)).normalized(),
        Vector((-1,  0, 0.25)).normalized(),
        Vector(( 0,  1, 0.25)).normalized(),
        Vector(( 0, -1, 0.25)).normalized(),
    ]
    for d in dirs:
        q = Vector((0, 0, 1)).rotation_difference(d)
        nm = mat4 @ Matrix.Translation(Vector((0, 0, 0.026 * s)) + d * 0.048 * s) @ q.to_matrix().to_4x4()
        add_cylinder_at(bm_noz, nm, 0.013 * s, 0.022 * s, 0.030 * s, segs=10)


def add_collar_ring(bm: bmesh.types.BMesh, r_outer: float, r_inner: float,
                    z_bot: float, z_top: float, segs: int = 48, bevel: float = 0.008):
    """Creates a clean machined hollow ring collar flush between z_bot and z_top."""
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
    # Remove duplicate closing point cleanly using add_lathe_profile without caps
    add_lathe_profile(bm, profile, segs=segs, cap_bottom=False, cap_top=False)


def add_solid_flange(bm: bmesh.types.BMesh, r_outer: float, z_bot: float, z_top: float,
                     segs: int = 48, bevel: float = 0.008):
    b = min(bevel, (z_top - z_bot) * 0.28)
    profile = [
        (r_outer - b, z_bot),
        (r_outer, z_bot + b),
        (r_outer, z_top - b),
        (r_outer - b, z_top),
    ]
    add_lathe_profile(bm, profile, segs=segs, cap_bottom=True, cap_top=True)


# ---------------------------------------------------------------------------
# 1. Mk1 Command Pod (H=1.50, R_top=0.34, R_bot=0.625)
# Inspired by KSP2 Ref Image 1 (sleek titanium-shouldered orbital capsule)
# ---------------------------------------------------------------------------
def build_command_pod(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H = 1.50
    R_TOP = 0.34
    R_BOT = 0.625
    Z_BOT, Z_TOP = -0.75, 0.75

    def hull_r(z):
        t = (z - Z_BOT) / H
        # Slight aerospace ogive fullness like real conical orbital capsules
        return R_BOT + (R_TOP - R_BOT) * (t ** 0.94)

    def slope(z):
        return (hull_r(z + 0.02) - hull_r(z - 0.02)) / 0.04

    objs = []

    # Primary painted hull (mid ceramic-white cone body, surface 0 for PAW paint variant tinting!)
    bm_hull = bmesh.new()
    prof_hull = [(hull_r(z), z) for z in (-0.54, -0.35, -0.10, 0.16, 0.36, 0.50)]
    add_lathe_profile(bm_hull, prof_hull, segs=56, cap_bottom=True, cap_top=True)

    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_tps = bmesh.new()
    bm_abl = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_glow = bmesh.new()
    bm_rail = bmesh.new()
    bm_orange = bmesh.new()

    # Upper machined titanium shoulder shroud (inspired by Ref Image 1 metallic cap!)
    add_lathe_profile(bm_ti, [(hull_r(z) + 0.004, z) for z in (0.48, 0.58, 0.65)], segs=56, cap_bottom=True, cap_top=True)
    # Warm anodized bronze docking neck band
    add_lathe_profile(bm_bronze, [(R_TOP + 0.022, 0.64), (R_TOP + 0.022, 0.685), (R_TOP + 0.008, 0.692)], segs=48, cap_bottom=True, cap_top=True)
    # Top mating docking & chute collar (EXACT R_TOP=0.34 flush at Z=+0.75!)
    add_solid_flange(bm_ti, R_TOP, 0.69, Z_TOP, segs=48, bevel=0.008)
    add_collar_ring(bm_ti_dark, R_TOP - 0.04, R_TOP - 0.14, Z_TOP - 0.03, Z_TOP + 0.003, segs=36, bevel=0.004)
    add_solid_flange(bm_comp, R_TOP - 0.15, Z_TOP - 0.015, Z_TOP + 0.002, segs=32, bevel=0.003)
    add_bolt_ring(bm_ti_dark, R_TOP - 0.032, Z_TOP + 0.001, count=12, bolt_r=0.009, bolt_h=0.010)
    add_bolt_ring(bm_ti_dark, R_TOP + 0.022, 0.662, count=16, bolt_r=0.007, bolt_h=0.010, radial_out=True)

    # Subtle accent band separating titanium shoulder and ceramic hull
    add_lathe_profile(bm_orange, [(hull_r(z) + 0.007, z) for z in (0.455, 0.482)], segs=56, cap_bottom=True, cap_top=True)

    # Lower corrugated dark TPS thermal protection skirt & bottom ablative heat shield (EXACT R_BOT=0.625 at Z=-0.75!)
    add_lathe_profile(bm_tps, [(hull_r(z) + 0.005, z) for z in (-0.64, -0.58, -0.52)], segs=56, cap_bottom=True, cap_top=True)
    # Machined clamp ring separating ceramic hull & TPS skirt
    add_lathe_profile(bm_ti, [(hull_r(-0.52) + 0.016, -0.545), (hull_r(-0.52) + 0.016, -0.515)], segs=56, cap_bottom=True, cap_top=True)
    add_bolt_ring(bm_ti_dark, hull_r(-0.53) + 0.016, -0.530, count=24, bolt_r=0.007, bolt_h=0.010, radial_out=True)
    # Integrated beveled carbon-phenolic ablative heat shield lip at Z=-0.75
    hs_prof = [
        (0.56, Z_BOT),
        (R_BOT - 0.014, Z_BOT),
        (R_BOT, Z_BOT + 0.022),
        (R_BOT - 0.004, -0.64),
        (hull_r(-0.63) + 0.004, -0.63),
    ]
    add_lathe_profile(bm_abl, hs_prof, segs=56, cap_bottom=True, cap_top=True)

    # Slight vertical thermal rib strakes around lower TPS skirt (gives realistic industrial texture)
    for i in range(16):
        a = 2.0 * math.pi * i / 16
        f = surface_frame(a, hull_r(-0.58) + 0.006, -0.58, slope(-0.58))
        add_box_at(bm_comp, f, (0.016, 0.11, 0.014), bevel_w=0.002)

    # Forward pilot recessed trapezoidal viewport (facing -Y -> +Z in Godot!)
    f_win = surface_frame(-math.pi * 0.5, hull_r(0.20) - 0.008, 0.20, slope(0.20))
    add_trapezoid_frame(bm_ti, bm_int, bm_glass, bm_glow, f_win,
                        w_bot=0.29, w_top=0.19, h=0.26, border=0.030, depth=0.048, add_glow=True)

    # Two subtle upper side navigation viewports (inspired by Ref Image 1 sleek capsule silhouette)
    for side in (-1.0, 1.0):
        ang = -math.pi * 0.5 + side * math.radians(52.0)
        f_sw = surface_frame(ang, hull_r(0.24) - 0.006, 0.24, slope(0.24))
        add_porthole(bm_ti, bm_int, bm_glass, bm_ti_dark, f_sw,
                     outer_r=0.072, inner_r=0.048, depth=0.032, segs=20, n_bolts=8)

    # Recessed side crew ingress hatch (+X / front-right so readable from 3/4 icon & hangar)
    f_hatch = surface_frame(-math.pi * 0.5 + math.radians(108.0), hull_r(-0.10) - 0.005, -0.10, slope(-0.10))
    add_crew_hatch(bm_hull, bm_comp, bm_ti_dark, f_hatch, width=0.38, height=0.46, depth=0.036)
    # Grab handles flanking hatch and beside viewport
    for ang_deg, zz, span in [(-90, 0.42, 0.17), (-90 + 108, 0.20, 0.20), (-90 - 95, 0.02, 0.22), (-90 + 180, 0.08, 0.22)]:
        fh = surface_frame(math.radians(ang_deg), hull_r(zz), zz, slope(zz))
        add_grab_handle(bm_rail, fh, span=span, standoff=0.034, radius=0.0085)

    # Vertical umbilical cable raceway on rear (-X/+Y side)
    f_umb = surface_frame(math.pi * 0.5, hull_r(-0.02) + 0.004, -0.02, slope(-0.02))
    add_box_at(bm_comp, f_umb, (0.085, 0.90, 0.038), bevel_w=0.008, bevel_segs=2)
    add_box_at(bm_ti, f_umb @ Matrix.Translation((0, 0.22, 0.022)), (0.055, 0.09, 0.020), bevel_w=0.004)
    add_box_at(bm_ti, f_umb @ Matrix.Translation((0, -0.22, 0.022)), (0.055, 0.09, 0.020), bevel_w=0.004)

    # Twin recessed RCS attitude thruster blisters
    for ang_deg in (-90 + 145, -90 - 145):
        frcs = surface_frame(math.radians(ang_deg), hull_r(-0.28) - 0.002, -0.28, slope(-0.28))
        add_rcs_pod(bm_comp, bm_ti_dark, frcs, scale=0.92)

    # Compact telemetry whip antenna + S-band patch on upper shoulder
    f_ant = surface_frame(-math.pi * 0.5 - math.radians(118.0), hull_r(0.46), 0.46, slope(0.46))
    add_cylinder_at(bm_comp, f_ant @ Matrix.Translation((0, 0, 0.015)), 0.028, 0.020, 0.036, segs=12)
    add_cylinder_at(bm_ti, f_ant @ Matrix.Translation((0, 0, 0.14)), 0.005, 0.003, 0.24, segs=8)
    f_pat = surface_frame(-math.pi * 0.5 + math.radians(40.0), hull_r(-0.26), -0.26, slope(-0.26))
    add_box_at(bm_comp, f_pat @ Matrix.Translation((0, 0, 0.012)), (0.11, 0.11, 0.022), bevel_w=0.005)
    add_box_at(bm_ti, f_pat @ Matrix.Translation((0, 0, 0.025)), (0.08, 0.08, 0.008), bevel_w=0.002)

    objs += [
        make_obj("command_pod_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.5),
        make_obj("command_pod_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("command_pod_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.9),
        make_obj("command_pod_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.0),
        make_obj("command_pod_TPS", bm_tps, mats["tps"], col, "cyl", 1.2),
        make_obj("command_pod_Ablator", bm_abl, mats["ablator"], col, "cyl", 1.2),
        make_obj("command_pod_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("command_pod_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("command_pod_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("command_pod_Glow", bm_glow, mats["avionics_glow"], col, "box", 1.0),
        make_obj("command_pod_Handrails", bm_rail, mats["handrail"], col, "box", 0.8),
        make_obj("command_pod_OrangeStripe", bm_orange, mats["stripe_orange"], col, "cyl", 1.0),
    ]
    return objs


# ---------------------------------------------------------------------------
# 2. Mk1-3 'Apollo' Command Pod (H=1.70, R_top=0.34, R_bot=0.94)
# Inspired by KSP2 Ref Image 2 (broad white ceramic cone + dark TPS skirt + EVA ladder)
# ---------------------------------------------------------------------------
def build_command_pod_heavy(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H = 1.70
    R_TOP = 0.34
    R_BOT = 0.94
    Z_BOT, Z_TOP = -0.85, 0.85

    def hull_r(z):
        t = (z - Z_BOT) / H
        return R_BOT + (R_TOP - R_BOT) * (t ** 0.96)

    def slope(z):
        return (hull_r(z + 0.02) - hull_r(z - 0.02)) / 0.04

    objs = []

    # Primary off-white ceramic deep-space cone hull
    bm_hull = bmesh.new()
    prof_hull = [(hull_r(z), z) for z in (-0.60, -0.35, -0.05, 0.25, 0.48, 0.62)]
    add_lathe_profile(bm_hull, prof_hull, segs=64, cap_bottom=True, cap_top=True)

    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_bronze = bmesh.new()
    bm_tps = bmesh.new()
    bm_abl = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_glow = bmesh.new()
    bm_rail = bmesh.new()

    # Dark thermal collar near nose + warm bronze docking adapter band
    add_lathe_profile(bm_tps, [(hull_r(z) + 0.005, z) for z in (0.61, 0.72)], segs=56, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_bronze, [(hull_r(0.72) + 0.015, 0.715), (hull_r(0.72) + 0.015, 0.768)], segs=56, cap_bottom=True, cap_top=True)
    # EXACT top docking collar R_TOP=0.34 at Z=+0.85
    add_solid_flange(bm_ti, R_TOP, 0.768, Z_TOP, segs=48, bevel=0.009)
    add_collar_ring(bm_ti_dark, R_TOP - 0.04, R_TOP - 0.15, Z_TOP - 0.03, Z_TOP + 0.003, segs=36, bevel=0.004)
    add_solid_flange(bm_comp, R_TOP - 0.16, Z_TOP - 0.015, Z_TOP + 0.002, segs=32, bevel=0.003)
    add_bolt_ring(bm_ti_dark, R_TOP - 0.032, Z_TOP + 0.001, count=16, bolt_r=0.0085, bolt_h=0.011)
    add_bolt_ring(bm_ti_dark, hull_r(0.74) + 0.016, 0.742, count=20, bolt_r=0.007, bolt_h=0.010, radial_out=True)

    # Lower TPS thermal tile skirt & heavy bolted titanium clamp ring
    add_lathe_profile(bm_tps, [(hull_r(z) + 0.006, z) for z in (-0.70, -0.58)], segs=64, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_ti, [(hull_r(-0.58) + 0.018, -0.605), (hull_r(-0.58) + 0.018, -0.568)], segs=64, cap_bottom=True, cap_top=True)
    add_bolt_ring(bm_ti_dark, hull_r(-0.585) + 0.018, -0.586, count=32, bolt_r=0.008, bolt_h=0.012, radial_out=True)

    # Toroidal carbon-phenolic ablative heat shield rim flush at EXACT R_BOT=0.94, Z=-0.85
    hs_prof = [
        (0.84, Z_BOT),
        (R_BOT - 0.020, Z_BOT),
        (R_BOT, Z_BOT + 0.028),
        (R_BOT - 0.006, -0.70),
        (hull_r(-0.69) + 0.004, -0.69),
    ]
    add_lathe_profile(bm_abl, hs_prof, segs=64, cap_bottom=True, cap_top=True)

    # Three deeply recessed panoramic trapezoidal crew viewports (center + flanking left/right)
    f_wc = surface_frame(-math.pi * 0.5, hull_r(0.28) - 0.010, 0.28, slope(0.28))
    add_trapezoid_frame(bm_ti, bm_int, bm_glass, bm_glow, f_wc,
                        w_bot=0.28, w_top=0.18, h=0.25, border=0.030, depth=0.052, add_glow=True)
    for side in (-1.0, 1.0):
        ang = -math.pi * 0.5 + side * math.radians(38.0)
        fw = surface_frame(ang, hull_r(0.23) - 0.008, 0.23, slope(0.23))
        add_trapezoid_frame(bm_ti, bm_int, bm_glass, bm_glow, fw,
                            w_bot=0.22, w_top=0.14, h=0.21, border=0.026, depth=0.048, add_glow=True)

    # Crew EVA hatch on front-right slope + vertical EVA ladder rungs down cone (inspired by Ref Image 2!)
    hatch_ang = -math.pi * 0.5 + math.radians(78.0)
    f_hatch = surface_frame(hatch_ang, hull_r(-0.14) - 0.004, -0.14, slope(-0.14))
    add_crew_hatch(bm_hull, bm_comp, bm_ti_dark, f_hatch, width=0.46, height=0.52, depth=0.042)

    # Ladder rails & rungs on front-center-below-window path (just like KSP2 VAB capsule Ref Image 2!)
    lad_ang = -math.pi * 0.5 - math.radians(2.0)
    for z_step in (-0.48, -0.34, -0.20, -0.06):
        fr = surface_frame(lad_ang, hull_r(z_step), z_step, slope(z_step))
        add_grab_handle(bm_ti_dark, fr, span=0.25, standoff=0.040, radius=0.009)
    # Recessed dark ladder backing strip so rungs feel bolted into a real EVA rail channel
    f_lad_bg = surface_frame(lad_ang, hull_r(-0.27) + 0.002, -0.27, slope(-0.27))
    add_box_at(bm_comp, f_lad_bg, (0.29, 0.50, 0.014), bevel_w=0.004)
    for side_x in (-0.125, 0.125):
        add_box_at(bm_ti_dark, f_lad_bg @ Matrix.Translation((side_x, 0.0, 0.014)), (0.018, 0.49, 0.022), bevel_w=0.003)
    # Yellow EVA grab handles flanking hatch & upper collar
    for ang_deg, zz, span in [(-90 + 78, 0.22, 0.26), (-90 + 130, 0.05, 0.26), (-90 - 110, 0.05, 0.26), (90, 0.20, 0.26)]:
        fh = surface_frame(math.radians(ang_deg), hull_r(zz), zz, slope(zz))
        add_grab_handle(bm_rail, fh, span=span, standoff=0.042, radius=0.010)

    # 4x flush-recessed RCS thruster quad blisters around lower mid-hull
    for ang_deg in (-90 + 45, -90 + 135, -90 + 225, -90 + 315):
        frcs = surface_frame(math.radians(ang_deg), hull_r(-0.34) - 0.004, -0.34, slope(-0.34))
        add_rcs_pod(bm_comp, bm_ti_dark, frcs, scale=1.18)

    # Dark thermal dorsal avionics panels & vertical umbilical fairing on rear
    for ang_deg in (90, 90 + 55, 90 - 55):
        fp = surface_frame(math.radians(ang_deg), hull_r(-0.12) + 0.004, -0.12, slope(-0.12))
        add_box_at(bm_comp, fp, (0.19, 0.34, 0.026), bevel_w=0.006)
        add_box_at(bm_ti, fp @ Matrix.Translation((0, 0.08, 0.015)), (0.12, 0.11, 0.010), bevel_w=0.003)

    # Star-tracker optical baffle shroud & S-band patch antenna
    f_st = surface_frame(-math.pi * 0.5 - math.radians(74.0), hull_r(0.28), 0.28, slope(0.28))
    add_box_at(bm_comp, f_st @ Matrix.Translation((0, 0, 0.025)), (0.12, 0.16, 0.055), bevel_w=0.008)
    add_cylinder_at(bm_ti_dark, f_st @ Matrix.Translation((0, 0.04, 0.058)), 0.032, 0.038, 0.045, segs=14)
    f_sb = surface_frame(-math.pi * 0.5 + math.radians(150.0), hull_r(0.32), 0.32, slope(0.32))
    add_box_at(bm_comp, f_sb @ Matrix.Translation((0, 0, 0.014)), (0.14, 0.14, 0.026), bevel_w=0.005)
    add_box_at(bm_ti, f_sb @ Matrix.Translation((0, 0, 0.028)), (0.10, 0.10, 0.008), bevel_w=0.002)

    objs += [
        make_obj("command_pod_heavy_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.9),
        make_obj("command_pod_heavy_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("command_pod_heavy_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("command_pod_heavy_Bronze", bm_bronze, mats["bronze"], col, "cyl", 1.1),
        make_obj("command_pod_heavy_TPS", bm_tps, mats["tps"], col, "cyl", 1.3),
        make_obj("command_pod_heavy_Ablator", bm_abl, mats["ablator"], col, "cyl", 1.4),
        make_obj("command_pod_heavy_Composite", bm_comp, mats["composite"], col, "box", 1.1),
        make_obj("command_pod_heavy_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("command_pod_heavy_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("command_pod_heavy_Glow", bm_glow, mats["avionics_glow"], col, "box", 1.0),
        make_obj("command_pod_heavy_Handrails", bm_rail, mats["handrail"], col, "box", 0.9),
    ]
    return objs


# ---------------------------------------------------------------------------
# 3. Mk2 Octagonal Lander Can (H=1.40, R_top=0.94, R_bot=0.94)
# Vacuum lunar/planetary excursion cabin with gold MLI bays & external tanks
# ---------------------------------------------------------------------------
def build_lander_can(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H = 1.40
    R = 0.94
    Z_BOT, Z_TOP = -0.70, 0.70
    objs = []

    # Octagonal pressure fuselage core (primary painted hull)
    bm_hull = bmesh.new()
    prof = [
        (0.84, -0.58),
        (0.90, -0.52),
        (0.90,  0.52),
        (0.84,  0.58),
    ]
    add_lathe_profile(bm_hull, prof, segs=8, cap_bottom=True, cap_top=True, phase=math.pi / 8.0)

    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_gold = bmesh.new()
    bm_tps = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_glow = bmesh.new()
    bm_rail = bmesh.new()

    # Exact top & bottom machined circular adapter rings (R=0.94 flush at Z=+-0.70)
    add_solid_flange(bm_ti, R, 0.57, Z_TOP, segs=56, bevel=0.012)
    add_solid_flange(bm_ti, R, Z_BOT, -0.57, segs=56, bevel=0.012)
    # Detailed recessed top crew transfer hatch ring (avoids flat bright lid)
    add_collar_ring(bm_ti_dark, 0.62, 0.48, Z_TOP - 0.02, Z_TOP + 0.004, segs=40, bevel=0.005)
    add_solid_flange(bm_comp, 0.48, Z_TOP - 0.012, Z_TOP + 0.003, segs=36, bevel=0.004)
    add_collar_ring(bm_ti, 0.36, 0.28, Z_TOP - 0.008, Z_TOP + 0.005, segs=32, bevel=0.003)
    add_bolt_ring(bm_ti_dark, 0.42, Z_TOP + 0.003, count=12, bolt_r=0.009, bolt_h=0.009)
    add_bolt_ring(bm_ti_dark, 0.89, Z_TOP + 0.001, count=24, bolt_r=0.011, bolt_h=0.012)
    add_bolt_ring(bm_ti_dark, R - 0.001, 0.635, count=32, bolt_r=0.0085, bolt_h=0.012, radial_out=True)
    add_bolt_ring(bm_ti_dark, R - 0.001, -0.635, count=32, bolt_r=0.0085, bolt_h=0.012, radial_out=True)

    # Dark thermal underside bulkhead plate
    add_solid_flange(bm_tps, 0.82, Z_BOT + 0.002, -0.58, segs=48, bevel=0.008)

    # Gold Kapton MLI foil corner thermal blankets (4 diagonal faces)
    apothem = 0.90 * math.cos(math.pi / 8.0)  # ~0.831m
    for k in (0, 2, 4, 6):
        ang = -math.pi * 0.5 + math.radians(45.0 * k + 45.0)
        fc = surface_frame(ang, apothem + 0.006, 0.0, 0.0)
        add_box_at(bm_gold, fc, (0.56, 0.92, 0.036), bevel_w=0.012, bevel_segs=2)
        # Retaining dark structural straps across MLI
        for sy in (-0.28, 0.28):
            add_box_at(bm_comp, fc @ Matrix.Translation((0, sy, 0.018)), (0.58, 0.034, 0.014), bevel_w=0.003)

    # Dual angled downward-canted pilot landing windows on front face (-Y -> +Z in Godot)
    f_front = surface_frame(-math.pi * 0.5, apothem + 0.006, 0.28, 0.0)
    for sx in (-0.18, 0.18):
        wm = f_front @ Matrix.Translation((sx, 0.0, 0.0)) @ Matrix.Rotation(math.radians(-12.0), 4, "X")
        add_trapezoid_frame(bm_ti, bm_int, bm_glass, bm_glow, wm,
                            w_bot=0.28, w_top=0.23, h=0.29, border=0.028, depth=0.056, add_glow=True)
        # Sun-glare visor hood above each landing window
        add_box_at(bm_comp, f_front @ Matrix.Translation((sx, 0.165, 0.052)), (0.29, 0.020, 0.095), bevel_w=0.004)

    # Vertical front EVA egress door below windows + flanking safety-yellow handrails + step bar
    f_door = surface_frame(-math.pi * 0.5, apothem + 0.004, -0.22, 0.0)
    add_crew_hatch(bm_hull, bm_comp, bm_ti_dark, f_door, width=0.40, height=0.46, depth=0.042)
    for sx in (-0.28, 0.28):
        hm = f_door @ Matrix.Translation((sx, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Z")
        add_grab_handle(bm_rail, hm, span=0.36, standoff=0.046, radius=0.010)
    add_grab_handle(bm_rail, f_door @ Matrix.Translation((0, -0.29, 0.0)), span=0.48, standoff=0.065, radius=0.011)

    # External pressurized spherical O2 / RCS propellant tanks on left & right flat faces
    for side_ang in (0.0, math.pi):
        fs = surface_frame(side_ang, apothem + 0.048, -0.02, 0.0)
        for sx in (-0.16, 0.16):
            tm = fs @ Matrix.Translation((sx, 0.0, 0.0))
            bmesh.ops.create_uvsphere(bm_ti, u_segments=22, v_segments=12, radius=0.115, matrix=tm)
            # Equatorial retaining clamp band oriented cleanly around sphere
            band_tmp = bmesh.new()
            add_collar_ring(band_tmp, 0.123, 0.108, -0.018, 0.018, segs=22, bevel=0.004)
            bmesh.ops.transform(band_tmp, matrix=tm @ Matrix.Rotation(math.pi * 0.5, 4, "X"), verts=band_tmp.verts)
            vmap = [bm_comp.verts.new(v.co) for v in band_tmp.verts]
            band_tmp.verts.index_update()
            for f in band_tmp.faces:
                bm_comp.faces.new([vmap[v.index] for v in f.verts])
            band_tmp.free()
            # Mounting cradle strap
            add_box_at(bm_comp, fs @ Matrix.Translation((sx, 0.0, -0.048)), (0.24, 0.036, 0.065), bevel_w=0.004)
        # Overhead protective frame rail
        add_grab_handle(bm_rail, fs @ Matrix.Translation((0, 0.28, -0.03)), span=0.46, standoff=0.09, radius=0.009)

    # Rear avionics equipment bay & S-band comm rack
    f_rear = surface_frame(math.pi * 0.5, apothem + 0.010, 0.0, 0.0)
    add_box_at(bm_comp, f_rear, (0.56, 0.78, 0.055), bevel_w=0.012, bevel_segs=2)
    for ry in (-0.22, 0.0, 0.22):
        add_box_at(bm_ti, f_rear @ Matrix.Translation((0, ry, 0.030)), (0.46, 0.14, 0.022), bevel_w=0.004)
    # 4x corner RCS thruster quads
    for k in (0, 2, 4, 6):
        ang = -math.pi * 0.5 + math.radians(45.0 * k + 45.0)
        frcs = surface_frame(ang, apothem + 0.024, 0.36, 0.0)
        add_rcs_pod(bm_comp, bm_ti_dark, frcs, scale=1.08)

    # Side-mounted compact telemetry dish on rear-left rim (stays flush within Z <= +0.70 for stacking!)
    f_ant = surface_frame(math.pi * 0.5 + math.radians(45.0), apothem + 0.025, 0.44, 0.0)
    add_cylinder_at(bm_comp, f_ant @ Matrix.Translation((0, 0, 0.035)), 0.020, 0.016, 0.075, segs=10)
    add_cylinder_at(bm_ti, f_ant @ Matrix.Translation((0, 0, 0.082)), 0.028, 0.105, 0.038, segs=20)
    add_cylinder_at(bm_ti_dark, f_ant @ Matrix.Translation((0, 0, 0.115)), 0.007, 0.003, 0.065, segs=8)

    objs += [
        make_obj("lander_can_Hull", bm_hull, mats["hull_white"], col, "box", 1.7, smooth_angle_deg=28.0),
        make_obj("lander_can_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.5),
        make_obj("lander_can_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("lander_can_GoldMLI", bm_gold, mats["gold_mli"], col, "box", 0.9),
        make_obj("lander_can_TPS", bm_tps, mats["tps"], col, "top", 1.4),
        make_obj("lander_can_Composite", bm_comp, mats["composite"], col, "box", 1.1),
        make_obj("lander_can_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("lander_can_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("lander_can_Glow", bm_glow, mats["avionics_glow"], col, "box", 1.0),
        make_obj("lander_can_Handrails", bm_rail, mats["handrail"], col, "box", 0.8),
    ]
    return objs


# ---------------------------------------------------------------------------
# 4. PPD-12 Cupola Observatory (H=1.10, R_top=0.625, R_bot=0.94)
# ISS-inspired 7-window panoramic dome with hinged shutter leaves
# ---------------------------------------------------------------------------
def build_cupola_module(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H = 1.10
    R_TOP = 0.625
    R_BOT = 0.94
    Z_BOT, Z_TOP = -0.55, 0.55
    objs = []

    def cone_r(z):
        t = (z - Z_BOT) / H
        return R_BOT + (R_TOP - R_BOT) * t

    slope = (R_TOP - R_BOT) / H

    # Primary off-white lower pressurized ring & upper dome shell
    bm_hull = bmesh.new()
    prof_hull = [
        (0.925, -0.44),
        (0.925, -0.18),
        (0.84,  -0.12),
        (0.66,   0.38),
        (R_TOP,  0.44),
    ]
    add_lathe_profile(bm_hull, prof_hull, segs=48, cap_bottom=True, cap_top=True)
    objs.append(make_obj("cupola_module_Hull", bm_hull, mats["hull_white"], col, "cyl", 1.8))

    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_glow = bmesh.new()
    bm_rail = bmesh.new()

    # Exact bottom & top machined docking flanges
    add_solid_flange(bm_ti, R_BOT, Z_BOT, -0.44, segs=56, bevel=0.011)
    add_bolt_ring(bm_ti_dark, R_BOT - 0.001, -0.495, count=32, bolt_r=0.0085, bolt_h=0.011, radial_out=True)
    add_collar_ring(bm_ti, R_TOP, 0.44, 0.44, Z_TOP, segs=48, bevel=0.010)
    add_bolt_ring(bm_ti_dark, R_TOP - 0.032, Z_TOP + 0.001, count=18, bolt_r=0.009, bolt_h=0.010)

    # Central Zenith panoramic circular window recessed inside top collar!
    z_top_frame = Matrix.Translation((0, 0, Z_TOP - 0.036))
    add_porthole(bm_ti, bm_int, bm_glass, bm_ti_dark, z_top_frame,
                 outer_r=0.47, inner_r=0.41, depth=0.036, segs=36, n_bolts=12)

    # 6 perimeter angled trapezoidal windows with forged mullions & outward-open shutter leaves!
    for i in range(6):
        ang = -math.pi * 0.5 + math.radians(60.0 * i)
        wz = 0.13
        wr = 0.775
        fw = surface_frame(ang, wr - 0.010, wz, slope)
        add_trapezoid_frame(bm_ti, bm_int, bm_glass, bm_glow, fw,
                            w_bot=0.49, w_top=0.33, h=0.44, border=0.038, depth=0.058, add_glow=True)
        # Open hinged protective micrometeoroid shutter flap resting cleanly outward along lower rim
        sh_m = fw @ Matrix.Translation((0.0, -0.228, 0.095)) @ Matrix.Rotation(math.radians(-62.0), 4, "X")
        add_box_at(bm_ti_dark, sh_m, (0.43, 0.13, 0.018), bevel_w=0.005)
        # Tiny hydraulic hinge brackets
        for sx in (-0.16, 0.16):
            add_box_at(bm_comp, fw @ Matrix.Translation((sx, -0.215, 0.052)), (0.024, 0.034, 0.046), bevel_w=0.003)

    # Lower perimeter yellow EVA translation handrails & radiator louvres
    for i in range(6):
        ang = -math.pi * 0.5 + math.radians(60.0 * i + 30.0)
        fh = surface_frame(ang, 0.925, -0.31, 0.0)
        add_grab_handle(bm_rail, fh, span=0.34, standoff=0.048, radius=0.0095)
        # Radiator/avionics vent louver block between windows
        fl = surface_frame(ang, 0.785, 0.10, slope)
        add_box_at(bm_comp, fl, (0.16, 0.28, 0.030), bevel_w=0.006)
        for ry in (-0.08, -0.02, 0.04, 0.10):
            add_box_at(bm_ti_dark, fl @ Matrix.Translation((0, ry, 0.018)), (0.12, 0.018, 0.010))

    objs += [
        make_obj("cupola_module_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.4),
        make_obj("cupola_module_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.0),
        make_obj("cupola_module_Composite", bm_comp, mats["composite"], col, "box", 1.0),
        make_obj("cupola_module_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("cupola_module_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("cupola_module_Glow", bm_glow, mats["avionics_glow"], col, "box", 1.0),
        make_obj("cupola_module_Handrails", bm_rail, mats["handrail"], col, "box", 0.8),
    ]
    return objs


# ---------------------------------------------------------------------------
# 5. PPD-10 Crew Habitat Module (H=2.10, R_top=0.94, R_bot=0.94)
# Deep-space pressurized habitation module with Whipple plates & 4 portholes
# ---------------------------------------------------------------------------
def build_crew_hitchhiker(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H = 2.10
    R = 0.94
    Z_BOT, Z_TOP = -1.05, 1.05
    objs = []

    # Primary off-white Whipple micrometeoroid armor cylinder
    bm_hull = bmesh.new()
    add_lathe_profile(bm_hull, [(0.920, -0.92), (0.920, 0.92)], segs=64, cap_bottom=True, cap_top=True)

    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_comp = bmesh.new()
    bm_glass = bmesh.new()
    bm_int = bmesh.new()
    bm_rail = bmesh.new()
    bm_orange = bmesh.new()

    # Exact top & bottom bolted berthing collars (R=0.94 flush at Z=+-1.05)
    add_solid_flange(bm_ti, R, 0.91, Z_TOP, segs=64, bevel=0.014)
    add_solid_flange(bm_ti, R, Z_BOT, -0.91, segs=64, bevel=0.014)
    # Detailed recessed Common Berthing Mechanism (CBM) hatch lid on top
    add_collar_ring(bm_ti_dark, 0.62, 0.48, Z_TOP - 0.02, Z_TOP + 0.004, segs=40, bevel=0.005)
    add_solid_flange(bm_comp, 0.48, Z_TOP - 0.012, Z_TOP + 0.003, segs=36, bevel=0.004)
    add_collar_ring(bm_ti, 0.36, 0.28, Z_TOP - 0.008, Z_TOP + 0.005, segs=32, bevel=0.003)
    add_bolt_ring(bm_ti_dark, 0.42, Z_TOP + 0.003, count=12, bolt_r=0.009, bolt_h=0.009)
    add_bolt_ring(bm_ti_dark, 0.89, Z_TOP + 0.001, count=24, bolt_r=0.011, bolt_h=0.012)
    add_bolt_ring(bm_ti_dark, R - 0.001, 0.98, count=36, bolt_r=0.0085, bolt_h=0.012, radial_out=True)
    add_bolt_ring(bm_ti_dark, R - 0.001, -0.98, count=36, bolt_r=0.0085, bolt_h=0.012, radial_out=True)

    # Heavy central machined girth ring + subtle orange orbital identification stripe
    add_lathe_profile(bm_ti, [(0.944, -0.055), (0.944, 0.055)], segs=64, cap_bottom=True, cap_top=True)
    add_bolt_ring(bm_ti_dark, 0.946, 0.0, count=32, bolt_r=0.008, bolt_h=0.011, radial_out=True)
    add_lathe_profile(bm_orange, [(0.926, 0.72), (0.926, 0.76)], segs=64, cap_bottom=True, cap_top=True)
    add_lathe_profile(bm_orange, [(0.926, -0.76), (0.926, -0.72)], segs=64, cap_bottom=True, cap_top=True)

    # 8 longitudinal dark-titanium structural stringer ribs separating Whipple armor bays
    for i in range(8):
        ang = math.radians(45.0 * i + 22.5)
        fs = surface_frame(ang, 0.926, 0.0, 0.0)
        add_box_at(bm_ti_dark, fs, (0.048, 1.82, 0.032), bevel_w=0.006)

    # 4 deeply recessed circular observation portholes (front-upper/lower pair + rear pair)
    for ang_deg, zz in [(-90 - 45, 0.42), (-90 + 45, 0.42), (90 - 45, 0.42), (90 + 45, 0.42)]:
        fp = surface_frame(math.radians(ang_deg), 0.920, zz, 0.0)
        add_porthole(bm_ti, bm_int, bm_glass, bm_ti_dark, fp,
                     outer_r=0.145, inner_r=0.105, depth=0.046, segs=24, n_bolts=10)

    # 2 opposite recessed crew/cargo airlock hatches (front -Y and rear +Y)
    for ang_deg in (-90.0, 90.0):
        fh = surface_frame(math.radians(ang_deg), 0.918, -0.44, 0.0)
        add_crew_hatch(bm_hull, bm_comp, bm_ti_dark, fh, width=0.46, height=0.58, depth=0.044)
        # Overhead hatch light housing / latch guard
        add_box_at(bm_comp, fh @ Matrix.Translation((0, 0.34, 0.025)), (0.28, 0.045, 0.034), bevel_w=0.006)

    # Full-length vertical yellow EVA translation handrails flanking hatches (never crossing side radiators!)
    for ang_deg in (-90 + 18, -90 - 18, 90 + 18, 90 - 18):
        for zz in (-0.42, 0.42):
            fr = surface_frame(math.radians(ang_deg), 0.922, zz, 0.0) @ Matrix.Rotation(math.pi * 0.5, 4, "Z")
            add_grab_handle(bm_rail, fr, span=0.48, standoff=0.052, radius=0.010)
    # Compact horizontal EVA grab bars right below side radiators (zero overlap!)
    for ang_deg in (0, 180):
        fr_lo = surface_frame(math.radians(ang_deg), 0.925, -0.14, 0.0)
        add_grab_handle(bm_rail, fr_lo, span=0.38, standoff=0.052, radius=0.010)

    # Side thermal radiator louvre panels & avionics junction boxes (at +-X)
    for ang_deg in (0.0, 180.0):
        frad = surface_frame(math.radians(ang_deg), 0.925, 0.42, 0.0)
        add_box_at(bm_comp, frad, (0.42, 0.56, 0.036), bevel_w=0.008)
        for ry in (-0.18, -0.09, 0.0, 0.09, 0.18):
            add_box_at(bm_ti, frad @ Matrix.Translation((0, ry, 0.022)), (0.36, 0.024, 0.014), bevel_w=0.003)
        fbox = surface_frame(math.radians(ang_deg), 0.925, -0.44, 0.0)
        add_box_at(bm_comp, fbox, (0.34, 0.42, 0.048), bevel_w=0.008)
        add_box_at(bm_ti, fbox @ Matrix.Translation((0.08, 0.08, 0.028)), (0.11, 0.14, 0.016), bevel_w=0.003)

    objs += [
        make_obj("crew_hitchhiker_Hull", bm_hull, mats["hull_white"], col, "cyl", 2.0),
        make_obj("crew_hitchhiker_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.8),
        make_obj("crew_hitchhiker_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 1.1),
        make_obj("crew_hitchhiker_Composite", bm_comp, mats["composite"], col, "box", 1.1),
        make_obj("crew_hitchhiker_Glass", bm_glass, mats["glass"], col, "box", 1.0),
        make_obj("crew_hitchhiker_Interior", bm_int, mats["interior"], col, "box", 1.0),
        make_obj("crew_hitchhiker_Handrails", bm_rail, mats["handrail"], col, "box", 0.9),
        make_obj("crew_hitchhiker_OrangeStripe", bm_orange, mats["stripe_orange"], col, "cyl", 1.0),
    ]
    return objs


# ---------------------------------------------------------------------------
# 6. Probodobodyne OKTO Core (H=0.44, R_top=0.625, R_bot=0.625)
# Autonomous gold-foil avionics bus with star-trackers, patch antenna & LEDs
# ---------------------------------------------------------------------------
def build_probe_core(mats: dict, col: bpy.types.Collection) -> list[bpy.types.Object]:
    H = 0.44
    R = 0.625
    Z_BOT, Z_TOP = -0.22, 0.22
    objs = []

    # Primary hull (octagonal titanium avionics core — allows PAW variant tinting while foil panels stay gold!)
    bm_hull = bmesh.new()
    add_lathe_profile(bm_hull, [(0.595, -0.155), (0.595, 0.155)], segs=8, cap_bottom=True, cap_top=True, phase=math.pi / 8.0)
    objs.append(make_obj("probe_core_Hull", bm_hull, mats["hull_ti"], col, "box", 1.0, smooth_angle_deg=26.0))

    bm_ti = bmesh.new()
    bm_ti_dark = bmesh.new()
    bm_gold = bmesh.new()
    bm_comp = bmesh.new()
    bm_led_cyan = bmesh.new()
    bm_led_green = bmesh.new()

    # Exact top & bottom machined aluminum adapter rings (R=0.625 flush at Z=+-0.22)
    add_solid_flange(bm_ti, R, 0.152, Z_TOP, segs=48, bevel=0.008)
    add_solid_flange(bm_ti, R, Z_BOT, -0.152, segs=48, bevel=0.008)
    # Recessed dark avionics service plate & alignment ring on top center (zero flat bright lid!)
    add_collar_ring(bm_ti_dark, 0.44, 0.36, Z_TOP - 0.014, Z_TOP + 0.003, segs=32, bevel=0.004)
    add_solid_flange(bm_comp, 0.36, Z_TOP - 0.010, Z_TOP + 0.002, segs=32, bevel=0.003)
    add_collar_ring(bm_ti, 0.24, 0.18, Z_TOP - 0.006, Z_TOP + 0.004, segs=24, bevel=0.002)
    add_bolt_ring(bm_ti_dark, 0.58, Z_TOP + 0.001, count=16, bolt_r=0.0085, bolt_h=0.009)
    add_bolt_ring(bm_ti_dark, R - 0.001, 0.186, count=24, bolt_r=0.007, bolt_h=0.009, radial_out=True)
    add_bolt_ring(bm_ti_dark, R - 0.001, -0.186, count=24, bolt_r=0.007, bolt_h=0.009, radial_out=True)

    apothem = 0.595 * math.cos(math.pi / 8.0)  # ~0.550m

    # Alternating crinkled Gold Kapton MLI blankets on 4 octagonal faces
    for k in (0, 2, 4, 6):
        ang = -math.pi * 0.5 + math.radians(45.0 * k + 45.0)
        fg = surface_frame(ang, apothem + 0.006, 0.0, 0.0)
        add_box_at(bm_gold, fg, (0.37, 0.27, 0.028), bevel_w=0.008, bevel_segs=2)
        add_box_at(bm_comp, fg @ Matrix.Translation((0, 0, 0.015)), (0.38, 0.024, 0.010), bevel_w=0.002)

    # Front face: S-band flat patch antenna + telemetry status LED strip!
    f_front = surface_frame(-math.pi * 0.5, apothem + 0.006, 0.0, 0.0)
    add_box_at(bm_comp, f_front, (0.34, 0.24, 0.026), bevel_w=0.006)
    add_box_at(bm_ti, f_front @ Matrix.Translation((-0.05, 0.0, 0.016)), (0.16, 0.16, 0.010), bevel_w=0.002)
    # Cyan & green telemetry indicator LEDs
    for idx, ly in enumerate((-0.06, -0.02, 0.02)):
        add_box_at(bm_led_green if idx == 0 else bm_led_cyan,
                   f_front @ Matrix.Translation((0.10, ly, 0.018)), (0.045, 0.016, 0.008))

    # Left & right faces: optical star-tracker barrels with beveled sun baffles
    for ang_deg in (0.0, 180.0):
        fs = surface_frame(math.radians(ang_deg), apothem + 0.006, 0.0, 0.0)
        add_box_at(bm_comp, fs, (0.32, 0.22, 0.028), bevel_w=0.006)
        st_m = fs @ Matrix.Translation((0.0, 0.0, 0.036)) @ Matrix.Rotation(math.radians(14.0), 4, "X")
        add_cylinder_at(bm_ti_dark, st_m, 0.048, 0.062, 0.072, segs=16)
        add_cylinder_at(bm_ti, st_m @ Matrix.Translation((0, 0, -0.015)), 0.054, 0.054, 0.022, segs=16)
        # Micro lens
        add_cylinder_at(bm_led_cyan, st_m @ Matrix.Translation((0, 0, 0.015)), 0.030, 0.030, 0.012, segs=14)

    # Rear face: recessed radiator louvres & umbilical connector block
    f_rear = surface_frame(math.pi * 0.5, apothem + 0.006, 0.0, 0.0)
    add_box_at(bm_comp, f_rear, (0.34, 0.24, 0.026), bevel_w=0.006)
    for ry in (-0.07, -0.02, 0.03, 0.08):
        add_box_at(bm_ti, f_rear @ Matrix.Translation((0, ry, 0.018)), (0.26, 0.018, 0.010), bevel_w=0.002)

    objs += [
        make_obj("probe_core_Titanium", bm_ti, mats["titanium"], col, "cyl", 1.2),
        make_obj("probe_core_TitaniumDark", bm_ti_dark, mats["titanium_dark"], col, "box", 0.9),
        make_obj("probe_core_GoldMLI", bm_gold, mats["gold_mli"], col, "box", 0.8),
        make_obj("probe_core_Composite", bm_comp, mats["composite"], col, "box", 0.9),
        make_obj("probe_core_LedCyan", bm_led_cyan, mats["avionics_glow"], col, "box", 0.5),
        make_obj("probe_core_LedGreen", bm_led_green, mats["green_glow"], col, "box", 0.5),
    ]
    return objs


# ---------------------------------------------------------------------------
# QA Verification, GLB Export, and Studio 256x256 Transparent Icon Renderer
# ---------------------------------------------------------------------------

def qa_check_capsule(part_id: str, objs: list[bpy.types.Object], expected_h: float, expected_r: float) -> dict:
    deps = bpy.context.evaluated_depsgraph_get()
    total_tris = 0
    total_verts = 0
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

    h_actual = max_b.z - min_b.z
    r_actual = max(abs(min_b.x), abs(max_b.x), abs(min_b.y), abs(max_b.y))
    return {
        "id": part_id,
        "objects": len(objs),
        "tris": total_tris,
        "verts": total_verts,
        "materials": len(mats_used),
        "z_range": [round(min_b.z, 3), round(max_b.z, 3)],
        "h_expected": expected_h,
        "h_actual": round(h_actual, 3),
        "r_expected": expected_r,
        "r_actual": round(r_actual, 3),
        "missing_uv": missing_uv,
    }


def export_capsule_glb(part_id: str, objs: list[bpy.types.Object]) -> str:
    bpy.ops.object.select_all(action="DESELECT")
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
        export_image_format="AUTO",
    )
    return out_path


def setup_icon_studio(scene: bpy.types.Scene):
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    scene.view_settings.exposure = -0.22

    # Studio environment
    world = bpy.data.worlds.new("IconStudioWorld")
    scene.world = world
    bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg:
        bg.inputs["Color"].default_value = (0.30, 0.36, 0.44, 1.0)
        bg.inputs["Strength"].default_value = 0.72

    studio_col = bpy.data.collections.new("IconStudio")
    scene.collection.children.link(studio_col)

    def add_area(name, loc, target, power, size, color):
        ld = bpy.data.lights.new(name, type="AREA")
        ld.energy = power
        ld.size = size
        ld.color = color
        lo = bpy.data.objects.new(name, ld)
        lo.location = Vector(loc)
        direction = Vector(target) - lo.location
        lo.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        studio_col.objects.link(lo)
        return lo

    add_area("KeyLight",  (3.6, -3.8, 2.2), (0, 0, 0), 260.0, 2.6, (1.0, 0.96, 0.90))
    add_area("FillLight", (-3.5, -2.5, 1.2), (0, 0, 0), 110.0, 3.6, (0.72, 0.84, 1.0))
    add_area("RimLight",  (-2.0,  3.8, 2.6), (0, 0, 0), 240.0, 2.4, (0.88, 0.94, 1.0))

    cam_data = bpy.data.cameras.new("IconCam")
    cam_data.lens = 52.0
    cam_obj = bpy.data.objects.new("IconCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return cam_obj


def render_capsule_icon(scene: bpy.types.Scene, cam_obj: bpy.types.Object,
                        part_id: str, objs: list[bpy.types.Object], max_dim: float):
    # Hide everything except this capsule
    for ob in bpy.data.objects:
        if ob.type == "MESH":
            ob.hide_render = ob not in objs

    # Frame cleanly from front-right 3/4 view (Blender -Y is Godot +Z front!)
    dist = max_dim * 2.55
    pos = Vector((dist * 0.56, -dist * 0.82, dist * 0.42))
    cam_obj.location = pos
    direction = Vector((0.0, 0.0, 0.0)) - pos
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    out_png = os.path.join(ICONS_DIR, f"icon_{part_id}.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    mats = build_materials()

    specs = [
        ("command_pod",       build_command_pod,       1.50, 0.625, 1.65),
        ("command_pod_heavy", build_command_pod_heavy, 1.70, 0.940, 2.05),
        ("lander_can",        build_lander_can,        1.40, 0.940, 2.00),
        ("cupola_module",     build_cupola_module,     1.10, 0.940, 1.95),
        ("crew_hitchhiker",   build_crew_hitchhiker,   2.10, 0.940, 2.38),
        ("probe_core",        build_probe_core,        0.44, 0.625, 1.38),
    ]

    capsule_objs = {}
    qa_reports = []

    for idx, (pid, builder, exp_h, exp_r, _icon_dim) in enumerate(specs):
        col = bpy.data.collections.new(f"Capsule_{pid}")
        scene.collection.children.link(col)
        objs = builder(mats, col)
        capsule_objs[pid] = objs

        # QA check at origin
        report = qa_check_capsule(pid, objs, exp_h, exp_r)
        # Export GLB at origin
        glb_path = export_capsule_glb(pid, objs)
        report["glb_kb"] = round(os.path.getsize(glb_path) / 1024.0, 1)
        qa_reports.append(report)
        print(f"[EXPORT] {pid}: tris={report['tris']}, mats={report['materials']}, "
              f"Z={report['z_range']}, R={report['r_actual']}m, size={report['glb_kb']} KB, "
              f"missing_uv={report['missing_uv']}")

    # Render crisp 256x256 transparent icons for all 6 capsules
    cam_obj = setup_icon_studio(scene)
    for pid, _builder, _eh, _er, icon_dim in specs:
        png_path = render_capsule_icon(scene, cam_obj, pid, capsule_objs[pid], icon_dim)
        print(f"[ICON] Saved {os.path.basename(png_path)} ({os.path.getsize(png_path)/1024.0:.1f} KB)")

    # Restore visibility and arrange side-by-side inside sky_capsules.blend for easy human inspection
    for idx, (pid, _builder, _eh, _er, _id) in enumerate(specs):
        for ob in capsule_objs[pid]:
            ob.hide_render = False
            ob.location.x = (idx - 2.5) * 2.4

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"[BLEND] Saved {BLEND_OUT}")
    print("@@JSON@@" + json.dumps(qa_reports, indent=2))


if __name__ == "__main__":
    main()
