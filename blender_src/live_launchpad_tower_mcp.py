#!/usr/bin/env python3
"""
AAA Orbital Launch Complex LC-39A & 16-Story Launch Umbilical Tower (LUT)
Built in Blender 5.3 -> Exports to assets/models/env/env_launchpad.glb

Features:
- Elevated reinforced-concrete octagonal blast apron (R = 26.5m, sloping skirt cleanly into Terra terrain
  right inside SpaceCenter's R = 29.5m safety ring — ZERO grass poke-through!)
- Sloped Crawler-Transporter ramp along -X aligning directly with SpaceCenter's VAB Crawlerway!
- Deep recessed V-shaped Refractory Steel Flame Trench & blast deflector wedge under rocket nozzle (Y = +0.02m)
- Non-overlapping circular blast ring (R = 2.45m), 4 heavy Hold-Down Clamps, 2 armored Tail Service Masts (TSMs),
  and perimeter Water Deluge Sound-Suppression Ring with 8 angled Rainbird deluge nozzles!
- Monumental 16-Story NASA International-Red Launch Umbilical Tower (X = -6.0m, 21.2m steel -> 28.5m spire!)
  with armored exhaust deflector pedestal, 16 slotted steel decks + 0.22m OSHA yellow rails,
  full interior zigzag steel staircases, enclosed dual-elevator shaft with glass cabs & glowing landings,
  exterior vertical LOX/LH2/N2 cryo pipe racks, and tiny 0.34m cleanroom pad engineers!
- 4 INDEPENDENTLY PIVOTED ARTICULATED SWING ARMS (LP_Arm_CrewAccess White Room, LP_Arm_CryoUpper,
  LP_Arm_CryoCore, LP_Arm_CryoBase) positioned at their exact tower hinge axes for smooth liftoff retraction!
- Rooftop Machinery Penthouse, 25-Ton Yellow Slewing Hammerhead Crane, 28.5m Lightning Spire & Red FAA Beacons!
- 4 Corner 26m Tapered Lightning Protection & Stadium Floodlight Towers + Pad Cryo Run-Tanks!
"""

import os
import math
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_GLB = os.path.join(PROJECT_DIR, "assets", "models", "env", "env_launchpad.glb")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_launchpad_tower.blend")

os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)


def clear_scene():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for col in list(bpy.data.collections):
        bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me, do_unlink=True)
    for ma in list(bpy.data.materials):
        bpy.data.materials.remove(ma, do_unlink=True)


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
        "tower_red":  make_slot_mat("LP_TowerRed",         (0.74, 0.14, 0.07), 0.24, 0.40),
        "white":      make_slot_mat("LP_WhiteAero",        (0.88, 0.90, 0.92), 0.14, 0.34),
        "steel":      make_slot_mat("LP_StructuralSteel",  (0.28, 0.32, 0.37), 0.80, 0.42),
        "dark":       make_slot_mat("LP_DarkForgedSteel",  (0.13, 0.15, 0.19), 0.82, 0.46),
        "grating":    make_slot_mat("LP_PlatformGrating",  (0.22, 0.25, 0.29), 0.78, 0.50),
        "yellow":     make_slot_mat("LP_SafetyYellow",     (0.92, 0.64, 0.05), 0.20, 0.36),
        "crane_y":    make_slot_mat("LP_CraneYellow",      (0.90, 0.60, 0.05), 0.26, 0.38),
        "alu":        make_slot_mat("LP_BrushedAluminum",  (0.72, 0.75, 0.80), 0.92, 0.26),
        "concrete":   make_slot_mat("LP_ConcretePad",      (0.56, 0.55, 0.52), 0.04, 0.78),
        "scorch":     make_slot_mat("LP_ScorchedConcrete", (0.20, 0.19, 0.18), 0.06, 0.88),
        "glass":      make_slot_mat("LP_IndustrialGlass",  (0.24, 0.48, 0.72), 0.20, 0.08, alpha=0.32),
        "rubber":     make_slot_mat("LP_IndustrialRubber", (0.06, 0.06, 0.07), 0.04, 0.86),
        "pipe_blue":  make_slot_mat("LP_PipeBlue",         (0.14, 0.42, 0.72), 0.26, 0.36),
        "red_beacon": make_slot_mat("LP_WarningRed",       (1.00, 0.10, 0.05), 0.00, 0.14, (1.0, 0.10, 0.05), 6.5),
        "led":        make_slot_mat("LP_WorkLED",          (0.98, 0.96, 0.90), 0.00, 0.14, (0.98, 0.96, 0.90), 4.2),
        "diag":       make_slot_mat("LP_DiagCyan",         (0.16, 0.84, 1.00), 0.00, 0.14, (0.16, 0.84, 1.00), 3.6),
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


def make_multi_mat_obj(name: str, bms_by_key: dict, mats: dict, col: bpy.types.Collection,
                       location=(0.0, 0.0, 0.0), uv_scales: dict = None,
                       smooth_angle_deg: float = 32.0) -> bpy.types.Object:
    """Combines multiple per-material BMeshes into one clean multi-material mesh object at `location`."""
    uv_scales = uv_scales or {}
    merged_bm = bmesh.new()
    mat_list = []
    uv_dst = merged_bm.loops.layers.uv.verify()

    for key, src_bm in bms_by_key.items():
        if len(src_bm.faces) == 0:
            src_bm.free()
            continue
        mat_idx = len(mat_list)
        mat_list.append(mats[key])
        bmesh.ops.recalc_face_normals(src_bm, faces=src_bm.faces)
        project_box_uvs(src_bm, scale=uv_scales.get(key, 1.6))
        bmesh.ops.triangulate(src_bm, faces=src_bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")

        uv_src = src_bm.loops.layers.uv.verify()
        vmap = {}
        for v in src_bm.verts:
            vmap[v.index] = merged_bm.verts.new(v.co)
        src_bm.verts.ensure_lookup_table()
        for f in src_bm.faces:
            try:
                nf = merged_bm.faces.new([vmap[v.index] for v in f.verts])
                nf.material_index = mat_idx
                nf.smooth = True
                for lp_s, lp_d in zip(f.loops, nf.loops):
                    lp_d[uv_dst].uv = lp_s[uv_src].uv
            except ValueError:
                pass
        src_bm.free()

    thresh = math.radians(smooth_angle_deg)
    for e in merged_bm.edges:
        if len(e.link_faces) == 2:
            e.smooth = e.calc_face_angle(0.0) <= thresh
        else:
            e.smooth = False

    mesh = bpy.data.meshes.new(name)
    merged_bm.to_mesh(mesh)
    merged_bm.free()
    for m in mat_list:
        mesh.materials.append(m)

    ob = bpy.data.objects.new(name, mesh)
    ob.location = Vector(location)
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
            segs: int = 20, rot_euler=(0.0, 0.0, 0.0)):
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
    """Tiny 0.34m cleanroom pad technician (exact 1:5.15 Saturn-V human scale matching VAB!)."""
    px, py, pz = pos
    ca, sa = math.cos(yaw_rad), math.sin(yaw_rad)

    def xf(lx, ly, lz):
        return (px + lx * ca - ly * sa, py + lx * sa + ly * ca, pz + lz)

    for sx in (-0.022, 0.022):
        add_box(bm_dk, xf(sx, 0.008, 0.018), (0.028, 0.048, 0.036), (0.0, 0.0, yaw_rad))
        add_cyl(bm_wh, xf(sx, 0.0, 0.102), 0.017, 0.018, 0.132, segs=8)
    add_box(bm_wh, xf(0.0, 0.0, 0.216), (0.088, 0.048, 0.104), (0.0, 0.0, yaw_rad))
    add_box(bm_ye, xf(0.0, 0.0, 0.220), (0.092, 0.053, 0.076), (0.0, 0.0, yaw_rad))
    add_cyl(bm_wh, xf(-0.056, 0.004, 0.205), 0.013, 0.012, 0.095, segs=8, rot_euler=(0.12, 0.0, yaw_rad))
    if pose == 1:
        add_cyl(bm_wh, xf(0.056, 0.032, 0.242), 0.012, 0.012, 0.090, segs=8, rot_euler=(-0.85, 0.0, yaw_rad))
    else:
        add_cyl(bm_wh, xf(0.056, 0.004, 0.205), 0.013, 0.012, 0.095, segs=8, rot_euler=(0.10, 0.0, yaw_rad))
    add_cyl(bm_dk, xf(0.0, 0.0, 0.278), 0.013, 0.013, 0.022, segs=8)
    add_cyl(bm_wh, xf(0.0, 0.0, 0.304), 0.024, 0.025, 0.038, segs=10)
    add_cyl(bm_ye, xf(0.0, 0.0, 0.328), 0.030, 0.022, 0.022, segs=10)


# ---------------------------------------------------------------------------
# 1. LC-39A Octagonal Concrete Launch Apron, Flame Trench, MLP Deck,
#    Hold-Down Clamps, Tail Service Masts & Water Deluge Ring!
#    (Rocket bottom nozzle rests cleanly at Z = +0.04m above origin (0,0,0)!)
# ---------------------------------------------------------------------------

def build_pad_base(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # A. Heavy Reinforced-Concrete Octagonal Launch Apron (R = 26.8m top -> 28.8m beveled skirt into Terra grass!)
    #    Top surface sits at Z = +0.04m (well above curved grass!) with clean central flame-trench cutout!
    #    Built as 2 concrete wings flanking the central trench (X = +-13.8m) + 2 end slabs (Y = +-16.0m) + outer octagonal skirt!
    add_ring(bms["concrete"], 26.8, 12.2, -1.10, 0.04, segs=16, bevel=0.08)
    # Sloped outer concrete berm skirt merging cleanly into Terra's curved terrain out to R = 28.8m!
    add_cyl(bms["concrete"], (0.0, 0.0, -0.68), 28.8, 26.8, 1.38, segs=16)

    # Inner concrete blast deck surrounding the recessed flame trench (runs along X so it stays 100% clear of the Y=+6.0m Tower!)
    add_box(bms["concrete"], (0.0, -7.55, -0.53), (25.0, 10.9, 1.14), bevel_w=0.04)
    add_box(bms["concrete"], (0.0,  7.55, -0.53), (25.0, 10.9, 1.14), bevel_w=0.04)
    # Clean sloped flame-trench concrete exhaust ramps at +-X (rising smoothly from trench floor Z=-2.4m up to pad Z=+0.02m!)
    add_box(bms["scorch"], ( 9.2, 0.0, -1.10), (6.2, 4.1, 0.35), rot_euler=(0.0, math.radians(-22.0), 0.0), bevel_w=0.03)
    add_box(bms["scorch"], (-9.2, 0.0, -1.10), (6.2, 4.1, 0.35), rot_euler=(0.0, math.radians( 22.0), 0.0), bevel_w=0.03)
    # Flush concrete bridge caps behind the exhaust ramps out to the outer ring
    add_box(bms["concrete"], ( 14.2, 0.0, -0.53), (4.6, 4.4, 1.14), bevel_w=0.03)
    add_box(bms["concrete"], (-14.2, 0.0, -0.53), (4.6, 4.4, 1.14), bevel_w=0.03)

    # Deep V-shaped Flame Trench Pit (X: -7.5 .. +7.5m, Y: -2.1 .. +2.1m, floor at Z = -2.4m!)
    add_box(bms["scorch"], (0.0, 0.0, -2.55), (17.0, 4.6, 0.32))
    # Twin refractory steel flame-deflector wedges directing rocket exhaust out along +-X!
    add_box(bms["dark"], (-1.1, 0.0, -1.55), (3.2, 3.8, 0.38), rot_euler=(0.0, math.radians(-32.0), 0.0), bevel_w=0.04)
    add_box(bms["dark"], ( 1.1, 0.0, -1.55), (3.2, 3.8, 0.38), rot_euler=(0.0, math.radians( 32.0), 0.0), bevel_w=0.04)
    add_box(bms["steel"], (0.0, 0.0, -0.78), (0.55, 3.85, 0.35), bevel_w=0.05)  # sharp central ridge cap!
    # Scorched refractory concrete trench side walls
    for sy in (-1.0, 1.0):
        add_box(bms["scorch"], (0.0, sy * 2.15, -1.25), (16.5, 0.35, 2.50))

    # B. Heavy Crawler-Transporter Approach Ramp along -X (aligns straight onto SpaceCenter's VAB Crawlerway!)
    add_box(bms["concrete"], (-21.0, 0.0, -0.52), (14.5, 13.5, 1.12), bevel_w=0.05)
    for sy in (-3.2, 3.2):
        add_box(bms["scorch"], (-19.5, sy, 0.045), (17.5, 2.2, 0.03))  # dark crawler tread lanes
        add_box(bms["yellow"], (-19.5, sy + (1.22 if sy > 0 else -1.22), 0.055), (17.5, 0.16, 0.02))

    # C. Elevated Mobile Launcher Platform (MLP) Steel Deck & Non-Overlapping Circular Launch Blast Ring!
    #    Strict non-overlapping concentric rings at Z <= +0.025m under nozzle -> ZERO z-fighting!
    add_ring(bms["dark"],    3.42, 2.86, -0.10, 0.085, segs=64, bevel=0.015)
    add_ring(bms["yellow"],  2.84, 2.66, -0.08, 0.075, segs=64, bevel=0.008)
    add_ring(bms["steel"],   2.64, 1.88, -0.12, 0.035, segs=64, bevel=0.008)
    add_ring(bms["dark"],    1.86, 1.74, -0.60, 0.055, segs=48, bevel=0.008)
    add_ring(bms["yellow"],  1.72, 1.62, -0.08, 0.065, segs=48, bevel=0.006)
    # Recessed blast-pit cross-girders + central rocket alignment bullseye hub (below nozzle at Z = +0.01m!)
    add_box(bms["dark"],  (0.0, 0.0, -0.12), (3.30, 0.18, 0.09))
    add_box(bms["dark"],  (0.0, 0.0, -0.17), (0.18, 3.30, 0.09))
    add_cyl(bms["steel"], (0.0, 0.0, -0.03), 0.72, 0.70, 0.075, segs=36)
    add_ring(bms["yellow"], 0.80, 0.74, -0.05, 0.025, segs=36, bevel=0.004)
    # 16 radial steel deck ribs + perimeter hazard curb lamps
    for i in range(16):
        a = i * (2.0 * math.pi / 16.0)
        ca, sa = math.cos(a), math.sin(a)
        add_box(bms["dark"], (ca * 2.26, sa * 2.26, 0.045), (0.72, 0.07, 0.022), rot_euler=(0, 0, a))
        add_box(bms["led"],  (ca * 3.16, sa * 3.16, 0.105), (0.14, 0.08, 0.025), rot_euler=(0, 0, a))

    # D. 4 Heavy Industrial Hold-Down Clamps (at R = 2.75m, +-45 deg — clears wide 2.6m core + boosters!)
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        ca, sa = math.cos(a), math.sin(a)
        cx, cy = ca * 2.85, sa * 2.85
        add_box(bms["dark"],   (cx, cy, 0.36), (0.56, 0.52, 0.62), rot_euler=(0, 0, a), bevel_w=0.025)
        add_box(bms["steel"],  (cx - ca * 0.24, cy - sa * 0.24, 0.66), (0.34, 0.28, 0.26), rot_euler=(0, 0, a), bevel_w=0.02)
        add_box(bms["yellow"], (cx, cy, 0.70), (0.48, 0.44, 0.06), rot_euler=(0, 0, a), bevel_w=0.008)
        # Hydraulic recoil cylinder behind clamp
        add_cyl(bms["alu"],    (cx + ca * 0.34, cy + sa * 0.34, 0.38), 0.065, 0.065, 0.56, segs=12, rot_euler=(0, 0.35, a))

    # E. 2 Iconic NASA Tail Service Masts (TSMs) — armored angled cryo umbilical hoods flanking the pad (+Y tower side)!
    for sx in (-1.0, 1.0):
        tx, ty = sx * 3.55, 2.35
        add_box(bms["white"],  (tx, ty, 0.92), (0.88, 1.05, 1.75), bevel_w=0.04)
        add_box(bms["dark"],   (tx, ty - 0.50, 1.05), (0.76, 0.18, 1.48), bevel_w=0.02)
        add_box(bms["yellow"], (tx, ty, 0.14), (0.94, 1.12, 0.18), bevel_w=0.015)
        add_box(bms["steel"],  (tx, ty + 0.12, 1.88), (0.74, 0.90, 0.22), bevel_w=0.02)
        add_cyl(bms["alu"],       (tx, ty + 0.65, 0.52), 0.11, 0.11, 0.85, segs=12, rot_euler=(math.pi * 0.5, 0, 0))
        add_cyl(bms["pipe_blue"], (tx + sx * 0.24, ty + 0.65, 0.52), 0.075, 0.075, 0.85, segs=10, rot_euler=(math.pi * 0.5, 0, 0))

    # F. Water Deluge Sound-Suppression Ring Manifold + 8 Angled "Rainbird" High-Volume Deluge Nozzles!
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0) + math.pi / 8.0
        a2 = (i + 1) * (2.0 * math.pi / 8.0) + math.pi / 8.0
        r_pipe = 3.78
        p0 = Vector((math.cos(a) * r_pipe, math.sin(a) * r_pipe, 0.22))
        p1 = Vector((math.cos(a2) * r_pipe, math.sin(a2) * r_pipe, 0.22))
        add_beam(bms["white"], p0, p1, 0.18, 0.18)
        # Rainbird riser nozzle aimed inward at blast pit
        ca, sa = math.cos(a), math.sin(a)
        add_cyl(bms["white"], (ca * r_pipe, sa * r_pipe, 0.52), 0.11, 0.085, 0.64, segs=12)
        add_cyl(bms["alu"],   (ca * (r_pipe - 0.22), sa * (r_pipe - 0.22), 0.78), 0.065, 0.095, 0.42, segs=12,
                rot_euler=(0.0, math.radians(-58.0), a))

    # G. Concrete Apron Perimeter Yellow Safety Curbs, Blast Wall & Pad Cryo LOX/LH2 Run-Tanks (behind +Y tower!)
    for sx in (-1.0, 1.0):
        add_box(bms["yellow"], (sx * 12.6,  12.4, 0.14), (10.5, 0.28, 0.20), bevel_w=0.02)
        add_box(bms["yellow"], (sx * 12.6, -12.4, 0.14), (10.5, 0.28, 0.20), bevel_w=0.02)
    # 2 Large White Cryogenic Propellant Run-Tanks + Concrete Blast Wall tucked cleanly behind the +Y tower!
    add_box(bms["concrete"], (7.8, 12.8, 1.15), (8.6, 0.85, 2.25), bevel_w=0.05)
    for ti, tx_r in enumerate([5.8, 9.6]):
        add_cyl(bms["white"], (tx_r, 16.4, 1.65), 1.02, 1.02, 4.8, segs=24, rot_euler=(math.pi * 0.5, 0.0, 0.0))
        for ey in (-2.4, 2.4):
            bmesh.ops.create_uvsphere(bms["white"], u_segments=20, v_segments=10, radius=1.02,
                                      matrix=Matrix.Translation((tx_r, 16.4 + ey, 1.65)) @ Matrix.Diagonal((1.0, 0.55, 1.0, 1.0)))
        for sy in (-1.5, 1.5):
            add_box(bms["dark"], (tx_r, 16.4 + sy, 0.55), (1.80, 0.40, 1.05), bevel_w=0.03)
        add_cyl(bms["pipe_blue"] if ti == 0 else bms["yellow"], (tx_r, 16.4, 1.65), 1.04, 1.04, 0.34, segs=24,
                rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Clean cryo supply pipelines connecting run-tanks directly into the +Y tower's rear (+Y) cryo pipe rack!
    add_box(bms["white"],     (4.0, 10.6, 0.22), (8.0, 0.24, 0.24))
    add_box(bms["pipe_blue"], (4.2, 10.9, 0.20), (8.4, 0.16, 0.16))
    add_box(bms["white"],     (0.15, 9.2, 0.22), (0.24, 3.0, 0.24))
    add_box(bms["pipe_blue"], (0.45, 9.3, 0.20), (0.16, 3.2, 0.16))

    # H. Tiny 0.34m Pad Telemetry Crew on Sunlit Front-Left Apron (instant Saturn-V 110m scale!)
    add_engineer(bms["white"], bms["yellow"], bms["dark"], (-4.2, -3.8, 0.04), yaw_rad=-0.7, pose=1)
    add_engineer(bms["white"], bms["yellow"], bms["dark"], (-3.7, -4.2, 0.04), yaw_rad=-0.3, pose=0)
    add_box(bms["dark"], (-4.55, -4.15, 0.20), (0.48, 0.26, 0.32), bevel_w=0.015)
    add_box(bms["diag"], (-4.55, -4.01, 0.26), (0.36, 0.02, 0.14))

    return make_multi_mat_obj("LP_PadBase", bms, mats, col, location=(0.0, 0.0, 0.0),
                              uv_scales={"concrete": 4.0, "scorch": 3.5, "steel": 2.0})


# ---------------------------------------------------------------------------
# 2. Monumental 16-Story NASA International-Red Launch Umbilical Tower (LUT)
#    Centered at Blender (-6.0, 0.0, 0.0) -> Godot (-6.0, Y, 0.0)!
#    Inner steel face at X = -4.40m (100% clear of widest 2.6m core + boosters!)
#    Height: 21.2m main 16-story steel lattice + 2.6m Hammerhead Crane + 28.5m Lightning Spire!
# ---------------------------------------------------------------------------

def build_umbilical_tower(mats, col):
    bms = {k: bmesh.new() for k in mats}
    tx, ty = -6.0, 0.0
    tw_x, tw_y = 3.20, 3.20   # X: -7.60 .. -4.40m, Y: -1.60 .. +1.60m
    hx, hy = tw_x * 0.5, tw_y * 0.5
    base_h = 1.40
    levels = 15
    lv_h = 1.12
    top_z = base_h + levels * lv_h  # 1.40 + 16.80 = 18.20m -> Hammerhead Crane at 19.6m, Lightning Spire peaks at 24.4m!

    corners = [
        (tx - hx, ty - hy),
        (tx + hx, ty - hy),
        (tx + hx, ty + hy),
        (tx - hx, ty + hy),
    ]

    # A. Heavy Armored Concrete & Blast-Deflector Tower Base Pedestal (Z = 0.0 .. 1.60m)
    add_box(bms["concrete"], (tx, ty, base_h * 0.5), (tw_x + 0.55, tw_y + 0.55, base_h), bevel_w=0.06)
    # Angled heavy forged-steel exhaust heat-deflector plate on rocket-facing +X base wall!
    add_box(bms["dark"], (tx + hx + 0.28, ty, base_h * 0.48), (0.24, tw_y + 0.35, base_h * 1.05),
            rot_euler=(0.0, math.radians(-14.0), 0.0), bevel_w=0.03)
    add_box(bms["yellow"], (tx, ty, 0.16), (tw_x + 0.62, tw_y + 0.62, 0.22), bevel_w=0.015)
    # Armored substation blast doors & electrical cabinets on rear (-X) & side faces
    add_box(bms["steel"], (tx - hx - 0.32, ty, 0.72), (0.14, 1.15, 1.10), bevel_w=0.02)
    add_box(bms["led"],   (tx - hx - 0.38, ty, 1.36), (0.06, 0.55, 0.08))
    add_box(bms["dark"],  (tx, ty - hy - 0.36, 0.68), (1.30, 0.28, 0.92), bevel_w=0.02)
    add_box(bms["diag"],  (tx, ty - hy - 0.51, 0.80), (0.72, 0.03, 0.28))

    # B. 4 Massive Corner H-Beam Steel Super-Columns (NASA International Red + dark bolted gusset plates!)
    for cx, cy in corners:
        add_box(bms["tower_red"], (cx, cy, base_h + (top_z - base_h) * 0.5), (0.24, 0.24, top_z - base_h), bevel_w=0.018)
        add_box(bms["dark"],      (cx, cy, base_h + (top_z - base_h) * 0.5), (0.29, 0.09, top_z - base_h))
        add_box(bms["dark"],      (cx, cy, base_h + 0.08), (0.44, 0.44, 0.16), bevel_w=0.02)  # anchor flange

    # C. Enclosed Central Dual-Elevator Core Shaft (running Z = 1.60 .. 21.12m, offset cleanly to -X side of tower!)
    ex, ey = tx - 0.62, ty - 0.05
    ew, ed = 1.12, 1.18
    add_box(bms["steel"], (ex, ey, base_h + (top_z - base_h) * 0.5), (ew, ed, top_z - base_h), bevel_w=0.02)
    # Armored corner ribs along elevator shaft
    for sx in (-ew * 0.5, ew * 0.5):
        for sy in (-ed * 0.5, ed * 0.5):
            add_box(bms["dark"], (ex + sx, ey + sy, base_h + (top_z - base_h) * 0.5), (0.10, 0.10, top_z - base_h))

    # D. 16 Stacked High-Frequency Structural Truss Stories + Grating Decks + 0.22m Yellow OSHA Rails + Zigzag Stairs!
    for lv in range(levels):
        z0 = base_h + lv * lv_h
        z1 = z0 + lv_h
        # Iconic Saturn-V NASA Red primary trusses with crisp White/Red aviation warning stripes near top (lv 12, 14)!
        is_white_band = (lv in (12, 14))
        brace_mat = "white" if is_white_band else "tower_red"

        # Slotted steel deck grating + dark perimeter fascia girder
        add_box(bms["grating"], (tx, ty, z1 - 0.03), (tw_x + 0.18, tw_y + 0.18, 0.06))
        add_box(bms["dark"],    (tx, ty, z1 - 0.10), (tw_x + 0.24, tw_y + 0.24, 0.10), bevel_w=0.01)

        # Ultra-fine 0.22m Saturn-V OSHA Yellow Double Handrails around all 4 deck edges!
        rw_x, rw_y = hx + 0.09, hy + 0.09
        for sy in (-rw_y, rw_y):
            add_box(bms["yellow"], (tx, ty + sy, z1 + 0.22), (tw_x + 0.18, 0.022, 0.022))
            add_box(bms["yellow"], (tx, ty + sy, z1 + 0.11), (tw_x + 0.18, 0.018, 0.018))
        for sx in (-rw_x, rw_x):
            add_box(bms["yellow"], (tx + sx, ty, z1 + 0.22), (0.022, tw_y + 0.18, 0.022))
            add_box(bms["yellow"], (tx + sx, ty, z1 + 0.11), (0.018, tw_y + 0.18, 0.018))
        # Corner bolted gusset brackets & handrail stanchions
        for cx, cy in corners:
            add_box(bms["dark"], (cx, cy, z1 - 0.08), (0.34, 0.34, 0.14))

        # Full X-Bracing on all 4 exterior faces (crisp industrial truss silhouette against Terra sky!)
        for ci in range(4):
            c0, c1 = corners[ci], corners[(ci + 1) % 4]
            p00, p10 = Vector((c0[0], c0[1], z0)), Vector((c1[0], c1[1], z0))
            p01, p11 = Vector((c0[0], c0[1], z1)), Vector((c1[0], c1[1], z1))
            add_beam(bms[brace_mat], p00, p11, 0.078)
            add_beam(bms[brace_mat], p10, p01, 0.078)
            # Horizontal mid-story tie-beam
            add_beam(bms["tower_red"], p00, p10, 0.105)

        # Interior Zigzag Steel Staircase on the +X half of the tower (clearly visible through the red truss!)
        st_x = tx + 0.72
        if lv % 2 == 0:
            s_p0, s_p1 = Vector((st_x, ty - 1.15, z0)), Vector((st_x, ty + 1.15, z1))
        else:
            s_p0, s_p1 = Vector((st_x, ty + 1.15, z0)), Vector((st_x, ty - 1.15, z1))
        add_beam(bms["steel"], s_p0, s_p1, 0.42, 0.06)
        add_beam(bms["yellow"], s_p0 + Vector((0.20, 0, 0.22)), s_p1 + Vector((0.20, 0, 0.22)), 0.02, 0.02)

        # Elevator shaft panoramic glass observation window + glowing floor landing strip every 2nd deck
        if lv % 2 == 0:
            add_box(bms["glass"], (ex + ew * 0.5 + 0.02, ey, z0 + lv_h * 0.52), (0.04, 0.68, 0.74))
            add_box(bms["glass"], (ex, ey - ed * 0.5 - 0.02, z0 + lv_h * 0.52), (0.68, 0.04, 0.74))
            add_box(bms["diag"],  (ex + ew * 0.5 + 0.03, ey, z0 + lv_h * 0.88), (0.03, 0.36, 0.07))
            # Under-deck crisp LED work-light bar facing the rocket (+X)
            add_box(bms["led"], (tx + hx - 0.08, ty, z1 - 0.14), (0.08, 1.35, 0.04))

        # Mid-tower red FAA corner obstruction beacons (lv 7 and top lv 14)
        if lv in (7, 14):
            for cx, cy in corners:
                ox = 0.22 if cx > tx else -0.22
                oy = 0.22 if cy > ty else -0.22
                add_box(bms["dark"],       (cx + ox, cy + oy, z1 + 0.12), (0.12, 0.12, 0.18))
                add_cyl(bms["red_beacon"], (cx + ox, cy + oy, z1 + 0.28), 0.065, 0.055, 0.14, segs=12)

    # E. Vertical Exterior Cryogenic Propellant & High-Pressure Gas Pipe Racks along rear (-X) & side (+Y)
    pipe_h = top_z - 0.2
    # Main insulated white LOX & LH2 risers
    add_cyl(bms["white"],     (tx - hx - 0.24, ty - 0.65, pipe_h * 0.5), 0.13, 0.13, pipe_h, segs=14)
    add_cyl(bms["white"],     (tx - hx - 0.24, ty - 0.30, pipe_h * 0.5), 0.11, 0.11, pipe_h, segs=14)
    # Brushed-aluminum high-pressure Helium & Blue Nitrogen purge lines
    add_cyl(bms["alu"],       (tx - hx - 0.24, ty + 0.08, pipe_h * 0.5), 0.085, 0.085, pipe_h, segs=12)
    add_cyl(bms["pipe_blue"], (tx - hx - 0.24, ty + 0.38, pipe_h * 0.5), 0.080, 0.080, pipe_h, segs=12)
    # Yellow power/telemetry cable tray + Red water deluge riser
    add_box(bms["yellow"],    (tx - hx - 0.22, ty + 0.72, pipe_h * 0.5), (0.16, 0.24, pipe_h))
    add_cyl(bms["tower_red"], (tx - hx - 0.24, ty + 1.05, pipe_h * 0.5), 0.10, 0.10, pipe_h, segs=12)
    # Pipe clamp brackets every 2nd deck
    for lv in range(0, levels, 2):
        zb = base_h + lv * lv_h + 0.45
        add_box(bms["dark"], (tx - hx - 0.22, ty + 0.18, zb), (0.34, 2.15, 0.10))

    # F. Vertical Crew-Access Arm Guide Rail Track along rocket-facing corner column (lets White Room slide to ANY rocket height!)
    add_box(bms["steel"], (tx + hx + 0.06, ty - 1.05, 9.8), (0.16, 0.24, 16.2))
    add_box(bms["dark"],  (tx + hx + 0.06, ty + 1.05, 9.2), (0.16, 0.24, 14.8))

    # G. Rooftop Machinery Penthouse (Z = 21.12 .. 22.35m) + S-Band Telemetry Dish + Parapet Railings!
    add_box(bms["steel"],  (tx - 0.20, ty, top_z + 0.62), (2.55, 2.60, 1.24), bevel_w=0.04)
    add_box(bms["white"],  (tx + 1.08, ty, top_z + 0.62), (0.08, 2.10, 0.85))  # white clean fascia
    add_box(bms["dark"],   (tx - 0.20, ty, top_z + 1.28), (2.75, 2.78, 0.12), bevel_w=0.02)
    # Small S-band parabolic telemetry dish on rooftop edge
    add_cyl(bms["white"],  (tx + 1.22, ty + 1.15, top_z + 1.55), 0.36, 0.06, 0.22, segs=16, rot_euler=(0.3, 0.9, 0.4))
    add_cyl(bms["dark"],   (tx + 1.12, ty + 1.15, top_z + 1.38), 0.05, 0.05, 0.30, segs=10)

    # H. Iconic 25-Ton Yellow NASA Hammerhead Rooftop Crane (Z = 22.35 .. 24.3m, extending +X toward rocket!)
    cr_z = top_z + 1.35
    # Turret pedestal & slewing ring
    add_cyl(bms["dark"],    (tx + 0.25, ty, cr_z + 0.28), 0.58, 0.64, 0.56, segs=20)
    add_box(bms["crane_y"], (tx + 0.25, ty, cr_z + 0.86), (1.35, 1.18, 0.68), bevel_w=0.03)
    add_box(bms["glass"],   (tx + 0.78, ty - 0.56, cr_z + 0.84), (0.58, 0.28, 0.44))  # operator glass cab!
    # Concrete counterweight tail (-X)
    add_box(bms["concrete"], (tx - 1.55, ty, cr_z + 0.96), (1.25, 1.12, 0.78), bevel_w=0.04)
    add_box(bms["crane_y"],  (tx - 0.95, ty, cr_z + 0.96), (2.45, 0.95, 0.36), bevel_w=0.02)
    # Tapered Yellow Lattice Crane Jib Boom extending +4.6m toward rocket (+X)!
    jib_x0, jib_x1 = tx + 0.25, tx + 4.85
    jib_z0, jib_z1 = cr_z + 0.95, cr_z + 1.65
    for sy in (-0.36, 0.36):
        add_beam(bms["crane_y"], Vector((jib_x0, ty + sy, jib_z0)), Vector((jib_x1, ty + sy, jib_z0 + 0.25)), 0.085)
    add_beam(bms["crane_y"], Vector((jib_x0, ty, jib_z1)), Vector((jib_x1, ty, jib_z0 + 0.48)), 0.095)
    # Jib diagonal lattice lacing (8 bays!)
    n_jib = 8
    for jb in range(n_jib):
        t0, t1 = jb / float(n_jib), (jb + 1) / float(n_jib)
        xa, xb = jib_x0 + (jib_x1 - jib_x0) * t0, jib_x0 + (jib_x1 - jib_x0) * t1
        za_b, zb_b = jib_z0 + 0.25 * t0, jib_z0 + 0.25 * t1
        za_t, zb_t = jib_z1 + (jib_z0 + 0.48 - jib_z1) * t0, jib_z1 + (jib_z0 + 0.48 - jib_z1) * t1
        for sy in (-0.36, 0.36):
            add_beam(bms["crane_y"], Vector((xa, ty + sy, za_b)), Vector((xa, ty, za_t)), 0.05)
            add_beam(bms["crane_y"], Vector((xa, ty + sy, za_b)), Vector((xb, ty, zb_t)), 0.045)
        add_beam(bms["dark"], Vector((xa, ty - 0.36, za_b)), Vector((xa, ty + 0.36, za_b)), 0.045)
    # Crane A-frame mast + guy cables + hanging hoist hook block!
    add_beam(bms["crane_y"], Vector((tx + 0.25, ty - 0.42, jib_z1)), Vector((tx + 0.25, ty, cr_z + 2.35)), 0.09)
    add_beam(bms["crane_y"], Vector((tx + 0.25, ty + 0.42, jib_z1)), Vector((tx + 0.25, ty, cr_z + 2.35)), 0.09)
    add_beam(bms["steel"],   Vector((tx + 0.25, ty, cr_z + 2.32)), Vector((jib_x1 - 0.2, ty, jib_z0 + 0.48)), 0.032)
    add_beam(bms["steel"],   Vector((tx + 0.25, ty, cr_z + 2.32)), Vector((tx - 1.85, ty, cr_z + 1.32)), 0.036)
    # Traveling trolley & striped hook block parked cleanly at X = tx + 3.0m
    hk_x = tx + 3.05
    add_box(bms["dark"],    (hk_x, ty, jib_z0 + 0.06), (0.52, 0.56, 0.22), bevel_w=0.015)
    add_cyl(bms["steel"],   (hk_x, ty - 0.12, jib_z0 - 0.72), 0.018, 0.018, 1.45, segs=6)
    add_cyl(bms["steel"],   (hk_x, ty + 0.12, jib_z0 - 0.72), 0.018, 0.018, 1.45, segs=6)
    add_box(bms["crane_y"], (hk_x, ty, jib_z0 - 1.50), (0.34, 0.26, 0.34), bevel_w=0.02)
    add_box(bms["dark"],    (hk_x, ty, jib_z0 - 1.50), (0.36, 0.28, 0.08))
    add_cyl(bms["dark"],    (hk_x, ty, jib_z0 - 1.80), 0.06, 0.06, 0.26, segs=10)

    # I. Soaring Tapered Lattice Lightning Arrestor Mast (Z = 19.4 .. 24.6m) + Glowing Red FAA Strobe Beacon!
    sp_x, sp_y = tx - 1.15, ty + 0.95
    sp_z0, sp_z1 = top_z + 1.20, top_z + 5.10
    sp_segs = 6
    for s in range(sp_segs):
        t0, t1 = s / float(sp_segs), (s + 1) / float(sp_segs)
        r0, r1 = 0.32 * (1.0 - 0.72 * t0), 0.32 * (1.0 - 0.72 * t1)
        za, zb = sp_z0 + (sp_z1 - sp_z0) * t0, sp_z0 + (sp_z1 - sp_z0) * t1
        m_k = "white" if s % 2 == 1 else "tower_red"
        c_a = [(sp_x + math.cos(k * 2.0944) * r0, sp_y + math.sin(k * 2.0944) * r0) for k in range(3)]
        c_b = [(sp_x + math.cos(k * 2.0944) * r1, sp_y + math.sin(k * 2.0944) * r1) for k in range(3)]
        for k in range(3):
            add_beam(bms[m_k], Vector((c_a[k][0], c_a[k][1], za)), Vector((c_b[k][0], c_b[k][1], zb)), 0.045)
            add_beam(bms[m_k], Vector((c_a[k][0], c_a[k][1], za)), Vector((c_b[(k + 1) % 3][0], c_b[(k + 1) % 3][1], zb)), 0.028)
            add_beam(bms["steel"], Vector((c_b[k][0], c_b[k][1], zb)), Vector((c_b[(k + 1) % 3][0], c_b[(k + 1) % 3][1], zb)), 0.028)
    # Fiberglass lightning rod + red FAA obstruction strobe orb at Z = 28.6m!
    add_cyl(bms["alu"],        (sp_x, sp_y, sp_z1 + 0.65), 0.045, 0.014, 1.35, segs=10)
    add_cyl(bms["red_beacon"], (sp_x, sp_y, sp_z1 + 1.38), 0.11, 0.09, 0.22, segs=14)

    # J. Tiny 0.34m Engineers standing on Deck 01 & Deck 09 behind the yellow OSHA railings!
    add_engineer(bms["white"], bms["yellow"], bms["dark"], (tx + hx - 0.32, ty + 0.40, base_h + lv_h), yaw_rad=-1.4, pose=1)
    add_engineer(bms["white"], bms["yellow"], bms["dark"], (tx + hx - 0.32, ty - 0.35, base_h + 9 * lv_h), yaw_rad=-1.6, pose=0)

    return make_multi_mat_obj("LP_TowerMain", bms, mats, col, location=(0.0, 0.0, 0.0),
                              uv_scales={"tower_red": 1.6, "steel": 1.6, "grating": 0.9, "concrete": 2.4})


# ---------------------------------------------------------------------------
# 3. 4 INDEPENDENTLY PIVOTED ARTICULATED SWING ARMS
#    Each arm is built in LOCAL coordinates with its hinge axis at (0, 0, 0)
#    extending along +X toward the rocket! Godot rotates `rotation.y` smoothly at launch!
# ---------------------------------------------------------------------------

def build_crew_access_arm(mats, col):
    """Iconic NASA White Room Crew Access Arm — hinge at Blender (-4.40, -1.05, 12.60) -> Godot (-4.40, 12.60, +1.05)."""
    bms = {k: bmesh.new() for k in mats}
    hinge = (-4.40, -1.05, 12.60)
    # Local geometry: hinge at (0,0,0), bridge runs diagonally from (0,0,0) to (+3.05, +1.05, 0) -> docks right at rocket (-1.35, 0.0)!
    dx, dy = 3.05, 1.05
    L = math.hypot(dx, dy)
    ang = math.atan2(dy, dx)
    ca, sa = math.cos(ang), math.sin(ang)

    def loc(u, v, w):
        return (u * ca - v * sa, u * sa + v * ca, w)

    # Heavy vertical hydraulic hinge column & twin pivot lugs at origin (0,0,0)
    add_cyl(bms["dark"],      (0.0, 0.0, 0.0), 0.16, 0.16, 1.15, segs=16)
    add_box(bms["tower_red"], (0.0, 0.0,  0.46), (0.38, 0.36, 0.14), bevel_w=0.015)
    add_box(bms["tower_red"], (0.0, 0.0, -0.46), (0.38, 0.36, 0.14), bevel_w=0.015)
    # Hydraulic swing actuator piston
    add_cyl(bms["alu"],       loc(0.55, -0.34, -0.32), 0.055, 0.055, 0.95, segs=10, rot_euler=(0.0, math.pi * 0.5, ang - 0.25))

    # Enclosed white corrugated cleanroom pedestrian walkway bridge (u = 0.20 .. L - 0.38)
    br_len = L - 0.62
    br_mid = 0.22 + br_len * 0.5
    add_box(bms["white"],   loc(br_mid, 0.0, 0.10), (br_len, 0.56, 0.68), rot_euler=(0, 0, ang), bevel_w=0.025)
    add_box(bms["steel"],   loc(br_mid, 0.0, -0.27), (br_len + 0.12, 0.60, 0.08), rot_euler=(0, 0, ang))
    add_box(bms["alu"],     loc(br_mid, 0.0,  0.48), (br_len - 0.20, 0.26, 0.10), rot_euler=(0, 0, ang))  # rooftop HVAC duct!
    # Rooftop safety-yellow handrails
    for sv in (-0.25, 0.25):
        add_box(bms["yellow"], loc(br_mid, sv, 0.58), (br_len, 0.02, 0.02), rot_euler=(0, 0, ang))
    # 5 panoramic blue-tinted cleanroom observation windows along BOTH sides + glowing interior cabin strip!
    for wi in range(5):
        uw = 0.48 + wi * (br_len - 0.55) / 4.0
        for sv in (-0.285, 0.285):
            add_box(bms["dark"],  loc(uw, sv, 0.14), (0.30, 0.03, 0.28), rot_euler=(0, 0, ang))
            add_box(bms["glass"], loc(uw, sv * 1.03, 0.14), (0.25, 0.02, 0.23), rot_euler=(0, 0, ang))
    # Open underside steel support truss webbing (6 bays!)
    for sb in range(6):
        u0 = 0.20 + sb * (br_len / 6.0)
        u1 = u0 + (br_len / 6.0)
        for sv in (-0.24, 0.24):
            p00 = Vector(loc(u0, sv, -0.28))
            p01 = Vector(loc(u0, sv, -0.58))
            p10 = Vector(loc(u1, sv, -0.28))
            p11 = Vector(loc(u1, sv, -0.58))
            add_beam(bms["tower_red"], p01, p11, 0.045)
            add_beam(bms["tower_red"], p00, p11, 0.038)
            add_beam(bms["steel"],     p01, p10, 0.038)

    # Iconic NASA "WHITE ROOM" Cleanroom Capsule Docking Vestibule + Black Soft-Dock Inflatable Bellows Collar!
    wr_u = L - 0.18
    add_box(bms["white"],  loc(wr_u, 0.0, 0.10), (0.58, 0.86, 0.88), rot_euler=(0, 0, ang), bevel_w=0.03)
    add_box(bms["yellow"], loc(wr_u, 0.0, -0.34), (0.62, 0.90, 0.07), rot_euler=(0, 0, ang))
    add_box(bms["diag"],   loc(wr_u + 0.02, 0.44, 0.20), (0.34, 0.02, 0.16), rot_euler=(0, 0, ang))
    add_box(bms["led"],    loc(wr_u, 0.0, -0.40), (0.34, 0.56, 0.04), rot_euler=(0, 0, ang))
    # Black rubber inflatable soft-dock bellows facing rocket capsule
    add_box(bms["rubber"], loc(wr_u + 0.34, 0.0, 0.10), (0.14, 0.78, 0.78), rot_euler=(0, 0, ang), bevel_w=0.025)

    return make_multi_mat_obj("LP_Arm_CrewAccess", bms, mats, col, location=hinge,
                              uv_scales={"white": 1.2, "tower_red": 1.2, "steel": 1.2})


def build_cryo_swing_arm(name: str, hinge, dx: float, dy: float, mats, col, is_heavy: bool = True):
    """Articulated LH2/LOX Cryogenic Propellant Umbilical Swing Arm with lattice boom, pipes & flex hoses."""
    bms = {k: bmesh.new() for k in mats}
    L = math.hypot(dx, dy)
    ang = math.atan2(dy, dx)
    ca, sa = math.cos(ang), math.sin(ang)

    def loc(u, v, w):
        return (u * ca - v * sa, u * sa + v * ca, w)

    # Heavy vertical hinge pin & counterweight drum at origin (0,0,0)
    add_cyl(bms["dark"],      (0.0, 0.0, 0.0), 0.14, 0.14, 0.86, segs=14)
    add_box(bms["tower_red"], (0.0, 0.0,  0.34), (0.34, 0.32, 0.12), bevel_w=0.012)
    add_box(bms["tower_red"], (0.0, 0.0, -0.34), (0.34, 0.32, 0.12), bevel_w=0.012)
    # Tapered open red/steel lattice truss boom
    bh = 0.24 if is_heavy else 0.18
    bw = 0.22 if is_heavy else 0.16
    n_bays = 7 if is_heavy else 5
    du = (L - 0.32) / float(n_bays)
    for b in range(n_bays):
        u0, u1 = 0.14 + b * du, 0.14 + (b + 1) * du
        for sv in (-bw, bw):
            for sw in (-bh, bh):
                add_beam(bms["tower_red"], Vector(loc(u0, sv, sw)), Vector(loc(u1, sv, sw)), 0.042)
            add_beam(bms["steel"], Vector(loc(u0, sv, -bh)), Vector(loc(u1, sv, bh)), 0.030)
            add_beam(bms["steel"], Vector(loc(u0, sv, bh)),  Vector(loc(u1, sv, -bh)), 0.030)
        add_beam(bms["dark"], Vector(loc(u1, -bw,  bh)), Vector(loc(u1, bw,  bh)), 0.032)
        add_beam(bms["dark"], Vector(loc(u1, -bw, -bh)), Vector(loc(u1, bw, -bh)), 0.032)

    # Frosted-white insulated LH2/LOX cryo pipes + brushed-aluminum purge line + yellow cable duct
    add_beam(bms["white"],     Vector(loc(0.08,  0.08, bh + 0.09)), Vector(loc(L - 0.12,  0.08, bh + 0.09)), 0.10, 0.10)
    add_beam(bms["white"],     Vector(loc(0.08, -0.09, bh + 0.08)), Vector(loc(L - 0.12, -0.09, bh + 0.08)), 0.085, 0.085)
    add_beam(bms["pipe_blue"], Vector(loc(0.08,  0.00, -bh - 0.07)), Vector(loc(L - 0.14, 0.00, -bh - 0.07)), 0.065, 0.065)
    add_beam(bms["yellow"],    Vector(loc(0.10,  bw + 0.05, 0.0)),   Vector(loc(L - 0.18, bw + 0.05, 0.0)),  0.05, 0.08)

    # Quick-Disconnect Umbilical Carrier Plate + Twin Flexible Black Cryo Jumper Hoses at tip!
    add_box(bms["alu"],    loc(L - 0.14, 0.0, 0.0), (0.14, bw * 2.2, bh * 2.4), rot_euler=(0, 0, ang), bevel_w=0.012)
    add_box(bms["yellow"], loc(L - 0.06, 0.0, 0.0), (0.06, bw * 1.9, bh * 2.0), rot_euler=(0, 0, ang))
    for sw in (-0.12, 0.12):
        add_box(bms["rubber"], loc(L + 0.06, 0.0, sw), (0.20, 0.07, 0.07), rot_euler=(0, 0, ang), bevel_w=0.01)

    return make_multi_mat_obj(name, bms, mats, col, location=hinge,
                              uv_scales={"tower_red": 1.2, "white": 1.0, "steel": 1.2})


# ---------------------------------------------------------------------------
# 4. 4 Corner 26m Tapered Lightning Protection & Stadium Floodlight Towers
#    Positioned at (+-18.5m, +-18.5m) on the octagonal concrete pad corners!
# ---------------------------------------------------------------------------

def build_perimeter_lightning_towers(mats, col):
    bms = {k: bmesh.new() for k in mats}
    tower_coords = [(-18.5, -18.5), (18.5, -18.5), (18.5, 18.5), (-18.5, 18.5)]
    H = 24.5
    segs = 11

    for px, py in tower_coords:
        ang_to_center = math.atan2(-py, -px)
        # Concrete plinth
        add_box(bms["concrete"], (px, py, 0.45), (2.2, 2.2, 0.90), bevel_w=0.05)
        add_box(bms["yellow"],   (px, py, 0.16), (2.28, 2.28, 0.18), bevel_w=0.015)

        # Tapered 4-leg silver-white lattice lightning tower (r = 0.85m at base -> 0.24m at Z = 24.5m!)
        for s in range(segs):
            t0, t1 = s / float(segs), (s + 1) / float(segs)
            r0, r1 = 0.85 * (1.0 - 0.72 * t0), 0.85 * (1.0 - 0.72 * t1)
            z0, z1 = 0.90 + (H - 0.90) * t0, 0.90 + (H - 0.90) * t1
            m_k = "tower_red" if (s in (8, 10)) else "white"
            ca = [(px - r0, py - r0), (px + r0, py - r0), (px + r0, py + r0), (px - r0, py + r0)]
            cb = [(px - r1, py - r1), (px + r1, py - r1), (px + r1, py + r1), (px - r1, py + r1)]
            for k in range(4):
                add_beam(bms[m_k],    Vector((ca[k][0], ca[k][1], z0)), Vector((cb[k][0], cb[k][1], z1)), 0.075)
                add_beam(bms["steel"], Vector((ca[k][0], ca[k][1], z0)), Vector((cb[(k + 1) % 4][0], cb[(k + 1) % 4][1], z1)), 0.038)
                add_beam(bms["steel"], Vector((ca[(k + 1) % 4][0], ca[(k + 1) % 4][1], z0)), Vector((cb[k][0], cb[k][1], z1)), 0.038)
                add_beam(bms["steel"], Vector((cb[k][0], cb[k][1], z1)), Vector((cb[(k + 1) % 4][0], cb[(k + 1) % 4][1], z1)), 0.042)

        # Stadium Floodlight Maintenance Platform at Z = 13.8m aimed straight at the launchpad rocket!
        fl_z = 13.8
        add_box(bms["grating"], (px, py, fl_z), (1.35, 1.35, 0.08))
        add_box(bms["yellow"],  (px, py, fl_z + 0.24), (1.38, 1.38, 0.04))
        fx = px + math.cos(ang_to_center) * 0.72
        fy = py + math.sin(ang_to_center) * 0.72
        add_box(bms["dark"], (fx, fy, fl_z + 0.45), (0.18, 1.15, 0.56), rot_euler=(0.0, math.radians(18.0), ang_to_center), bevel_w=0.015)
        add_box(bms["led"],  (fx + math.cos(ang_to_center) * 0.10, fy + math.sin(ang_to_center) * 0.10, fl_z + 0.44),
                (0.05, 1.02, 0.44), rot_euler=(0.0, math.radians(18.0), ang_to_center))

        # Top fiberglass lightning rod + glowing red FAA aviation beacon at Z = 26.8m!
        add_cyl(bms["alu"],        (px, py, H + 1.15), 0.05, 0.015, 2.35, segs=10)
        add_cyl(bms["red_beacon"], (px, py, H + 2.38), 0.11, 0.09, 0.22, segs=12)

    return make_multi_mat_obj("LP_PerimeterTowers", bms, mats, col, location=(0.0, 0.0, 0.0),
                              uv_scales={"white": 1.6, "steel": 1.6, "concrete": 2.4})


def run_launchpad_pipeline() -> dict:
    clear_scene()
    mats = build_materials()
    col = bpy.data.collections.new("LaunchPad_LC39A")
    bpy.context.scene.collection.children.link(col)

    pad_base = build_pad_base(mats, col)
    perim = build_perimeter_lightning_towers(mats, col)

    # Parent the entire 15-story Launch Umbilical Tower + 4 Articulated Swing Arms under `LP_TowerAssembly`
    # rotated -90 deg around Z -> Tower sits cleanly at Godot (0, Y, -6.0) PERPENDICULAR to the -X Sun,
    # so BOTH the rocket AND the NASA Red LUT + White Room + Hammerhead Crane glow in 100% direct sunlight!
    tower_rig = bpy.data.objects.new("LP_TowerAssembly", None)
    tower_rig.rotation_euler = (0.0, 0.0, -math.pi * 0.5)
    col.objects.link(tower_rig)

    tower_parts = [
        build_umbilical_tower(mats, col),
        build_crew_access_arm(mats, col),
        build_cryo_swing_arm("LP_Arm_CryoUpper", (-4.40,  1.05, 8.80),  3.00, -1.05, mats, col, True),
        build_cryo_swing_arm("LP_Arm_CryoCore",  (-4.40, -1.05, 5.20),  2.90,  1.05, mats, col, True),
        build_cryo_swing_arm("LP_Arm_CryoBase",  (-4.40,  1.05, 2.45),  2.25, -0.75, mats, col, False),
    ]
    for tp in tower_parts:
        tp.parent = tower_rig

    objs = [pad_base, perim, tower_rig] + tower_parts
    bpy.context.view_layer.update()

    bpy.ops.object.select_all(action="DESELECT")
    total_tris = 0
    for ob in objs:
        ob.select_set(True)
        if ob.type == "MESH":
            ob.data.calc_loop_triangles()
            tris = len(ob.data.loop_triangles)
            total_tris += tris
            print(f"  PART {ob.name:24s} loc={tuple(round(c,2) for c in ob.location)} tris={tris:6d}")
    bpy.context.view_layer.objects.active = pad_base

    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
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
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    kb = round(os.path.getsize(OUT_GLB) / 1024.0, 1)
    print(f"EXPORTED {os.path.basename(OUT_GLB)} total_tris={total_tris} size={kb} KB")
    return {"glb": OUT_GLB, "tris": total_tris, "kb": kb}


if __name__ == "__main__":
    run_launchpad_pipeline()
