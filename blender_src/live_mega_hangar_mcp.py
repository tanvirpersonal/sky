#!/usr/bin/env python3
"""
Monumental Aerospace Mega-VAB High-Bay 01 — Modular Architectural Kit
Built LIVE in Blender 5.3 via Blender MCP (`localhost:9876`)!

Exports 10 high-detail reusable modular glTF 2.0 assets (`export_image_format='NONE'`)
into `res://assets/hangar/mega/` using exact Godot HangarEnvironment PBR shader slot names:
  1. mega_integration_pedestal.glb  — Hero R=8.4m Recessed Flame-Trench Pad, Deflector Louvers & Crawler Rails
  2. mega_super_column.glb          — 112m Colossal Laced Steel Box Super-Column w/ Crane Corbel & Vertical LEDs
  3. mega_roof_truss.glb            — 118m Cathedral Clear-Span Steel Space-Frame Roof Truss + 6 High-Bay LEDs
  4. mega_curved_work_platform.glb  — Retractable NASA VAB Semi-Circular Rocket Integration Platform (R=16.5m clear)
  5. mega_hero_bridge_crane.glb     — 325-Ton 116m Double-Girder Yellow Bridge Crane, Operator Cab & Hook Block
  6. mega_highbay_blast_door.glb    — 96m Sealed Inverted-T Vertical-Lift Blast Door (100% Light-Tight Indoors)
  7. mega_control_gallery.glb       — 3-Story Cantilevered Glass Launch Control & Telemetry Gallery
  8. mega_gse_cryo_tank.glb         — 12m Horizontal LOX/LH2 Ground Cryogenic Storage Vessel
  9. mega_gse_cradle.glb            — 9m Mobile Rocket Service Scaffold Tower & Booster Dolly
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


# ---------------------------------------------------------------------------
# Scene Cleanup & Exact Godot HangarEnvironment Shader Material Slots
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
    # Exact material resource_names automatically overridden by HangarEnvironment._shader_mats!
    return {
        "steel":     make_slot_mat("MH_StructuralSteel",  (0.18, 0.21, 0.25), 0.88, 0.44),
        "dark":      make_slot_mat("MH_DarkForgedSteel",  (0.09, 0.11, 0.14), 0.90, 0.48),
        "grating":   make_slot_mat("MH_PlatformGrating",  (0.22, 0.25, 0.29), 0.85, 0.50),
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
        "diag":      make_slot_mat("MH_DiagScreen",       (0.14, 0.80, 0.98), 0.0, 0.14, (0.14, 0.80, 0.98), 3.0),
        "white_iso": make_slot_mat("MH_AeroWhiteTank",    (0.86, 0.89, 0.92), 0.12, 0.34),
    }


# ---------------------------------------------------------------------------
# Fast Precision BMesh Structural Helpers (Blender Z-up -> Godot Y-up via glTF)
# ---------------------------------------------------------------------------
# Coordinate convention during modeling in Blender:
#   Blender X -> Godot X
#   Blender Y -> Godot -Z  (so Blender +Y = Godot -Z front, Blender -Y = Godot +Z rear)
#   Blender Z -> Godot +Y  (Height UP!)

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
    n_iter = segs
    for k in range(np_):
        r0, r1 = rings[k], rings[(k + 1) % np_]
        for i in range(n_iter):
            j = (i + 1) % segs if full else (i + 1)
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    if not full:
        bm.faces.new([rings[k][0] for k in range(np_)])
        bm.faces.new([rings[k][-1] for k in reversed(range(np_))])


# ---------------------------------------------------------------------------
# 1. Hero Rocket Integration Pedestal & Recessed Flame-Trench Pit (R=8.4m)
# ---------------------------------------------------------------------------

def build_integration_pedestal(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_al, bm_am = [bmesh.new() for _ in range(6)]

    # Strict non-overlapping concentric radii & Z-steps -> ZERO z-fighting from ANY camera angle!
    # 1. Outer bolted chamfered steel curb ring (R = 7.48 .. 8.54m, Z = -0.08 .. +0.18m)
    add_ring(bm_dk, 8.54, 7.48, -0.08, 0.18, segs=64, bevel=0.035)
    # 2. Outer safety-yellow beveled border ring (R = 7.20 .. 7.46m, Z = -0.06 .. +0.14m)
    add_ring(bm_ye, 7.46, 7.20, -0.06, 0.14, segs=64, bevel=0.015)
    # 3. Flush radial heavy steel apron deck (R = 4.94 .. 7.18m, Z = -0.14 .. +0.04m)
    add_ring(bm_st, 7.18, 4.94, -0.14, 0.04, segs=64, bevel=0.01)
    # 4. Inner recessed blast-pit retaining curb (R = 4.68 .. 4.92m, Z = -3.60 .. +0.10m)
    add_ring(bm_dk, 4.92, 4.68, -3.60, 0.10, segs=48, bevel=0.018)
    # 5. Inner safety-yellow pit lip ring (R = 4.46 .. 4.66m, Z = -0.14 .. +0.13m)
    add_ring(bm_ye, 4.66, 4.46, -0.14, 0.13, segs=48, bevel=0.012)

    # Deep pit bottom slab + angled brushed-steel flame deflector wedge!
    add_cyl(bm_dk, (0, 0, -3.55), 4.64, 4.64, 0.25, segs=40)
    add_box(bm_st, (0, 0, -2.45), (5.6, 3.2, 1.8), rot_euler=(0.0, 0.0, 0.0), bevel_w=0.12)

    # 9 heavy angled steel blast deflector louvers cleanly recessed inside pit at Z = -0.44m!
    for i in range(-4, 5):
        y_l = i * 0.90
        half_w = math.sqrt(max(4.36 * 4.36 - y_l * y_l, 0.25)) * 1.92
        add_box(bm_gr, (0.0, y_l, -0.44), (half_w, 0.28, 0.14), rot_euler=(math.radians(26.0), 0.0, 0.0), bevel_w=0.015)

    # Heavy recessed cross-girders inside the blast pit (staggered Z so ZERO coplanar overlap at crossing!)
    add_box(bm_dk, (0.0, 0.0, -0.20), (8.80, 0.44, 0.18))
    add_box(bm_dk, (0.0, 0.0, -0.25), (0.44, 8.80, 0.18))

    # Central bolted rocket alignment bullseye hub (R = 2.00m, Z = -0.10 .. +0.02m) + outer yellow ring (R = 2.02..2.22m)
    add_cyl(bm_st, (0.0, 0.0, -0.04), 2.00, 1.96, 0.12, segs=36)
    add_ring(bm_ye, 2.22, 2.02, -0.08, 0.04, segs=36, bevel=0.006)

    # 24 radial deck stiffener ribs seated cleanly ON TOP of apron (Z = 0.045 .. 0.085m -> zero coplanar overlap!)
    for i in range(24):
        a = i * (2.0 * math.pi / 24.0)
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 6.06, sa * 6.06, 0.065), (2.10, 0.15, 0.04), rot_euler=(0, 0, a))
        if i % 3 == 0:
            # Heavy steel hold-down anchor cleat at R = 6.12m (seated cleanly above deck Z = 0.045 .. 0.28m)
            add_box(bm_dk, (ca * 6.12, sa * 6.12, 0.165), (0.68, 0.56, 0.24), rot_euler=(0, 0, a), bevel_w=0.025)
            add_box(bm_ye, (ca * 6.12, sa * 6.12, 0.315), (0.46, 0.36, 0.05), rot_euler=(0, 0, a), bevel_w=0.01)

    # 16 glowing recessed warm-amber perimeter pit guide lights seated cleanly ON TOP of outer dark curb (Z = 0.185 .. 0.28m!)
    for i in range(16):
        a = i * (2.0 * math.pi / 16.0) + math.pi / 16.0
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_dk, (ca * 8.00, sa * 8.00, 0.225), (0.38, 0.26, 0.08), rot_euler=(0, 0, a), bevel_w=0.012)
        add_box(bm_am, (ca * 8.00, sa * 8.00, 0.280), (0.24, 0.14, 0.03), rot_euler=(0, 0, a))

    # Dual Crawler-Transporter Heavy Steel Rail Tracks lifted cleanly ABOVE Y=0.0 floor & cleanly outside pedestal curb!
    for sx in (-1.0, 1.0):
        for dx in (-0.55, 0.55):
            rx = sx * 9.8 + dx
            add_box(bm_dk, (rx, 5.0, 0.070), (0.22, 126.0, 0.07))
            add_box(bm_al, (rx, 5.0, 0.120), (0.14, 126.0, 0.024))
        # Steel sleeper tie plates every 2.5m (bottom at Z = +0.008m cleanly above floor Y=0.0!)
        for ti in range(-22, 27):
            ty = ti * 2.5
            add_box(bm_st, (sx * 9.8, ty, 0.022), (1.75, 0.32, 0.028))

    return [
        make_obj("ped_Steel", bm_st, mats["steel"], col, 3.0),
        make_obj("ped_Dark", bm_dk, mats["dark"], col, 3.0),
        make_obj("ped_Grating", bm_gr, mats["grating"], col, 1.5),
        make_obj("ped_Yellow", bm_ye, mats["yellow"], col, 1.5),
        make_obj("ped_Aluminum", bm_al, mats["alu"], col, 2.0),
        make_obj("ped_Amber", bm_am, mats["amber"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 2. Colossal 112m Box-Laced Structural Steel Super-Column
#    Origin at base center; faces inward along +X (rotate 180 deg Z for right wall!)
# ---------------------------------------------------------------------------

def build_super_column(mats, col):
    bm_st, bm_dk, bm_ye, bm_al, bm_led, bm_am = [bmesh.new() for _ in range(6)]
    H = 112.0
    # Heavy bolted concrete/steel anchor plinth at floor (Z = 0 .. 3.6m)
    add_box(bm_dk, (0.0, 0.0, 1.8), (4.4, 4.2, 3.6), bevel_w=0.12)
    add_box(bm_ye, (2.15, 0.0, 1.15), (0.18, 3.9, 1.6), bevel_w=0.03)

    # 4 Colossal vertical corner H-beam legs rising 112m
    cx_p = [(-1.6, -1.5), (1.6, -1.5), (1.6, 1.5), (-1.6, 1.5)]
    for cx, cy in cx_p:
        add_box(bm_st, (cx, cy, H * 0.5), (0.62, 0.62, H))
        add_box(bm_dk, (cx, cy, H * 0.5), (0.76, 0.24, H))

    # 16 vertical lacing bays with X-diagonals and horizontal tie-girders
    n_bays = 16
    dh = (H - 3.6) / n_bays
    for b in range(n_bays):
        z0 = 3.6 + b * dh
        z1 = z0 + dh
        for i in range(4):
            x0, y0 = cx_p[i]
            x1, y1 = cx_p[(i + 1) % 4]
            p00, p10 = Vector((x0, y0, z0)), Vector((x1, y1, z0))
            p01, p11 = Vector((x0, y0, z1)), Vector((x1, y1, z1))
            add_beam(bm_dk, p00, p10, 0.26)
            add_beam(bm_st, p00, p11, 0.18)
            add_beam(bm_st, p10, p01, 0.18)

    # Heavy Overhead Bridge Crane Runway Corbel Bracket at Z = 89.2m!
    add_box(bm_dk, (3.2, 0.0, 89.0), (3.6, 3.2, 2.4), bevel_w=0.08)
    add_beam(bm_st, Vector((1.6, -1.2, 83.0)), Vector((4.6, -1.2, 88.2)), 0.42)
    add_beam(bm_st, Vector((1.6,  1.2, 83.0)), Vector((4.6,  1.2, 88.2)), 0.42)
    # Crane runway steel box girder segment along column bay (Y = -7..+7m)
    add_box(bm_st, (4.2, 0.0, 90.6), (1.35, 14.0, 2.2), bevel_w=0.05)
    add_box(bm_ye, (4.92, 0.0, 90.6), (0.14, 14.0, 0.42))

    # Brushed-aluminum vertical cryogenic/power utility riser pipes + recessed LED wash strips + amber beacons
    for sy in (-1.95, 1.95):
        add_cyl(bm_al, (0.8, sy, 52.0), 0.24, 0.24, 98.0, segs=12)
    for zl in [14.0, 32.0, 50.0, 68.0, 84.0]:
        add_box(bm_dk, (2.05, 0.0, zl), (0.28, 0.72, 6.2))
        add_box(bm_led, (2.20, 0.0, zl), (0.08, 0.48, 5.6))
    for za in [22.0, 58.0, 92.0]:
        add_box(bm_am, (2.22, 0.0, za), (0.32, 0.32, 0.32))

    return [
        make_obj("scol_Steel", bm_st, mats["steel"], col, 4.0),
        make_obj("scol_Dark", bm_dk, mats["dark"], col, 4.0),
        make_obj("scol_Yellow", bm_ye, mats["yellow"], col, 2.0),
        make_obj("scol_Alu", bm_al, mats["alu"], col, 2.5),
        make_obj("scol_LED", bm_led, mats["led"], col, 1.0),
        make_obj("scol_Amber", bm_am, mats["amber"], col, 0.5),
    ]


# ---------------------------------------------------------------------------
# 3. Cathedral 118m Clear-Span Space-Frame Roof Truss + 6 High-Bay LEDs
#    Spans X: -59 .. +59m, height Z: 0 .. 11.2m (placed at Godot Y = 103.5m)
# ---------------------------------------------------------------------------

def build_roof_truss(mats, col):
    bm_st, bm_dk, bm_al, bm_led = [bmesh.new() for _ in range(4)]
    span = 118.0
    half = span * 0.5
    ht = 10.5
    # Twin top & bottom heavy double-chord steel girders
    for sy in (-1.35, 1.35):
        add_box(bm_dk, (0.0, sy, 0.0), (span, 0.68, 0.85))
        add_box(bm_st, (0.0, sy, ht), (span, 0.72, 0.90))

    # 14 monumental Pratt/Warren triangular space-frame bays across 118m!
    n_bays = 14
    dx = span / n_bays
    for b in range(n_bays + 1):
        x = -half + b * dx
        for sy in (-1.35, 1.35):
            add_beam(bm_st, Vector((x, sy, 0.0)), Vector((x, sy, ht)), 0.36)
        add_beam(bm_dk, Vector((x, -1.35, 0.0)), Vector((x, 1.35, 0.0)), 0.30)
        add_beam(bm_dk, Vector((x, -1.35, ht)), Vector((x, 1.35, ht)), 0.30)
        if b < n_bays:
            xn = x + dx
            for sy in (-1.35, 1.35):
                if b % 2 == 0:
                    add_beam(bm_st, Vector((x, sy, 0.0)), Vector((xn, sy, ht)), 0.30)
                else:
                    add_beam(bm_st, Vector((x, sy, ht)), Vector((xn, sy, 0.0)), 0.30)
            # Bottom wind cross-brace
            add_beam(bm_dk, Vector((x, -1.35, 0.0)), Vector((xn, 1.35, 0.0)), 0.20)

    # Overhead brushed-aluminum HVAC plenum duct + 6 industrial High-Bay LED light banks!
    add_cyl(bm_al, (0.0, 0.0, 5.2), 1.35, 1.35, span - 8.0, segs=16, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for lx in [-42.0, -25.0, -9.0, 9.0, 25.0, 42.0]:
        add_box(bm_dk, (lx, 0.0, -0.65), (4.6, 2.2, 0.45), bevel_w=0.04)
        add_box(bm_led, (lx, 0.0, -0.92), (4.1, 1.75, 0.14))

    return [
        make_obj("rtruss_Steel", bm_st, mats["steel"], col, 4.0),
        make_obj("rtruss_Dark", bm_dk, mats["dark"], col, 4.0),
        make_obj("rtruss_Alu", bm_al, mats["alu"], col, 3.0),
        make_obj("rtruss_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 4. NASA VAB Retractable Curved Circular Rocket Integration Work Platform
#    Origin at rocket center (0,0,0), built on -X side (arc around 180 deg)
#    leaving R_in = 24.5m clear central well (49m diameter canyon!!).
#    Mirror 180 deg for +X side!
# ---------------------------------------------------------------------------

def build_curved_work_platform(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_led, bm_dg = [bmesh.new() for _ in range(6)]
    r_in = 24.5
    r_out = 30.5
    arc_half = math.radians(44.0)
    a0 = math.pi - arc_half
    a1 = math.pi + arc_half

    # Sleek beveled industrial steel grating deck + sculpted gunmetal rim beam (NO chunky black box!)
    add_ring(bm_gr, r_out, r_in, 0.0, 0.28, segs=32, arc_start=a0, arc_end=a1, bevel=0.02)
    add_ring(bm_st, r_out + 0.25, r_in - 0.08, -0.52, 0.0, segs=32, arc_start=a0, arc_end=a1, bevel=0.04)
    # Protective yellow safety toe-board & bumper lip facing rocket core!
    add_ring(bm_ye, r_in + 0.22, r_in - 0.16, -0.02, 0.38, segs=32, arc_start=a0, arc_end=a1, bevel=0.02)

    # Human-scale (1.15m tall!) yellow tubular OSHA safety handrail & stanchion posts along inner & end edges!
    add_ring(bm_ye, r_in + 0.18, r_in + 0.07, 1.12, 1.22, segs=32, arc_start=a0, arc_end=a1)
    add_ring(bm_ye, r_in + 0.16, r_in + 0.08, 0.62, 0.70, segs=32, arc_start=a0, arc_end=a1)
    # Open lower circular steel truss chord running underneath deck (real NASA VAB truss silhouette!)
    add_ring(bm_st, r_in + 2.4, r_in + 1.8, -1.85, -1.45, segs=32, arc_start=a0, arc_end=a1)
    add_ring(bm_dk, r_out - 0.4, r_out - 1.0, -2.05, -1.65, segs=32, arc_start=a0, arc_end=a1)

    n_posts = 14
    for i in range(n_posts + 1):
        a = a0 + (a1 - a0) * (i / float(n_posts))
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_ye, (ca * (r_in + 0.12), sa * (r_in + 0.12), 0.74), (0.09, 0.09, 1.05), rot_euler=(0, 0, a))
        # Open diagonal steel cantilever truss ribs underneath the curved deck!
        if i % 2 == 0:
            p_in_t = Vector((ca * (r_in + 0.4), sa * (r_in + 0.4), -0.45))
            p_in_b = Vector((ca * (r_in + 2.1), sa * (r_in + 2.1), -1.65))
            p_out_t = Vector((ca * (r_out - 0.4), sa * (r_out - 0.4), -0.45))
            p_out_b = Vector((ca * (r_out - 0.7), sa * (r_out - 0.7), -1.85))
            add_beam(bm_st, p_in_t, p_in_b, 0.24)
            add_beam(bm_st, p_in_b, p_out_b, 0.26)
            add_beam(bm_st, p_out_b, p_out_t, 0.28)
            add_beam(bm_dk, p_in_b, p_out_t, 0.20)
            add_beam(bm_dk, p_in_t, p_out_b, 0.18)

    # Twin sleek cantilevered open-truss carriage arms cleanly meeting r_out (X = -58m .. -28.2m, zero poke-through!)
    for sy in (-11.5, 11.5):
        add_box(bm_gr, (-43.2, sy, 0.14), (29.6, 4.4, 0.28))
        add_box(bm_st, (-43.2, sy, -0.35), (29.6, 4.5, 0.42), bevel_w=0.04)
        # Open bottom truss chord & diagonal web struts along carriage arm
        add_box(bm_dk, (-43.2, sy, -1.75), (29.2, 0.95, 0.42))
        for k in range(6):
            x0 = -57.0 + k * 4.7
            x1 = x0 + 4.7
            add_beam(bm_st, Vector((x0, sy, -0.45)), Vector((x1, sy, -1.75)), 0.22)
            add_beam(bm_st, Vector((x0, sy, -1.75)), Vector((x1, sy, -0.45)), 0.22)
        ry_out = sy + (2.15 if sy > 0 else -2.15)
        add_box(bm_ye, (-43.2, ry_out, 1.12), (29.2, 0.10, 0.10))
        add_box(bm_ye, (-43.2, ry_out, 0.62), (29.2, 0.08, 0.08))
        # Angled steel wall knee-brace transferring load into perimeter super-bay
        add_beam(bm_st, Vector((-58.0, sy, -8.5)), Vector((-42.0, sy, -1.75)), 0.50, 0.65)

    # Perimeter side gallery deck connecting both arms along X = -49..-58.5m
    add_box(bm_gr, (-53.8, 0.0, 0.14), (9.6, 44.0, 0.28))
    add_box(bm_st, (-53.8, 0.0, -0.48), (9.6, 44.0, 0.72))
    add_box(bm_ye, (-49.05, 0.0, 1.12), (0.10, 43.8, 0.10))

    # Glowing under-deck linear white work-lights + twin engineering telemetry consoles on inner deck!
    for a_l in [math.pi - 0.46, math.pi, math.pi + 0.46]:
        ca, sa = math.cos(a_l), math.sin(a_l)
        add_box(bm_led, (ca * (r_in + 1.2), sa * (r_in + 1.2), -0.60), (0.38, 3.6, 0.12), rot_euler=(0, 0, a_l))
    for a_c in [math.pi - 0.24, math.pi + 0.24]:
        ca, sa = math.cos(a_c), math.sin(a_c)
        add_box(bm_dk, (ca * (r_in + 1.6), sa * (r_in + 1.6), 1.00), (0.75, 1.35, 1.45), rot_euler=(0, 0, a_c), bevel_w=0.04)
        add_box(bm_dg, (ca * (r_in + 1.18), sa * (r_in + 1.18), 1.28), (0.08, 1.08, 0.58), rot_euler=(0, 0, a_c))

    return [
        make_obj("cplat_Steel", bm_st, mats["steel"], col, 3.5),
        make_obj("cplat_Dark", bm_dk, mats["dark"], col, 3.5),
        make_obj("cplat_Grating", bm_gr, mats["grating"], col, 2.0),
        make_obj("cplat_Yellow", bm_ye, mats["yellow"], col, 1.5),
        make_obj("cplat_LED", bm_led, mats["led"], col, 1.0),
        make_obj("cplat_Diag", bm_dg, mats["diag"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 5. Colossal 325-Ton Double-Girder Yellow Overhead Bridge Crane (116m Span!)
#    Origin at crane rail centerline Z = 0 (placed at Godot Y = 92.0m!)
# ---------------------------------------------------------------------------

def build_hero_bridge_crane(mats, col):
    bm_cy, bm_st, bm_dk, bm_gr, bm_gl, bm_dg, bm_am, bm_led = [bmesh.new() for _ in range(8)]
    span = 114.0
    # Twin monumental safety-yellow riveted box girders spanning 114m!
    for sy in (-3.2, 3.2):
        add_box(bm_cy, (0.0, sy, 2.2), (span, 1.65, 4.2), bevel_w=0.08)
        # Stiffener ribs every 6m along both girders
        for xi in range(-9, 10):
            add_box(bm_dk, (xi * 6.0, sy, 2.2), (0.28, 1.85, 4.28))
        # Full-length top service catwalk & yellow safety railing
        add_box(bm_gr, (0.0, sy + (1.35 if sy > 0 else -1.35), 4.38), (span - 4.0, 1.15, 0.14))
        add_box(bm_cy, (0.0, sy + (1.88 if sy > 0 else -1.88), 5.38), (span - 4.0, 0.10, 0.10))

    # Heavy wheel end-trucks riding on crane rails at X = +-55.8m
    for sx in (-1.0, 1.0):
        add_box(bm_dk, (sx * 55.8, 0.0, 1.4), (2.6, 11.8, 2.8), bevel_w=0.08)
        for wy in (-4.4, -2.4, 2.4, 4.4):
            add_cyl(bm_st, (sx * 55.8, wy, -0.15), 0.72, 0.72, 1.4, segs=18, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # Underslung Glass Crane Operator Control Cab (at X = -24m)
    add_box(bm_dk, (-24.0, -4.6, -2.4), (5.2, 3.8, 3.6), bevel_w=0.08)
    add_box(bm_gl, (-24.0, -4.6, -2.2), (5.35, 3.95, 1.8))
    add_box(bm_dg, (-24.0, -4.4, -2.4), (3.4, 2.0, 1.2))
    add_box(bm_am, (-24.0, -6.5, -0.4), (0.42, 0.42, 0.42))
    add_box(bm_am, ( 24.0, -4.1,  0.4), (0.42, 0.42, 0.42))

    # Giant Central 325-Ton Hoist Trolley + Cable Drums + 4 Hoist Ropes + Heavy Double-Sheave Hook Block!
    add_box(bm_dk, (0.0, 0.0, 4.8), (11.5, 8.2, 2.4), bevel_w=0.10)
    add_box(bm_cy, (0.0, 0.0, 6.2), (8.4, 6.4, 1.6), bevel_w=0.08)
    for dy in (-1.6, 1.6):
        add_cyl(bm_st, (0.0, dy, 4.6), 1.35, 1.35, 5.2, segs=22, rot_euler=(0.0, math.pi * 0.5, 0.0))
    # 4 heavy taut braided steel hoist cables descending 16m to hook block (Z = -13.5m -> Godot Y = 78.5m!)
    hook_z = -13.5
    for cx in (-1.35, 1.35):
        for cy in (-0.85, 0.85):
            add_cyl(bm_st, (cx, cy, (4.2 + hook_z) * 0.5), 0.085, 0.085, 4.2 - hook_z, segs=8)
    # Sculpted 325-Ton Yellow/Dark Heavy Double-Sheave Crane Hook Block!
    add_box(bm_cy, (0.0, 0.0, hook_z), (3.6, 2.2, 3.2), bevel_w=0.12)
    add_box(bm_dk, (0.0, 0.0, hook_z + 0.65), (3.72, 2.32, 0.55))
    add_box(bm_dk, (0.0, 0.0, hook_z - 0.65), (3.72, 2.32, 0.55))
    add_cyl(bm_dk, (0.0, 0.0, hook_z - 2.3), 0.55, 0.55, 1.6, segs=16)
    # Forged Twin Ramshorn Heavy Lifting Hooks!
    add_box(bm_dk, (0.0, 0.0, hook_z - 3.3), (3.2, 0.85, 0.95), bevel_w=0.12)
    for sx in (-1.0, 1.0):
        add_beam(bm_dk, Vector((sx * 1.4, 0.0, hook_z - 3.3)), Vector((sx * 2.1, 0.0, hook_z - 2.3)), 0.55, 0.65)
    # Overhead floodlights mounted along underside of bridge crane illuminating rocket top!
    for lx in [-36.0, -14.0, 14.0, 36.0]:
        add_box(bm_led, (lx, 0.0, -0.05), (4.2, 1.4, 0.14))

    return [
        make_obj("crane_Yellow", bm_cy, mats["crane_y"], col, 3.5),
        make_obj("crane_Steel", bm_st, mats["steel"], col, 3.0),
        make_obj("crane_Dark", bm_dk, mats["dark"], col, 3.0),
        make_obj("crane_Grating", bm_gr, mats["grating"], col, 2.0),
        make_obj("crane_Glass", bm_gl, mats["glass"], col, 2.0),
        make_obj("crane_Diag", bm_dg, mats["diag"], col, 1.0),
        make_obj("crane_Amber", bm_am, mats["amber"], col, 0.5),
        make_obj("crane_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 6. Monumental 96m Sealed NASA VAB Inverted-T High-Bay Blast Door
#    Centered at X=0, Z=0..98m, faces -Y (Godot +Z into hangar!)
# ---------------------------------------------------------------------------

def build_highbay_blast_door(mats, col):
    bm_st, bm_dk, bm_sl, bm_ye, bm_am, bm_led = [bmesh.new() for _ in range(6)]

    # Massive Outer Reinforced Steel Portal Piers (framing 42m lower crawler portal + 22m upper tower slot!)
    for sx in (-1.0, 1.0):
        # Lower massive pier columns (|X| = 21..25m, Z = 0..42m)
        add_box(bm_dk, (sx * 23.0, 0.0, 21.0), (4.2, 4.4, 42.0), bevel_w=0.12)
        # Upper tower slot guide jambs (|X| = 11..15m, Z = 38..98m)
        add_box(bm_dk, (sx * 13.0, 0.0, 68.0), (4.0, 4.4, 60.0), bevel_w=0.12)
        # Diagonal portal shoulder knee struts bridging 23m -> 13m at Z = 38..46m
        add_beam(bm_st, Vector((sx * 23.0, -1.2, 41.0)), Vector((sx * 13.0, -1.2, 48.0)), 1.6, 1.8)
        # Yellow safety crash bollards & amber warning strobes along lower portal edge
        add_box(bm_ye, (sx * 20.8, -2.0, 2.0), (0.45, 0.45, 4.0), bevel_w=0.04)
        for za in [6.0, 24.0, 42.0, 68.0, 92.0]:
            add_box(bm_am, (sx * (20.6 if za < 40.0 else 10.6), -2.35, za), (0.55, 0.45, 0.55))

    # Massive Horizontal Portal Header Lintels (at Z = 40m and Z = 98m)
    add_box(bm_dk, (0.0, 0.0, 40.5), (50.0, 4.6, 3.6), bevel_w=0.12)
    add_box(bm_ye, (0.0, -2.35, 39.2), (41.6, 0.14, 0.72))
    add_box(bm_dk, (0.0, 0.0, 98.0), (32.0, 4.8, 4.2), bevel_w=0.12)
    add_box(bm_led, (0.0, -2.42, 97.6), (18.0, 0.12, 0.65))

    # 5 Heavy Stacked Lower Blast Door Leaves (42m wide, Z = 0..38.8m) — 100% SEALED & LIGHT-TIGHT!
    for i in range(5):
        z_mid = 3.85 + i * 7.70
        add_box(bm_sl, (0.0, 0.85, z_mid), (42.4, 1.45, 7.35), bevel_w=0.06)
        add_box(bm_st, (0.0, 0.02, z_mid - 3.65), (42.4, 0.42, 0.48))
        add_box(bm_st, (0.0, 0.05, z_mid), (42.2, 0.28, 0.34))
        # Vertical structural blast door stiffener mullions
        for vx in [-16.0, -8.0, 0.0, 8.0, 16.0]:
            add_box(bm_dk, (vx, 0.05, z_mid), (0.52, 0.46, 7.4))
    # Crisp human-scale yellow hazard threshold strip at bottom of blast door (Z = 0.2..1.35m!)
    add_box(bm_ye, (0.0, 0.02, 0.80), (41.6, 0.18, 1.05))

    # 7 Heavy Stacked Upper Vertical-Lift Tower Leaves (22m wide, Z = 42.2..96.0m) — 100% SEALED!
    for i in range(7):
        z_mid = 46.1 + i * 7.65
        add_box(bm_sl, (0.0, 0.85, z_mid), (22.4, 1.45, 7.30), bevel_w=0.06)
        add_box(bm_st, (0.0, 0.02, z_mid - 3.60), (22.4, 0.40, 0.44))
        for vx in [-7.0, 0.0, 7.0]:
            add_box(bm_dk, (vx, 0.05, z_mid), (0.48, 0.42, 7.35))

    return [
        make_obj("bdoor_Steel", bm_st, mats["steel"], col, 4.0),
        make_obj("bdoor_Dark", bm_dk, mats["dark"], col, 4.0),
        make_obj("bdoor_Slate", bm_sl, mats["slate"], col, 4.0),
        make_obj("bdoor_Yellow", bm_ye, mats["yellow"], col, 2.0),
        make_obj("bdoor_Amber", bm_am, mats["amber"], col, 0.5),
        make_obj("bdoor_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 7. Rear 3-Story Cantilevered Glass Launch Control Gallery & Freight Doors
#    Centered at X=0, faces +Y (Godot -Z into hangar!)
# ---------------------------------------------------------------------------

def build_control_gallery(mats, col):
    bm_st, bm_dk, bm_sl, bm_gr, bm_ye, bm_gl, bm_dg, bm_led = [bmesh.new() for _ in range(8)]

    # Twin Ground-Level Freight Transfer Blast Doors (X = +-16m, Z = 0..13m)
    for sx in (-1.0, 1.0):
        bx = sx * 16.0
        add_box(bm_dk, (bx, 0.0, 6.8), (15.2, 1.8, 13.6), bevel_w=0.08)
        add_box(bm_sl, (bx, 0.35, 6.4), (13.4, 0.8, 12.6), bevel_w=0.04)
        add_box(bm_ye, (bx, 0.92, 0.65), (13.2, 0.14, 0.85))
        add_box(bm_ye, (bx, 0.92, 13.1), (14.6, 0.16, 0.52))
        for ri in range(1, 5):
            add_box(bm_st, (bx, 0.82, ri * 2.5), (13.4, 0.16, 0.24))

    # Elevated 3-Story Cantilevered Mission Control Observation Pod (Z = 16.5..35.5m, width = 54m!)
    add_box(bm_dk, (0.0, 2.8, 26.0), (54.0, 6.4, 18.8), bevel_w=0.14)
    # Recessed illuminated 3-story Launch Control interior bays + crisp multi-screen telemetry walls + warm ceiling strip lights!
    for lv_z in [19.8, 25.8, 31.8]:
        for sx in [-18.0, -9.0, 0.0, 9.0, 18.0]:
            # Glowing cyan panoramic flight-telemetry display console in each bay!
            add_box(bm_dg, (sx, 5.72, lv_z - 0.25), (6.6, 0.16, 2.2))
            # Crisp white control-room ceiling light bar directly above each window bay
            add_box(bm_led, (sx, 5.82, lv_z + 1.85), (5.8, 0.20, 0.26))
        # Structural steel window mullions
        add_box(bm_st, (0.0, 6.12, lv_z - 2.3), (53.6, 0.55, 0.85))
        # Exterior cantilevered observation catwalk balcony + human-scale yellow OSHA railing!
        add_box(bm_gr, (0.0, 7.6, lv_z - 2.2), (52.0, 2.5, 0.26))
        add_box(bm_ye, (0.0, 8.75, lv_z - 1.1), (52.0, 0.10, 0.10))
        add_box(bm_ye, (0.0, 8.75, lv_z - 1.6), (52.0, 0.08, 0.08))
    # Angled Armored Observation Glass Facade
    add_box(bm_gl, (0.0, 6.10, 26.0), (50.0, 0.18, 16.2))
    # Vertical steel mullions + heavy cantilever diagonal knee braces underneath gallery
    for mx in range(-24, 25, 6):
        add_box(bm_dk, (float(mx), 6.18, 26.0), (0.52, 0.52, 18.2))
        if mx in (-24, -12, 0, 12, 24):
            add_beam(bm_st, Vector((float(mx), 0.2, 10.5)), Vector((float(mx), 6.8, 16.8)), 0.55, 0.70)
    # Overhead gallery fascia floodlight bar
    add_box(bm_led, (0.0, 6.45, 35.8), (44.0, 0.25, 0.52))

    return [
        make_obj("ctrl_Steel", bm_st, mats["steel"], col, 3.5),
        make_obj("ctrl_Dark", bm_dk, mats["dark"], col, 3.5),
        make_obj("ctrl_Slate", bm_sl, mats["slate"], col, 3.5),
        make_obj("ctrl_Grating", bm_gr, mats["grating"], col, 2.0),
        make_obj("ctrl_Yellow", bm_ye, mats["yellow"], col, 1.5),
        make_obj("ctrl_Glass", bm_gl, mats["glass"], col, 2.0),
        make_obj("ctrl_Diag", bm_dg, mats["diag"], col, 1.5),
        make_obj("ctrl_LED", bm_led, mats["led"], col, 1.0),
    ]


# ---------------------------------------------------------------------------
# 8-10. Human-Scale Aerospace Ground Support Equipment (GSE) Storytelling Props
# ---------------------------------------------------------------------------

def build_gse_cryo_tank(mats, col):
    bm_wh, bm_st, bm_dk, bm_al, bm_ye, bm_bl = [bmesh.new() for _ in range(6)]
    # 12m horizontal white pressurized LOX/LH2 cryo vessel on twin forged steel saddles!
    add_cyl(bm_wh, (0.0, 0.0, 2.35), 1.55, 1.55, 10.4, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for sx in (-1.0, 1.0):
        bmesh.ops.create_uvsphere(bm_wh, u_segments=24, v_segments=12, radius=1.55,
                                  matrix=Matrix.Translation((sx * 5.2, 0.0, 2.35)) @ Matrix.Diagonal((0.55, 1.0, 1.0, 1.0)))
        add_box(bm_dk, (sx * 3.4, 0.0, 0.72), (0.85, 2.9, 1.44), bevel_w=0.05)
        add_box(bm_ye, (sx * 3.4, 0.0, 0.16), (1.15, 3.2, 0.32), bevel_w=0.03)
    # Brushed-aluminum cryogenic stiffening hoops & top transfer manifold
    for hx in [-3.4, 0.0, 3.4]:
        add_cyl(bm_al, (hx, 0.0, 2.35), 1.60, 1.60, 0.24, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_bl, (0.0, 0.0, 2.35), 1.57, 1.57, 0.75, segs=28, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_al, (5.8, 0.0, 2.35), 0.28, 0.28, 1.2, segs=14, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_box(bm_st, (6.5, 0.0, 1.55), (0.95, 1.6, 2.2), bevel_w=0.04)
    return [
        make_obj("cryo_White", bm_wh, mats["white_iso"], col, 2.5),
        make_obj("cryo_Steel", bm_st, mats["steel"], col, 2.0),
        make_obj("cryo_Dark", bm_dk, mats["dark"], col, 2.0),
        make_obj("cryo_Alu", bm_al, mats["alu"], col, 2.0),
        make_obj("cryo_Yellow", bm_ye, mats["yellow"], col, 1.5),
        make_obj("cryo_Blue", bm_bl, mats["blue"], col, 2.0),
    ]


def build_gse_cradle(mats, col):
    bm_st, bm_dk, bm_gr, bm_ye, bm_rb, bm_led = [bmesh.new() for _ in range(6)]
    # 8.8m Mobile Rocket Maintenance Scaffold Tower (human-scale decks at 2.8m, 5.6m, 8.4m!)
    w, d = 3.2, 4.4
    corners = [(-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)]
    for cx, cy in corners:
        add_box(bm_st, (cx, cy, 4.8), (0.18, 0.18, 9.2))
        add_cyl(bm_rb, (cx, cy, 0.28), 0.28, 0.28, 0.22, segs=14, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    for lv in [2.8, 5.6, 8.4]:
        add_box(bm_gr, (0.0, 0.0, lv), (w, d, 0.14))
        add_box(bm_dk, (0.0, 0.0, lv - 0.12), (w + 0.1, d + 0.1, 0.16))
        # Human-scale 1.05m yellow OSHA railings on all 4 sides
        for sy in (-d * 0.5, d * 0.5):
            add_box(bm_ye, (0.0, sy, lv + 1.02), (w, 0.07, 0.07))
            add_box(bm_ye, (0.0, sy, lv + 0.52), (w, 0.06, 0.06))
        for sx in (-w * 0.5, w * 0.5):
            add_box(bm_ye, (sx, 0.0, lv + 1.02), (0.07, d, 0.07))
            add_box(bm_ye, (sx, 0.0, lv + 0.52), (0.06, d, 0.06))
        # Diagonal stiffening braces below level
        add_beam(bm_st, Vector((-w * 0.5, -d * 0.5, lv - 2.6)), Vector((w * 0.5, -d * 0.5, lv)), 0.09)
        add_beam(bm_st, Vector((w * 0.5, d * 0.5, lv - 2.6)), Vector((-w * 0.5, d * 0.5, lv)), 0.09)
    # Overhead work-lamp arch at top deck
    add_box(bm_dk, (0.0, 0.0, 10.2), (w * 0.8, 0.25, 0.22))
    add_box(bm_led, (0.0, 0.0, 10.05), (w * 0.65, 0.20, 0.10))
    return [
        make_obj("scaf_Steel", bm_st, mats["steel"], col, 2.0),
        make_obj("scaf_Dark", bm_dk, mats["dark"], col, 2.0),
        make_obj("scaf_Grating", bm_gr, mats["grating"], col, 1.5),
        make_obj("scaf_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("scaf_Rubber", bm_rb, mats["rubber"], col, 1.0),
        make_obj("scaf_LED", bm_led, mats["led"], col, 1.0),
    ]


def build_gse_console(mats, col):
    bm_dk, bm_st, bm_rd, bm_bl, bm_ye, bm_dg = [bmesh.new() for _ in range(6)]
    # Human-scale Mobile Flight-Readiness Telemetry Console + Red Tool Chest + Blue N2 Gas Bottles!
    add_box(bm_dk, (0.0, 0.0, 0.58), (2.4, 1.05, 1.05), bevel_w=0.04)
    add_box(bm_st, (0.0, 0.0, 1.12), (2.5, 1.12, 0.08))
    add_box(bm_dk, (0.0, -0.22, 1.65), (2.1, 0.42, 0.96), bevel_w=0.04)
    add_box(bm_dg, (-0.52, 0.01, 1.68), (0.88, 0.05, 0.62))
    add_box(bm_dg, ( 0.52, 0.01, 1.68), (0.88, 0.05, 0.62))
    # Red rolling aerospace tool cabinet beside console
    add_box(bm_rd, (2.15, 0.0, 0.62), (1.35, 0.85, 1.15), bevel_w=0.04)
    add_box(bm_ye, (2.15, 0.44, 0.22), (1.28, 0.04, 0.14))
    # Rack of 3 pressurized blue helium/nitrogen cylinders on left
    add_box(bm_dk, (-1.95, 0.0, 0.08), (1.15, 0.72, 0.16))
    for i in (-1, 0, 1):
        add_cyl(bm_bl, (-1.95 + i * 0.34, 0.0, 0.92), 0.14, 0.14, 1.55, segs=14)
        add_cyl(bm_ye, (-1.95 + i * 0.34, 0.0, 1.74), 0.09, 0.04, 0.18, segs=12)
    return [
        make_obj("gse_Dark", bm_dk, mats["dark"], col, 1.5),
        make_obj("gse_Steel", bm_st, mats["steel"], col, 1.5),
        make_obj("gse_Red", bm_rd, mats["red"], col, 1.2),
        make_obj("gse_Blue", bm_bl, mats["blue"], col, 1.2),
        make_obj("gse_Yellow", bm_ye, mats["yellow"], col, 1.0),
        make_obj("gse_Diag", bm_dg, mats["diag"], col, 0.8),
    ]


# ---------------------------------------------------------------------------
# Export & QA Runner
# ---------------------------------------------------------------------------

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
