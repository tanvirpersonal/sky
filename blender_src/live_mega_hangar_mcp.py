#!/usr/bin/env python3
"""
Hero-Proportioned Aerospace Mega-VAB High-Bay 01 (78m W x 88m D x 72m H)
Built in Blender 5.3 — Engineered so the Rocket feels MONUMENTAL while the High-Bay feels HUGE!

Exports 10 high-detail reusable modular glTF 2.0 assets (`export_image_format='NONE'`)
into `res://assets/hangar/mega/` with strict non-overlapping geometry (ZERO z-fighting!):
  1. mega_integration_pedestal.glb  — Hero R=5.45m Recessed Flame-Trench Pad, 9 Louvers & Crawler Rails (X=+-6.5m)
  2. mega_super_column.glb          — 70m Colossal Laced Steel Box Super-Column w/ Crane Corbel at 55m & LEDs
  3. mega_roof_truss.glb            — 76m Cathedral Clear-Span Steel Space-Frame Roof Truss + 6 High-Bay LEDs
  4. mega_curved_work_platform.glb  — Retractable NASA VAB Semi-Circular Work Platform (R_in=13.5m -> 27m well!)
  5. mega_hero_bridge_crane.glb     — 325-Ton 74m Double-Girder Yellow Bridge Crane, Operator Cab & Hook Block
  6. mega_highbay_blast_door.glb    — 62m Sealed Inverted-T Vertical-Lift Blast Door (100% Light-Tight Indoors)
  7. mega_control_gallery.glb       — 3-Story Cantilevered Glass Launch Control & Telemetry Gallery
  8. mega_gse_cryo_tank.glb         — 8.6m Horizontal LOX/LH2 Ground Cryogenic Storage Vessel
  9. mega_gse_cradle.glb            — 5.8m Human-Scale Mobile Rocket Service Scaffold Tower
 10. mega_gse_console.glb           — Human-Scale Telemetry Console Cart, Red Tool Chest & Pressurized Gas Rack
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
        "steel":     make_slot_mat("MH_StructuralSteel",  (0.24, 0.28, 0.33), 0.82, 0.44),
        "dark":      make_slot_mat("MH_DarkForgedSteel",  (0.13, 0.16, 0.20), 0.82, 0.48),
        "grating":   make_slot_mat("MH_PlatformGrating",  (0.22, 0.25, 0.29), 0.80, 0.50),
        "yellow":    make_slot_mat("MH_SafetyYellow",     (0.90, 0.62, 0.05), 0.22, 0.38),
        "crane_y":   make_slot_mat("MH_CraneYellow",      (0.88, 0.58, 0.05), 0.28, 0.40),
        "slate":     make_slot_mat("MH_PaintedWallSlate", (0.20, 0.24, 0.29), 0.32, 0.52),
        "red":       make_slot_mat("MH_ToolRed",          (0.68, 0.10, 0.08), 0.24, 0.38),
        "blue":      make_slot_mat("MH_CylinderBlue",     (0.14, 0.38, 0.66), 0.24, 0.36),
        "alu":       make_slot_mat("MH_BrushedAluminum",  (0.68, 0.72, 0.78), 0.94, 0.26),
        "concrete":  make_slot_mat("MH_ConcreteFloor",    (0.32, 0.34, 0.37), 0.04, 0.62),
        "rubber":    make_slot_mat("MH_IndustrialRubber", (0.06, 0.06, 0.07), 0.04, 0.86),
        "glass":     make_slot_mat("MH_IndustrialGlass",  (0.34, 0.56, 0.74), 0.22, 0.08, alpha=0.38),
        "amber":     make_slot_mat("MH_WarningAmber",     (1.00, 0.56, 0.04), 0.0, 0.16, (1.0, 0.56, 0.04), 4.5),
        "led":       make_slot_mat("MH_HighBayLED",       (0.98, 0.97, 0.93), 0.0, 0.14, (0.98, 0.97, 0.93), 4.0),
        "diag":      make_slot_mat("MH_DiagScreen",       (0.14, 0.80, 0.98), 0.0, 0.14, (0.14, 0.80, 0.98), 3.4),
        "white_iso": make_slot_mat("MH_AeroWhiteTank",    (0.86, 0.89, 0.92), 0.12, 0.34),
    }


def project_box_uvs(bm: bmesh.types.BMesh, scale: float = 2.0):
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
             col: bpy.types.Collection, uv_scale: float = 2.5,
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
# 1. Hero-Scaled Rocket Integration Pedestal & Flame-Trench Pit (R = 5.45m!)
#    Rocket now COMMANDS the launch pad instead of looking tiny on a 17m dish!
# ---------------------------------------------------------------------------

def build_integration_pedestal(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_al, bm_am = [bmesh.new() for _ in range(6)]

    # Strict non-overlapping concentric rings & Z-steps -> ZERO z-fighting!
    # 1. Outer bolted chamfered steel curb ring (R = 4.78 .. 5.48m, Z = -0.08 .. +0.16m)
    add_ring(bm_dk, 5.48, 4.78, -0.08, 0.16, segs=64, bevel=0.030)
    # 2. Outer safety-yellow beveled border ring (R = 4.58 .. 4.76m, Z = -0.06 .. +0.13m)
    add_ring(bm_ye, 4.76, 4.58, -0.06, 0.13, segs=64, bevel=0.012)
    # 3. Flush radial heavy steel apron deck (R = 3.24 .. 4.56m, Z = -0.14 .. +0.04m)
    add_ring(bm_st, 4.56, 3.24, -0.14, 0.04, segs=64, bevel=0.010)
    # 4. Inner recessed blast-pit retaining curb (R = 3.04 .. 3.22m, Z = -2.80 .. +0.10m)
    add_ring(bm_dk, 3.22, 3.04, -2.80, 0.10, segs=48, bevel=0.015)
    # 5. Inner safety-yellow pit lip ring (R = 2.88 .. 3.02m, Z = -0.12 .. +0.12m)
    add_ring(bm_ye, 3.02, 2.88, -0.12, 0.12, segs=48, bevel=0.010)

    # Deep recessed blast pit bottom + angled brushed-steel flame deflector wedge!
    add_cyl(bm_dk, (0, 0, -2.75), 3.02, 3.02, 0.22, segs=40)
    add_box(bm_st, (0, 0, -1.85), (3.8, 2.2, 1.35), bevel_w=0.10)

    # 9 heavy angled steel blast deflector louvers cleanly recessed inside pit at Z = -0.38m!
    for i in range(-4, 5):
        y_l = i * 0.62
        half_w = math.sqrt(max(2.82 * 2.82 - y_l * y_l, 0.16)) * 1.92
        add_box(bm_gr, (0.0, y_l, -0.38), (half_w, 0.20, 0.11), rot_euler=(math.radians(26.0), 0.0, 0.0), bevel_w=0.012)

    # Staggered recessed cross-girders inside blast pit (zero coplanar crossing!)
    add_box(bm_dk, (0.0, 0.0, -0.18), (5.70, 0.34, 0.15))
    add_box(bm_dk, (0.0, 0.0, -0.23), (0.34, 5.70, 0.15))

    # Central bolted rocket alignment bullseye hub (R = 1.38m, Z = -0.09..+0.02m) + yellow target ring (1.40..1.54m)
    add_cyl(bm_st, (0.0, 0.0, -0.035), 1.38, 1.35, 0.11, segs=36)
    add_ring(bm_ye, 1.54, 1.40, -0.07, 0.04, segs=36, bevel=0.005)

    # 24 radial deck stiffener ribs seated cleanly ON TOP of apron (Z = 0.045 .. 0.080m) + 8 hold-down cleats
    for i in range(24):
        a = i * (2.0 * math.pi / 24.0)
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 3.90, sa * 3.90, 0.062), (1.26, 0.12, 0.035), rot_euler=(0, 0, a))
        if i % 3 == 0:
            add_box(bm_dk, (ca * 3.92, sa * 3.92, 0.145), (0.52, 0.44, 0.20), rot_euler=(0, 0, a), bevel_w=0.02)
            add_box(bm_ye, (ca * 3.92, sa * 3.92, 0.270), (0.36, 0.28, 0.045), rot_euler=(0, 0, a), bevel_w=0.008)

    # 16 glowing warm-amber perimeter pit guide lights seated ON TOP of outer dark curb (Z = 0.165 .. 0.245m)
    for i in range(16):
        a = i * (2.0 * math.pi / 16.0) + math.pi / 16.0
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 5.13, sa * 5.13, 0.195), (0.30, 0.20, 0.065), rot_euler=(0, 0, a), bevel_w=0.01)
        add_box(bm_am, (ca * 5.13, sa * 5.13, 0.240), (0.19, 0.11, 0.025), rot_euler=(0, 0, a))

    # Dual Crawler-Transporter Heavy Steel Rail Tracks cleanly outside pedestal at X = +-6.45m, Y = -36 .. +42m!
    for sx in (-1.0, 1.0):
        for dx in (-0.42, 0.42):
            rx = sx * 6.45 + dx
            add_box(bm_dk, (rx, 3.0, 0.060), (0.18, 78.0, 0.06))
            add_box(bm_al, (rx, 3.0, 0.102), (0.11, 78.0, 0.022))
        for ti in range(-17, 21):
            ty = ti * 2.0
            add_box(bm_st, (sx * 6.45, ty, 0.020), (1.38, 0.26, 0.024))

    return [
        make_obj("ped_Steel", bm_st, mats["steel"], col, 2.5),
        make_obj("ped_Dark", bm_dk, mats["dark"], col, 2.5),
        make_obj("ped_Grating", bm_gr, mats["grating"], col, 1.2),
        make_obj("ped_Yellow", bm_ye, mats["yellow"], col, 1.2),
        make_obj("ped_Aluminum", bm_al, mats["alu"], col, 1.8),
        make_obj("ped_Amber", bm_am, mats["amber"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 2. 70m Box-Laced Structural Steel Super-Column (Crane Runway Corbel at 55m!)
# ---------------------------------------------------------------------------

def build_super_column(mats, col):
    bm_st, bm_dk, bm_ye, bm_al, bm_led, bm_am = [bmesh.new() for _ in range(6)]
    H = 70.0
    add_box(bm_dk, (0.0, 0.0, 1.3), (3.0, 2.9, 2.6), bevel_w=0.09)
    add_box(bm_ye, (1.48, 0.0, 0.85), (0.14, 2.7, 1.1), bevel_w=0.025)

    cx_p = [(-1.1, -1.05), (1.1, -1.05), (1.1, 1.05), (-1.1, 1.05)]
    for cx, cy in cx_p:
        add_box(bm_st, (cx, cy, H * 0.5), (0.44, 0.44, H))
        add_box(bm_dk, (cx, cy, H * 0.5), (0.54, 0.18, H))

    n_bays = 14
    dh = (H - 2.6) / n_bays
    for b in range(n_bays):
        z0 = 2.6 + b * dh
        z1 = z0 + dh
        for i in range(4):
            x0, y0 = cx_p[i]
            x1, y1 = cx_p[(i + 1) % 4]
            p00, p10 = Vector((x0, y0, z0)), Vector((x1, y1, z0))
            p01, p11 = Vector((x0, y0, z1)), Vector((x1, y1, z1))
            add_beam(bm_dk, p00, p10, 0.18)
            add_beam(bm_st, p00, p11, 0.13)
            add_beam(bm_st, p10, p01, 0.13)

    # Overhead Bridge Crane Runway Corbel & Girder at Z = 55.2m!
    add_box(bm_dk, (2.2, 0.0, 54.4), (2.6, 2.2, 1.7), bevel_w=0.06)
    add_beam(bm_st, Vector((1.1, -0.85, 50.2)), Vector((3.2, -0.85, 53.8)), 0.30)
    add_beam(bm_st, Vector((1.1,  0.85, 50.2)), Vector((3.2,  0.85, 53.8)), 0.30)
    add_box(bm_st, (2.9, 0.0, 55.5), (0.95, 11.2, 1.6), bevel_w=0.04)
    add_box(bm_ye, (3.42, 0.0, 55.5), (0.10, 11.2, 0.32))

    for sy in (-1.35, 1.35):
        add_cyl(bm_al, (0.55, sy, 32.0), 0.17, 0.17, 60.0, segs=12)
    for zl in [9.5, 22.0, 34.5, 47.0]:
        add_box(bm_dk, (1.42, 0.0, zl), (0.22, 0.52, 4.4))
        add_box(bm_led, (1.55, 0.0, zl), (0.06, 0.34, 4.0))
    for za in [15.0, 38.0, 56.5]:
        add_box(bm_am, (1.56, 0.0, za), (0.24, 0.24, 0.24))

    return [
        make_obj("scol_Steel", bm_st, mats["steel"], col, 3.0),
        make_obj("scol_Dark", bm_dk, mats["dark"], col, 3.0),
        make_obj("scol_Yellow", bm_ye, mats["yellow"], col, 1.8),
        make_obj("scol_Alu", bm_al, mats["alu"], col, 2.0),
        make_obj("scol_LED", bm_led, mats["led"], col, 1.0),
        make_obj("scol_Amber", bm_am, mats["amber"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 3. 76m Clear-Span Space-Frame Cathedral Roof Truss + 6 High-Bay LEDs
#    Spans X: -38..+38m, height Z: 0..7.2m (placed at Godot Y = 64.0m!)
# ---------------------------------------------------------------------------

def build_roof_truss(mats, col):
    bm_st, bm_dk, bm_al, bm_led = [bmesh.new() for _ in range(4)]
    span = 76.0
    half = span * 0.5
    ht = 7.0
    for sy in (-0.95, 0.95):
        add_box(bm_dk, (0.0, sy, 0.0), (span, 0.48, 0.60))
        add_box(bm_st, (0.0, sy, ht), (span, 0.52, 0.64))

    n_bays = 12
    dx = span / n_bays
    for b in range(n_bays + 1):
        x = -half + b * dx
        for sy in (-0.95, 0.95):
            add_beam(bm_st, Vector((x, sy, 0.0)), Vector((x, sy, ht)), 0.26)
        add_beam(bm_dk, Vector((x, -0.95, 0.0)), Vector((x, 0.95, 0.0)), 0.22)
        add_beam(bm_dk, Vector((x, -0.95, ht)), Vector((x, 0.95, ht)), 0.22)
        if b < n_bays:
            xn = x + dx
            for sy in (-0.95, 0.95):
                if b % 2 == 0:
                    add_beam(bm_st, Vector((x, sy, 0.0)), Vector((xn, sy, ht)), 0.22)
                else:
                    add_beam(bm_st, Vector((x, sy, ht)), Vector((xn, sy, 0.0)), 0.22)
            add_beam(bm_dk, Vector((x, -0.95, 0.0)), Vector((xn, 0.95, 0.0)), 0.16)

    add_cyl(bm_al, (0.0, 0.0, 3.6), 0.92, 0.92, span - 6.0, segs=16, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for lx in [-27.0, -16.0, -6.0, 6.0, 16.0, 27.0]:
        add_box(bm_dk, (lx, 0.0, -0.45), (3.4, 1.6, 0.34), bevel_w=0.03)
        add_box(bm_led, (lx, 0.0, -0.66), (3.0, 1.25, 0.10))

    return [
        make_obj("rtruss_Steel", bm_st, mats["steel"], col, 3.0),
        make_obj("rtruss_Dark", bm_dk, mats["dark"], col, 3.0),
        make_obj("rtruss_Alu", bm_al, mats["alu"], col, 2.5),
        make_obj("rtruss_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 4. NASA VAB Retractable Curved Circular Rocket Work Platform (R_in = 13.5m!)
#    Leaves 27m wide clear central canyon — embraces rocket mid/upper stage!
# ---------------------------------------------------------------------------

def build_curved_work_platform(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_led, bm_dg = [bmesh.new() for _ in range(6)]
    r_in = 13.5
    r_out = 17.6
    arc_half = math.radians(44.0)
    a0 = math.pi - arc_half
    a1 = math.pi + arc_half

    add_ring(bm_gr, r_out, r_in, 0.0, 0.22, segs=32, arc_start=a0, arc_end=a1, bevel=0.015)
    add_ring(bm_st, r_out + 0.18, r_in - 0.06, -0.38, 0.0, segs=32, arc_start=a0, arc_end=a1, bevel=0.03)
    add_ring(bm_ye, r_in + 0.16, r_in - 0.12, -0.02, 0.30, segs=32, arc_start=a0, arc_end=a1, bevel=0.015)

    # True human-scale 1.08m OSHA yellow safety handrail!
    add_ring(bm_ye, r_in + 0.14, r_in + 0.05, 1.04, 1.12, segs=32, arc_start=a0, arc_end=a1)
    add_ring(bm_ye, r_in + 0.13, r_in + 0.06, 0.56, 0.62, segs=32, arc_start=a0, arc_end=a1)
    # Sleek open steel lower truss chords underneath deck
    add_ring(bm_st, r_in + 1.6, r_in + 1.15, -1.30, -1.02, segs=32, arc_start=a0, arc_end=a1)
    add_ring(bm_dk, r_out - 0.3, r_out - 0.72, -1.42, -1.14, segs=32, arc_start=a0, arc_end=a1)

    n_posts = 12
    for i in range(n_posts + 1):
        a = a0 + (a1 - a0) * (i / float(n_posts))
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_ye, (ca * (r_in + 0.10), sa * (r_in + 0.10), 0.68), (0.075, 0.075, 0.96), rot_euler=(0, 0, a))
        if i % 2 == 0:
            p_in_t = Vector((ca * (r_in + 0.3), sa * (r_in + 0.3), -0.32))
            p_in_b = Vector((ca * (r_in + 1.38), sa * (r_in + 1.38), -1.16))
            p_out_t = Vector((ca * (r_out - 0.3), sa * (r_out - 0.3), -0.32))
            p_out_b = Vector((ca * (r_out - 0.5), sa * (r_out - 0.5), -1.28))
            add_beam(bm_st, p_in_t, p_in_b, 0.18)
            add_beam(bm_st, p_in_b, p_out_b, 0.20)
            add_beam(bm_st, p_out_b, p_out_t, 0.20)
            add_beam(bm_dk, p_in_b, p_out_t, 0.15)
            add_beam(bm_dk, p_in_t, p_out_b, 0.14)

    # Twin sleek cantilevered open-truss carriage arms anchoring cleanly to X = -38m wall!
    for sy in (-7.2, 7.2):
        add_box(bm_gr, (-26.8, sy, 0.11), (22.4, 3.2, 0.22))
        add_box(bm_st, (-26.8, sy, -0.26), (22.4, 3.3, 0.32), bevel_w=0.03)
        add_box(bm_dk, (-26.8, sy, -1.22), (22.0, 0.72, 0.30))
        for k in range(6):
            x0 = -37.2 + k * 3.5
            x1 = x0 + 3.5
            add_beam(bm_st, Vector((x0, sy, -0.34)), Vector((x1, sy, -1.22)), 0.16)
            add_beam(bm_st, Vector((x0, sy, -1.22)), Vector((x1, sy, -0.34)), 0.16)
        ry_out = sy + (1.56 if sy > 0 else -1.56)
        add_box(bm_ye, (-26.8, ry_out, 1.04), (22.0, 0.08, 0.08))
        add_box(bm_ye, (-26.8, ry_out, 0.56), (22.0, 0.07, 0.07))
        add_beam(bm_st, Vector((-38.0, sy, -5.8)), Vector((-26.0, sy, -1.22)), 0.36, 0.48)

    # Perimeter side gallery deck along X = -31.5..-38.4m
    add_box(bm_gr, (-35.0, 0.0, 0.11), (7.0, 29.0, 0.22))
    add_box(bm_st, (-35.0, 0.0, -0.35), (7.0, 29.0, 0.52))
    add_box(bm_ye, (-31.55, 0.0, 1.04), (0.08, 28.8, 0.08))

    for a_l in [math.pi - 0.44, math.pi, math.pi + 0.44]:
        ca, sa = math.cos(a_l), math.sin(a_l)
        add_box(bm_led, (ca * (r_in + 0.85), sa * (r_in + 0.85), -0.44), (0.28, 2.4, 0.09), rot_euler=(0, 0, a_l))
    for a_c in [math.pi - 0.24, math.pi + 0.24]:
        ca, sa = math.cos(a_c), math.sin(a_c)
        add_box(bm_dk, (ca * (r_in + 1.25), sa * (r_in + 1.25), 0.90), (0.62, 1.15, 1.32), rot_euler=(0, 0, a_c), bevel_w=0.03)
        add_box(bm_dg, (ca * (r_in + 0.90), sa * (r_in + 0.90), 1.14), (0.06, 0.92, 0.48), rot_euler=(0, 0, a_c))

    return [
        make_obj("cplat_Steel", bm_st, mats["steel"], col, 2.8),
        make_obj("cplat_Dark", bm_dk, mats["dark"], col, 2.8),
        make_obj("cplat_Grating", bm_gr, mats["grating"], col, 1.6),
        make_obj("cplat_Yellow", bm_ye, mats["yellow"], col, 1.2),
        make_obj("cplat_LED", bm_led, mats["led"], col, 1.0),
        make_obj("cplat_Diag", bm_dg, mats["diag"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 5. 325-Ton Double-Girder Yellow Overhead Bridge Crane (74m Span at Y = 56.5m!)
# ---------------------------------------------------------------------------

def build_hero_bridge_crane(mats, col):
    bm_cy, bm_st, bm_dk, bm_gr, bm_gl, bm_dg, bm_am, bm_led = [bmesh.new() for _ in range(8)]
    span = 73.6
    for sy in (-2.2, 2.2):
        add_box(bm_cy, (0.0, sy, 1.55), (span, 1.18, 2.9), bevel_w=0.06)
        for xi in range(-7, 8):
            add_box(bm_dk, (xi * 4.8, sy, 1.55), (0.20, 1.32, 2.96))
        add_box(bm_gr, (0.0, sy + (0.95 if sy > 0 else -0.95), 3.08), (span - 3.0, 0.85, 0.12))
        add_box(bm_cy, (0.0, sy + (1.34 if sy > 0 else -1.34), 3.98), (span - 3.0, 0.08, 0.08))

    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 35.8, 0.0, 1.0), (1.9, 8.2, 2.0), bevel_w=0.06)
        for wy in (-3.0, -1.5, 1.5, 3.0):
            add_cyl(bm_st, (sx * 35.8, wy, -0.10), 0.52, 0.52, 1.0, segs=18, rot_euler=(0.0, math.pi * 0.5, 0.0))

    add_box(bm_dk, (-15.0, -3.2, -1.7), (3.8, 2.8, 2.6), bevel_w=0.06)
    add_box(bm_gl, (-15.0, -3.2, -1.55), (3.92, 2.92, 1.35))
    add_box(bm_dg, (-15.0, -3.05, -1.7), (2.4, 1.4, 0.85))
    add_box(bm_am, (-15.0, -4.6, -0.3), (0.30, 0.30, 0.30))
    add_box(bm_am, ( 15.0, -2.9,  0.3), (0.30, 0.30, 0.30))

    add_box(bm_dk, (0.0, 0.0, 3.4), (7.8, 5.8, 1.7), bevel_w=0.08)
    add_box(bm_cy, (0.0, 0.0, 4.4), (5.8, 4.4, 1.15), bevel_w=0.06)
    for dy in (-1.1, 1.1):
        add_cyl(bm_st, (0.0, dy, 3.2), 0.95, 0.95, 3.6, segs=22, rot_euler=(0.0, math.pi * 0.5, 0.0))

    hook_z = -9.5
    for cx in (-0.95, 0.95):
        for cy in (-0.60, 0.60):
            add_cyl(bm_st, (cx, cy, (2.9 + hook_z) * 0.5), 0.065, 0.065, 2.9 - hook_z, segs=8)
    add_box(bm_cy, (0.0, 0.0, hook_z), (2.6, 1.6, 2.3), bevel_w=0.09)
    add_box(bm_dk, (0.0, 0.0, hook_z + 0.45), (2.68, 1.68, 0.40))
    add_box(bm_dk, (0.0, 0.0, hook_z - 0.45), (2.68, 1.68, 0.40))
    add_cyl(bm_dk, (0.0, 0.0, hook_z - 1.65), 0.40, 0.40, 1.15, segs=16)
    add_box(bm_dk, (0.0, 0.0, hook_z - 2.35), (2.3, 0.62, 0.68), bevel_w=0.09)
    for sx in (-1.0, 1.0):
        add_beam(bm_dk, Vector((sx * 1.0, 0.0, hook_z - 2.35)), Vector((sx * 1.5, 0.0, hook_z - 1.65)), 0.40, 0.48)

    for lx in [-24.0, -9.5, 9.5, 24.0]:
        add_box(bm_led, (lx, 0.0, -0.04), (3.0, 1.0, 0.10))

    return [
        make_obj("crane_Yellow", bm_cy, mats["crane_y"], col, 3.0),
        make_obj("crane_Steel", bm_st, mats["steel"], col, 2.5),
        make_obj("crane_Dark", bm_dk, mats["dark"], col, 2.5),
        make_obj("crane_Grating", bm_gr, mats["grating"], col, 1.6),
        make_obj("crane_Glass", bm_gl, mats["glass"], col, 1.8),
        make_obj("crane_Diag", bm_dg, mats["diag"], col, 1.0),
        make_obj("crane_Amber", bm_am, mats["amber"], col, 0.5),
        make_obj("crane_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 6. 62m Sealed NASA VAB Inverted-T High-Bay Blast Door (Front Z = -43.2m!)
# ---------------------------------------------------------------------------

def build_highbay_blast_door(mats, col):
    bm_st, bm_dk, bm_sl, bm_ye, bm_am, bm_led = [bmesh.new() for _ in range(6)]
    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 14.8, 0.0, 13.5), (2.8, 3.0, 27.0), bevel_w=0.09)
        add_box(bm_dk, (sx * 8.4, 0.0, 44.0), (2.6, 3.0, 38.0), bevel_w=0.09)
        add_beam(bm_st, Vector((sx * 14.8, -0.9, 26.5)), Vector((sx * 8.4, -0.9, 31.0)), 1.1, 1.2)
        add_box(bm_ye, (sx * 13.3, -1.4, 1.4), (0.34, 0.34, 2.8), bevel_w=0.03)
        for za in [4.5, 16.0, 27.0, 44.0, 59.0]:
            add_box(bm_am, (sx * (13.2 if za < 26.0 else 6.9), -1.65, za), (0.40, 0.34, 0.40))

    add_box(bm_dk, (0.0, 0.0, 26.2), (32.8, 3.2, 2.4), bevel_w=0.09)
    add_box(bm_ye, (0.0, -1.65, 25.3), (27.0, 0.12, 0.50))
    add_box(bm_dk, (0.0, 0.0, 63.0), (21.0, 3.4, 2.8), bevel_w=0.09)
    add_box(bm_led, (0.0, -1.72, 62.6), (12.0, 0.10, 0.45))

    for i in range(5):
        z_mid = 2.50 + i * 5.0
        add_box(bm_sl, (0.0, 0.60, z_mid), (27.4, 1.0, 4.78), bevel_w=0.04)
        add_box(bm_st, (0.0, 0.02, z_mid - 2.38), (27.4, 0.30, 0.34))
        for vx in [-10.0, -5.0, 0.0, 5.0, 10.0]:
            add_box(bm_dk, (vx, 0.05, z_mid), (0.38, 0.34, 4.82))
    add_box(bm_ye, (0.0, 0.02, 0.55), (27.0, 0.14, 0.72))

    for i in range(7):
        z_mid = 29.8 + i * 4.95
        add_box(bm_sl, (0.0, 0.60, z_mid), (14.6, 1.0, 4.72), bevel_w=0.04)
        add_box(bm_st, (0.0, 0.02, z_mid - 2.35), (14.6, 0.28, 0.32))
        for vx in [-4.5, 0.0, 4.5]:
            add_box(bm_dk, (vx, 0.05, z_mid), (0.34, 0.30, 4.76))

    return [
        make_obj("bdoor_Steel", bm_st, mats["steel"], col, 3.0),
        make_obj("bdoor_Dark", bm_dk, mats["dark"], col, 3.0),
        make_obj("bdoor_Slate", bm_sl, mats["slate"], col, 3.0),
        make_obj("bdoor_Yellow", bm_ye, mats["yellow"], col, 1.5),
        make_obj("bdoor_Amber", bm_am, mats["amber"], col, 0.5),
        make_obj("bdoor_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 7. Rear 3-Story Cantilevered Glass Launch Control Gallery (Z = +43.3m!)
# ---------------------------------------------------------------------------

def build_control_gallery(mats, col):
    bm_st, bm_dk, bm_sl, bm_gr, bm_ye, bm_gl, bm_dg, bm_led = [bmesh.new() for _ in range(8)]
    for sx in (-1.0, 1.0):
        bx = sx * 10.5
        add_box(bm_dk, (bx, 0.0, 4.5), (10.2, 1.4, 9.0), bevel_w=0.06)
        add_box(bm_sl, (bx, 0.28, 4.25), (9.0, 0.65, 8.3), bevel_w=0.03)
        add_box(bm_ye, (bx, 0.72, 0.45), (8.8, 0.12, 0.62))
        add_box(bm_ye, (bx, 0.72, 8.65), (9.8, 0.14, 0.38))
        for ri in range(1, 4):
            add_box(bm_st, (bx, 0.64, ri * 2.1), (9.0, 0.14, 0.20))

    add_box(bm_dk, (0.0, 2.0, 17.5), (36.0, 4.8, 13.0), bevel_w=0.10)
    for lv_z in [13.2, 17.4, 21.6]:
        for sx in [-12.0, -6.0, 0.0, 6.0, 12.0]:
            add_box(bm_dg, (sx, 4.15, lv_z - 0.15), (4.5, 0.14, 1.55))
            add_box(bm_led, (sx, 4.22, lv_z + 1.25), (4.0, 0.16, 0.20))
        add_box(bm_st, (0.0, 4.48, lv_z - 1.65), (35.6, 0.42, 0.62))
        add_box(bm_gr, (0.0, 5.55, lv_z - 1.55), (34.6, 1.8, 0.20))
        add_box(bm_ye, (0.0, 6.40, lv_z - 0.60), (34.6, 0.08, 0.08))
        add_box(bm_ye, (0.0, 6.40, lv_z - 1.05), (34.6, 0.06, 0.06))
    add_box(bm_gl, (0.0, 4.45, 17.5), (33.6, 0.14, 11.4))
    for mx in range(-16, 17, 4):
        add_box(bm_dk, (float(mx), 4.52, 17.5), (0.38, 0.38, 12.6))
        if mx in (-16, -8, 0, 8, 16):
            add_beam(bm_st, Vector((float(mx), 0.2, 7.2)), Vector((float(mx), 4.8, 11.2)), 0.40, 0.52)
    add_box(bm_led, (0.0, 4.72, 24.3), (30.0, 0.20, 0.38))

    return [
        make_obj("ctrl_Steel", bm_st, mats["steel"], col, 2.8),
        make_obj("ctrl_Dark", bm_dk, mats["dark"], col, 2.8),
        make_obj("ctrl_Slate", bm_sl, mats["slate"], col, 2.8),
        make_obj("ctrl_Grating", bm_gr, mats["grating"], col, 1.6),
        make_obj("ctrl_Yellow", bm_ye, mats["yellow"], col, 1.2),
        make_obj("ctrl_Glass", bm_gl, mats["glass"], col, 1.8),
        make_obj("ctrl_Diag", bm_dg, mats["diag"], col, 1.2),
        make_obj("ctrl_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 8-10. Human-Scale Aerospace Ground Support Equipment (Rocket TOWERS above!)
# ---------------------------------------------------------------------------

def build_gse_cryo_tank(mats, col):
    bm_wh, bm_st, bm_dk, bm_al, bm_ye, bm_bl = [bmesh.new() for _ in range(6)]
    add_cyl(bm_wh, (0.0, 0.0, 1.75), 1.15, 1.15, 7.4, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for sx in (-1.0, 1.0):
        bmesh.ops.create_uvsphere(bm_wh, u_segments=24, v_segments=12, radius=1.15,
                                  matrix=Matrix.Translation((sx * 3.7, 0.0, 1.75)) @ Matrix.Diagonal((0.55, 1.0, 1.0, 1.0)))
        add_box(bm_dk, (sx * 2.4, 0.0, 0.54), (0.62, 2.15, 1.08), bevel_w=0.04)
        add_box(bm_ye, (sx * 2.4, 0.0, 0.12), (0.85, 2.35, 0.24), bevel_w=0.02)
    for hx in [-2.4, 0.0, 2.4]:
        add_cyl(bm_al, (hx, 0.0, 1.75), 1.19, 1.19, 0.18, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_bl, (0.0, 0.0, 1.75), 1.17, 1.17, 0.55, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_al, (4.2, 0.0, 1.75), 0.20, 0.20, 0.9, segs=14, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_box(bm_st, (4.7, 0.0, 1.15), (0.72, 1.2, 1.65), bevel_w=0.03)
    return [
        make_obj("cryo_White", bm_wh, mats["white_iso"], col, 2.0),
        make_obj("cryo_Steel", bm_st, mats["steel"], col, 1.8),
        make_obj("cryo_Dark", bm_dk, mats["dark"], col, 1.8),
        make_obj("cryo_Alu", bm_al, mats["alu"], col, 1.8),
        make_obj("cryo_Yellow", bm_ye, mats["yellow"], col, 1.2),
        make_obj("cryo_Blue", bm_bl, mats["blue"], col, 1.8),
    ]


def build_gse_cradle(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_rb, bm_led = [bmesh.new() for _ in range(6)]
    # Compact human-scale 5.6m mobile 2-deck maintenance scaffold (rocket towers dramatically above it!)
    w, d = 2.3, 3.1
    corners = [(-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)]
    for cx, cy in corners:
        add_box(bm_st, (cx, cy, 3.0), (0.14, 0.14, 5.7))
        add_cyl(bm_rb, (cx, cy, 0.20), 0.20, 0.20, 0.16, segs=14, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    for lv in [2.3, 4.6]:
        add_box(bm_gr, (0.0, 0.0, lv), (w, d, 0.11))
        add_box(bm_dk, (0.0, 0.0, lv - 0.10), (w + 0.08, d + 0.08, 0.13))
        for sy in (-d * 0.5, d * 0.5):
            add_box(bm_ye, (0.0, sy, lv + 0.96), (w, 0.055, 0.055))
            add_box(bm_ye, (0.0, sy, lv + 0.48), (w, 0.05, 0.05))
        for sx in (-w * 0.5, w * 0.5):
            add_box(bm_ye, (sx, 0.0, lv + 0.96), (0.055, d, 0.055))
            add_box(bm_ye, (sx, 0.0, lv + 0.48), (0.05, d, 0.05))
        add_beam(bm_st, Vector((-w * 0.5, -d * 0.5, lv - 2.1)), Vector((w * 0.5, -d * 0.5, lv)), 0.07)
        add_beam(bm_st, Vector((w * 0.5, d * 0.5, lv - 2.1)), Vector((-w * 0.5, d * 0.5, lv)), 0.07)
    add_box(bm_dk, (0.0, 0.0, 6.0), (w * 0.78, 0.20, 0.18))
    add_box(bm_led, (0.0, 0.0, 5.88), (w * 0.62, 0.16, 0.08))
    return [
        make_obj("scaf_Steel", bm_st, mats["steel"], col, 1.8),
        make_obj("scaf_Dark", bm_dk, mats["dark"], col, 1.8),
        make_obj("scaf_Grating", bm_gr, mats["grating"], col, 1.4),
        make_obj("scaf_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("scaf_Rubber", bm_rb, mats["rubber"], col, 1.0),
        make_obj("scaf_LED", bm_led, mats["led"], col, 1.0),
    ]


def build_gse_console(mats, col):
    bm_dk, bm_st, bm_rd, bm_bl, bm_ye, bm_dg = [bmesh.new() for _ in range(6)]
    add_box(bm_dk, (0.0, 0.0, 0.48), (1.9, 0.85, 0.88), bevel_w=0.03)
    add_box(bm_st, (0.0, 0.0, 0.94), (2.0, 0.92, 0.06))
    add_box(bm_dk, (0.0, -0.18, 1.38), (1.7, 0.34, 0.78), bevel_w=0.03)
    add_box(bm_dg, (-0.42, 0.01, 1.40), (0.72, 0.04, 0.50))
    add_box(bm_dg, ( 0.42, 0.01, 1.40), (0.72, 0.04, 0.50))
    add_box(bm_rd, (1.75, 0.0, 0.52), (1.10, 0.72, 0.96), bevel_w=0.03)
    add_box(bm_ye, (1.75, 0.37, 0.18), (1.04, 0.03, 0.11))
    add_box(bm_dk, (-1.58, 0.0, 0.07), (0.95, 0.60, 0.14))
    for i in (-1, 0, 1):
        add_cyl(bm_bl, (-1.58 + i * 0.28, 0.0, 0.78), 0.11, 0.11, 1.30, segs=14)
        add_cyl(bm_ye, (-1.58 + i * 0.28, 0.0, 1.46), 0.07, 0.03, 0.15, segs=12)
    return [
        make_obj("gse_Dark", bm_dk, mats["dark"], col, 1.4),
        make_obj("gse_Steel", bm_st, mats["steel"], col, 1.4),
        make_obj("gse_Red", bm_rd, mats["red"], col, 1.2),
        make_obj("gse_Blue", bm_bl, mats["blue"], col, 1.2),
        make_obj("gse_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("gse_Diag", bm_dg, mats["diag"], col, 0.8),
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
