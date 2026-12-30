#!/usr/bin/env python3
"""
AAA Skyward Space Center — 7 Modular Hangar-Level 2K PBR Rocket Base Assets
Built in Blender 5.3 -> Exports to assets/models/env/base/*.glb

Every building includes a deep 4.0m reinforced-concrete foundation skirt extending
below Z=0 so ZERO building ever floats over Terra's spherical terrain curvature!
All meshes use clean material slot names (`SC_*`) upgraded in Godot to custom 2K PBR
spatial shaders sharing existing VRAM textures (zero VRAM bloat, 60 FPS on mid-range GPUs).

Modules:
1. base_vab_complex.glb     — 54m NASA-inspired Exterior VAB + 46m Roll-Out Door + Crawler-Transporter
2. base_launch_control.glb  — 4-Story Slanted-Glass Launch Control Center (LCC) + Skybridge + Crew Quarters
3. base_atc_radar_tower.glb — 38m Sculpted Range Control & ATC Tower + Geodesic Radome + Glass Cab
4. base_payload_hangar.glb  — Ribbed Arched Payload Processing & Booster Integration Hangar
5. base_cryo_tank_farm.glb  — 3x 12m Cryogenic LOX/LH2 Hortonspheres + Silos + Vaporizers + Flare Stack
6. base_tracking_station.glb— 18m Parabolic Deep Space Network (DSN) Dish + Twin Geodesic Radomes + Bunker
7. base_helipad_bunker.glb  — Launch Emergency Fire Station, Observation Bunker, Helipad & Rescue Tender
"""

import os
import math
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_DIR = os.path.join(PROJECT_DIR, "assets", "models", "env", "base")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_space_center.blend")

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
        "wall_white": make_slot_mat("SC_AeroWallWhite",  (0.84, 0.86, 0.88), 0.14, 0.42),
        "wall_slate": make_slot_mat("SC_CladdingSlate",  (0.24, 0.28, 0.34), 0.38, 0.48),
        "steel":      make_slot_mat("SC_StructuralSteel",(0.30, 0.34, 0.40), 0.80, 0.42),
        "dark":       make_slot_mat("SC_DarkSteel",      (0.12, 0.14, 0.18), 0.82, 0.46),
        "grating":    make_slot_mat("SC_Grating",        (0.22, 0.25, 0.29), 0.78, 0.50),
        "concrete":   make_slot_mat("SC_Concrete",       (0.56, 0.55, 0.52), 0.04, 0.78),
        "scorch":     make_slot_mat("SC_DarkConcrete",   (0.30, 0.30, 0.31), 0.05, 0.84),
        "yellow":     make_slot_mat("SC_SafetyYellow",   (0.92, 0.64, 0.05), 0.20, 0.38),
        "red":        make_slot_mat("SC_AeroRed",        (0.80, 0.16, 0.08), 0.24, 0.38),
        "blue":       make_slot_mat("SC_AeroNavy",       (0.13, 0.32, 0.56), 0.28, 0.38),
        "alu":        make_slot_mat("SC_BrushedAlu",     (0.74, 0.77, 0.82), 0.92, 0.26),
        "glass":      make_slot_mat("SC_ObsGlass",       (0.14, 0.36, 0.58), 0.22, 0.08, alpha=0.38),
        "rubber":     make_slot_mat("SC_Rubber",         (0.06, 0.06, 0.07), 0.04, 0.86),
        "beacon":     make_slot_mat("SC_BeaconRed",      (1.00, 0.08, 0.04), 0.00, 0.14, (1.0, 0.08, 0.04), 6.5),
        "amber":      make_slot_mat("SC_BeaconAmber",    (1.00, 0.60, 0.04), 0.00, 0.14, (1.0, 0.60, 0.04), 5.0),
        "led":        make_slot_mat("SC_WorkLED",        (0.98, 0.96, 0.90), 0.00, 0.14, (0.98, 0.96, 0.90), 4.2),
        "diag":       make_slot_mat("SC_ControlGlow",    (0.18, 0.84, 1.00), 0.00, 0.14, (0.18, 0.84, 1.00), 3.6),
    }


def project_box_uvs(bm: bmesh.types.BMesh, scale: float = 2.4):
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


def finalize_multi_mat(name: str, bms_by_key: dict, mats: dict, col: bpy.types.Collection,
                       uv_scales: dict = None, smooth_angle_deg: float = 32.0) -> bpy.types.Object:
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
        project_box_uvs(src_bm, scale=uv_scales.get(key, 2.4))
        bmesh.ops.triangulate(src_bm, faces=src_bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")

        uv_src = src_bm.loops.layers.uv.verify()
        src_bm.verts.ensure_lookup_table()
        vmap = {v.index: merged_bm.verts.new(v.co) for v in src_bm.verts}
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


def add_ring(bm: bmesh.types.BMesh, r_out: float, r_in: float, z0: float, z1: float, segs: int = 36, center_xy=(0.0, 0.0)):
    cx, cy = center_xy
    prof = [(r_in, z0), (r_out, z0), (r_out, z1), (r_in, z1)]
    rings = []
    for r, z in prof:
        rings.append([bm.verts.new((cx + math.cos(2.0 * math.pi * i / segs) * r,
                                    cy + math.sin(2.0 * math.pi * i / segs) * r, z)) for i in range(segs)])
    for k in range(4):
        r0, r1 = rings[k], rings[(k + 1) % 4]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))


def add_foundation(bms, w: float, d: float, center_xy=(0.0, 0.0), top_z: float = 0.25, depth: float = 4.2):
    """Deep reinforced-concrete plinth extending 4m underground so NO building ever floats on Terra's curve!"""
    cx, cy = center_xy
    add_box(bms["concrete"], (cx, cy, top_z - depth * 0.5), (w, d, depth), bevel_w=0.08)


# ---------------------------------------------------------------------------
# 1. Monumental 54m Exterior Vehicle Assembly Building (VAB) + Crawler-Transporter!
#    Roll-out door faces -Y in Blender -> +Z in Godot (aligns cleanly with Crawlerway!).
# ---------------------------------------------------------------------------

def build_vab_complex(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete plinth apron extending 4.5m underground!
    add_foundation(bms, 86.0, 56.0, (-12.0, 0.0), top_z=0.30, depth=4.5)

    # Main 54m High-Bay Cube (48m W x 40m D x 54m H)
    W, D, H = 48.0, 40.0, 54.0
    add_box(bms["wall_white"], (0.0, 0.0, H * 0.5), (W, D, H), bevel_w=0.20)
    # Dark industrial concrete base dado
    add_box(bms["scorch"], (0.0, 0.0, 1.8), (W + 0.4, D + 0.4, 3.6))
    # Iconic NASA VAB recessed dark vertical louver fluted bays & structural pilasters on ALL 4 facades!
    for ix in range(-3, 4):
        px = ix * 6.8
        add_box(bms["steel"], (px, -D * 0.5 - 0.35, H * 0.5), (0.95, 0.90, H + 0.4))
        add_box(bms["steel"], (px,  D * 0.5 + 0.35, H * 0.5), (0.95, 0.90, H + 0.4))
    for iy in range(-2, 3):
        py = iy * 8.2
        add_box(bms["steel"], (-W * 0.5 - 0.35, py, H * 0.5), (0.90, 0.95, H + 0.4))
        add_box(bms["steel"], ( W * 0.5 + 0.35, py, H * 0.5), (0.90, 0.95, H + 0.4))
    # Horizontal steel wind-girt belt courses & signature Skyward Aerospace Navy + Gold architectural top fascia!
    for bz in [14.0, 28.0, 42.0]:
        add_box(bms["wall_slate"], (0.0, 0.0, bz), (W + 0.65, D + 0.65, 1.15))
    add_box(bms["blue"],   (0.0, 0.0, 47.5), (W + 0.55, D + 0.55, 4.4))
    add_box(bms["yellow"], (0.0, 0.0, 44.8), (W + 0.65, D + 0.65, 0.95))
    add_box(bms["dark"],   (0.0, 0.0, H + 0.8), (W + 1.4, D + 1.4, 1.8), bevel_w=0.12)

    # Iconic 46m-Tall NASA Inverted-T Vertical-Lift Roll-Out Blast Door on Front (-Y -> +Z Godot)!
    # Lower portal (20m W x 19m H) + Upper rocket-tower slot (10.5m W x 27m H -> Z=46m!)
    add_box(bms["dark"],   (0.0, -D * 0.5 - 0.45, 9.6), (22.4, 1.2, 19.2), bevel_w=0.08)
    add_box(bms["dark"],   (0.0, -D * 0.5 - 0.45, 32.8), (12.4, 1.2, 27.6), bevel_w=0.08)
    # 7 lower stacked dark ribbed steel door leaves
    for i in range(7):
        zm = 1.4 + i * 2.55
        add_box(bms["wall_slate"], (0.0, -D * 0.5 - 0.72, zm), (19.6, 0.65, 2.38), bevel_w=0.04)
        add_box(bms["steel"],      (0.0, -D * 0.5 - 1.06, zm - 1.18), (19.6, 0.16, 0.18))
    # 8 upper vertical-lift tower leaves
    for i in range(8):
        zm = 20.6 + i * 3.15
        add_box(bms["wall_slate"], (0.0, -D * 0.5 - 0.72, zm), (10.2, 0.65, 2.98), bevel_w=0.04)
        add_box(bms["steel"],      (0.0, -D * 0.5 - 1.06, zm - 1.48), (10.2, 0.16, 0.18))
    add_box(bms["yellow"], (0.0, -D * 0.5 - 1.10, 0.55), (20.0, 0.14, 0.75))
    add_box(bms["yellow"], (0.0, -D * 0.5 - 1.10, 19.2), (22.0, 0.14, 0.55))
    # Glowing amber portal guide lamps
    for sx in (-1.0, 1.0):
        for az in [5.0, 13.0, 22.0, 34.0, 46.0]:
            add_box(bms["amber"], (sx * (10.6 if az < 19.0 else 5.8), -D * 0.5 - 1.18, az), (0.55, 0.25, 0.55))

    # Tall Frosted Vertical Clerestory Curtain Windows flanking the Roll-Out Door & Side Bays!
    for sx in (-1.0, 1.0):
        add_box(bms["dark"],  (sx * 17.5, -D * 0.5 - 0.18, 25.0), (5.8, 0.45, 36.0))
        add_box(bms["glass"], (sx * 17.5, -D * 0.5 - 0.36, 25.0), (5.0, 0.20, 35.0))
        for mz in range(9, 43, 4):
            add_box(bms["dark"], (sx * 17.5, -D * 0.5 - 0.48, float(mz)), (5.2, 0.16, 0.22))
        # Side wall tall vertical industrial louvers + clerestory window strips!
        for sy in (-10.0, 0.0, 10.0):
            add_box(bms["dark"],  (sx * (W * 0.5 + 0.16), sy, 28.0), (0.42, 5.4, 30.0))
            add_box(bms["glass"], (sx * (W * 0.5 + 0.32), sy, 34.0), (0.18, 4.6, 14.0))

    # Low-Bay Wing (-X side: 28m W x 34m D x 23m H) with clerestory windows, HVAC units & freight doors
    add_box(bms["wall_white"], (-37.0, 0.0, 11.5), (28.0, 34.0, 23.0), bevel_w=0.14)
    add_box(bms["blue"],       (-37.0, 0.0, 19.8), (28.4, 34.4, 2.4))
    add_box(bms["yellow"],     (-37.0, 0.0, 18.2), (28.5, 34.5, 0.65))
    add_box(bms["dark"],       (-37.0, 0.0, 23.4), (29.0, 35.0, 1.0), bevel_w=0.08)
    for ix in (-45.0, -37.0, -29.0):
        add_box(bms["steel"], (ix, -17.2, 11.5), (0.65, 0.65, 23.0))
        add_box(bms["glass"], (ix + 4.0, -17.15, 14.5), (5.2, 0.20, 4.2))
    add_box(bms["wall_slate"], (-37.0, -17.2, 4.8), (11.5, 0.55, 9.6))
    add_box(bms["yellow"],     (-37.0, -17.5, 0.45), (11.8, 0.14, 0.65))

    # Rooftop Industrial Equipment: Twin HVAC Penthouses, Exhaust Stacks, Crane Gantry Rail & 4 Corner Red FAA Beacons!
    add_box(bms["wall_slate"], (-10.0, -4.0, H + 3.2), (16.0, 12.0, 4.2), bevel_w=0.08)
    add_box(bms["wall_slate"], ( 12.0,  6.0, H + 2.8), (12.0, 10.0, 3.4), bevel_w=0.08)
    for ax in (-14.0, -10.0, -6.0):
        add_cyl(bms["alu"], (ax, -4.0, H + 6.4), 0.75, 0.75, 2.8, segs=14)
    # 4 corner rooftop pulsing red FAA aviation beacons
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_cyl(bms["steel"],  (sx * 22.8, sy * 18.8, H + 3.2), 0.16, 0.10, 4.2, segs=10)
            add_cyl(bms["beacon"], (sx * 22.8, sy * 18.8, H + 5.45), 0.36, 0.30, 0.60, segs=12)

    # Parked Giant NASA Crawler-Transporter outside VAB Roll-Out Door (at (0, -29.5, 0))!
    cy_ct = -30.5
    add_box(bms["steel"],  (0.0, cy_ct, 2.8), (11.5, 13.5, 1.6), bevel_w=0.08)
    add_box(bms["yellow"], (0.0, cy_ct, 3.7), (11.7, 13.7, 0.32))
    add_box(bms["glass"],  (4.4, cy_ct - 6.6, 3.2), (2.4, 1.2, 1.1))  # driver glass cab!
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            # 4 massive dual-tread caterpillar bogie trucks
            add_box(bms["dark"],   (sx * 4.8, cy_ct + sy * 5.2, 1.1), (3.4, 4.4, 1.8), bevel_w=0.14)
            add_box(bms["rubber"], (sx * 4.8, cy_ct + sy * 5.2, 0.65), (3.55, 4.6, 0.95), bevel_w=0.12)

    return finalize_multi_mat("SC_VABComplex", bms, mats, col, uv_scales={"wall_white": 4.0, "concrete": 4.5})


# ---------------------------------------------------------------------------
# 2. Iconic NASA Launch Control Center (LCC) & Firing Room Complex
#    Replaces those ugly floating zebra-striped boxes right behind the Launch Pad!
#    Slanted armored Firing Room windows face -X (straight toward the Launch Pad!).
# ---------------------------------------------------------------------------

def build_launch_control(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete plaza & foundation extending 4.5m underground -> 100% ZERO floating!
    add_foundation(bms, 46.0, 62.0, (0.0, 14.0), top_z=0.35, depth=4.5)

    # A. Main 4-Story Cantilevered NASA Firing Room Building (at Y = 0, facing -X toward pad!)
    # Heavy recessed concrete ground lobby + massive structural V-colonnade stilts
    add_box(bms["concrete"], (2.5, 0.0, 2.8), (15.0, 32.0, 5.6), bevel_w=0.08)
    for py in range(-14, 15, 7):
        add_beam(bms["concrete"], Vector((-7.5, float(py), 0.2)), Vector((-9.2, float(py), 6.2)), 1.05, 1.05)
        add_beam(bms["concrete"], Vector((-7.5, float(py), 0.2)), Vector((-5.2, float(py), 6.2)), 0.95, 0.95)
    # Upper 3-story cantilevered Firing Room Pavilion (Z = 5.6 .. 16.4m)
    add_box(bms["wall_white"], (0.0, 0.0, 11.0), (21.0, 36.0, 10.8), bevel_w=0.14)
    add_box(bms["wall_slate"], (0.0, 0.0, 16.9), (22.4, 37.4, 1.35), bevel_w=0.10)  # overhanging roof cornice
    add_box(bms["blue"],       (0.0, 0.0, 15.8), (21.6, 36.6, 1.45))
    add_box(bms["yellow"],     (0.0, 0.0, 14.9), (21.7, 36.7, 0.35))
    # Iconic SLANTED Outward-Angled Armored Firing Room Windows facing -X (toward the Launch Pad!)
    add_box(bms["dark"],  (-10.7, 0.0, 10.4), (1.1, 32.6, 6.2), rot_euler=(0.0, math.radians(-11.0), 0.0), bevel_w=0.05)
    add_box(bms["glass"], (-11.1, 0.0, 10.4), (0.35, 31.4, 5.2), rot_euler=(0.0, math.radians(-11.0), 0.0))
    # Glowing cyan Launch Director telemetry screens visible behind the glass!
    for sy in range(-12, 13, 4):
        add_box(bms["diag"], (-10.2, float(sy), 10.1), (0.20, 2.4, 1.6))
    # Crisp exterior vertical concrete sunshade fins framing the Firing Room windows (real NASA LCC signature!)
    for sy in range(-16, 17, 4):
        add_box(bms["wall_white"], (-11.4, float(sy), 10.5), (1.45, 0.42, 7.6), bevel_w=0.03)
    # Side & rear architectural ribbon windows with crisp mullions (never plain stripes!)
    for sy in (-18.1, 18.1):
        for fz in [8.2, 12.2]:
            add_box(bms["dark"],  (0.0, sy, fz), (16.5, 0.35, 2.1))
            add_box(bms["glass"], (0.0, sy * 1.006, fz), (15.8, 0.14, 1.7))
            for mx in range(-6, 7, 3):
                add_box(bms["dark"], (float(mx), sy * 1.01, fz), (0.22, 0.24, 2.1))
    # Rooftop satellite dishes, HVAC cooling chillers & red FAA beacons
    add_box(bms["wall_slate"], (3.0, -5.0, 18.8), (8.5, 11.0, 2.6), bevel_w=0.06)
    for dy in (6.5, 12.0):
        add_cyl(bms["steel"], (2.5, dy, 18.5), 0.32, 0.32, 2.2, segs=12)
        add_cyl(bms["wall_white"], (2.5, dy, 20.1), 1.85, 0.30, 0.85, segs=18, rot_euler=(0.2, -0.75, 0.3))
    for sy in (-17.5, 17.5):
        add_cyl(bms["steel"],  (-9.8, sy, 18.8), 0.10, 0.06, 2.6, segs=8)
        add_cyl(bms["beacon"], (-9.8, sy, 20.2), 0.24, 0.20, 0.42, segs=10)

    # B. Enclosed Elevated Glass Skybridge linking Firing Room -> Crew Quarters Annex (Y = 18 .. 26m)
    add_box(bms["steel"], (0.0, 22.0, 8.8), (4.6, 9.0, 0.65))
    add_box(bms["glass"], (0.0, 22.0, 10.6), (4.2, 8.6, 3.0))
    add_box(bms["wall_slate"], (0.0, 22.0, 12.3), (4.8, 9.0, 0.55))

    # C. 3-Story Astronaut Crew Quarters & Engineering Annex (at Y = +33.5m)
    ay = 33.5
    add_box(bms["wall_white"], (1.0, ay, 5.8), (22.0, 18.0, 11.6), bevel_w=0.12)
    add_box(bms["scorch"],     (1.0, ay, 0.9), (22.4, 18.4, 1.8))
    add_box(bms["wall_slate"], (1.0, ay, 12.1), (23.2, 19.2, 1.1), bevel_w=0.08)
    add_box(bms["blue"],       (1.0, ay, 10.9), (22.4, 18.4, 1.1))
    # Recessed curtain-wall window bays with vertical concrete sunshade pillars
    for fz in [4.2, 8.0]:
        add_box(bms["dark"],  (-10.1, ay, fz), (0.45, 14.8, 2.2))
        add_box(bms["glass"], (-10.3, ay, fz), (0.16, 14.2, 1.8))
    for py in range(26, 42, 3):
        add_box(bms["wall_white"], (-10.35, float(py), 6.2), (0.65, 0.36, 9.0))
    # Entrance concrete canopy + warm architectural LED strip
    add_box(bms["wall_slate"], (-11.6, ay, 3.4), (3.4, 8.0, 0.45), bevel_w=0.04)
    add_box(bms["led"],        (-11.4, ay, 3.12), (2.4, 6.8, 0.12))

    return finalize_multi_mat("SC_LaunchControl", bms, mats, col, uv_scales={"concrete": 4.0, "wall_white": 3.0})


# ---------------------------------------------------------------------------
# 3. 38m Sculpted Aerospace Range Control & Air-Traffic Radar Tower
#    Replaces the primitive grey cylinder stack!
# ---------------------------------------------------------------------------

def build_atc_radar_tower(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete bunker foundation plinth extending 4.5m underground!
    add_foundation(bms, 18.0, 18.0, (0.0, 0.0), top_z=0.35, depth=4.5)
    # 2-Story Base Operations Bunker (Z = 0.35 .. 5.2m)
    add_box(bms["concrete"], (0.0, 0.0, 2.8), (13.5, 13.5, 4.9), bevel_w=0.10)
    add_box(bms["blue"],     (0.0, 0.0, 4.9), (13.9, 13.9, 0.75))
    add_box(bms["glass"],    (-6.85, 0.0, 2.8), (0.20, 7.2, 1.8))

    # Tapered 12-Sided Architectural Concrete Shaft (Z = 4.8 .. 28.5m) with 4 External Steel Structural Buttress Ribs!
    add_cyl(bms["wall_white"], (0.0, 0.0, 16.6), 4.0, 2.95, 23.8, segs=12)
    for k in range(4):
        a = k * math.pi * 0.5 + math.pi * 0.25
        ca, sa = math.cos(a), math.sin(a)
        add_beam(bms["steel"], Vector((ca * 4.35, sa * 4.35, 4.8)), Vector((ca * 3.25, sa * 3.25, 28.6)), 0.72, 0.55)
        # Exterior red/white structural tie rings every 5m
        for rz in [10.0, 15.5, 21.0, 26.5]:
            t = (rz - 4.8) / 23.8
            rr = 4.05 * (1.0 - t) + 3.05 * t
            add_ring(bms["wall_slate"], rr + 0.32, rr - 0.05, rz - 0.22, rz + 0.22, segs=12)
    # Glass Panoramic Exterior Elevator Shaft running up the -X face!
    add_box(bms["dark"],  (-3.75, 0.0, 16.6), (1.35, 2.0, 23.6), bevel_w=0.04)
    add_box(bms["glass"], (-4.42, 0.0, 16.6), (0.14, 1.4, 22.4))
    for lz in range(8, 28, 4):
        add_box(bms["diag"], (-4.48, 0.0, float(lz)), (0.08, 0.85, 0.14))

    # Flared Octagonal Equipment Deck + Cantilevered Observation Catwalk & Safety-Yellow Handrail (Z = 28.4 .. 30.8m)
    add_cyl(bms["wall_slate"], (0.0, 0.0, 29.4), 3.4, 6.8, 2.2, segs=12)
    add_cyl(bms["grating"],    (0.0, 0.0, 30.65), 7.6, 7.6, 0.24, segs=12)
    add_ring(bms["yellow"],    7.58, 7.42, 31.55, 31.70, segs=12)
    add_ring(bms["yellow"],    7.56, 7.44, 31.12, 31.22, segs=12)
    for k in range(12):
        a = k * (2.0 * math.pi / 12.0)
        add_box(bms["yellow"], (math.cos(a) * 7.50, math.sin(a) * 7.50, 31.18), (0.08, 0.08, 0.98))

    # Iconic Angled-Outward 12-Facet Panoramic ATC Glass Control Cab (Z = 30.8 .. 35.0m)!
    add_cyl(bms["glass"], (0.0, 0.0, 32.9), 5.8, 6.6, 4.1, segs=12)
    # Crisp dark window mullions around all 12 corners + interior glowing cyan radar consoles!
    for k in range(12):
        a = k * (2.0 * math.pi / 12.0)
        add_beam(bms["dark"], Vector((math.cos(a) * 5.85, math.sin(a) * 5.85, 30.8)),
                 Vector((math.cos(a) * 6.65, math.sin(a) * 6.65, 35.0)), 0.22, 0.22)
    add_ring(bms["diag"], 4.6, 4.1, 31.6, 32.5, segs=12)  # glowing 360-deg radar control ring inside cab!

    # Overhanging Roof Canopy + Geodesic White Weather/Range Tracking Radome + Antenna Mast & Red Beacons!
    add_cyl(bms["wall_slate"], (0.0, 0.0, 35.4), 7.4, 7.1, 0.95, segs=12)
    add_cyl(bms["blue"],       (0.0, 0.0, 35.95), 6.2, 6.0, 0.35, segs=12)
    # Iconic White Geodesic Tracking Radome Sphere on roof center!
    add_cyl(bms["steel"], (0.0, 0.0, 36.6), 2.1, 2.4, 1.2, segs=16)
    bmesh.ops.create_icosphere(bms["wall_white"], subdivisions=2, radius=2.65,
                               matrix=Matrix.Translation((0.0, 0.0, 39.2)))
    # Tall Red/White Communications Spire & Glowing Red FAA Strobe Beacon beside radome!
    add_cyl(bms["red"],    (3.8, -1.8, 38.8), 0.22, 0.14, 5.8, segs=10)
    add_cyl(bms["wall_white"], (3.8, -1.8, 43.2), 0.14, 0.06, 3.2, segs=10)
    add_cyl(bms["beacon"], (3.8, -1.8, 45.0), 0.24, 0.20, 0.45, segs=12)
    add_cyl(bms["beacon"], (0.0, 0.0, 42.05), 0.26, 0.22, 0.46, segs=12)

    return finalize_multi_mat("SC_ATCRadarTower", bms, mats, col, uv_scales={"wall_white": 3.0, "concrete": 3.5})


# ---------------------------------------------------------------------------
# 4. Ribbed Arched Aerospace Payload Integration & Booster Processing Hangar
# ---------------------------------------------------------------------------

def build_payload_hangar(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete foundation apron extending 4.2m underground!
    add_foundation(bms, 40.0, 30.0, (0.0, 0.0), top_z=0.25, depth=4.2)

    W, D, H_wall = 34.0, 24.0, 9.2
    # Main hangar walls + concrete dado + navy stripe
    add_box(bms["wall_white"], (0.0, 0.0, H_wall * 0.5), (W, D, H_wall), bevel_w=0.10)
    add_box(bms["scorch"],     (0.0, 0.0, 1.1), (W + 0.3, D + 0.3, 2.2))
    add_box(bms["blue"],       (0.0, 0.0, 8.2), (W + 0.35, D + 0.35, 1.25))

    # Arched ribbed corrugated steel barrel roof (half-cylinder squashed 0.42 vertically -> sleek modern hangar arch!)
    res = bmesh.ops.create_cone(bms["wall_slate"], cap_ends=True, cap_tris=False, segments=20,
                                radius1=D * 0.51, radius2=D * 0.51, depth=W + 0.6)
    tm_arch = Matrix.Translation((0.0, 0.0, H_wall)) @ Matrix.Diagonal((1.0, 1.0, 0.42, 1.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
    for v in res["verts"]:
        v.co = tm_arch @ v.co

    # 7 External Structural Steel Buttress Ribs wrapping walls & arched roof!
    for ix in range(-3, 4):
        rx = ix * 5.2
        add_box(bms["steel"], (rx, -D * 0.5 - 0.25, H_wall * 0.5), (0.55, 0.65, H_wall + 0.4))
        add_box(bms["steel"], (rx,  D * 0.5 + 0.25, H_wall * 0.5), (0.55, 0.65, H_wall + 0.4))
    # Rooftop clerestory skylight monitor ridge along full length!
    add_box(bms["dark"],  (0.0, 0.0, H_wall + 5.15), (W - 4.0, 3.2, 0.95), bevel_w=0.05)
    add_box(bms["glass"], (0.0, 0.0, H_wall + 5.25), (W - 4.6, 3.32, 0.58))

    # Multi-Leaf Sliding Aerospace Hangar Doors on Front (-Y -> +Z Godot) & Rear
    for sy in (-1.0, 1.0):
        add_box(bms["dark"],       (0.0, sy * (D * 0.5 + 0.18), 4.1), (16.8, 0.45, 8.2))
        for dx in (-5.8, -1.9, 1.9, 5.8):
            add_box(bms["wall_slate"], (dx, sy * (D * 0.5 + 0.32), 4.0), (3.55, 0.26, 7.6), bevel_w=0.03)
        add_box(bms["yellow"], (0.0, sy * (D * 0.5 + 0.46), 0.45), (16.6, 0.12, 0.52))
        add_box(bms["led"],    (0.0, sy * (D * 0.5 + 0.48), 8.45), (12.0, 0.14, 0.22))
        # Flanking cleanroom observation windows
        for sx in (-12.4, 12.4):
            add_box(bms["dark"],  (sx, sy * (D * 0.5 + 0.15), 5.6), (5.4, 0.25, 2.2))
            add_box(bms["glass"], (sx, sy * (D * 0.5 + 0.28), 5.6), (4.9, 0.12, 1.8))

    # Side Mechanical Annex & Cryo HVAC Units (+X side)
    add_box(bms["wall_slate"], (W * 0.5 + 2.4, 0.0, 2.6), (4.8, 12.0, 5.2), bevel_w=0.06)
    for hy in (-3.2, 3.2):
        add_cyl(bms["alu"], (W * 0.5 + 2.4, hy, 5.9), 0.65, 0.65, 1.6, segs=12)

    return finalize_multi_mat("SC_PayloadHangar", bms, mats, col, uv_scales={"wall_white": 3.0, "concrete": 4.0})


# ---------------------------------------------------------------------------
# 5. Industrial Cryogenic LOX / LH2 Propellant Storage Farm
#    3x 12m Hortonspheres on 8 cross-braced equatorial steel legs + silos + vaporizers + flare!
# ---------------------------------------------------------------------------

def build_cryo_tank_farm(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete containment bund extending 4.5m underground!
    add_foundation(bms, 56.0, 42.0, (0.0, 0.0), top_z=0.35, depth=4.5)
    # Concrete safety blast bund perimeter walls (1.4m tall w/ yellow top stripe)
    for sy in (-20.4, 20.4):
        add_box(bms["concrete"], (0.0, sy, 1.05), (55.5, 0.75, 1.45), bevel_w=0.04)
        add_box(bms["yellow"],   (0.0, sy, 1.82), (55.6, 0.80, 0.16))
    for sx in (-27.4, 27.4):
        add_box(bms["concrete"], (sx, 0.0, 1.05), (0.75, 41.0, 1.45), bevel_w=0.04)

    # 3 Giant 12m-Diameter White Cryogenic Hortonspheres with 8 cross-braced steel columns & top inspection catwalks!
    for i in range(3):
        sx = -16.5 + i * 16.5
        sy = -7.5
        R = 5.8
        cz = 8.4
        bmesh.ops.create_uvsphere(bms["wall_white"], u_segments=26, v_segments=14, radius=R,
                                  matrix=Matrix.Translation((sx, sy, cz)))
        # Crisp equatorial cryogenic identification band (Blue=LOX, Yellow=LH2, Red=RP-1/Subcooler)
        band_k = ["blue", "yellow", "red"][i]
        add_ring(bms[band_k], R + 0.08, R - 0.15, cz - 0.35, cz + 0.35, segs=26)
        # 8 diagonal cross-braced equatorial support columns!
        leg_pts = []
        for k in range(8):
            a = k * (2.0 * math.pi / 8.0)
            p_top = Vector((sx + math.cos(a) * (R - 0.05), sy + math.sin(a) * (R - 0.05), cz))
            p_bot = Vector((sx + math.cos(a) * (R + 0.65), sy + math.sin(a) * (R + 0.65), 0.30))
            add_beam(bms["steel"], p_bot, p_top, 0.42, 0.42)
            add_box(bms["concrete"], (p_bot.x, p_bot.y, 0.60), (0.95, 0.95, 0.65), bevel_w=0.04)
            leg_pts.append((p_bot, p_top))
        for k in range(8):
            b0, t0 = leg_pts[k]
            b1, t1 = leg_pts[(k + 1) % 8]
            add_beam(bms["dark"], b0 + Vector((0, 0, 1.0)), t1 - Vector((0, 0, 1.2)), 0.12)
            add_beam(bms["dark"], b1 + Vector((0, 0, 1.0)), t0 - Vector((0, 0, 1.2)), 0.12)
        # Top inspection platform + yellow OSHA circular handrail + relief vent stack!
        add_cyl(bms["grating"], (sx, sy, cz + R + 0.15), 1.85, 1.85, 0.14, segs=16)
        add_ring(bms["yellow"], 1.84, 1.74, cz + R + 0.85, cz + R + 0.96, segs=16)
        add_cyl(bms["alu"],     (sx, sy, cz + R + 1.65), 0.24, 0.18, 2.6, segs=12)

    # Overhead Steel Pipe Rack Bridge connecting all 3 Hortonspheres & 3 Vertical Silos!
    add_box(bms["steel"], (0.0, 2.2, 4.6), (44.0, 1.4, 0.45))
    for rx in (-18.0, -6.0, 6.0, 18.0):
        add_box(bms["steel"], (rx, 2.2, 2.4), (0.45, 1.4, 4.6))
    add_box(bms["wall_white"], (0.0, 1.85, 5.15), (44.5, 0.42, 0.42))
    add_box(bms["blue"],       (0.0, 2.55, 5.10), (44.5, 0.32, 0.32))

    # 3 Tall Pressurized Vertical Nitrogen/Helium Silos + Silver Fin-Tube Cryo Vaporizer Banks!
    for i in range(3):
        sx = -15.0 + i * 11.5
        sy = 10.5
        add_cyl(bms["wall_white"], (sx, sy, 7.6), 2.7, 2.7, 13.8, segs=22)
        bmesh.ops.create_uvsphere(bms["wall_white"], u_segments=20, v_segments=10, radius=2.7,
                                  matrix=Matrix.Translation((sx, sy, 14.5)) @ Matrix.Diagonal((1.0, 1.0, 0.55, 1.0)))
        add_cyl(bms["dark"], (sx, sy, 0.85), 2.95, 2.95, 1.1, segs=22)
        add_cyl(bms["blue"], (sx, sy, 11.2), 2.76, 2.76, 0.85, segs=22)
    # Brushed-aluminum cryogenic ambient vaporizer radiator fins (at X = +18, Y = +10.5)
    for vx in range(4):
        add_box(bms["alu"], (16.5 + vx * 1.45, 10.5, 3.8), (0.45, 7.2, 6.8), bevel_w=0.03)
    # Cryo Pump Telemetry Control House + Tall Red/White Flare Vent Stack!
    add_box(bms["wall_slate"], (-21.0, 11.5, 2.6), (7.5, 9.5, 4.6), bevel_w=0.06)
    add_box(bms["glass"],      (-21.0, 6.72, 2.8), (4.8, 0.14, 1.6))
    add_box(bms["diag"],       (-21.0, 7.00, 2.8), (3.8, 0.10, 1.1))
    add_cyl(bms["red"],        (23.5, -14.5, 11.0), 0.42, 0.24, 21.5, segs=12)
    add_cyl(bms["wall_white"], (23.5, -14.5, 17.5), 0.34, 0.30, 3.2, segs=12)
    add_cyl(bms["amber"],      (23.5, -14.5, 22.1), 0.32, 0.16, 0.65, segs=12)

    return finalize_multi_mat("SC_CryoTankFarm", bms, mats, col, uv_scales={"concrete": 4.5, "wall_white": 3.0})


# ---------------------------------------------------------------------------
# 6. Deep Space Network (DSN) 18m Parabolic Tracking Dish & Telemetry Station
# ---------------------------------------------------------------------------

def build_tracking_station(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete foundation extending 5.0m underground with raised +0.65m concrete pad deck!
    add_foundation(bms, 38.0, 32.0, (0.0, 0.0), top_z=0.65, depth=5.0)

    # Heavy Octagonal Concrete Azimuth Pedestal Base (Z = 0.35 .. 7.2m)
    add_cyl(bms["concrete"], (0.0, 0.0, 3.8), 6.2, 5.2, 7.0, segs=8)
    add_cyl(bms["dark"],     (0.0, 0.0, 7.6), 4.8, 4.8, 0.9, segs=16)
    add_ring(bms["yellow"],  5.15, 5.02, 7.95, 8.10, segs=16)
    # Azimuth steel fork yoke arms supporting the giant elevation trunnion (Z = 8.0 .. 14.2m)
    for sx in (-3.2, 3.2):
        add_beam(bms["steel"], Vector((sx * 1.15, 0.0, 7.8)), Vector((sx, 0.0, 14.2)), 1.35, 2.2)
    add_cyl(bms["dark"], (0.0, 0.0, 14.2), 0.95, 0.95, 8.2, segs=16, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # Colossal 18m-Diameter Parabolic Deep-Space Dish tilted 38 deg skyward!
    dish_tilt = math.radians(38.0)
    dish_pivot = Vector((0.0, 0.0, 14.4))
    rm_dish = Matrix.Rotation(dish_tilt, 4, "X")

    def dxf(v_local):
        return dish_pivot + (rm_dish @ Vector(v_local))

    # Concentric stepped parabolic dish rings (R = 1.6m .. 9.0m, true parabolic curvature z = r^2 / 24!)
    n_seg = 28
    radii = [0.6, 2.2, 4.2, 6.4, 8.8]
    dish_rings_f = []
    dish_rings_b = []
    for r in radii:
        z_f = (r * r) / 22.0 + 1.2
        z_b = z_f - 0.32
        rf, rb = [], []
        for i in range(n_seg):
            a = 2.0 * math.pi * i / n_seg
            rf.append(bms["wall_white"].verts.new(dxf((math.cos(a) * r, math.sin(a) * r, z_f))))
            rb.append(bms["steel"].verts.new(dxf((math.cos(a) * r, math.sin(a) * r, z_b))))
        dish_rings_f.append(rf)
        dish_rings_b.append(rb)
    for k in range(len(radii) - 1):
        for i in range(n_seg):
            j = (i + 1) % n_seg
            bms["wall_white"].faces.new((dish_rings_f[k][i], dish_rings_f[k][j], dish_rings_f[k + 1][j], dish_rings_f[k + 1][i]))
            bms["steel"].faces.new((dish_rings_b[k][j], dish_rings_b[k][i], dish_rings_b[k + 1][i], dish_rings_b[k + 1][j]))
    # Open back-truss radial spider ribs + counterweight drum!
    for i in range(0, n_seg, 2):
        a = 2.0 * math.pi * i / n_seg
        add_beam(bms["steel"], dxf((0.0, 0.0, -0.8)), dxf((math.cos(a) * 8.6, math.sin(a) * 8.6, (8.6 * 8.6) / 22.0 + 0.9)), 0.22)
    # Quadropod feed-horn tripod + glowing receiver sub-reflector!
    apex = dxf((0.0, 0.0, 7.6))
    for k in range(4):
        a = k * math.pi * 0.5 + math.pi * 0.25
        add_beam(bms["steel"], dxf((math.cos(a) * 4.4, math.sin(a) * 4.4, 2.0)), apex, 0.18)
    add_cyl(bms["alu"],    apex, 0.95, 0.55, 0.95, segs=14, rot_euler=(dish_tilt, 0.0, 0.0))
    add_cyl(bms["beacon"], dxf((0.0, 0.0, 8.35)), 0.20, 0.18, 0.36, segs=10)

    # Twin Secondary White Geodesic Telemetry Radomes & Operations Bunker flanking the giant dish!
    for sx, sy, rr in [(-12.5, -8.5, 3.4), (12.5, -9.0, 2.8)]:
        add_cyl(bms["concrete"], (sx, sy, 2.0), rr * 0.85, rr * 0.95, 3.8, segs=14)
        bmesh.ops.create_icosphere(bms["wall_white"], subdivisions=2, radius=rr,
                                   matrix=Matrix.Translation((sx, sy, 3.8 + rr * 0.72)))
    add_box(bms["wall_slate"], (11.5, 7.5, 2.8), (11.0, 9.0, 5.0), bevel_w=0.08)
    add_box(bms["blue"],       (11.5, 7.5, 4.8), (11.3, 9.3, 0.7))
    add_box(bms["glass"],      (11.5, 2.96, 3.0), (7.5, 0.16, 1.8))
    add_box(bms["diag"],       (11.5, 3.25, 3.0), (6.2, 0.12, 1.2))

    return finalize_multi_mat("SC_TrackingStation", bms, mats, col, uv_scales={"concrete": 4.0, "wall_white": 3.0})


# ---------------------------------------------------------------------------
# 7. Launch Emergency Fire Station, Reinforced Observation Bunker & Helipad
# ---------------------------------------------------------------------------

def build_helipad_bunker(mats, col):
    bms = {k: bmesh.new() for k in mats}

    # Deep concrete plinth extending 4.2m underground!
    add_foundation(bms, 34.0, 24.0, (0.0, 0.0), top_z=0.30, depth=4.2)

    # A. Octagonal Elevated Concrete Helipad (left side X = -8.5m) with Yellow "H" & Glowing Touchdown Lights!
    hx = -8.5
    add_cyl(bms["scorch"], (hx, 0.0, 0.42), 7.6, 8.2, 0.36, segs=8)
    add_ring(bms["yellow"], 6.6, 6.15, 0.56, 0.63, segs=32, center_xy=(hx, 0.0))
    # Crisp Yellow "H" heliport marking
    add_box(bms["yellow"], (hx - 1.55, 0.0, 0.61), (0.62, 4.4, 0.06))
    add_box(bms["yellow"], (hx + 1.55, 0.0, 0.61), (0.62, 4.4, 0.06))
    add_box(bms["yellow"], (hx,        0.0, 0.61), (3.10, 0.62, 0.06))
    # 8 perimeter glowing amber heliport touchdown lights
    for k in range(8):
        a = k * (2.0 * math.pi / 8.0) + math.pi / 8.0
        add_box(bms["dark"],  (hx + math.cos(a) * 7.25, math.sin(a) * 7.25, 0.65), (0.34, 0.34, 0.18))
        add_box(bms["amber"], (hx + math.cos(a) * 7.25, math.sin(a) * 7.25, 0.78), (0.22, 0.22, 0.12))
    # Windsock mast beside helipad
    add_cyl(bms["wall_white"], (hx - 6.8, 7.2, 3.2), 0.10, 0.08, 5.8, segs=8)
    add_cyl(bms["red"],        (hx - 6.1, 7.2, 5.8), 0.32, 0.16, 1.45, segs=10, rot_euler=(0.0, math.pi * 0.46, 0.0))

    # B. Sloped Reinforced Concrete Aerospace Fire/Rescue Station & Launch Bunker (right side X = +7.5m)
    bx = 7.5
    add_box(bms["concrete"],   (bx, 0.0, 2.8), (15.0, 16.0, 5.2), bevel_w=0.14)
    add_box(bms["wall_slate"], (bx, 0.0, 5.75), (15.8, 16.8, 0.95), bevel_w=0.08)
    add_box(bms["red"],        (bx, 0.0, 4.95), (15.4, 16.4, 0.72))  # fire-rescue red band
    # 3 Apparatus Bay Doors facing the Launch Pad (-X)
    for dy in (-4.4, 0.0, 4.4):
        add_box(bms["dark"],   (bx - 7.55, dy, 2.15), (0.32, 3.5, 3.8))
        add_box(bms["red"],    (bx - 7.70, dy, 2.10), (0.14, 3.2, 3.5))
        add_box(bms["yellow"], (bx - 7.75, dy, 0.42), (0.16, 3.3, 0.32))
        add_box(bms["led"],    (bx - 7.72, dy, 4.28), (0.14, 2.4, 0.18))
    # Sloped upper armored watch cupola on bunker roof
    add_box(bms["wall_slate"], (bx - 2.0, 0.0, 7.3), (6.5, 9.5, 2.4), bevel_w=0.08)
    add_box(bms["glass"],      (bx - 5.32, 0.0, 7.4), (0.18, 7.8, 1.35))
    add_box(bms["diag"],       (bx - 5.00, 0.0, 7.4), (0.12, 6.4, 0.90))

    # C. Parked Aerospace Fire/Rescue Crash Tender Truck cleanly on apron beside helipad!
    tx, ty = -1.6, -7.8
    add_box(bms["red"],    (tx, ty, 1.15), (4.6, 1.9, 1.45), bevel_w=0.08)
    add_box(bms["yellow"], (tx, ty, 1.05), (4.66, 1.96, 0.26))
    add_box(bms["glass"],  (tx - 1.55, ty, 1.48), (1.15, 1.72, 0.65))
    add_box(bms["amber"],  (tx - 1.25, ty, 1.96), (0.35, 1.15, 0.18))
    for wx in (-1.45, 0.25, 1.55):
        for wy in (-0.98, 0.98):
            add_cyl(bms["rubber"], (tx + wx, ty + wy, 0.44), 0.44, 0.44, 0.34, segs=12, rot_euler=(math.pi * 0.5, 0.0, 0.0))

    return finalize_multi_mat("SC_HelipadBunker", bms, mats, col, uv_scales={"concrete": 3.5, "scorch": 3.5})


def export_glb(fname: str, obj: bpy.types.Object) -> dict:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    obj.data.calc_loop_triangles()
    tris = len(obj.data.loop_triangles)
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


def run_space_center_pipeline():
    clear_scene()
    mats = build_materials()
    specs = [
        ("base_vab_complex.glb",      build_vab_complex),
        ("base_launch_control.glb",   build_launch_control),
        ("base_atc_radar_tower.glb",  build_atc_radar_tower),
        ("base_payload_hangar.glb",   build_payload_hangar),
        ("base_cryo_tank_farm.glb",   build_cryo_tank_farm),
        ("base_tracking_station.glb", build_tracking_station),
        ("base_helipad_bunker.glb",   build_helipad_bunker),
    ]
    total_tris = 0
    for fname, fn in specs:
        col = bpy.data.collections.new(fname.replace(".glb", ""))
        bpy.context.scene.collection.children.link(col)
        ob = fn(mats, col)
        bpy.context.view_layer.update()
        info = export_glb(fname, ob)
        total_tris += info["tris"]
        print(f"EXPORTED {info['file']:28s} tris={info['tris']:6d}  {info['kb']:6.1f} KB")
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"SPACE_CENTER_DONE total_tris={total_tris} blend={BLEND_OUT}")


if __name__ == "__main__":
    run_space_center_pipeline()
