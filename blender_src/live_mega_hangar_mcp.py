#!/usr/bin/env python3
"""
Saturn-V Megascale Aerospace Mega-VAB High-Bay 01 (78m W x 88m D x 72m H)
Built in Blender 5.3 — Engineered with true miniature-human micro-scale cues (0.52m human unit,
0.38m delicate OSHA railings, 10-story curved platforms, 18-leaf blast door w/ tiny personnel man-door,
6-story glass Mission Control Gallery, tiny NASA tow tractor & fine rolling scaffolds)
so EVERY rocket looks ENORMOUS like a real 110-meter Saturn V / Artemis SLS!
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
             col: bpy.types.Collection, uv_scale: float = 2.0,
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


# ---------------------------------------------------------------------------
# 1. Saturn-V Tight Mobile Launcher Pedestal & Flame-Trench Pit (R = 3.95m!)
#    Rocket core & boosters fill the pad heroically like Apollo Saturn V on LUT-1!
# ---------------------------------------------------------------------------

def build_integration_pedestal(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_al, bm_am = [bmesh.new() for _ in range(6)]

    # Strict non-overlapping concentric rings -> ZERO z-fighting!
    # 1. Outer bolted chamfered curb ring (R = 3.46 .. 3.96m, Z = -0.06 .. +0.12m)
    add_ring(bm_dk, 3.96, 3.46, -0.06, 0.12, segs=64, bevel=0.022)
    # 2. Outer safety-yellow border ring (R = 3.30 .. 3.44m, Z = -0.05 .. +0.10m)
    add_ring(bm_ye, 3.44, 3.30, -0.05, 0.10, segs=64, bevel=0.010)
    # 3. Radial heavy steel apron deck (R = 2.48 .. 3.28m, Z = -0.10 .. +0.035m)
    add_ring(bm_st, 3.28, 2.48, -0.10, 0.035, segs=64, bevel=0.008)
    # 4. Inner recessed blast-pit retaining curb (R = 2.34 .. 2.46m, Z = -2.20 .. +0.08m)
    add_ring(bm_dk, 2.46, 2.34, -2.20, 0.08, segs=48, bevel=0.012)
    # 5. Inner safety-yellow pit lip ring (R = 2.22 .. 2.32m, Z = -0.08 .. +0.095m)
    add_ring(bm_ye, 2.32, 2.22, -0.08, 0.095, segs=48, bevel=0.008)

    # Deep recessed blast pit bottom + angled brushed-steel flame deflector wedge!
    add_cyl(bm_dk, (0, 0, -2.15), 2.32, 2.32, 0.18, segs=40)
    add_box(bm_st, (0, 0, -1.45), (2.9, 1.7, 1.05), bevel_w=0.08)

    # 11 fine angled steel blast deflector louvers recessed inside pit at Z = -0.32m!
    for i in range(-5, 6):
        y_l = i * 0.40
        half_w = math.sqrt(max(2.16 * 2.16 - y_l * y_l, 0.10)) * 1.92
        add_box(bm_gr, (0.0, y_l, -0.32), (half_w, 0.13, 0.08), rot_euler=(math.radians(26.0), 0.0, 0.0), bevel_w=0.008)

    # Staggered recessed cross-girders inside pit (zero coplanar crossing!)
    add_box(bm_dk, (0.0, 0.0, -0.15), (4.40, 0.24, 0.11))
    add_box(bm_dk, (0.0, 0.0, -0.20), (0.24, 4.40, 0.11))

    # Central rocket alignment bullseye hub (R = 0.96m) + yellow target ring (0.98..1.08m)
    add_cyl(bm_st, (0.0, 0.0, -0.03), 0.96, 0.94, 0.09, segs=36)
    add_ring(bm_ye, 1.08, 0.98, -0.06, 0.035, segs=36, bevel=0.004)

    # 32 fine radial deck ribs + 8 miniature-human-scale hold-down anchor cleats & safety bollards!
    for i in range(32):
        a = i * (2.0 * math.pi / 32.0)
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 2.88, sa * 2.88, 0.052), (0.76, 0.075, 0.025), rot_euler=(0, 0, a))
        if i % 4 == 0:
            add_box(bm_dk, (ca * 2.90, sa * 2.90, 0.11), (0.34, 0.28, 0.14), rot_euler=(0, 0, a), bevel_w=0.015)
            add_box(bm_ye, (ca * 2.90, sa * 2.90, 0.20), (0.24, 0.18, 0.03), rot_euler=(0, 0, a), bevel_w=0.005)
            # Tiny 0.36m human-scale yellow safety bollard on outer rim!
            add_cyl(bm_ye, (ca * 3.82, sa * 3.82, 0.28), 0.045, 0.045, 0.32, segs=10)

    # 16 fine glowing amber perimeter guide lights on outer curb
    for i in range(16):
        a = i * (2.0 * math.pi / 16.0) + math.pi / 16.0
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 3.70, sa * 3.70, 0.145), (0.20, 0.14, 0.045), rot_euler=(0, 0, a), bevel_w=0.008)
        add_box(bm_am, (ca * 3.70, sa * 3.70, 0.175), (0.13, 0.08, 0.020), rot_euler=(0, 0, a))

    # Dual Crawler-Transporter Heavy Steel Rail Tracks at X = +-4.70m, Y = -38..+42m!
    for sx in (-1.0, 1.0):
        for dx in (-0.28, 0.28):
            rx = sx * 4.70 + dx
            add_box(bm_dk, (rx, 2.0, 0.045), (0.12, 80.0, 0.045))
            add_box(bm_al, (rx, 2.0, 0.078), (0.075, 80.0, 0.018))
        for ti in range(-28, 31):
            ty = ti * 1.35
            add_box(bm_st, (sx * 4.70, ty, 0.016), (0.94, 0.18, 0.018))

    return [
        make_obj("ped_Steel", bm_st, mats["steel"], col, 2.0),
        make_obj("ped_Dark", bm_dk, mats["dark"], col, 2.0),
        make_obj("ped_Grating", bm_gr, mats["grating"], col, 1.0),
        make_obj("ped_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("ped_Aluminum", bm_al, mats["alu"], col, 1.5),
        make_obj("ped_Amber", bm_am, mats["amber"], col, 0.4),
    ]


# ---------------------------------------------------------------------------
# 2. 70m High-Frequency Laced Structural Steel Super-Column (24 fine bays!)
# ---------------------------------------------------------------------------

def build_super_column(mats, col):
    bm_st, bm_dk, bm_ye, bm_al, bm_led, bm_am = [bmesh.new() for _ in range(6)]
    H = 70.0
    add_box(bm_dk, (0.0, 0.0, 0.9), (2.5, 2.4, 1.8), bevel_w=0.07)
    add_box(bm_ye, (1.24, 0.0, 0.55), (0.10, 2.2, 0.65), bevel_w=0.02)

    cx_p = [(-0.92, -0.88), (0.92, -0.88), (0.92, 0.88), (-0.92, 0.88)]
    for cx, cy in cx_p:
        add_box(bm_st, (cx, cy, H * 0.5), (0.34, 0.34, H))
        add_box(bm_dk, (cx, cy, H * 0.5), (0.42, 0.14, H))

    n_bays = 22
    dh = (H - 1.8) / n_bays
    for b in range(n_bays):
        z0 = 1.8 + b * dh
        z1 = z0 + dh
        for i in range(4):
            x0, y0 = cx_p[i]
            x1, y1 = cx_p[(i + 1) % 4]
            p00, p10 = Vector((x0, y0, z0)), Vector((x1, y1, z0))
            p01, p11 = Vector((x0, y0, z1)), Vector((x1, y1, z1))
            add_beam(bm_dk, p00, p10, 0.13)
            add_beam(bm_st, p00, p11, 0.09)
            add_beam(bm_st, p10, p01, 0.09)

    add_box(bm_dk, (1.9, 0.0, 54.4), (2.2, 1.8, 1.4), bevel_w=0.05)
    add_beam(bm_st, Vector((0.92, -0.7, 50.8)), Vector((2.8, -0.7, 53.9)), 0.22)
    add_beam(bm_st, Vector((0.92,  0.7, 50.8)), Vector((2.8,  0.7, 53.9)), 0.22)
    add_box(bm_st, (2.5, 0.0, 55.4), (0.78, 11.2, 1.3), bevel_w=0.03)
    add_box(bm_ye, (2.92, 0.0, 55.4), (0.08, 11.2, 0.24))

    for sy in (-1.15, 1.15):
        add_cyl(bm_al, (0.45, sy, 32.0), 0.12, 0.12, 60.0, segs=12)
    for zl in [6.0, 14.0, 22.0, 30.0, 38.0, 46.0]:
        add_box(bm_dk, (1.18, 0.0, zl), (0.16, 0.36, 2.8))
        add_box(bm_led, (1.28, 0.0, zl), (0.05, 0.22, 2.5))
    for za in [12.0, 28.0, 44.0, 56.5]:
        add_box(bm_am, (1.30, 0.0, za), (0.18, 0.18, 0.18))

    return [
        make_obj("scol_Steel", bm_st, mats["steel"], col, 2.4),
        make_obj("scol_Dark", bm_dk, mats["dark"], col, 2.4),
        make_obj("scol_Yellow", bm_ye, mats["yellow"], col, 1.4),
        make_obj("scol_Alu", bm_al, mats["alu"], col, 1.8),
        make_obj("scol_LED", bm_led, mats["led"], col, 0.8),
        make_obj("scol_Amber", bm_am, mats["amber"], col, 0.4),
    ]


# ---------------------------------------------------------------------------
# 3. 76m Fine Cathedral Space-Frame Roof Truss (16 intricate bays!)
# ---------------------------------------------------------------------------

def build_roof_truss(mats, col):
    bm_st, bm_dk, bm_al, bm_led = [bmesh.new() for _ in range(4)]
    span = 76.0
    half = span * 0.5
    ht = 6.2
    for sy in (-0.82, 0.82):
        add_box(bm_dk, (0.0, sy, 0.0), (span, 0.38, 0.48))
        add_box(bm_st, (0.0, sy, ht), (span, 0.42, 0.52))

    n_bays = 16
    dx = span / n_bays
    for b in range(n_bays + 1):
        x = -half + b * dx
        for sy in (-0.82, 0.82):
            add_beam(bm_st, Vector((x, sy, 0.0)), Vector((x, sy, ht)), 0.20)
        add_beam(bm_dk, Vector((x, -0.82, 0.0)), Vector((x, 0.82, 0.0)), 0.18)
        add_beam(bm_dk, Vector((x, -0.82, ht)), Vector((x, 0.82, ht)), 0.18)
        if b < n_bays:
            xn = x + dx
            for sy in (-0.82, 0.82):
                if b % 2 == 0:
                    add_beam(bm_st, Vector((x, sy, 0.0)), Vector((xn, sy, ht)), 0.17)
                else:
                    add_beam(bm_st, Vector((x, sy, ht)), Vector((xn, sy, 0.0)), 0.17)
            add_beam(bm_dk, Vector((x, -0.82, 0.0)), Vector((xn, 0.82, 0.0)), 0.12)

    add_cyl(bm_al, (0.0, 0.0, 3.2), 0.72, 0.72, span - 6.0, segs=16, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for lx in [-30.0, -20.0, -10.0, 0.0, 10.0, 20.0, 30.0]:
        add_box(bm_dk, (lx, 0.0, -0.38), (2.4, 1.15, 0.26), bevel_w=0.025)
        add_box(bm_led, (lx, 0.0, -0.54), (2.1, 0.88, 0.08))

    return [
        make_obj("rtruss_Steel", bm_st, mats["steel"], col, 2.5),
        make_obj("rtruss_Dark", bm_dk, mats["dark"], col, 2.5),
        make_obj("rtruss_Alu", bm_al, mats["alu"], col, 2.2),
        make_obj("rtruss_LED", bm_led, mats["led"], col, 0.8),
    ]


# ---------------------------------------------------------------------------
# 4. Saturn-V Delicate Multi-Story Circular Work Platform (R_in = 8.4m, 0.38m rails!)
#    Stacked across 10 stories! Tiny 0.38m OSHA handrails make the rocket look 110m TALL!!
# ---------------------------------------------------------------------------

def build_curved_work_platform(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_led, bm_dg = [bmesh.new() for _ in range(6)]
    r_in = 8.4
    r_out = 11.4
    arc_half = math.radians(46.0)
    a0 = math.pi - arc_half
    a1 = math.pi + arc_half

    # Sleek thin deck grating + refined steel rim fascia
    add_ring(bm_gr, r_out, r_in, 0.0, 0.11, segs=36, arc_start=a0, arc_end=a1, bevel=0.01)
    add_ring(bm_st, r_out + 0.10, r_in - 0.04, -0.20, 0.0, segs=36, arc_start=a0, arc_end=a1, bevel=0.018)
    add_ring(bm_ye, r_in + 0.09, r_in - 0.07, -0.01, 0.14, segs=36, arc_start=a0, arc_end=a1, bevel=0.008)

    # ULTRA-FINE Saturn-V Miniature-Human OSHA Yellow Safety Handrail (0.38m tall, fine stanchions!)
    add_ring(bm_ye, r_in + 0.075, r_in + 0.032, 0.36, 0.40, segs=36, arc_start=a0, arc_end=a1)
    add_ring(bm_ye, r_in + 0.070, r_in + 0.036, 0.20, 0.23, segs=36, arc_start=a0, arc_end=a1)
    # Delicate open steel underside truss chords
    add_ring(bm_st, r_in + 1.0, r_in + 0.72, -0.78, -0.60, segs=36, arc_start=a0, arc_end=a1)
    add_ring(bm_dk, r_out - 0.18, r_out - 0.45, -0.84, -0.66, segs=36, arc_start=a0, arc_end=a1)

    n_posts = 22
    for i in range(n_posts + 1):
        a = a0 + (a1 - a0) * (i / float(n_posts))
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_ye, (ca * (r_in + 0.055), sa * (r_in + 0.055), 0.25), (0.032, 0.032, 0.34), rot_euler=(0, 0, a))
        if i % 3 == 0:
            p_in_t = Vector((ca * (r_in + 0.18), sa * (r_in + 0.18), -0.18))
            p_in_b = Vector((ca * (r_in + 0.85), sa * (r_in + 0.85), -0.68))
            p_out_t = Vector((ca * (r_out - 0.18), sa * (r_out - 0.18), -0.18))
            p_out_b = Vector((ca * (r_out - 0.30), sa * (r_out - 0.30), -0.75))
            add_beam(bm_st, p_in_t, p_in_b, 0.10)
            add_beam(bm_st, p_in_b, p_out_b, 0.11)
            add_beam(bm_st, p_out_b, p_out_t, 0.11)
            add_beam(bm_dk, p_in_b, p_out_t, 0.085)
            add_beam(bm_dk, p_in_t, p_out_b, 0.080)

    # Twin sleek cantilevered open-truss carriage arms anchoring cleanly to X = -38m wall!
    for sy in (-4.8, 4.8):
        add_box(bm_gr, (-24.2, sy, 0.055), (27.6, 1.9, 0.11))
        add_box(bm_st, (-24.2, sy, -0.14), (27.6, 1.95, 0.18), bevel_w=0.02)
        add_box(bm_dk, (-24.2, sy, -0.74), (27.2, 0.42, 0.18))
        for k in range(9):
            x0 = -37.2 + k * 3.0
            x1 = x0 + 3.0
            add_beam(bm_st, Vector((x0, sy, -0.20)), Vector((x1, sy, -0.74)), 0.095)
            add_beam(bm_st, Vector((x0, sy, -0.74)), Vector((x1, sy, -0.20)), 0.095)
        ry_out = sy + (0.92 if sy > 0 else -0.92)
        add_box(bm_ye, (-24.2, ry_out, 0.38), (27.2, 0.04, 0.04))
        add_box(bm_ye, (-24.2, ry_out, 0.21), (27.2, 0.035, 0.035))
        add_beam(bm_st, Vector((-38.0, sy, -3.6)), Vector((-28.0, sy, -0.74)), 0.22, 0.28)

    # Perimeter side gallery walkway along X = -34..-38.4m
    add_box(bm_gr, (-36.2, 0.0, 0.055), (4.4, 24.0, 0.11))
    add_box(bm_st, (-36.2, 0.0, -0.18), (4.4, 24.0, 0.28))
    add_box(bm_ye, (-34.05, 0.0, 0.38), (0.04, 23.8, 0.04))

    # Fine under-deck linear work-lights & tiny 0.55m-tall engineering consoles on inner curved deck!
    for a_l in [math.pi - 0.52, math.pi - 0.18, math.pi + 0.18, math.pi + 0.52]:
        ca, sa = math.cos(a_l), math.sin(a_l)
        add_box(bm_led, (ca * (r_in + 0.55), sa * (r_in + 0.55), -0.24), (0.14, 1.35, 0.05), rot_euler=(0, 0, a_l))
    for a_c in [math.pi - 0.32, math.pi, math.pi + 0.32]:
        ca, sa = math.cos(a_c), math.sin(a_c)
        add_box(bm_dk, (ca * (r_in + 0.72), sa * (r_in + 0.72), 0.34), (0.28, 0.54, 0.52), rot_euler=(0, 0, a_c), bevel_w=0.015)
        add_box(bm_dg, (ca * (r_in + 0.56), sa * (r_in + 0.56), 0.44), (0.03, 0.44, 0.22), rot_euler=(0, 0, a_c))

    return [
        make_obj("cplat_Steel", bm_st, mats["steel"], col, 2.2),
        make_obj("cplat_Dark", bm_dk, mats["dark"], col, 2.2),
        make_obj("cplat_Grating", bm_gr, mats["grating"], col, 1.2),
        make_obj("cplat_Yellow", bm_ye, mats["yellow"], col, 0.9),
        make_obj("cplat_LED", bm_led, mats["led"], col, 0.8),
        make_obj("cplat_Diag", bm_dg, mats["diag"], col, 0.8),
    ]


# ---------------------------------------------------------------------------
# 5. 325-Ton Double-Girder Yellow Overhead Bridge Crane (fine 0.38m catwalk rails!)
# ---------------------------------------------------------------------------

def build_hero_bridge_crane(mats, col):
    bm_cy, bm_st, bm_dk, bm_gr, bm_gl, bm_dg, bm_am, bm_led = [bmesh.new() for _ in range(8)]
    span = 73.6
    for sy in (-1.9, 1.9):
        add_box(bm_cy, (0.0, sy, 1.25), (span, 0.96, 2.3), bevel_w=0.05)
        for xi in range(-10, 11):
            add_box(bm_dk, (xi * 3.4, sy, 1.25), (0.14, 1.08, 2.36))
        # Fine human-scale top inspection catwalk & 0.38m safety rail!
        add_box(bm_gr, (0.0, sy + (0.76 if sy > 0 else -0.76), 2.46), (span - 3.0, 0.58, 0.08))
        add_box(bm_cy, (0.0, sy + (1.02 if sy > 0 else -1.02), 2.84), (span - 3.0, 0.04, 0.04))

    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 35.8, 0.0, 0.85), (1.6, 6.8, 1.6), bevel_w=0.05)
        for wy in (-2.5, -1.2, 1.2, 2.5):
            add_cyl(bm_st, (sx * 35.8, wy, -0.08), 0.42, 0.42, 0.8, segs=18, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # Tiny human-scale underslung Crane Operator Glass Cab!
    add_box(bm_dk, (-12.5, -2.6, -1.05), (2.2, 1.6, 1.45), bevel_w=0.04)
    add_box(bm_gl, (-12.5, -2.6, -0.95), (2.28, 1.68, 0.78))
    add_box(bm_dg, (-12.5, -2.5, -1.05), (1.4, 0.85, 0.48))
    add_box(bm_am, (-12.5, -3.5, -0.2), (0.20, 0.20, 0.20))
    add_box(bm_am, ( 12.5, -2.5,  0.2), (0.20, 0.20, 0.20))

    # Central Hoist Trolley + 4 Cables + Heavy Yellow/Black Double-Sheave Hook Block!
    add_box(bm_dk, (0.0, 0.0, 2.75), (6.2, 4.8, 1.35), bevel_w=0.06)
    add_box(bm_cy, (0.0, 0.0, 3.55), (4.6, 3.6, 0.90), bevel_w=0.05)
    for dy in (-0.95, 0.95):
        add_cyl(bm_st, (0.0, dy, 2.6), 0.75, 0.75, 2.8, segs=22, rot_euler=(0.0, math.pi * 0.5, 0.0))

    hook_z = -8.2
    for cx in (-0.75, 0.75):
        for cy in (-0.48, 0.48):
            add_cyl(bm_st, (cx, cy, (2.4 + hook_z) * 0.5), 0.048, 0.048, 2.4 - hook_z, segs=8)
    add_box(bm_cy, (0.0, 0.0, hook_z), (1.9, 1.2, 1.7), bevel_w=0.07)
    add_box(bm_dk, (0.0, 0.0, hook_z + 0.34), (1.96, 1.26, 0.30))
    add_box(bm_dk, (0.0, 0.0, hook_z - 0.34), (1.96, 1.26, 0.30))
    add_cyl(bm_dk, (0.0, 0.0, hook_z - 1.25), 0.30, 0.30, 0.85, segs=16)
    add_box(bm_dk, (0.0, 0.0, hook_z - 1.75), (1.7, 0.48, 0.52), bevel_w=0.07)
    for sx in (-1.0, 1.0):
        add_beam(bm_dk, Vector((sx * 0.75, 0.0, hook_z - 1.75)), Vector((sx * 1.15, 0.0, hook_z - 1.25)), 0.30, 0.36)

    for lx in [-24.0, -12.0, 12.0, 24.0]:
        add_box(bm_led, (lx, 0.0, -0.04), (2.2, 0.75, 0.08))

    return [
        make_obj("crane_Yellow", bm_cy, mats["crane_y"], col, 2.5),
        make_obj("crane_Steel", bm_st, mats["steel"], col, 2.2),
        make_obj("crane_Dark", bm_dk, mats["dark"], col, 2.2),
        make_obj("crane_Grating", bm_gr, mats["grating"], col, 1.4),
        make_obj("crane_Glass", bm_gl, mats["glass"], col, 1.5),
        make_obj("crane_Diag", bm_dg, mats["diag"], col, 0.8),
        make_obj("crane_Amber", bm_am, mats["amber"], col, 0.4),
        make_obj("crane_LED", bm_led, mats["led"], col, 0.8),
    ]


# ---------------------------------------------------------------------------
# 6. 62m Sealed NASA VAB Inverted-T Blast Door (18 fine leaves + TINY 0.85m personnel man-door!!)
# ---------------------------------------------------------------------------

def build_highbay_blast_door(mats, col):
    bm_st, bm_dk, bm_sl, bm_ye, bm_am, bm_led = [bmesh.new() for _ in range(6)]
    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 14.8, 0.0, 13.5), (2.4, 2.6, 27.0), bevel_w=0.07)
        add_box(bm_dk, (sx * 8.4, 0.0, 44.0), (2.2, 2.6, 38.0), bevel_w=0.07)
        add_beam(bm_st, Vector((sx * 14.8, -0.8, 26.5)), Vector((sx * 8.4, -0.8, 31.0)), 0.9, 1.0)
        add_box(bm_ye, (sx * 13.4, -1.25, 0.85), (0.24, 0.24, 1.7), bevel_w=0.025)
        for za in [3.5, 11.0, 19.0, 27.0, 38.0, 49.0, 59.0]:
            add_box(bm_am, (sx * (13.3 if za < 26.0 else 7.1), -1.45, za), (0.28, 0.24, 0.28))

    add_box(bm_dk, (0.0, 0.0, 26.2), (32.4, 2.8, 2.0), bevel_w=0.07)
    add_box(bm_ye, (0.0, -1.45, 25.4), (27.0, 0.10, 0.36))
    add_box(bm_dk, (0.0, 0.0, 63.0), (20.6, 3.0, 2.4), bevel_w=0.07)
    add_box(bm_led, (0.0, -1.52, 62.6), (11.5, 0.08, 0.35))

    # 8 fine stacked lower door leaves (27m wide, Z = 0..25.2m)
    for i in range(8):
        z_mid = 1.56 + i * 3.12
        add_box(bm_sl, (0.0, 0.50, z_mid), (27.4, 0.85, 2.98), bevel_w=0.03)
        add_box(bm_st, (0.0, 0.02, z_mid - 1.48), (27.4, 0.24, 0.24))
        for vx in [-11.0, -7.3, -3.6, 0.0, 3.6, 7.3, 11.0]:
            add_box(bm_dk, (vx, 0.05, z_mid), (0.24, 0.26, 3.02))
    # Crisp tiny 0.36m human-scale yellow hazard threshold strip at bottom!
    add_box(bm_ye, (0.0, 0.02, 0.24), (27.0, 0.12, 0.36))

    # TINY HUMAN-SCALE PERSONNEL MAN-DOOR (0.55m W x 0.92m H!) + tiny bright light right beside the 62m giant portal!
    # Nothing sells Saturn-V 110m scale like seeing a tiny human door next to the colossal launch gate!
    for sx in (-1.0, 1.0):
        px = sx * 12.1
        add_box(bm_dk, (px, -0.04, 0.50), (0.64, 0.14, 1.00))
        add_box(bm_ye, (px, -0.10, 0.50), (0.52, 0.06, 0.90))
        add_box(bm_led, (px, -0.12, 1.08), (0.36, 0.06, 0.10))

    # 10 fine stacked upper vertical-lift tower leaves (14.6m wide, Z = 27.6..61.8m)
    for i in range(10):
        z_mid = 29.3 + i * 3.40
        add_box(bm_sl, (0.0, 0.50, z_mid), (14.6, 0.85, 3.24), bevel_w=0.03)
        add_box(bm_st, (0.0, 0.02, z_mid - 1.62), (14.6, 0.22, 0.22))
        for vx in [-5.0, -2.5, 0.0, 2.5, 5.0]:
            add_box(bm_dk, (vx, 0.05, z_mid), (0.22, 0.24, 3.28))

    return [
        make_obj("bdoor_Steel", bm_st, mats["steel"], col, 2.5),
        make_obj("bdoor_Dark", bm_dk, mats["dark"], col, 2.5),
        make_obj("bdoor_Slate", bm_sl, mats["slate"], col, 2.5),
        make_obj("bdoor_Yellow", bm_ye, mats["yellow"], col, 1.2),
        make_obj("bdoor_Amber", bm_am, mats["amber"], col, 0.4),
        make_obj("bdoor_LED", bm_led, mats["led"], col, 0.8),
    ]


# ---------------------------------------------------------------------------
# 7. Rear 6-Story Fine Cantilevered Glass Launch Control Gallery (each floor 2.2m!)
# ---------------------------------------------------------------------------

def build_control_gallery(mats, col):
    bm_st, bm_dk, bm_sl, bm_gr, bm_ye, bm_gl, bm_dg, bm_led = [bmesh.new() for _ in range(8)]
    # Twin compact vehicle freight doors below (6m W x 4.5m H)
    for sx in (-1.0, 1.0):
        bx = sx * 9.5
        add_box(bm_dk, (bx, 0.0, 2.4), (7.2, 1.1, 4.8), bevel_w=0.05)
        add_box(bm_sl, (bx, 0.22, 2.25), (6.4, 0.5, 4.4), bevel_w=0.025)
        add_box(bm_ye, (bx, 0.52, 0.22), (6.2, 0.10, 0.34))
        add_box(bm_ye, (bx, 0.52, 4.62), (7.0, 0.10, 0.24))
        for ri in range(1, 5):
            add_box(bm_st, (bx, 0.48, ri * 0.92), (6.4, 0.10, 0.12))

    # 6 Fine Glowing Glass Stories of Launch Control (Z = 6.2 .. 20.6m -> 6 stories of tiny monitors!)
    add_box(bm_dk, (0.0, 1.8, 13.4), (36.0, 4.2, 14.2), bevel_w=0.08)
    for story in range(6):
        lv_z = 7.4 + story * 2.35
        for sx in [-14.0, -10.5, -7.0, -3.5, 0.0, 3.5, 7.0, 10.5, 14.0]:
            add_box(bm_dg, (sx, 3.62, lv_z - 0.10), (2.4, 0.12, 0.85))
            add_box(bm_led, (sx, 3.68, lv_z + 0.65), (2.2, 0.12, 0.12))
        add_box(bm_st, (0.0, 3.92, lv_z - 0.98), (35.8, 0.32, 0.34))
        # Fine exterior balcony & delicate 0.38m yellow OSHA handrail on every second story!
        if story % 2 == 0:
            add_box(bm_gr, (0.0, 4.72, lv_z - 0.94), (35.0, 1.25, 0.12))
            add_box(bm_ye, (0.0, 5.30, lv_z - 0.56), (35.0, 0.045, 0.045))
            add_box(bm_ye, (0.0, 5.30, lv_z - 0.74), (35.0, 0.04, 0.04))
    add_box(bm_gl, (0.0, 3.90, 13.4), (34.2, 0.12, 13.2))
    for mx in range(-16, 17, 2):
        add_box(bm_dk, (float(mx), 3.96, 13.4), (0.20, 0.22, 13.8))
    for mx in (-16, -8, 0, 8, 16):
        add_beam(bm_st, Vector((float(mx), 0.2, 3.5)), Vector((float(mx), 4.2, 6.4)), 0.30, 0.36)
    add_box(bm_led, (0.0, 4.12, 20.8), (30.0, 0.16, 0.26))

    return [
        make_obj("ctrl_Steel", bm_st, mats["steel"], col, 2.2),
        make_obj("ctrl_Dark", bm_dk, mats["dark"], col, 2.2),
        make_obj("ctrl_Slate", bm_sl, mats["slate"], col, 2.2),
        make_obj("ctrl_Grating", bm_gr, mats["grating"], col, 1.4),
        make_obj("ctrl_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("ctrl_Glass", bm_gl, mats["glass"], col, 1.5),
        make_obj("ctrl_Diag", bm_dg, mats["diag"], col, 1.0),
        make_obj("ctrl_LED", bm_led, mats["led"], col, 0.8),
    ]


# ---------------------------------------------------------------------------
# 8-10. Tiny Saturn-V Human-Scale Ground Support Equipment (0.52m human unit!!)
#       Seeing tiny tow tractors, 2.5m rolling stairs & 0.36m tool carts beside
#       the rocket instantly makes EVERY rocket feel 110 METERS TALL!
# ---------------------------------------------------------------------------

def build_gse_cryo_tank(mats, col):
    bm_wh, bm_st, bm_dk, bm_al, bm_ye, bm_bl = [bmesh.new() for _ in range(6)]
    add_cyl(bm_wh, (0.0, 0.0, 1.05), 0.68, 0.68, 4.8, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for sx in (-1.0, 1.0):
        bmesh.ops.create_uvsphere(bm_wh, u_segments=24, v_segments=12, radius=0.68,
                                  matrix=Matrix.Translation((sx * 2.4, 0.0, 1.05)) @ Matrix.Diagonal((0.55, 1.0, 1.0, 1.0)))
        add_box(bm_dk, (sx * 1.55, 0.0, 0.32), (0.38, 1.28, 0.64), bevel_w=0.025)
        add_box(bm_ye, (sx * 1.55, 0.0, 0.07), (0.52, 1.42, 0.14), bevel_w=0.015)
    for hx in [-1.55, 0.0, 1.55]:
        add_cyl(bm_al, (hx, 0.0, 1.05), 0.71, 0.71, 0.11, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_bl, (0.0, 0.0, 1.05), 0.695, 0.695, 0.34, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_al, (2.75, 0.0, 1.05), 0.12, 0.12, 0.6, segs=14, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_box(bm_st, (3.1, 0.0, 0.68), (0.44, 0.75, 1.0), bevel_w=0.02)
    return [
        make_obj("cryo_White", bm_wh, mats["white_iso"], col, 1.6),
        make_obj("cryo_Steel", bm_st, mats["steel"], col, 1.4),
        make_obj("cryo_Dark", bm_dk, mats["dark"], col, 1.4),
        make_obj("cryo_Alu", bm_al, mats["alu"], col, 1.4),
        make_obj("cryo_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("cryo_Blue", bm_bl, mats["blue"], col, 1.4),
    ]


def build_gse_cradle(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_rb, bm_led = [bmesh.new() for _ in range(6)]
    # Tiny delicate 3-deck rolling maintenance stair tower (2.9m tall w/ 0.36m human OSHA rails!)
    w, d = 1.25, 1.75
    corners = [(-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)]
    for cx, cy in corners:
        add_box(bm_st, (cx, cy, 1.62), (0.07, 0.07, 3.05))
        add_cyl(bm_rb, (cx, cy, 0.10), 0.10, 0.10, 0.08, segs=12, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    for lv in [0.95, 1.90, 2.85]:
        add_box(bm_gr, (0.0, 0.0, lv), (w, d, 0.06))
        add_box(bm_dk, (0.0, 0.0, lv - 0.05), (w + 0.04, d + 0.04, 0.07))
        for sy in (-d * 0.5, d * 0.5):
            add_box(bm_ye, (0.0, sy, lv + 0.38), (w, 0.028, 0.028))
            add_box(bm_ye, (0.0, sy, lv + 0.19), (w, 0.024, 0.024))
        for sx in (-w * 0.5, w * 0.5):
            add_box(bm_ye, (sx, 0.0, lv + 0.38), (0.028, d, 0.028))
            add_box(bm_ye, (sx, 0.0, lv + 0.19), (0.024, d, 0.024))
        add_beam(bm_st, Vector((-w * 0.5, -d * 0.5, lv - 0.88)), Vector((w * 0.5, -d * 0.5, lv)), 0.036)
        add_beam(bm_st, Vector((w * 0.5, d * 0.5, lv - 0.88)), Vector((-w * 0.5, d * 0.5, lv)), 0.036)
    add_box(bm_dk, (0.0, 0.0, 3.32), (w * 0.78, 0.10, 0.09))
    add_box(bm_led, (0.0, 0.0, 3.26), (w * 0.62, 0.08, 0.04))
    return [
        make_obj("scaf_Steel", bm_st, mats["steel"], col, 1.4),
        make_obj("scaf_Dark", bm_dk, mats["dark"], col, 1.4),
        make_obj("scaf_Grating", bm_gr, mats["grating"], col, 1.0),
        make_obj("scaf_Yellow", bm_ye, mats["yellow"], col, 0.8),
        make_obj("scaf_Rubber", bm_rb, mats["rubber"], col, 0.8),
        make_obj("scaf_LED", bm_led, mats["led"], col, 0.6),
    ]


def build_gse_console(mats, col):
    bm_dk, bm_st, bm_rd, bm_bl, bm_ye, bm_dg, bm_rb, bm_gl = [bmesh.new() for _ in range(8)]
    # 1. Tiny Human-Scale Aerospace Tow Tractor / Utility Tug (0.72m tall!) — INSTANT Saturn-V scale cue!
    add_box(bm_ye, (0.0, -1.65, 0.34), (1.65, 0.86, 0.42), bevel_w=0.04)
    add_box(bm_dk, (0.25, -1.65, 0.68), (0.72, 0.78, 0.42), bevel_w=0.03)
    add_box(bm_gl, (0.28, -1.65, 0.70), (0.76, 0.80, 0.24))
    add_box(bm_ye, (0.25, -1.65, 0.90), (0.78, 0.82, 0.05))
    for wx in (-0.54, 0.54):
        for wy in (-2.08, -1.22):
            add_cyl(bm_rb, (wx, wy, 0.17), 0.17, 0.17, 0.14, segs=14, rot_euler=(math.pi * 0.5, 0.0, 0.0))

    # 2. Tiny Human-Scale Mobile Flight-Readiness Telemetry Console (0.65m tall!)
    add_box(bm_dk, (0.0, 0.0, 0.22), (0.85, 0.40, 0.40), bevel_w=0.02)
    add_box(bm_st, (0.0, 0.0, 0.44), (0.90, 0.44, 0.03))
    add_box(bm_dk, (0.0, -0.08, 0.62), (0.76, 0.16, 0.34), bevel_w=0.015)
    add_box(bm_dg, (-0.18, 0.01, 0.64), (0.32, 0.02, 0.22))
    add_box(bm_dg, ( 0.18, 0.01, 0.64), (0.32, 0.02, 0.22))

    # 3. Tiny Rolling Red Tool Cabinet (0.42m tall!) + Rack of 3 Blue N2 Gas Bottles (0.64m tall!)
    add_box(bm_rd, (0.82, 0.0, 0.22), (0.50, 0.34, 0.42), bevel_w=0.02)
    add_box(bm_ye, (0.82, 0.18, 0.09), (0.46, 0.02, 0.05))
    add_box(bm_dk, (-0.72, 0.0, 0.035), (0.44, 0.28, 0.07))
    for i in (-1, 0, 1):
        add_cyl(bm_bl, (-0.72 + i * 0.13, 0.0, 0.36), 0.05, 0.05, 0.58, segs=12)
        add_cyl(bm_ye, (-0.72 + i * 0.13, 0.0, 0.67), 0.032, 0.015, 0.07, segs=10)

    return [
        make_obj("gse_Dark", bm_dk, mats["dark"], col, 1.0),
        make_obj("gse_Steel", bm_st, mats["steel"], col, 1.0),
        make_obj("gse_Red", bm_rd, mats["red"], col, 0.8),
        make_obj("gse_Blue", bm_bl, mats["blue"], col, 0.8),
        make_obj("gse_Yellow", bm_ye, mats["yellow"], col, 0.8),
        make_obj("gse_Diag", bm_dg, mats["diag"], col, 0.6),
        make_obj("gse_Rubber", bm_rb, mats["rubber"], col, 0.6),
        make_obj("gse_Glass", bm_gl, mats["glass"], col, 0.8),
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
