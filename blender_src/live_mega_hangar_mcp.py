#!/usr/bin/env python3
"""
TRUE 3x SATURN-V MEGASCALE Aerospace Mega-VAB High-Bay 01 (48m W x 54m D x 34m H)
Built in Blender 5.3 — Calibrated to exact 1:5.15 Saturn-V human micro-scale (0.34m human engineers,
0.21m ultra-fine OSHA handrails, tight R_in=3.85m 11-story curved work platforms, R=2.48m Mobile Launcher
pedestal, 29m 20-leaf blast door w/ 0.38m human man-doors, 8-story glass Mission Control Gallery,
26.8m 325-ton yellow overhead bridge crane, tiny 0.40m tow tractors & 1.28m rolling stair towers)
so EVERY rocket looks 2.5x-3x MORE COLOSSAL like a real 110-meter Saturn V / Artemis SLS!
"""

import os
import math
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_DIR = os.path.join(PROJECT_DIR, "assets", "hangar", "mega")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_mega_hangar.blend")

os.makedirs(OUT_DIR, exist_ok=True)


def clear_scene():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for col in list(bpy.data.collections):
        bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me, do_unlink=True)
    for ma in list(bpy.data.materials):
        bpy.data.materials.remove(ma, do_unlink=True)
    for ca in list(bpy.data.cameras):
        bpy.data.cameras.remove(ca, do_unlink=True)
    for li in list(bpy.data.lights):
        bpy.data.lights.remove(li, do_unlink=True)


def make_slot_mat(name: str, color, metallic: float = 0.5, rough: float = 0.45,
                  emission=None, em_str: float = 0.0, alpha: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if emission is not None and em_str > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = em_str
    if alpha < 0.99:
        bsdf.inputs["Alpha"].default_value = alpha
    return mat


def build_materials() -> dict:
    return {
        "steel":     make_slot_mat("MH_StructuralSteel",  (0.24, 0.28, 0.33), 0.80, 0.46),
        "dark":      make_slot_mat("MH_DarkForgedSteel",  (0.13, 0.16, 0.20), 0.80, 0.48),
        "grating":   make_slot_mat("MH_PlatformGrating",  (0.22, 0.25, 0.29), 0.78, 0.50),
        "yellow":    make_slot_mat("MH_SafetyYellow",     (0.90, 0.62, 0.05), 0.20, 0.38),
        "crane_y":   make_slot_mat("MH_CraneYellow",      (0.88, 0.58, 0.05), 0.26, 0.40),
        "slate":     make_slot_mat("MH_PaintedWallSlate", (0.20, 0.24, 0.29), 0.32, 0.52),
        "red":       make_slot_mat("MH_ToolRed",          (0.68, 0.10, 0.08), 0.24, 0.38),
        "blue":      make_slot_mat("MH_CylinderBlue",     (0.14, 0.38, 0.66), 0.24, 0.36),
        "alu":       make_slot_mat("MH_BrushedAluminum",  (0.68, 0.72, 0.78), 0.92, 0.28),
        "concrete":  make_slot_mat("MH_ConcreteFloor",    (0.32, 0.34, 0.37), 0.04, 0.62),
        "rubber":    make_slot_mat("MH_IndustrialRubber", (0.06, 0.06, 0.07), 0.04, 0.86),
        "glass":     make_slot_mat("MH_IndustrialGlass",  (0.32, 0.56, 0.78), 0.22, 0.08, alpha=0.26),
        "amber":     make_slot_mat("MH_WarningAmber",     (1.00, 0.56, 0.04), 0.0, 0.16, (1.0, 0.56, 0.04), 4.5),
        "led":       make_slot_mat("MH_HighBayLED",       (0.98, 0.97, 0.93), 0.0, 0.14, (0.98, 0.97, 0.93), 4.0),
        "diag":      make_slot_mat("MH_DiagScreen",       (0.14, 0.82, 1.00), 0.0, 0.14, (0.14, 0.82, 1.00), 3.6),
        "white_iso": make_slot_mat("MH_AeroWhiteTank",    (0.86, 0.89, 0.92), 0.12, 0.34),
    }


def project_box_uvs(bm: bmesh.types.BMesh, scale: float = 1.6):
    uv_layer = bm.loops.layers.uv.verify()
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
            loop[uv_layer].uv = (u / scale, v / scale)


def make_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material,
             col: bpy.types.Collection, uv_scale: float = 1.6,
             smooth_angle_deg: float = 32.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    project_box_uvs(bm, scale=uv_scale)
    bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
    thresh = math.radians(smooth_angle_deg)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2:
            e.smooth = e.calc_face_angle(0.0) <= thresh
        else:
            e.smooth = False
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    col.objects.link(ob)
    return ob


def add_box(bm: bmesh.types.BMesh, center, size_xyz, rot_euler=(0.0, 0.0, 0.0), bevel_w: float = 0.0):
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    sx, sy, sz = size_xyz
    sm = Matrix.Diagonal((sx, sy, sz, 1.0))
    for v in verts:
        v.co = sm @ v.co
    if bevel_w > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bres = bmesh.ops.bevel(bm, geom=edges, offset=bevel_w, segments=1, affect="EDGES", clamp_overlap=True)
        verts = list({v for v in verts if v.is_valid} | {v for v in bres.get("verts", []) if v.is_valid})
    rm = Matrix.Rotation(rot_euler[2], 4, "Z") @ Matrix.Rotation(rot_euler[1], 4, "Y") @ Matrix.Rotation(rot_euler[0], 4, "X")
    tm = Matrix.Translation(center) @ rm
    for v in verts:
        v.co = tm @ v.co


def add_beam(bm: bmesh.types.BMesh, p0: Vector, p1: Vector, w: float, h: float = None):
    if h is None:
        h = w
    vec = p1 - p0
    length = vec.length
    if length < 1e-4:
        return
    mid = (p0 + p1) * 0.5
    quat = Vector((0, 0, 1)).rotation_difference(vec.normalized())
    res = bmesh.ops.create_cube(bm, size=1.0)
    sm = Matrix.Diagonal((w, h, length, 1.0))
    tm = Matrix.Translation(mid) @ quat.to_matrix().to_4x4() @ sm
    for v in res["verts"]:
        v.co = tm @ v.co


def add_cyl(bm: bmesh.types.BMesh, center, r1: float, r2: float, depth: float,
            segs: int = 24, rot_euler=(0.0, 0.0, 0.0)):
    res = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs,
                                radius1=r1, radius2=r2, depth=depth)
    rm = Matrix.Rotation(rot_euler[2], 4, "Z") @ Matrix.Rotation(rot_euler[1], 4, "Y") @ Matrix.Rotation(rot_euler[0], 4, "X")
    tm = Matrix.Translation(center) @ rm
    for v in res["verts"]:
        v.co = tm @ v.co


def add_ring(bm: bmesh.types.BMesh, r_out: float, r_in: float, z0: float, z1: float,
             segs: int = 48, arc_start: float = 0.0, arc_end: float = 2.0 * math.pi,
             bevel: float = 0.0):
    full = abs((arc_end - arc_start) - 2.0 * math.pi) < 1e-3
    b = min(bevel, (z1 - z0) * 0.25, (r_out - r_in) * 0.25)
    if b > 1e-4:
        prof = [
            (r_in + b, z0), (r_out - b, z0), (r_out, z0 + b), (r_out, z1 - b),
            (r_out - b, z1), (r_in + b, z1), (r_in, z1 - b), (r_in, z0 + b),
        ]
    else:
        prof = [(r_in, z0), (r_out, z0), (r_out, z1), (r_in, z1)]
    n_s = segs if full else segs + 1
    rings = []
    for r, z in prof:
        ring = []
        for i in range(n_s):
            t = i / float(segs)
            a = arc_start + (arc_end - arc_start) * t
            ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, z)))
        rings.append(ring)
    np_ = len(rings)
    for k in range(np_):
        r0, r1 = rings[k], rings[(k + 1) % np_]
        for i in range(segs):
            j = (i + 1) % segs if full else (i + 1)
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    if not full:
        bm.faces.new([rings[k][0] for k in range(np_)])
        bm.faces.new([rings[k][-1] for k in reversed(range(np_))])


def add_engineer(bm_wh, bm_ye, bm_dk, pos, yaw_rad: float = 0.0, pose: int = 0):
    """
    Ultra-crisp 0.34m-tall cleanroom aerospace technician (true 1:5.15 Saturn-V human scale!).
    White cleanroom coveralls, safety-yellow reflective vest, hard hat & dark boots.
    Seeing 0.34m technicians beside a 14.5m-24m rocket makes the rocket feel 75-120 METERS TALL!
    """
    px, py, pz = pos
    ca, sa = math.cos(yaw_rad), math.sin(yaw_rad)

    def xf(lx, ly, lz):
        return (px + lx * ca - ly * sa, py + lx * sa + ly * ca, pz + lz)

    # Dark work boots + cleanroom white trouser legs
    for sx in (-0.022, 0.022):
        add_box(bm_dk, xf(sx, 0.008, 0.018), (0.028, 0.048, 0.036), (0.0, 0.0, yaw_rad))
        add_cyl(bm_wh, xf(sx, 0.0, 0.102), 0.017, 0.018, 0.132, segs=8)
    # Torso in white coveralls + high-vis safety-yellow vest
    add_box(bm_wh, xf(0.0, 0.0, 0.216), (0.088, 0.048, 0.104), (0.0, 0.0, yaw_rad))
    add_box(bm_ye, xf(0.0, 0.0, 0.220), (0.092, 0.053, 0.076), (0.0, 0.0, yaw_rad))
    # Arms (pose 0 = relaxed inspection, pose 1 = one hand raised pointing/clipboard)
    add_cyl(bm_wh, xf(-0.056, 0.004, 0.205), 0.013, 0.012, 0.095, segs=8, rot_euler=(0.12, 0.0, yaw_rad))
    if pose == 1:
        add_cyl(bm_wh, xf(0.056, 0.032, 0.242), 0.012, 0.012, 0.090, segs=8, rot_euler=(-0.85, 0.0, yaw_rad))
    else:
        add_cyl(bm_wh, xf(0.056, 0.004, 0.205), 0.013, 0.012, 0.095, segs=8, rot_euler=(0.10, 0.0, yaw_rad))
    # Head + white/yellow aerospace hard hat
    add_cyl(bm_dk, xf(0.0, 0.0, 0.278), 0.013, 0.013, 0.022, segs=8)
    add_cyl(bm_wh, xf(0.0, 0.0, 0.304), 0.024, 0.025, 0.038, segs=10)
    add_cyl(bm_ye, xf(0.0, 0.0, 0.328), 0.030, 0.022, 0.022, segs=10)


def add_safety_cone(bm_rd, bm_wh, pos):
    """Tiny 0.15m high-visibility aerospace safety cone (1:5.15 human scale!)."""
    px, py, pz = pos
    add_box(bm_rd, (px, py, pz + 0.008), (0.095, 0.095, 0.016))
    add_cyl(bm_rd, (px, py, pz + 0.078), 0.036, 0.010, 0.132, segs=10)
    add_cyl(bm_wh, (px, py, pz + 0.092), 0.024, 0.019, 0.024, segs=10)


# ---------------------------------------------------------------------------
# 1. Tight Saturn-V Mobile Launcher Pedestal & Flame-Trench Pit (R = 2.48m!)
#    Rocket core & side boosters COMPLETELY COMMAND the circular pad!
# ---------------------------------------------------------------------------

def build_integration_pedestal(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_al, bm_am, bm_rd, bm_wh = [bmesh.new() for _ in range(8)]

    # Strict non-overlapping concentric rings -> 100% ZERO z-fighting!
    # 1. Outer bolted chamfered curb ring (R = 2.16 .. 2.48m, Z = -0.05 .. +0.085m)
    add_ring(bm_dk, 2.48, 2.16, -0.05, 0.085, segs=64, bevel=0.016)
    # 2. Outer safety-yellow border ring (R = 2.04 .. 2.14m, Z = -0.04 .. +0.072m)
    add_ring(bm_ye, 2.14, 2.04, -0.04, 0.072, segs=64, bevel=0.008)
    # 3. Radial heavy steel apron deck (R = 1.54 .. 2.02m, Z = -0.08 .. +0.025m)
    add_ring(bm_st, 2.02, 1.54, -0.08, 0.025, segs=64, bevel=0.006)
    # 4. Inner recessed blast-pit retaining curb (R = 1.44 .. 1.52m, Z = -1.60 .. +0.058m)
    add_ring(bm_dk, 1.52, 1.44, -1.60, 0.058, segs=48, bevel=0.008)
    # 5. Inner safety-yellow pit lip ring (R = 1.36 .. 1.42m, Z = -0.06 .. +0.068m)
    add_ring(bm_ye, 1.42, 1.36, -0.06, 0.068, segs=48, bevel=0.006)

    # Deep recessed blast pit bottom + flame deflector wedge
    add_cyl(bm_dk, (0, 0, -1.55), 1.44, 1.44, 0.14, segs=36)
    add_box(bm_st, (0, 0, -1.02), (1.85, 1.05, 0.72), bevel_w=0.05)

    # 11 fine angled steel blast deflector louvers recessed cleanly at Z = -0.22m
    for i in range(-5, 6):
        y_l = i * 0.24
        half_w = math.sqrt(max(1.32 * 1.32 - y_l * y_l, 0.06)) * 1.90
        add_box(bm_gr, (0.0, y_l, -0.22), (half_w, 0.085, 0.05), rot_euler=(math.radians(26.0), 0.0, 0.0), bevel_w=0.005)

    # Staggered recessed cross-girders inside pit (zero coplanar crossing!)
    add_box(bm_dk, (0.0, 0.0, -0.10), (2.72, 0.14, 0.07))
    add_box(bm_dk, (0.0, 0.0, -0.145), (0.14, 2.72, 0.07))

    # Central rocket alignment bullseye hub (R = 0.62m) + yellow ring (0.64..0.70m)
    add_cyl(bm_st, (0.0, 0.0, -0.025), 0.62, 0.60, 0.065, segs=36)
    add_ring(bm_ye, 0.70, 0.64, -0.04, 0.022, segs=36, bevel=0.003)

    # 32 fine radial deck ribs + 8 hold-down anchor cleats + tiny 0.20m human-scale yellow bollards!
    for i in range(32):
        a = i * (2.0 * math.pi / 32.0)
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 1.78, sa * 1.78, 0.038), (0.46, 0.045, 0.018), rot_euler=(0, 0, a))
        if i % 4 == 0:
            add_box(bm_dk, (ca * 1.79, sa * 1.79, 0.072), (0.21, 0.17, 0.09), rot_euler=(0, 0, a), bevel_w=0.010)
            add_box(bm_ye, (ca * 1.79, sa * 1.79, 0.125), (0.15, 0.11, 0.02), rot_euler=(0, 0, a), bevel_w=0.004)
            # Tiny 0.20m human-scale yellow safety bollard on outer rim
            add_cyl(bm_ye, (ca * 2.38, sa * 2.38, 0.18), 0.026, 0.026, 0.20, segs=10)
        if i % 4 == 2:
            # Tiny 0.15m safety cone on pad perimeter!
            add_safety_cone(bm_rd, bm_wh, (ca * 2.66, sa * 2.66, 0.0))

    # 16 fine glowing amber perimeter guide lights on outer curb
    for i in range(16):
        a = i * (2.0 * math.pi / 16.0) + math.pi / 16.0
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 2.30, sa * 2.30, 0.10), (0.12, 0.085, 0.03), rot_euler=(0, 0, a), bevel_w=0.005)
        add_box(bm_am, (ca * 2.30, sa * 2.30, 0.12), (0.08, 0.05, 0.014), rot_euler=(0, 0, a))

    # Dual Crawler-Transporter Heavy Steel Rail Tracks tight at X = +-2.95m, Y = -24.5..+24.5m!
    for sx in (-1.0, 1.0):
        for dx in (-0.16, 0.16):
            rx = sx * 2.95 + dx
            add_box(bm_dk, (rx, 0.0, 0.028), (0.072, 49.0, 0.028))
            add_box(bm_al, (rx, 0.0, 0.048), (0.045, 49.0, 0.012))
        for ti in range(-32, 33):
            ty = ti * 0.75
            add_box(bm_st, (sx * 2.95, ty, 0.010), (0.56, 0.11, 0.012))

    return [
        make_obj("ped_Steel", bm_st, mats["steel"], col, 1.5),
        make_obj("ped_Dark", bm_dk, mats["dark"], col, 1.5),
        make_obj("ped_Grating", bm_gr, mats["grating"], col, 0.8),
        make_obj("ped_Yellow", bm_ye, mats["yellow"], col, 0.8),
        make_obj("ped_Aluminum", bm_al, mats["alu"], col, 1.2),
        make_obj("ped_Amber", bm_am, mats["amber"], col, 0.3),
        make_obj("ped_Red", bm_rd, mats["red"], col, 0.5),
        make_obj("ped_White", bm_wh, mats["white_iso"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 2. 33m High-Frequency Laced Structural Steel Super-Column (24 fine bays!)
# ---------------------------------------------------------------------------

def build_super_column(mats, col):
    bm_st, bm_dk, bm_ye, bm_al, bm_led, bm_am = [bmesh.new() for _ in range(6)]
    H = 33.0
    add_box(bm_dk, (0.0, 0.0, 0.48), (1.45, 1.40, 0.96), bevel_w=0.04)
    add_box(bm_ye, (0.72, 0.0, 0.30), (0.06, 1.28, 0.36), bevel_w=0.012)

    cx_p = [(-0.52, -0.50), (0.52, -0.50), (0.52, 0.50), (-0.52, 0.50)]
    for cx, cy in cx_p:
        add_box(bm_st, (cx, cy, H * 0.5), (0.19, 0.19, H))
        add_box(bm_dk, (cx, cy, H * 0.5), (0.24, 0.08, H))

    n_bays = 24
    dh = (H - 0.96) / n_bays
    for b in range(n_bays):
        z0 = 0.96 + b * dh
        z1 = z0 + dh
        for i in range(4):
            x0, y0 = cx_p[i]
            x1, y1 = cx_p[(i + 1) % 4]
            p00, p10 = Vector((x0, y0, z0)), Vector((x1, y1, z0))
            p01, p11 = Vector((x0, y0, z1)), Vector((x1, y1, z1))
            add_beam(bm_dk, p00, p10, 0.072)
            add_beam(bm_st, p00, p11, 0.052)
            add_beam(bm_st, p10, p01, 0.052)

    # Overhead crane rail bracket at Z = 25.6m (supports Y = 26.8m yellow bridge crane!)
    add_box(bm_dk, (1.12, 0.0, 25.4), (1.35, 1.05, 0.80), bevel_w=0.03)
    add_beam(bm_st, Vector((0.52, -0.42, 23.2)), Vector((1.65, -0.42, 25.1)), 0.13)
    add_beam(bm_st, Vector((0.52,  0.42, 23.2)), Vector((1.65,  0.42, 25.1)), 0.13)
    add_box(bm_st, (1.46, 0.0, 26.0), (0.48, 6.2, 0.78), bevel_w=0.02)
    add_box(bm_ye, (1.72, 0.0, 26.0), (0.05, 6.2, 0.14))

    for sy in (-0.66, 0.66):
        add_cyl(bm_al, (0.28, sy, 15.8), 0.07, 0.07, 30.0, segs=12)
    for zl in [3.2, 7.6, 12.0, 16.4, 20.8, 25.2]:
        add_box(bm_dk, (0.68, 0.0, zl), (0.10, 0.22, 1.65))
        add_box(bm_led, (0.74, 0.0, zl), (0.03, 0.13, 1.48))
    for za in [6.0, 14.0, 22.0, 27.0]:
        add_box(bm_am, (0.75, 0.0, za), (0.11, 0.11, 0.11))

    return [
        make_obj("scol_Steel", bm_st, mats["steel"], col, 1.6),
        make_obj("scol_Dark", bm_dk, mats["dark"], col, 1.6),
        make_obj("scol_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("scol_Alu", bm_al, mats["alu"], col, 1.2),
        make_obj("scol_LED", bm_led, mats["led"], col, 0.6),
        make_obj("scol_Amber", bm_am, mats["amber"], col, 0.3),
    ]


# ---------------------------------------------------------------------------
# 3. 46.5m Fine Cathedral Space-Frame Roof Truss (22 intricate bays!)
# ---------------------------------------------------------------------------

def build_roof_truss(mats, col):
    bm_st, bm_dk, bm_al, bm_led = [bmesh.new() for _ in range(4)]
    span = 46.5
    half = span * 0.5
    ht = 3.2
    for sy in (-0.48, 0.48):
        add_box(bm_dk, (0.0, sy, 0.0), (span, 0.22, 0.28))
        add_box(bm_st, (0.0, sy, ht), (span, 0.24, 0.30))

    n_bays = 22
    dx = span / n_bays
    for b in range(n_bays + 1):
        x = -half + b * dx
        for sy in (-0.48, 0.48):
            add_beam(bm_st, Vector((x, sy, 0.0)), Vector((x, sy, ht)), 0.115)
        add_beam(bm_dk, Vector((x, -0.48, 0.0)), Vector((x, 0.48, 0.0)), 0.105)
        add_beam(bm_dk, Vector((x, -0.48, ht)), Vector((x, 0.48, ht)), 0.105)
        if b < n_bays:
            xn = x + dx
            for sy in (-0.48, 0.48):
                if b % 2 == 0:
                    add_beam(bm_st, Vector((x, sy, 0.0)), Vector((xn, sy, ht)), 0.095)
                else:
                    add_beam(bm_st, Vector((x, sy, ht)), Vector((xn, sy, 0.0)), 0.095)
            add_beam(bm_dk, Vector((x, -0.48, 0.0)), Vector((xn, 0.48, 0.0)), 0.070)

    add_cyl(bm_al, (0.0, 0.0, 1.65), 0.42, 0.42, span - 3.0, segs=16, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for lx in [-18.0, -12.0, -6.0, 0.0, 6.0, 12.0, 18.0]:
        add_box(bm_dk, (lx, 0.0, -0.22), (1.45, 0.68, 0.16), bevel_w=0.015)
        add_box(bm_led, (lx, 0.0, -0.32), (1.28, 0.52, 0.05))

    return [
        make_obj("rtruss_Steel", bm_st, mats["steel"], col, 1.8),
        make_obj("rtruss_Dark", bm_dk, mats["dark"], col, 1.8),
        make_obj("rtruss_Alu", bm_al, mats["alu"], col, 1.6),
        make_obj("rtruss_LED", bm_led, mats["led"], col, 0.6),
    ]


# ---------------------------------------------------------------------------
# 4. Tight-Hugging 11-Story Saturn-V Curved Work Platform (R_in = 3.85m, 0.21m rails + 0.34m Engineers!)
#    Hugs right around the rocket like NASA VAB High Bay 1! Rockets tower 7 to 11 FULL STORIES tall!
# ---------------------------------------------------------------------------

def build_curved_work_platform(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_led, bm_dg, bm_wh = [bmesh.new() for _ in range(7)]
    r_in = 3.85
    r_out = 5.45
    arc_half = math.radians(48.0)
    a0 = math.pi - arc_half
    a1 = math.pi + arc_half

    # Sleek thin deck grating + refined steel rim fascia
    add_ring(bm_gr, r_out, r_in, 0.0, 0.065, segs=36, arc_start=a0, arc_end=a1, bevel=0.006)
    add_ring(bm_st, r_out + 0.06, r_in - 0.025, -0.12, 0.0, segs=36, arc_start=a0, arc_end=a1, bevel=0.010)
    add_ring(bm_ye, r_in + 0.055, r_in - 0.04, -0.006, 0.08, segs=36, arc_start=a0, arc_end=a1, bevel=0.005)

    # ULTRA-FINE 1:5.15 Saturn-V OSHA Yellow Double Handrail (0.21m tall -> real 1.1m waist rail!)
    add_ring(bm_ye, r_in + 0.045, r_in + 0.020, 0.205, 0.228, segs=36, arc_start=a0, arc_end=a1)
    add_ring(bm_ye, r_in + 0.042, r_in + 0.022, 0.112, 0.130, segs=36, arc_start=a0, arc_end=a1)
    # Delicate open steel underside truss chords
    add_ring(bm_st, r_in + 0.56, r_in + 0.40, -0.44, -0.34, segs=36, arc_start=a0, arc_end=a1)
    add_ring(bm_dk, r_out - 0.10, r_out - 0.26, -0.48, -0.38, segs=36, arc_start=a0, arc_end=a1)

    n_posts = 26
    for i in range(n_posts + 1):
        a = a0 + (a1 - a0) * (i / float(n_posts))
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_ye, (ca * (r_in + 0.032), sa * (r_in + 0.032), 0.14), (0.018, 0.018, 0.195), rot_euler=(0, 0, a))
        if i % 3 == 0:
            p_in_t = Vector((ca * (r_in + 0.10), sa * (r_in + 0.10), -0.10))
            p_in_b = Vector((ca * (r_in + 0.48), sa * (r_in + 0.48), -0.39))
            p_out_t = Vector((ca * (r_out - 0.10), sa * (r_out - 0.10), -0.10))
            p_out_b = Vector((ca * (r_out - 0.18), sa * (r_out - 0.18), -0.43))
            add_beam(bm_st, p_in_t, p_in_b, 0.056)
            add_beam(bm_st, p_in_b, p_out_b, 0.062)
            add_beam(bm_st, p_out_b, p_out_t, 0.062)
            add_beam(bm_dk, p_in_b, p_out_t, 0.048)
            add_beam(bm_dk, p_in_t, p_out_b, 0.044)

    # Twin sleek cantilevered open-truss carriage arms anchoring cleanly to X = -23.8m wall!
    for sy in (-2.55, 2.55):
        add_box(bm_gr, (-14.5, sy, 0.032), (18.8, 1.05, 0.065))
        add_box(bm_st, (-14.5, sy, -0.085), (18.8, 1.08, 0.11), bevel_w=0.012)
        add_box(bm_dk, (-14.5, sy, -0.42), (18.5, 0.24, 0.11))
        for k in range(10):
            x0 = -23.4 + k * 1.80
            x1 = x0 + 1.80
            add_beam(bm_st, Vector((x0, sy, -0.11)), Vector((x1, sy, -0.42)), 0.052)
            add_beam(bm_st, Vector((x0, sy, -0.42)), Vector((x1, sy, -0.11)), 0.052)
        ry_out = sy + (0.50 if sy > 0 else -0.50)
        add_box(bm_ye, (-14.5, ry_out, 0.22), (18.5, 0.022, 0.022))
        add_box(bm_ye, (-14.5, ry_out, 0.12), (18.5, 0.018, 0.018))
        add_beam(bm_st, Vector((-23.8, sy, -2.0)), Vector((-17.8, sy, -0.42)), 0.12, 0.16)

    # Perimeter side gallery walkway along X = -21.4..-23.8m
    add_box(bm_gr, (-22.6, 0.0, 0.032), (2.4, 15.0, 0.065))
    add_box(bm_st, (-22.6, 0.0, -0.11), (2.4, 15.0, 0.16))
    add_box(bm_ye, (-21.42, 0.0, 0.22), (0.022, 14.8, 0.022))

    # Fine under-deck linear work-lights + tiny 0.30m engineering consoles + 2 TINY 0.34m ENGINEERS!
    for a_l in [math.pi - 0.56, math.pi - 0.18, math.pi + 0.18, math.pi + 0.56]:
        ca, sa = math.cos(a_l), math.sin(a_l)
        add_box(bm_led, (ca * (r_in + 0.34), sa * (r_in + 0.34), -0.145), (0.08, 0.78, 0.03), rot_euler=(0, 0, a_l))
    for a_c in [math.pi - 0.36, math.pi, math.pi + 0.36]:
        ca, sa = math.cos(a_c), math.sin(a_c)
        add_box(bm_dk, (ca * (r_in + 0.42), sa * (r_in + 0.42), 0.21), (0.16, 0.32, 0.30), rot_euler=(0, 0, a_c), bevel_w=0.008)
        add_box(bm_dg, (ca * (r_in + 0.33), sa * (r_in + 0.33), 0.27), (0.02, 0.25, 0.13), rot_euler=(0, 0, a_c))

    # 2 Tiny 0.34m Cleanroom Engineers standing right at the inner railing inspecting the rocket!
    for idx, a_e in enumerate([math.pi - 0.22, math.pi + 0.48]):
        ca, sa = math.cos(a_e), math.sin(a_e)
        add_engineer(bm_wh, bm_ye, bm_dk, (ca * (r_in + 0.28), sa * (r_in + 0.28), 0.065), yaw_rad=a_e + math.pi * 0.5, pose=idx % 2)

    return [
        make_obj("cplat_Steel", bm_st, mats["steel"], col, 1.5),
        make_obj("cplat_Dark", bm_dk, mats["dark"], col, 1.5),
        make_obj("cplat_Grating", bm_gr, mats["grating"], col, 0.8),
        make_obj("cplat_Yellow", bm_ye, mats["yellow"], col, 0.7),
        make_obj("cplat_LED", bm_led, mats["led"], col, 0.5),
        make_obj("cplat_Diag", bm_dg, mats["diag"], col, 0.5),
        make_obj("cplat_White", bm_wh, mats["white_iso"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 5. 325-Ton Double-Girder Yellow Overhead Bridge Crane (44.6m span, Y=26.8m!)
# ---------------------------------------------------------------------------

def build_hero_bridge_crane(mats, col):
    bm_cy, bm_st, bm_dk, bm_gr, bm_gl, bm_dg, bm_am, bm_led = [bmesh.new() for _ in range(8)]
    span = 44.6
    for sy in (-1.15, 1.15):
        add_box(bm_cy, (0.0, sy, 0.72), (span, 0.58, 1.38), bevel_w=0.03)
        for xi in range(-10, 11):
            add_box(bm_dk, (xi * 2.05, sy, 0.72), (0.085, 0.65, 1.42))
        # Fine human-scale top inspection catwalk & 0.21m yellow safety rail
        add_box(bm_gr, (0.0, sy + (0.45 if sy > 0 else -0.45), 1.44), (span - 2.0, 0.34, 0.05))
        add_box(bm_cy, (0.0, sy + (0.60 if sy > 0 else -0.60), 1.66), (span - 2.0, 0.022, 0.022))

    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 21.6, 0.0, 0.50), (0.96, 4.1, 0.96), bevel_w=0.03)
        for wy in (-1.5, -0.7, 0.7, 1.5):
            add_cyl(bm_st, (sx * 21.6, wy, -0.05), 0.25, 0.25, 0.48, segs=18, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # Tiny human-scale underslung Crane Operator Glass Cab
    add_box(bm_dk, (-7.5, -1.55, -0.62), (1.30, 0.95, 0.86), bevel_w=0.025)
    add_box(bm_gl, (-7.5, -1.55, -0.56), (1.35, 1.00, 0.46))
    add_box(bm_dg, (-7.5, -1.50, -0.62), (0.82, 0.50, 0.28))
    add_box(bm_am, (-7.5, -2.08, -0.12), (0.12, 0.12, 0.12))
    add_box(bm_am, ( 7.5, -1.48,  0.12), (0.12, 0.12, 0.12))

    # Central Hoist Trolley + 4 Cables + Heavy Yellow/Black Double-Sheave Hook Block (hangs 4.0m down!)
    add_box(bm_dk, (0.0, 0.0, 1.64), (3.7, 2.85, 0.80), bevel_w=0.035)
    add_box(bm_cy, (0.0, 0.0, 2.12), (2.75, 2.15, 0.54), bevel_w=0.03)
    for dy in (-0.56, 0.56):
        add_cyl(bm_st, (0.0, dy, 1.55), 0.45, 0.45, 1.68, segs=22, rot_euler=(0.0, math.pi * 0.5, 0.0))

    hook_z = -3.8
    for cx in (-0.44, 0.44):
        for cy in (-0.28, 0.28):
            add_cyl(bm_st, (cx, cy, (1.4 + hook_z) * 0.5), 0.028, 0.028, 1.4 - hook_z, segs=8)
    add_box(bm_cy, (0.0, 0.0, hook_z), (1.12, 0.72, 1.02), bevel_w=0.04)
    add_box(bm_dk, (0.0, 0.0, hook_z + 0.20), (1.16, 0.76, 0.18))
    add_box(bm_dk, (0.0, 0.0, hook_z - 0.20), (1.16, 0.76, 0.18))
    add_cyl(bm_dk, (0.0, 0.0, hook_z - 0.74), 0.18, 0.18, 0.52, segs=16)
    add_box(bm_dk, (0.0, 0.0, hook_z - 1.04), (1.02, 0.28, 0.30), bevel_w=0.04)
    for sx in (-1.0, 1.0):
        add_beam(bm_dk, Vector((sx * 0.45, 0.0, hook_z - 1.04)), Vector((sx * 0.68, 0.0, hook_z - 0.74)), 0.18, 0.22)

    for lx in [-14.0, -7.0, 7.0, 14.0]:
        add_box(bm_led, (lx, 0.0, -0.02), (1.32, 0.44, 0.05))

    return [
        make_obj("crane_Yellow", bm_cy, mats["crane_y"], col, 1.6),
        make_obj("crane_Steel", bm_st, mats["steel"], col, 1.5),
        make_obj("crane_Dark", bm_dk, mats["dark"], col, 1.5),
        make_obj("crane_Grating", bm_gr, mats["grating"], col, 1.0),
        make_obj("crane_Glass", bm_gl, mats["glass"], col, 1.0),
        make_obj("crane_Diag", bm_dg, mats["diag"], col, 0.6),
        make_obj("crane_Amber", bm_am, mats["amber"], col, 0.3),
        make_obj("crane_LED", bm_led, mats["led"], col, 0.6),
    ]


# ---------------------------------------------------------------------------
# 6. 29m Sealed NASA VAB Inverted-T Blast Door (20 fine leaves + TINY 0.38m personnel man-doors!)
# ---------------------------------------------------------------------------

def build_highbay_blast_door(mats, col):
    bm_st, bm_dk, bm_sl, bm_ye, bm_am, bm_led, bm_wh = [bmesh.new() for _ in range(7)]
    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 8.0, 0.0, 6.8), (1.35, 1.50, 13.6), bevel_w=0.04)
        add_box(bm_dk, (sx * 4.5, 0.0, 21.8), (1.25, 1.50, 17.0), bevel_w=0.04)
        add_beam(bm_st, Vector((sx * 8.0, -0.45, 13.3)), Vector((sx * 4.5, -0.45, 15.8)), 0.50, 0.58)
        add_box(bm_ye, (sx * 7.25, -0.72, 0.48), (0.14, 0.14, 0.96), bevel_w=0.015)
        for za in [2.0, 6.0, 10.0, 14.0, 19.0, 24.0, 28.8]:
            add_box(bm_am, (sx * (7.15 if za < 13.5 else 3.8), -0.84, za), (0.16, 0.14, 0.16))

    add_box(bm_dk, (0.0, 0.0, 13.4), (17.6, 1.65, 1.15), bevel_w=0.04)
    add_box(bm_ye, (0.0, -0.85, 12.95), (14.6, 0.06, 0.22))
    add_box(bm_dk, (0.0, 0.0, 30.2), (11.2, 1.75, 1.35), bevel_w=0.04)
    add_box(bm_led, (0.0, -0.90, 29.95), (6.5, 0.05, 0.20))

    # 10 fine stacked lower door leaves (14.6m wide, Z = 0..12.8m)
    for i in range(10):
        z_mid = 0.64 + i * 1.28
        add_box(bm_sl, (0.0, 0.30, z_mid), (14.8, 0.52, 1.21), bevel_w=0.018)
        add_box(bm_st, (0.0, 0.02, z_mid - 0.60), (14.8, 0.14, 0.12))
        for vx in [-6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0]:
            add_box(bm_dk, (vx, 0.04, z_mid), (0.13, 0.15, 1.24))
    # Crisp 0.20m human-scale yellow hazard threshold strip at bottom
    add_box(bm_ye, (0.0, 0.02, 0.12), (14.6, 0.07, 0.20))

    # TINY 1:5.15 HUMAN PERSONNEL MAN-DOORS (0.20m W x 0.38m H!) + tiny engineer right beside the 29m giant gate!
    for sx in (-1.0, 1.0):
        px = sx * 6.55
        add_box(bm_dk, (px, -0.02, 0.21), (0.25, 0.08, 0.42))
        add_box(bm_ye, (px, -0.06, 0.21), (0.20, 0.04, 0.38))
        add_box(bm_led, (px, -0.07, 0.46), (0.15, 0.04, 0.045))
    add_engineer(bm_wh, bm_ye, bm_dk, (6.05, -0.55, 0.0), yaw_rad=-math.pi * 0.6, pose=0)

    # 10 fine stacked upper vertical-lift tower leaves (7.6m wide, Z = 14.0..29.6m)
    for i in range(10):
        z_mid = 14.78 + i * 1.54
        add_box(bm_sl, (0.0, 0.30, z_mid), (7.7, 0.52, 1.46), bevel_w=0.018)
        add_box(bm_st, (0.0, 0.02, z_mid - 0.73), (7.7, 0.13, 0.12))
        for vx in [-2.6, -1.3, 0.0, 1.3, 2.6]:
            add_box(bm_dk, (vx, 0.04, z_mid), (0.12, 0.14, 1.50))

    return [
        make_obj("bdoor_Steel", bm_st, mats["steel"], col, 1.6),
        make_obj("bdoor_Dark", bm_dk, mats["dark"], col, 1.6),
        make_obj("bdoor_Slate", bm_sl, mats["slate"], col, 1.6),
        make_obj("bdoor_Yellow", bm_ye, mats["yellow"], col, 0.9),
        make_obj("bdoor_Amber", bm_am, mats["amber"], col, 0.3),
        make_obj("bdoor_LED", bm_led, mats["led"], col, 0.6),
        make_obj("bdoor_White", bm_wh, mats["white_iso"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 7. Rear 8-Story Fine Cantilevered Glass Launch Control Gallery (each floor 1.48m!)
#    Rocket now towers right past ALL 8 STORIES of glowing Mission Control!
# ---------------------------------------------------------------------------

def build_control_gallery(mats, col):
    bm_st, bm_dk, bm_sl, bm_gr, bm_ye, bm_gl, bm_dg, bm_led = [bmesh.new() for _ in range(8)]
    # Twin human-scale vehicle freight doors below (3.8m W x 2.3m H)
    for sx in (-1.0, 1.0):
        bx = sx * 5.8
        add_box(bm_dk, (bx, 0.0, 1.25), (4.2, 0.65, 2.5), bevel_w=0.03)
        add_box(bm_sl, (bx, 0.14, 1.18), (3.8, 0.30, 2.3), bevel_w=0.015)
        add_box(bm_ye, (bx, 0.32, 0.11), (3.7, 0.06, 0.18))
        add_box(bm_ye, (bx, 0.32, 2.42), (4.1, 0.06, 0.13))
        for ri in range(1, 5):
            add_box(bm_st, (bx, 0.30, ri * 0.48), (3.8, 0.06, 0.07))

    # 8 Fine Glowing Glass Stories of Launch Control (Z = 2.9 .. 14.8m!)
    add_box(bm_dk, (0.0, 1.1, 8.85), (24.0, 2.6, 11.9), bevel_w=0.05)
    for story in range(8):
        lv_z = 3.65 + story * 1.48
        for sx in [-9.6, -7.2, -4.8, -2.4, 0.0, 2.4, 4.8, 7.2, 9.6]:
            add_box(bm_dg, (sx, 2.24, lv_z - 0.06), (1.65, 0.08, 0.54))
            add_box(bm_led, (sx, 2.28, lv_z + 0.40), (1.50, 0.08, 0.08))
        add_box(bm_st, (0.0, 2.42, lv_z - 0.62), (23.8, 0.20, 0.22))
        if story % 2 == 0:
            add_box(bm_gr, (0.0, 2.90, lv_z - 0.60), (23.4, 0.76, 0.07))
            add_box(bm_ye, (0.0, 3.26, lv_z - 0.39), (23.4, 0.024, 0.024))
            add_box(bm_ye, (0.0, 3.26, lv_z - 0.49), (23.4, 0.020, 0.020))
    add_box(bm_gl, (0.0, 2.40, 8.85), (22.8, 0.08, 11.2))
    for mx in range(-11, 12, 1):
        if mx % 2 == 0:
            add_box(bm_dk, (float(mx), 2.44, 8.85), (0.12, 0.14, 11.6))
    for mx in (-10.0, -5.0, 0.0, 5.0, 10.0):
        add_beam(bm_st, Vector((mx, 0.15, 1.8)), Vector((mx, 2.6, 3.0)), 0.18, 0.22)
    add_box(bm_led, (0.0, 2.54, 14.95), (20.0, 0.10, 0.16))

    return [
        make_obj("ctrl_Steel", bm_st, mats["steel"], col, 1.6),
        make_obj("ctrl_Dark", bm_dk, mats["dark"], col, 1.6),
        make_obj("ctrl_Slate", bm_sl, mats["slate"], col, 1.6),
        make_obj("ctrl_Grating", bm_gr, mats["grating"], col, 1.0),
        make_obj("ctrl_Yellow", bm_ye, mats["yellow"], col, 0.8),
        make_obj("ctrl_Glass", bm_gl, mats["glass"], col, 1.2),
        make_obj("ctrl_Diag", bm_dg, mats["diag"], col, 0.7),
        make_obj("ctrl_LED", bm_led, mats["led"], col, 0.6),
    ]


# ---------------------------------------------------------------------------
# 8-10. TRUE 1:5.15 SATURN-V MICRO-HUMAN GROUND SUPPORT EQUIPMENT (0.34m Humans!!)
#       Seeing 0.34m engineers & 0.40m yellow tow tugs right next to the rocket
#       nozzles makes EVERY rocket feel 2.5x-3x BIGGER (75m-115m Saturn V scale!!)!
# ---------------------------------------------------------------------------

def build_gse_cryo_tank(mats, col):
    bm_wh, bm_st, bm_dk, bm_al, bm_ye, bm_bl = [bmesh.new() for _ in range(6)]
    add_cyl(bm_wh, (0.0, 0.0, 0.60), 0.38, 0.38, 2.8, segs=24, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for sx in (-1.0, 1.0):
        bmesh.ops.create_uvsphere(bm_wh, u_segments=20, v_segments=10, radius=0.38,
                                  matrix=Matrix.Translation((sx * 1.4, 0.0, 0.60)) @ Matrix.Diagonal((0.55, 1.0, 1.0, 1.0)))
        add_box(bm_dk, (sx * 0.90, 0.0, 0.18), (0.22, 0.74, 0.36), bevel_w=0.015)
        add_box(bm_ye, (sx * 0.90, 0.0, 0.04), (0.30, 0.82, 0.08), bevel_w=0.008)
    for hx in [-0.90, 0.0, 0.90]:
        add_cyl(bm_al, (hx, 0.0, 0.60), 0.40, 0.40, 0.065, segs=24, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_bl, (0.0, 0.0, 0.60), 0.39, 0.39, 0.20, segs=24, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_al, (1.60, 0.0, 0.60), 0.07, 0.07, 0.36, segs=12, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_box(bm_st, (1.80, 0.0, 0.38), (0.26, 0.44, 0.58), bevel_w=0.012)
    return [
        make_obj("cryo_White", bm_wh, mats["white_iso"], col, 1.0),
        make_obj("cryo_Steel", bm_st, mats["steel"], col, 1.0),
        make_obj("cryo_Dark", bm_dk, mats["dark"], col, 1.0),
        make_obj("cryo_Alu", bm_al, mats["alu"], col, 1.0),
        make_obj("cryo_Yellow", bm_ye, mats["yellow"], col, 0.8),
        make_obj("cryo_Blue", bm_bl, mats["blue"], col, 1.0),
    ]


def build_gse_cradle(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_rb, bm_led, bm_wh = [bmesh.new() for _ in range(7)]
    # Tiny 1.28m 3-deck rolling maintenance stair tower + 0.34m cleanroom engineer on top deck!
    w, d = 0.62, 0.88
    corners = [(-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)]
    for cx, cy in corners:
        add_box(bm_st, (cx, cy, 0.74), (0.036, 0.036, 1.38))
        add_cyl(bm_rb, (cx, cy, 0.048), 0.048, 0.048, 0.04, segs=10, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    for lv in [0.42, 0.84, 1.26]:
        add_box(bm_gr, (0.0, 0.0, lv), (w, d, 0.032))
        add_box(bm_dk, (0.0, 0.0, lv - 0.025), (w + 0.02, d + 0.02, 0.035))
        for sy in (-d * 0.5, d * 0.5):
            add_box(bm_ye, (0.0, sy, lv + 0.21), (w, 0.015, 0.015))
            add_box(bm_ye, (0.0, sy, lv + 0.105), (w, 0.012, 0.012))
        for sx in (-w * 0.5, w * 0.5):
            add_box(bm_ye, (sx, 0.0, lv + 0.21), (0.015, d, 0.015))
            add_box(bm_ye, (sx, 0.0, lv + 0.105), (0.012, d, 0.012))
        add_beam(bm_st, Vector((-w * 0.5, -d * 0.5, lv - 0.39)), Vector((w * 0.5, -d * 0.5, lv)), 0.018)
        add_beam(bm_st, Vector((w * 0.5, d * 0.5, lv - 0.39)), Vector((-w * 0.5, d * 0.5, lv)), 0.018)
    add_box(bm_dk, (0.0, 0.0, 1.50), (w * 0.78, 0.055, 0.045))
    add_box(bm_led, (0.0, 0.0, 1.47), (w * 0.62, 0.04, 0.02))
    # Tiny 0.34m cleanroom engineer inspecting from the top 1.26m rolling scaffold deck!
    add_engineer(bm_wh, bm_ye, bm_dk, (0.0, 0.12, 1.276), yaw_rad=0.2, pose=1)
    return [
        make_obj("scaf_Steel", bm_st, mats["steel"], col, 0.8),
        make_obj("scaf_Dark", bm_dk, mats["dark"], col, 0.8),
        make_obj("scaf_Grating", bm_gr, mats["grating"], col, 0.6),
        make_obj("scaf_Yellow", bm_ye, mats["yellow"], col, 0.5),
        make_obj("scaf_Rubber", bm_rb, mats["rubber"], col, 0.5),
        make_obj("scaf_LED", bm_led, mats["led"], col, 0.4),
        make_obj("scaf_White", bm_wh, mats["white_iso"], col, 0.5),
    ]


def build_gse_console(mats, col):
    bm_dk, bm_st, bm_rd, bm_bl, bm_ye, bm_dg, bm_rb, bm_gl, bm_wh = [bmesh.new() for _ in range(9)]
    # 1. Tiny 1:5.15 Yellow Aerospace Tow Tractor / Utility Tug (0.72m L x 0.38m W x 0.40m H!)
    #    Now 2.5x SMALLER than before -> Rocket's single engine bell dwarfs the tow tractor!
    add_box(bm_ye, (0.0, -0.78, 0.16), (0.74, 0.38, 0.19), bevel_w=0.018)
    add_box(bm_dk, (0.11, -0.78, 0.31), (0.32, 0.34, 0.19), bevel_w=0.014)
    add_box(bm_gl, (0.13, -0.78, 0.32), (0.34, 0.36, 0.11))
    add_box(bm_ye, (0.11, -0.78, 0.41), (0.35, 0.37, 0.025))
    for wx in (-0.24, 0.24):
        for wy in (-0.98, -0.58):
            add_cyl(bm_rb, (wx, wy, 0.08), 0.08, 0.08, 0.065, segs=12, rot_euler=(math.pi * 0.5, 0.0, 0.0))

    # 2. Tiny Mobile Flight-Readiness Telemetry Console (0.34m tall!)
    add_box(bm_dk, (0.0, 0.0, 0.11), (0.42, 0.20, 0.20), bevel_w=0.01)
    add_box(bm_st, (0.0, 0.0, 0.22), (0.44, 0.22, 0.016))
    add_box(bm_dk, (0.0, -0.04, 0.31), (0.37, 0.08, 0.16), bevel_w=0.008)
    add_box(bm_dg, (-0.09, 0.005, 0.32), (0.16, 0.012, 0.11))
    add_box(bm_dg, ( 0.09, 0.005, 0.32), (0.16, 0.012, 0.11))

    # 3. Tiny Rolling Red Tool Cabinet (0.21m tall!) + Rack of 3 Blue N2 Gas Bottles (0.32m tall!)
    add_box(bm_rd, (0.42, 0.0, 0.11), (0.26, 0.18, 0.21), bevel_w=0.01)
    add_box(bm_ye, (0.42, 0.095, 0.045), (0.24, 0.01, 0.025))
    add_box(bm_dk, (-0.36, 0.0, 0.018), (0.22, 0.14, 0.036))
    for i in (-1, 0, 1):
        add_cyl(bm_bl, (-0.36 + i * 0.065, 0.0, 0.18), 0.026, 0.026, 0.29, segs=10)
        add_cyl(bm_ye, (-0.36 + i * 0.065, 0.0, 0.335), 0.016, 0.008, 0.035, segs=8)

    # 4. 2 Tiny 0.34m White-Suited Cleanroom Aerospace Engineers + 2 Tiny 0.15m Safety Cones!
    add_engineer(bm_wh, bm_ye, bm_dk, (0.04, 0.32, 0.0), yaw_rad=-math.pi * 0.92, pose=0)
    add_engineer(bm_wh, bm_ye, bm_dk, (-0.54, -0.52, 0.0), yaw_rad=math.pi * 0.35, pose=1)
    add_safety_cone(bm_rd, bm_wh, (0.72, -0.52, 0.0))
    add_safety_cone(bm_rd, bm_wh, (-0.72, 0.28, 0.0))

    return [
        make_obj("gse_Dark", bm_dk, mats["dark"], col, 0.8),
        make_obj("gse_Steel", bm_st, mats["steel"], col, 0.8),
        make_obj("gse_Red", bm_rd, mats["red"], col, 0.6),
        make_obj("gse_Blue", bm_bl, mats["blue"], col, 0.6),
        make_obj("gse_Yellow", bm_ye, mats["yellow"], col, 0.6),
        make_obj("gse_Diag", bm_dg, mats["diag"], col, 0.5),
        make_obj("gse_Rubber", bm_rb, mats["rubber"], col, 0.5),
        make_obj("gse_Glass", bm_gl, mats["glass"], col, 0.6),
        make_obj("gse_White", bm_wh, mats["white_iso"], col, 0.6),
    ]


def export_glb(fname: str, objs: list[bpy.types.Object]) -> dict:
    bpy.ops.object.select_all(action="DESELECT")
    tris = 0
    for ob in objs:
        ob.select_set(True)
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
    bpy.context.view_layer.objects.active = objs[0]
    out_p = os.path.join(OUT_DIR, fname)
    bpy.ops.export_scene.gltf(
        filepath=out_p,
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
    return {"file": fname, "tris": tris, "kb": round(os.path.getsize(out_p) / 1024.0, 1)}


def run_mega_hangar_pipeline() -> dict:
    clear_scene()
    mats = build_materials()
    specs = [
        ("mega_integration_pedestal.glb", build_integration_pedestal),
        ("mega_super_column.glb",         build_super_column),
        ("mega_roof_truss.glb",           build_roof_truss),
        ("mega_curved_work_platform.glb", build_curved_work_platform),
        ("mega_hero_bridge_crane.glb",    build_hero_bridge_crane),
        ("mega_highbay_blast_door.glb",   build_highbay_blast_door),
        ("mega_control_gallery.glb",      build_control_gallery),
        ("mega_gse_cryo_tank.glb",        build_gse_cryo_tank),
        ("mega_gse_cradle.glb",           build_gse_cradle),
        ("mega_gse_console.glb",          build_gse_console),
    ]
    report = []
    for fname, fn in specs:
        col = bpy.data.collections.new(fname.replace(".glb", ""))
        bpy.context.scene.collection.children.link(col)
        objs = fn(mats, col)
        bpy.context.view_layer.update()
        report.append(export_glb(fname, objs))
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    return {"modules": report, "blend": BLEND_OUT}


if __name__ == "__main__":
    res = run_mega_hangar_pipeline()
    for m in res["modules"]:
        print(f"EXPORTED {m['file']:32s} tris={m['tris']:6d}  {m['kb']:6.1f} KB")
    print("BLEND SAVED:", res["blend"])
