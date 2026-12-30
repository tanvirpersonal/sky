#!/usr/bin/env python3
"""
AAA Orbital Launch Complex — Golden-Hour Brutalist Concrete & Steel Launchpad
Built in Blender 5.3 -> Exports to assets/models/env/env_launchpad.glb

Coordinate Convention (Blender -> Godot glTF 2.0):
  Blender (X, Y, Z) -> Godot (X, Z, -Y)
  - Rocket centerline at (0, 0), standing on elevated concrete blast pedestal top at Z = +3.20m (Godot Y = +3.20m)
  - Camera faces from Blender -Y (Godot +Z) looking toward Blender +Y (Godot -Z, coastal ocean sunset!)
  - Right of rocket (+X): Brutalist Steel Lattice + Cast-Concrete Spine Umbilical Tower & Blast Blockhouse
  - Left of rocket  (-X): Elevated Spherical White LOX Hortonsphere on 6 concrete columns, Cryo Run-Tanks, Power Shelter
  - Flanking (-18.2, -5.2) & (+19.5, -5.2): Twin Tapered Steel Stadium Floodlight & Lightning Masts (4x2 LED banks + FAA strobes)
  - Center Forecourt (Blender Y = -11.5 -> Godot Z = +11.5): Heavy concrete deck w/ yellow-framed target box & warm amber deck markers
"""

import os
import math
import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_GLB = os.path.join(PROJECT_DIR, "assets", "models", "env", "env_launchpad.glb")
BLEND_OUT = os.path.join(SCRIPT_DIR, "sky_launchpad_tower.blend")

os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)

DECK_Z = 3.20  # Elevated concrete launch table deck height (matches RocketVessel LAUNCHPAD_DECK_Y!)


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
        "concrete":    make_slot_mat("LP_ConcretePad",       (0.54, 0.53, 0.50), 0.04, 0.78),
        "conc_wall":   make_slot_mat("LP_ConcreteWall",      (0.46, 0.45, 0.43), 0.05, 0.80),
        "scorch":      make_slot_mat("LP_ScorchedConcrete",  (0.16, 0.15, 0.15), 0.06, 0.88),
        "hazard":      make_slot_mat("LP_HazardChevron",     (0.86, 0.62, 0.06), 0.12, 0.48),
        "steel":       make_slot_mat("LP_StructuralSteel",   (0.28, 0.31, 0.35), 0.82, 0.42),
        "dark":        make_slot_mat("LP_DarkForgedSteel",   (0.13, 0.15, 0.18), 0.85, 0.46),
        "grating":     make_slot_mat("LP_PlatformGrating",   (0.20, 0.23, 0.27), 0.80, 0.50),
        "white":       make_slot_mat("LP_WhiteAero",         (0.88, 0.89, 0.91), 0.12, 0.36),
        "alu":         make_slot_mat("LP_BrushedAluminum",   (0.72, 0.75, 0.79), 0.90, 0.28),
        "yellow":      make_slot_mat("LP_SafetyYellow",      (0.92, 0.64, 0.04), 0.18, 0.38),
        "rubber":      make_slot_mat("LP_IndustrialRubber",  (0.06, 0.06, 0.07), 0.04, 0.86),
        "glass":       make_slot_mat("LP_IndustrialGlass",   (0.18, 0.38, 0.62), 0.20, 0.08, alpha=0.35),
        "flood_led":   make_slot_mat("LP_FloodBright",       (1.00, 0.97, 0.90), 0.00, 0.10, (1.00, 0.97, 0.90), 14.0),
        "work_led":    make_slot_mat("LP_WorkLED",           (1.00, 0.88, 0.68), 0.00, 0.14, (1.00, 0.88, 0.68), 6.5),
        "amber_light": make_slot_mat("LP_AmberDeckLight",    (1.00, 0.52, 0.08), 0.00, 0.12, (1.00, 0.52, 0.08), 9.5),
        "blast_ember": make_slot_mat("LP_BlastEmber",        (1.00, 0.26, 0.04), 0.00, 0.20, (1.00, 0.26, 0.04), 7.5),
        "red_beacon":  make_slot_mat("LP_WarningRed",        (1.00, 0.08, 0.03), 0.00, 0.12, (1.00, 0.08, 0.03), 10.0),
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


def make_multi_mat_obj(name: str, bms_by_key: dict, mats: dict, col: bpy.types.Collection,
                       location=(0.0, 0.0, 0.0), uv_scales: dict = None,
                       smooth_angle_deg: float = 34.0) -> bpy.types.Object:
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
        project_box_uvs(src_bm, scale=uv_scales.get(key, 2.0))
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
        bmesh.ops.bevel(bm, geom=edges, offset=bevel_w, segments=1, affect='EDGES', clamp_overlap=True)
        verts = list({v for f in bm.faces for v in f.verts})[-len(verts)*4:]
    rm = Matrix.Euler(rot_euler, 'XYZ').to_4x4()
    tm = Matrix.Translation(Vector(center))
    xf = tm @ rm
    # Apply only to newly created vertices if bevel wasn't run; simpler: create in temp bm!


def add_box_clean(bm: bmesh.types.BMesh, center, size_xyz, rot_euler=(0.0, 0.0, 0.0), bevel_w: float = 0.0):
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    sx, sy, sz = size_xyz
    sm = Matrix.Diagonal((sx, sy, sz, 1.0))
    for v in tmp.verts:
        v.co = sm @ v.co
    if bevel_w > 0.0:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel_w, segments=1, affect='EDGES', clamp_overlap=True)
    xf = Matrix.Translation(Vector(center)) @ Euler(rot_euler, 'XYZ').to_matrix().to_4x4()
    for v in tmp.verts:
        v.co = xf @ v.co
    _append_bm(bm, tmp)
    tmp.free()


def add_trapezoid(bm: bmesh.types.BMesh, center_xy, z0: float, z1: float,
                  bot_xy, top_xy, bevel_w: float = 0.0):
    """Sloped battered concrete block/pedestal from z0 to z1."""
    tmp = bmesh.new()
    cx, cy = center_xy
    bx, by = bot_xy[0] * 0.5, bot_xy[1] * 0.5
    tx, ty = top_xy[0] * 0.5, top_xy[1] * 0.5
    v0 = tmp.verts.new((cx - bx, cy - by, z0))
    v1 = tmp.verts.new((cx + bx, cy - by, z0))
    v2 = tmp.verts.new((cx + bx, cy + by, z0))
    v3 = tmp.verts.new((cx - bx, cy + by, z0))
    v4 = tmp.verts.new((cx - tx, cy - ty, z1))
    v5 = tmp.verts.new((cx + tx, cy - ty, z1))
    v6 = tmp.verts.new((cx + tx, cy + ty, z1))
    v7 = tmp.verts.new((cx - tx, cy + ty, z1))
    tmp.faces.new((v3, v2, v1, v0))
    tmp.faces.new((v4, v5, v6, v7))
    tmp.faces.new((v0, v1, v5, v4))
    tmp.faces.new((v1, v2, v6, v5))
    tmp.faces.new((v2, v3, v7, v6))
    tmp.faces.new((v3, v0, v4, v7))
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    if bevel_w > 0.0:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel_w, segments=1, affect='EDGES', clamp_overlap=True)
    _append_bm(bm, tmp)
    tmp.free()


def add_cylinder(bm: bmesh.types.BMesh, p0, p1, r0: float, r1: float = None, segs: int = 16, cap: bool = True):
    if r1 is None:
        r1 = r0
    v0 = Vector(p0)
    v1 = Vector(p1)
    d = v1 - v0
    length = d.length
    if length < 1e-5:
        return
    tmp = bmesh.new()
    bmesh.ops.create_cone(tmp, cap_ends=cap, cap_tris=False, segments=segs, radius1=r0, radius2=r1, depth=length)
    z_axis = d.normalized()
    q = Vector((0.0, 0.0, 1.0)).rotation_difference(z_axis)
    xf = Matrix.Translation((v0 + v1) * 0.5) @ q.to_matrix().to_4x4()
    for v in tmp.verts:
        v.co = xf @ v.co
    _append_bm(bm, tmp)
    tmp.free()


def add_sphere(bm: bmesh.types.BMesh, center, radius: float, segs: int = 28, rings: int = 16):
    tmp = bmesh.new()
    bmesh.ops.create_uvsphere(tmp, u_segments=segs, v_segments=rings, radius=radius)
    tm = Matrix.Translation(Vector(center))
    for v in tmp.verts:
        v.co = tm @ v.co
    _append_bm(bm, tmp)
    tmp.free()


def add_strut(bm: bmesh.types.BMesh, p0, p1, thick: float):
    v0 = Vector(p0)
    v1 = Vector(p1)
    d = v1 - v0
    length = d.length
    if length < 1e-5:
        return
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    sm = Matrix.Diagonal((thick, thick, length, 1.0))
    for v in tmp.verts:
        v.co = sm @ v.co
    q = Vector((0.0, 0.0, 1.0)).rotation_difference(d.normalized())
    xf = Matrix.Translation((v0 + v1) * 0.5) @ q.to_matrix().to_4x4()
    for v in tmp.verts:
        v.co = xf @ v.co
    _append_bm(bm, tmp)
    tmp.free()


def add_railing_run(bm: bmesh.types.BMesh, p0, p1, height: float = 0.85, post_step: float = 2.2):
    v0 = Vector(p0)
    v1 = Vector(p1)
    run = v1 - v0
    dist = run.length
    if dist < 0.2:
        return
    # Top rail + mid rail + toe kick
    add_strut(bm, v0 + Vector((0, 0, height)), v1 + Vector((0, 0, height)), 0.055)
    add_strut(bm, v0 + Vector((0, 0, height * 0.52)), v1 + Vector((0, 0, height * 0.52)), 0.04)
    posts = max(2, int(math.ceil(dist / post_step)) + 1)
    for i in range(posts):
        t = i / float(posts - 1)
        bp = v0.lerp(v1, t)
        add_strut(bm, bp, bp + Vector((0, 0, height)), 0.055)


def _append_bm(dst: bmesh.types.BMesh, src: bmesh.types.BMesh):
    vmap = {}
    for v in src.verts:
        vmap[v.index] = dst.verts.new(v.co)
    src.verts.ensure_lookup_table()
    for f in src.faces:
        try:
            dst.faces.new([vmap[v.index] for v in f.verts])
        except ValueError:
            pass


# ---------------------------------------------------------------------------
# 1. CONCRETE PAD APRON, TARGET MARKING BOX, AMBER DECK MARKERS & CRAWLER RAMP
# ---------------------------------------------------------------------------
def build_pad_apron(mats: dict, col: bpy.types.Collection):
    bms = {k: bmesh.new() for k in ("concrete", "conc_wall", "scorch", "yellow", "white", "grating", "dark", "amber_light")}

    # Heavy octagonal concrete blast apron (R = 29.2m, deep -2.6m skirt so ZERO edge floats on Terra!)
    add_cylinder(bms["concrete"], (0, 0, -2.6), (0, 0, 0.05), 29.6, 29.2, segs=32)

    # Raised concrete forecourt slab sections with expansion-joint grooves in front of pedestal
    add_box_clean(bms["concrete"], (0.0, -12.8, 0.06), (26.0, 14.0, 0.14), bevel_w=0.04)
    # Recessed dark steel drainage trench strips cutting cleanly across the forecourt
    for y_t in (-6.2, -17.5):
        add_box_clean(bms["grating"], (0.0, y_t, 0.13), (24.0, 0.55, 0.04))
    for x_t in (-8.5, 8.5):
        add_box_clean(bms["grating"], (x_t, -12.0, 0.13), (0.52, 11.2, 0.04))

    # Central dark painted Target / Positioning Box right in front of the launch pedestal (Reference centerpiece!)
    box_y = -10.6
    add_box_clean(bms["scorch"], (0.0, box_y, 0.135), (11.2, 5.8, 0.03))
    # Crisp Yellow Safety Frame Borders around the target box
    add_box_clean(bms["yellow"], (0.0, box_y - 2.95, 0.145), (11.6, 0.24, 0.025))
    add_box_clean(bms["yellow"], (0.0, box_y + 2.95, 0.145), (11.6, 0.24, 0.025))
    add_box_clean(bms["yellow"], (-5.70, box_y, 0.145), (0.24, 6.0, 0.025))
    add_box_clean(bms["yellow"], ( 5.70, box_y, 0.145), (0.24, 6.0, 0.025))
    # Bold White Aerospace Pad Emblem inside target box (clean geometric H / Launchpad stencil!)
    add_box_clean(bms["white"], (-1.8, box_y, 0.15), (0.52, 2.7, 0.02))
    add_box_clean(bms["white"], ( 1.8, box_y, 0.15), (0.52, 2.7, 0.02))
    add_box_clean(bms["white"], ( 0.0, box_y, 0.15), (3.6, 0.54, 0.02))
    add_box_clean(bms["white"], ( 0.0, box_y, 0.15), (0.52, 3.8, 0.02))

    # Heavy industrial concrete curbing & yellow safety guardrails along front-right & front-left deck edges
    add_railing_run(bms["yellow"], (10.5, -14.8, 0.12), (22.8, -14.8, 0.12), 0.90)
    add_railing_run(bms["yellow"], (-22.8, -14.8, 0.12), (-10.5, -14.8, 0.12), 0.90)

    # Low concrete blast wall & utility junction boxes on foreground corners (exact bottom-left/right framing!)
    add_box_clean(bms["conc_wall"], (-18.8, -13.6, 0.95), (3.4, 2.2, 1.9), bevel_w=0.06)
    add_box_clean(bms["dark"],      (-18.8, -14.72, 0.95), (1.8, 0.08, 1.25))
    add_box_clean(bms["conc_wall"], ( 19.2, -14.2, 0.65), (3.8, 2.4, 1.3), bevel_w=0.06)

    # 14 Warm Glowing Amber Recessed Deck Perimeter Marker Bollards (iconic golden-hour apron sparkle!)
    amber_pts = [
        (-13.2, -16.2), (-7.6, -16.2), (7.6, -16.2), (13.2, -16.2),
        (-15.5, -11.0), (-15.5, -5.8), (15.5, -11.0), (15.5, -5.8),
        (-10.2,  -7.8), ( 10.2, -7.8), (-12.5,  6.5), ( 12.5,  6.5),
        (-21.5,  -2.0), ( 21.5, -2.0),
    ]
    for ax, ay in amber_pts:
        add_box_clean(bms["dark"], (ax, ay, 0.34), (0.34, 0.34, 0.62), bevel_w=0.03)
        add_box_clean(bms["amber_light"], (ax, ay, 0.66), (0.28, 0.28, 0.24), bevel_w=0.02)

    # Crawlerway concrete approach apron connecting toward -X SpaceCenter Crawlerway
    add_box_clean(bms["concrete"], (-26.5, 0.0, -0.5), (9.5, 16.2, 1.1), bevel_w=0.08)

    make_multi_mat_obj("LP_PadBase", bms, mats, col, uv_scales={"concrete": 4.0, "scorch": 3.0})


# ---------------------------------------------------------------------------
# 2. MONUMENTAL BATTERED CONCRETE LAUNCH PEDESTAL, HAZARD CHEVRONS & BLAST TUNNEL
# ---------------------------------------------------------------------------
def build_launch_pedestal(mats: dict, col: bpy.types.Collection):
    bms = {k: bmesh.new() for k in (
        "conc_wall", "concrete", "scorch", "hazard", "steel", "dark", "grating", "yellow", "blast_ember", "work_led"
    )}

    # Twin massive battered reinforced-concrete side piers flanking the central exhaust flame tunnel!
    # Left pier (X = -8.6..-2.2) & Right pier (X = +2.2..+8.6), height 0 -> DECK_Z (3.20m)
    add_trapezoid(bms["conc_wall"], (-5.5, 0.0), -0.4, DECK_Z - 0.16, (6.8, 12.4), (5.2, 9.6), bevel_w=0.08)
    add_trapezoid(bms["conc_wall"], ( 5.5, 0.0), -0.4, DECK_Z - 0.16, (6.8, 12.4), (5.2, 9.6), bevel_w=0.08)

    # Heavy reinforced concrete bridge lintels spanning front & back above the flame tunnel
    add_box_clean(bms["conc_wall"], (0.0, -3.7, DECK_Z - 0.55), (5.4, 2.2, 1.10), bevel_w=0.06)
    add_box_clean(bms["conc_wall"], (0.0,  3.7, DECK_Z - 0.55), (5.4, 2.2, 1.10), bevel_w=0.06)

    # Heavy sloped outer buttress ribs (6 pairs on front & rear faces for brutalist monumental shadow catch!)
    for side_y in (-1.0, 1.0):
        for rx in (-8.2, -5.5, -2.5, 2.5, 5.5, 8.2):
            add_trapezoid(bms["concrete"], (rx, side_y * 5.65), 0.0, DECK_Z - 0.10, (0.95, 1.6), (0.72, 0.65), bevel_w=0.04)

    # BOLD DIAGONAL YELLOW/BLACK HAZARD CHEVRON BAYS inset cleanly into the battered concrete front & rear faces!
    # (Matches the exact signature twin yellow-black hazard panels flanking the blast tunnel in the reference!)
    tilt_rad = math.atan2(1.4, DECK_Z)
    for side_y in (-1.0, 1.0):
        for cx in (-4.1, 4.1):
            add_box_clean(
                bms["hazard"],
                (cx, side_y * 5.56, DECK_Z * 0.46),
                (2.72, 0.16, DECK_Z * 0.84),
                rot_euler=(side_y * tilt_rad, 0.0, 0.0),
                bevel_w=0.025,
            )
            # Heavy steel recessed frame border around each chevron bay
            add_box_clean(
                bms["dark"],
                (cx, side_y * 5.45, DECK_Z * 0.46),
                (2.94, 0.16, DECK_Z * 0.90),
                rot_euler=(side_y * tilt_rad, 0.0, 0.0),
            )

    # Top reinforced blast table deck slab at Z = DECK_Z (with central circular exhaust aperture R = 2.15m!)
    # 4 heavy deck slabs framing the central 4.3m x 4.3m exhaust opening cleanly
    add_box_clean(bms["concrete"], (-5.2,  0.0, DECK_Z - 0.16), (6.4, 10.2, 0.32), bevel_w=0.05)
    add_box_clean(bms["concrete"], ( 5.2,  0.0, DECK_Z - 0.16), (6.4, 10.2, 0.32), bevel_w=0.05)
    add_box_clean(bms["concrete"], ( 0.0, -3.6, DECK_Z - 0.16), (4.6,  3.0, 0.32), bevel_w=0.05)
    add_box_clean(bms["concrete"], ( 0.0,  3.6, DECK_Z - 0.16), (4.6,  3.0, 0.32), bevel_w=0.05)

    # Armored steel launch mount ring + blast grating collar right around rocket nozzle base at Z = DECK_Z
    segs = 20
    r_in, r_out = 1.95, 2.85
    for i in range(segs):
        a0 = i * (2.0 * math.pi / segs)
        a1 = (i + 1) * (2.0 * math.pi / segs)
        am = (a0 + a1) * 0.5
        rm = (r_in + r_out) * 0.5
        seg_l = 2.0 * rm * math.sin(math.pi / segs) + 0.06
        add_box_clean(
            bms["dark"],
            (math.cos(am) * rm, math.sin(am) * rm, DECK_Z - 0.06),
            (r_out - r_in, seg_l, 0.16),
            rot_euler=(0.0, 0.0, am),
        )

    # Recessed Central Refractory Blast Tunnel & Steel V-Deflector Wedge glowing warm orange under rocket nozzles!
    add_box_clean(bms["scorch"], (0.0, 0.0, 0.12), (4.5, 11.8, 0.24))
    # Angled dark steel exhaust diverter wedge right under the rocket engines
    add_trapezoid(bms["dark"], (0.0, 0.0), 0.22, 1.85, (4.0, 6.2), (3.8, 0.35), bevel_w=0.05)
    # Subtle glowing red-orange blast pit ember strips inside the recessed tunnel (warm under-engine glow!)
    add_box_clean(bms["blast_ember"], (-1.65, 0.0, 1.95), (0.22, 3.6, 0.36))
    add_box_clean(bms["blast_ember"], ( 1.65, 0.0, 1.95), (0.22, 3.6, 0.36))
    add_box_clean(bms["blast_ember"], ( 0.0, 0.0, 1.75), (2.4, 0.35, 0.22))

    # Steel maintenance catwalk platforms + continuous OSHA Yellow Perimeter Railings all around the Y = DECK_Z rim!
    add_box_clean(bms["grating"], (0.0, -5.15, DECK_Z - 0.05), (16.4, 0.85, 0.10))
    add_box_clean(bms["grating"], (0.0,  5.15, DECK_Z - 0.05), (16.4, 0.85, 0.10))
    add_railing_run(bms["yellow"], (-8.2, -5.50, DECK_Z), ( 8.2, -5.50, DECK_Z), 0.92)
    add_railing_run(bms["yellow"], (-8.2,  5.50, DECK_Z), ( 8.2,  5.50, DECK_Z), 0.92)
    add_railing_run(bms["yellow"], (-8.2, -5.50, DECK_Z), (-8.2,  5.50, DECK_Z), 0.92)
    add_railing_run(bms["yellow"], ( 8.2, -5.50, DECK_Z), ( 8.2,  5.50, DECK_Z), 0.92)

    # Diagonal access stairway climbing up front-left corner of the pedestal
    for s in range(10):
        t = s / 9.0
        add_box_clean(bms["grating"], (-9.05, -4.6 + t * 3.8, 0.32 + t * (DECK_Z - 0.42)), (1.1, 0.36, 0.08))
    add_strut(bms["yellow"], (-9.55, -4.7, 0.9), (-9.55, -0.7, DECK_Z + 0.9), 0.055)

    # 4 Armored Base Hold-Down Clamp Piers & Water Deluge Ring Pipes around rocket skirt
    for ang_deg in (45, 135, 225, 315):
        a = math.radians(ang_deg)
        px, py = math.cos(a) * 3.15, math.sin(a) * 3.15
        add_box_clean(bms["steel"], (px, py, DECK_Z + 0.55), (0.85, 0.72, 1.10), rot_euler=(0, 0, a), bevel_w=0.04)
        add_box_clean(bms["dark"],  (math.cos(a) * 2.55, math.sin(a) * 2.55, DECK_Z + 1.02), (0.75, 0.42, 0.34), rot_euler=(0, 0, a))
    # Pedestal top work LED bollards lighting the rocket skirt
    for lx in (-6.2, 6.2):
        add_box_clean(bms["work_led"], (lx, -4.6, DECK_Z + 0.45), (0.45, 0.14, 0.18))

    make_multi_mat_obj(
        "LP_PadPedestal", bms, mats, col,
        uv_scales={"concrete": 3.2, "conc_wall": 3.0, "hazard": 2.6, "scorch": 2.5}
    )


# ---------------------------------------------------------------------------
# 3. MASSIVE ANGLED STEEL HOLD-DOWN STRONGBACK CLAMPS (Articulated Left & Right!)
# ---------------------------------------------------------------------------
def build_strongback_clamps(mats: dict, col: bpy.types.Collection):
    """Iconic heavy angled industrial lattice launch hold-down strongbacks leaning inward from the pedestal!"""
    for side, name in ((-1.0, "LP_Arm_ClampLeft"), (1.0, "LP_Arm_ClampRight")):
        bms = {k: bmesh.new() for k in ("steel", "dark", "alu", "yellow")}
        # Local origin sits right on the pedestal hinge pier at (side * 5.45, 0.0, DECK_Z)
        # Reaches inward cleanly to side-booster shoulder height (Y = DECK_Z + 4.55 = 7.75m, |X| = 2.45m!)
        tip_x = -side * 3.00
        tip_z = 4.55
        # Wide-flange twin structural A-frame legs (wider at base, tapering toward booster cradle!)
        for dy_b, dy_t in ((-0.52, -0.30), (0.52, 0.30)):
            add_strut(bms["steel"], (0.0, dy_b, 0.15), (tip_x, dy_t, tip_z), 0.36)
            add_strut(bms["dark"],  (side * 0.38, dy_b * 0.85, 0.15), (tip_x + side * 0.28, dy_t * 0.85, tip_z - 0.12), 0.22)
        # Heavy cross-plate gussets & truss web diagonals connecting front & back chords
        for k in range(5):
            t0 = k / 5.0
            t1 = (k + 1) / 5.0
            y0 = 0.52 + (0.30 - 0.52) * t0
            y1 = 0.52 + (0.30 - 0.52) * t1
            p_a0 = Vector((tip_x * t0, -y0, 0.15 + tip_z * t0))
            p_b0 = Vector((tip_x * t0,  y0, 0.15 + tip_z * t0))
            p_b1 = Vector((tip_x * t1,  y1, 0.15 + tip_z * t1))
            add_strut(bms["dark"], p_a0, p_b0, 0.15)
            add_strut(bms["dark"], p_a0, p_b1, 0.11)
            # Side depth strut connecting main beam to rear chord
            add_strut(bms["steel"], p_a0, p_a0 + Vector((side * 0.34, 0.0, -0.08)), 0.14)
            add_strut(bms["steel"], p_b0, p_b0 + Vector((side * 0.34, 0.0, -0.08)), 0.14)
        # Heavy forged hydraulic actuator cylinders & base trunnion housing
        add_box_clean(bms["dark"], (0.0, 0.0, 0.38), (1.35, 1.45, 0.88), bevel_w=0.05)
        for dy_h in (-0.28, 0.28):
            add_cylinder(bms["alu"], (-side * 0.85, dy_h, 0.35), (tip_x * 0.56, dy_h * 0.8, tip_z * 0.48), 0.12, 0.10, segs=10)
        # Sleek tapered upper clamp jaw & yellow cushioning bumper gripping rocket cleanly (no blocky cube!)
        add_box_clean(bms["dark"],   (tip_x - side * 0.06, 0.0, tip_z - 0.08), (0.48, 0.82, 0.52), bevel_w=0.04)
        add_box_clean(bms["yellow"], (tip_x - side * 0.26, 0.0, tip_z - 0.08), (0.12, 0.72, 0.40))

        make_multi_mat_obj(name, bms, mats, col, location=(side * 5.45, 0.0, DECK_Z))


# ---------------------------------------------------------------------------
# 4. BRUTALIST STEEL LATTICE & CAST-CONCRETE UMBILICAL TOWER (Right Side, X = +7.4m)
# ---------------------------------------------------------------------------
def build_umbilical_tower(mats: dict, col: bpy.types.Collection):
    bms = {k: bmesh.new() for k in (
        "steel", "dark", "conc_wall", "concrete", "grating", "yellow", "alu", "white", "glass", "work_led", "red_beacon"
    )}

    tx = 7.0    # Tower lattice center X (tight sculptural composition beside rocket!)
    ty = 0.6    # Slightly behind rocket centerline (Blender +Y = Godot -Z)
    hw = 2.00   # Lattice half-width X (total 4.0m)
    hd = 2.00   # Lattice half-depth Y (total 4.0m)
    z0 = 0.0
    levels = 10
    lvl_h = 2.35
    z_top = levels * lvl_h  # 23.5m steel gantry top + 8.0m spire = 31.5m!

    # Heavy cast-concrete tower foundation block tying seamlessly into the launch pedestal
    add_box_clean(bms["conc_wall"], (tx + 0.6, ty, 1.6), (6.4, 5.4, 3.6), bevel_w=0.08)

    # BRUTALIST CAST-CONCRETE ELEVATOR CORE SPINE along outer right flank (+X side of gantry, exact reference match!)
    core_x = tx + hw + 1.15
    add_box_clean(bms["conc_wall"], (core_x, ty, z_top * 0.50), (2.25, 3.65, z_top + 0.6), bevel_w=0.08)
    # Architectural formwork horizontal concrete rib bands + service shaft recesses
    for lv in range(1, levels + 1):
        zz = lv * lvl_h
        add_box_clean(bms["concrete"], (core_x, ty, zz), (2.42, 3.82, 0.24), bevel_w=0.03)
        # Dark service doorway / elevator landing portal facing the lattice bay
        add_box_clean(bms["dark"], (core_x - 1.14, ty, zz - 1.1), (0.12, 1.35, 1.85))
    # Exterior vertical brushed-aluminum cryo pipe bundle bolted up the concrete spine
    for py_off in (-1.05, -0.55, 0.55, 1.05):
        add_cylinder(bms["alu"], (core_x, ty + py_off, 1.5), (core_x, ty + py_off, z_top - 0.5), 0.14, 0.14, segs=10)

    # 4 Heavy Structural Steel Vertical Corner Columns of the Open Lattice Tower
    corners = [
        (tx - hw, ty - hd),
        (tx + hw, ty - hd),
        (tx + hw, ty + hd),
        (tx - hw, ty + hd),
    ]
    for cx, cy in corners:
        add_box_clean(bms["steel"], (cx, cy, z_top * 0.5), (0.34, 0.34, z_top + 0.4), bevel_w=0.02)

    # 10 Open-Truss Structural Stories w/ X-Bracing, Grating Decks, Yellow Handrails, Zigzag Stairs & Warm Deck Lamps!
    for lv in range(levels):
        za = lv * lvl_h
        zb = (lv + 1) * lvl_h
        # Perimeter horizontal steel girders
        for k in range(4):
            p0 = corners[k]
            p1 = corners[(k + 1) % 4]
            add_strut(bms["steel"], (p0[0], p0[1], zb), (p1[0], p1[1], zb), 0.20)
            # Crisp diagonal X-bracing on front (-Y), back (+Y), and rocket-facing (-X) faces
            if k in (0, 2, 3):
                add_strut(bms["dark"], (p0[0], p0[1], za), (p1[0], p1[1], zb), 0.11)
                add_strut(bms["dark"], (p1[0], p1[1], za), (p0[0], p0[1], zb), 0.11)
        # Slotted steel deck grating + interior zigzag staircase
        if lv >= 1:
            add_box_clean(bms["grating"], (tx, ty, za + 0.06), (hw * 2.0 - 0.15, hd * 2.0 - 0.15, 0.10))
            # Yellow OSHA perimeter handrails on front (-Y) and rocket-facing (-X) decks
            add_railing_run(bms["yellow"], (tx - hw, ty - hd - 0.04, za + 0.10), (tx + hw, ty - hd - 0.04, za + 0.10), 0.85, 2.0)
            # Interior diagonal stair run alternating direction each floor
            sx0 = tx - 1.1 if (lv % 2 == 0) else tx + 1.1
            sx1 = tx + 1.1 if (lv % 2 == 0) else tx - 1.1
            add_strut(bms["steel"], (sx0, ty + 0.85, za + 0.1), (sx1, ty + 0.85, zb + 0.1), 0.16)
            # Glowing warm tungsten interior ceiling work lamp on every deck level!
            add_box_clean(bms["work_led"], (tx - 0.3, ty - 0.6, zb - 0.18), (0.95, 0.22, 0.12))

    # Rooftop Machinery Penthouse, Lightning Arrester Spire (Z = 24.0 -> 32.5m) & Pulsing Red FAA Beacon!
    add_box_clean(bms["dark"], (tx + 0.4, ty, z_top + 1.05), (4.6, 3.8, 1.9), bevel_w=0.06)
    add_railing_run(bms["yellow"], (tx - hw, ty - hd, z_top + 0.08), (tx + hw, ty - hd, z_top + 0.08), 0.90)
    # Tapered lightning mast rising cleanly above the gantry (matches towering spire in reference!)
    add_cylinder(bms["steel"], (tx - 0.4, ty, z_top + 1.8), (tx - 0.4, ty, z_top + 5.8), 0.24, 0.12, segs=12)
    add_cylinder(bms["white"], (tx - 0.4, ty, z_top + 5.8), (tx - 0.4, ty, z_top + 8.6), 0.10, 0.04, segs=10)
    add_sphere(bms["red_beacon"], (tx - 0.4, ty, z_top + 8.75), 0.24, segs=14, rings=10)
    # Secondary roof red warning strobe on concrete core corner
    add_sphere(bms["red_beacon"], (core_x + 0.8, ty - 1.4, z_top + 0.65), 0.16, segs=12, rings=8)

    make_multi_mat_obj(
        "LP_UmbilicalTower", bms, mats, col,
        uv_scales={"conc_wall": 3.0, "concrete": 3.0, "steel": 2.0}
    )


# ---------------------------------------------------------------------------
# 5. THREE ARTICULATED OPEN-TRUSS UMBILICAL ACCESS BRIDGES (Hinged at X = +5.35m)
# ---------------------------------------------------------------------------
def build_umbilical_arms(mats: dict, col: bpy.types.Collection):
    """
    Hinged at the rocket-facing tower edge (X = +5.35m, Y = 0.0).
    Arm geometry extends along -X toward rocket centerline (X = 0.0).
    LaunchTowerController slides CrewAccess vertically to pod height & swings all arms +-82 deg on liftoff!
    """
    hinge_x = 5.00
    arm_specs = [
        # (name, z_height, reach_len, width_y, is_crew)
        # All 3 bridges align naturally with standard multi-stage rockets so all 3 visibly span on the pad!
        ("LP_Arm_CrewAccess", 14.8, 3.80, 1.32, True),
        ("LP_Arm_CryoUpper",  11.6, 3.75, 1.12, False),
        ("LP_Arm_CryoCore",    8.4, 3.65, 1.02, False),
    ]
    for name, z_h, reach, wy, is_crew in arm_specs:
        bms = {k: bmesh.new() for k in ("steel", "dark", "grating", "yellow", "alu", "rubber", "work_led")}
        hw = wy * 0.5
        truss_h = 1.35 if is_crew else 1.05
        # Heavy cylindrical tower hinge knuckle at local (0, 0, 0)
        add_cylinder(bms["dark"], (0.0, 0.0, -0.55), (0.0, 0.0, truss_h + 0.35), 0.30, 0.30, segs=12)
        # Slotted walkway deck grating
        add_box_clean(bms["grating"], (-reach * 0.5, 0.0, 0.0), (reach, wy, 0.12))
        # Open-truss side frames (top chord, bottom chord, vertical & diagonal web bars)
        bays = 5
        bay_l = reach / bays
        for sy in (-hw, hw):
            add_strut(bms["steel"], (0.0, sy, 0.05), (-reach, sy, 0.05), 0.12)
            add_strut(bms["steel"], (0.0, sy, truss_h), (-reach, sy, truss_h), 0.11)
            for b in range(bays + 1):
                bx = -b * bay_l
                add_strut(bms["steel"], (bx, sy, 0.05), (bx, sy, truss_h), 0.085)
                if b < bays:
                    add_strut(bms["dark"], (bx, sy, 0.05), (bx - bay_l, sy, truss_h), 0.065)
            # Crisp Yellow OSHA safety handrails along outer bridge edge
            add_railing_run(bms["yellow"], (0.0, sy * 1.04, 0.08), (-reach, sy * 1.04, 0.08), 0.88, 1.8)
        # Overhead aluminum cryo supply hoses + glowing warm walkway strip lamp
        add_cylinder(bms["alu"], (0.0, -hw * 0.5, truss_h - 0.18), (-reach + 0.15, -hw * 0.5, truss_h - 0.18), 0.09, 0.09, segs=10)
        add_cylinder(bms["alu"], (0.0,  hw * 0.5, truss_h - 0.18), (-reach + 0.15,  hw * 0.5, truss_h - 0.18), 0.09, 0.09, segs=10)
        add_box_clean(bms["work_led"], (-reach * 0.5, 0.0, truss_h - 0.10), (reach * 0.55, 0.18, 0.08))
        # Rocket-side quick-disconnect umbilical collar & black rubber bumper
        add_box_clean(bms["dark"],   (-reach - 0.12, 0.0, truss_h * 0.48), (0.34, wy * 0.92, truss_h * 0.78), bevel_w=0.03)
        add_box_clean(bms["rubber"], (-reach - 0.30, 0.0, truss_h * 0.48), (0.14, wy * 0.84, truss_h * 0.68))

        make_multi_mat_obj(name, bms, mats, col, location=(hinge_x, 0.0, z_h))


# ---------------------------------------------------------------------------
# 6. FLANKING SUPPORT FACILITIES: BLOCKHOUSES, LOX HORTONSPHERE, CRYO TANKS & DUCT
# ---------------------------------------------------------------------------
def build_support_facilities(mats: dict, col: bpy.types.Collection):
    bms = {k: bmesh.new() for k in (
        "conc_wall", "concrete", "steel", "dark", "white", "alu", "yellow", "grating", "amber_light", "work_led"
    )}

    # --- A. RIGHT ARMORED BLAST BLOCKHOUSE (X = +17.6, Y = -2.4 -> Godot Z = +2.4) ---
    bx, by = 17.6, -2.4
    add_box_clean(bms["conc_wall"], (bx, by, 2.75), (8.2, 8.4, 5.7), bevel_w=0.10)
    # Concrete roof parapet coping & architectural facade pilasters
    add_box_clean(bms["concrete"],  (bx, by, 5.70), (8.5, 8.7, 0.35), bevel_w=0.05)
    for px in (-3.8, -2.5, 2.5, 3.8):
        add_box_clean(bms["concrete"], (bx + px, by - 4.22, 2.8), (0.48, 0.24, 5.5))
    # Recessed dark corrugated steel roll-up blast door facing front (-Y -> Godot +Z!)
    add_box_clean(bms["dark"], (bx, by - 4.16, 2.25), (4.7, 0.28, 4.3))
    for slat in range(9):
        add_box_clean(bms["steel"], (bx, by - 4.28, 0.45 + slat * 0.44), (4.5, 0.08, 0.14))
    # Concrete overhang lintel + iconic twin bright white doorway strip lamps right above the blast door!
    add_box_clean(bms["dark"], (bx, by - 4.36, 4.55), (5.2, 0.42, 0.28))
    add_box_clean(bms["work_led"], (bx - 1.35, by - 4.44, 4.42), (1.35, 0.16, 0.12))
    add_box_clean(bms["work_led"], (bx + 1.35, by - 4.44, 4.42), (1.35, 0.16, 0.12))
    add_box_clean(bms["amber_light"], (bx - 2.95, by - 4.36, 4.55), (0.28, 0.18, 0.22))
    add_box_clean(bms["amber_light"], (bx + 2.95, by - 4.36, 4.55), (0.28, 0.18, 0.22))
    # Rooftop HVAC condenser & safety rails
    add_box_clean(bms["steel"], (bx + 1.2, by + 0.8, 6.4), (2.6, 2.2, 1.1), bevel_w=0.04)
    add_railing_run(bms["yellow"], (bx - 4.0, by - 4.0, 5.88), (bx + 4.0, by - 4.0, 5.88), 0.85)

    # MASSIVE HORIZONTAL FLANGED CRYO EXHAUST / FEED DUCT connecting Right Blockhouse -> Launch Pedestal!
    add_cylinder(bms["steel"], (7.8, -2.6, 1.45), (13.8, -2.6, 1.45), 0.72, 0.72, segs=18)
    for fx in (9.0, 10.6, 12.2, 13.4):
        add_cylinder(bms["dark"], (fx - 0.10, -2.6, 1.45), (fx + 0.10, -2.6, 1.45), 0.86, 0.86, segs=18)
        # Concrete pipe saddle cradles
        add_box_clean(bms["conc_wall"], (fx, -2.6, 0.45), (0.55, 1.55, 0.90))
    # Secondary parallel brushed-aluminum LOX feed line above main duct
    add_cylinder(bms["alu"], (7.8, -1.5, 2.15), (13.8, -1.5, 2.15), 0.26, 0.26, segs=12)

    # --- B. LEFT ELEVATED SPHERICAL WHITE LOX HORTONSPHERE ON 6 COLUMNS (X = -15.2, Y = +2.4 -> Godot Z = -2.4) ---
    sx, sy, sz_c = -15.2, 2.4, 7.2
    sr = 2.95
    add_sphere(bms["white"], (sx, sy, sz_c), sr, segs=28, rings=18)
    # Equator welded structural ring band & polar cap flange
    add_cylinder(bms["alu"], (sx, sy, sz_c - 0.16), (sx, sy, sz_c + 0.16), sr + 0.08, sr + 0.08, segs=28)
    add_cylinder(bms["steel"], (sx, sy, sz_c + sr - 0.15), (sx, sy, sz_c + sr + 0.50), 0.70, 0.60, segs=14)
    # 6 Tapered Reinforced-Concrete Support Columns + horizontal tie-beams (exact reference silhouette!)
    col_r = 2.48
    for i in range(6):
        a = i * (2.0 * math.pi / 6.0) + math.pi / 6.0
        cx = sx + math.cos(a) * col_r
        cy = sy + math.sin(a) * col_r
        add_cylinder(bms["conc_wall"], (cx, cy, -0.3), (cx, cy, sz_c - 0.45), 0.32, 0.25, segs=12)
        # Concrete collar footing pad
        add_box_clean(bms["concrete"], (cx, cy, 0.22), (0.90, 0.90, 0.48), bevel_w=0.04)
        # Horizontal tie-beam to next column at mid-height
        a2 = (i + 1) * (2.0 * math.pi / 6.0) + math.pi / 6.0
        nx = sx + math.cos(a2) * col_r
        ny = sy + math.sin(a2) * col_r
        add_strut(bms["steel"], (cx, cy, 3.0), (nx, ny, 3.0), 0.16)
        add_strut(bms["steel"], (cx, cy, 5.1), (nx, ny, 5.1), 0.14)
    # Central insulated LOX downcomer pipe + transfer header
    add_cylinder(bms["alu"], (sx, sy, 0.2), (sx, sy, sz_c - sr + 0.2), 0.34, 0.34, segs=12)
    add_cylinder(bms["alu"], (sx, sy, 0.85), (-11.2, 1.5, 0.85), 0.22, 0.22, segs=10)

    # --- C. LEFT TWIN VERTICAL STAINLESS CRYO RUN-TANKS (X = -11.4 & -9.5, Y = +1.5) ---
    for tx_k in (-11.4, -9.5):
        add_cylinder(bms["white"], (tx_k, 1.5, 0.35), (tx_k, 1.5, 4.25), 0.86, 0.86, segs=18)
        add_sphere(bms["alu"], (tx_k, 1.5, 4.25), 0.86, segs=18, rings=10)
        # Bolted steel band ribs & concrete foundation plinth
        add_box_clean(bms["conc_wall"], (tx_k, 1.5, 0.22), (1.95, 1.95, 0.45), bevel_w=0.04)
        for rz in (1.3, 2.7, 3.9):
            add_cylinder(bms["steel"], (tx_k, 1.5, rz - 0.06), (tx_k, 1.5, rz + 0.06), 0.91, 0.91, segs=18)
    # Cryo transfer manifold bridging run-tanks directly into the left pedestal buttress
    add_cylinder(bms["alu"], (-9.5, 1.5, 1.45), (-7.4, 1.5, 1.45), 0.22, 0.22, segs=12)
    add_cylinder(bms["alu"], (-9.5, 0.5, 2.10), (-7.4, 0.5, 2.10), 0.18, 0.18, segs=12)

    # --- D. LEFT GROUND POWER CONCRETE SHELTER (X = -19.2, Y = -5.6 -> Godot Z = +5.6) ---
    px, py = -19.2, -5.6
    add_box_clean(bms["conc_wall"], (px, py, 2.05), (6.2, 5.2, 4.2), bevel_w=0.08)
    add_box_clean(bms["concrete"],  (px, py, 4.22), (6.5, 5.5, 0.28), bevel_w=0.04)
    add_box_clean(bms["dark"],      (px + 0.5, py - 2.62, 1.5), (1.8, 0.14, 2.7))
    add_box_clean(bms["steel"],     (px - 1.5, py - 2.62, 2.2), (1.6, 0.18, 1.25))
    add_box_clean(bms["work_led"],  (px + 0.5, py - 2.68, 3.15), (0.95, 0.14, 0.14))

    make_multi_mat_obj(
        "LP_SupportFacilities", bms, mats, col,
        uv_scales={"conc_wall": 3.0, "concrete": 3.2, "white": 2.4}
    )


# ---------------------------------------------------------------------------
# 7. FOUR TALL TAPERED STEEL STADIUM FLOODLIGHT & LIGHTNING PROTECTION MASTS
# ---------------------------------------------------------------------------
def build_floodlight_masts(mats: dict, col: bpy.types.Collection):
    bms = {k: bmesh.new() for k in ("conc_wall", "steel", "dark", "white", "flood_led", "red_beacon", "yellow")}

    # Two hero flanking stadium floodlight masts framed symmetrically inside the 16:9 launch camera + rear masts!
    mast_specs = [
        # (x, y, lattice_h, spire_h, is_hero_flood)
        (-17.8, -3.2, 20.6, 5.2, True),   # Left hero stadium floodlight tower (just behind left power shelter!)
        ( 18.2, -0.5, 19.2, 4.8, True),   # Right hero stadium floodlight tower (rising cleanly behind right blockhouse!)
        (-18.5, 16.5, 22.0, 5.2, False),  # Rear-left lightning/flood mast
        ( 18.5, 16.5, 22.0, 5.2, False),  # Rear-right lightning/flood mast
    ]

    for mx, my, lh, sh, is_hero in mast_specs:
        # Heavy concrete footing pedestal
        add_trapezoid(bms["conc_wall"], (mx, my), -0.5, 1.15, (2.6, 2.6), (1.95, 1.95), bevel_w=0.05)

        bays = 10
        r_bot = 0.92
        r_top = 0.34
        # 4 Tapered corner steel legs + crisp diagonal X-bracing per bay
        for b in range(bays):
            t0 = b / float(bays)
            t1 = (b + 1) / float(bays)
            z0 = 1.10 + t0 * (lh - 1.10)
            z1 = 1.10 + t1 * (lh - 1.10)
            r0 = r_bot + (r_top - r_bot) * t0
            r1 = r_bot + (r_top - r_bot) * t1
            pts0 = [(mx - r0, my - r0, z0), (mx + r0, my - r0, z0), (mx + r0, my + r0, z0), (mx - r0, my + r0, z0)]
            pts1 = [(mx - r1, my - r1, z1), (mx + r1, my - r1, z1), (mx + r1, my + r1, z1), (mx - r1, my + r1, z1)]
            for k in range(4):
                add_strut(bms["steel"], pts0[k], pts1[k], 0.12 - 0.04 * t0)
                k2 = (k + 1) % 4
                add_strut(bms["dark"], pts1[k], pts1[k2], 0.075)
                add_strut(bms["dark"], pts0[k], pts1[k2], 0.055)
                add_strut(bms["dark"], pts0[k2], pts1[k], 0.055)

        # Top catwalk service ring + angled 4x2 Blazing Stadium LED Floodlight Head aiming toward rocket & front apron!
        add_box_clean(bms["dark"], (mx, my, lh + 0.15), (1.35, 1.35, 0.22))
        # Hero masts face slightly forward (-Y -> Godot +Z) so their blazing 4x2 LED banks gleam directly at camera & rocket!
        aim_target = Vector((0.0, -5.5 if is_hero else 0.0, 0.0))
        to_center = (aim_target - Vector((mx, my, 0.0))).normalized()
        yaw = math.atan2(to_center.y, to_center.x)
        # Angled head mounting bracket
        head_pos = Vector((mx, my, lh + 0.65)) + to_center * 0.52
        tilt = math.radians(18.0 if is_hero else 24.0)
        rot_head = (0.0, tilt, yaw)
        add_box_clean(bms["dark"], head_pos, (0.36, 2.45 if is_hero else 1.65, 1.20), rot_euler=rot_head, bevel_w=0.03)
        # 4x2 individual glowing stadium floodlight lamp cells!
        cols_n = 4 if is_hero else 3
        for ci in range(cols_n):
            u_off = (ci - (cols_n - 1) * 0.5) * 0.54
            for ri in (-0.28, 0.28):
                local_p = Vector((0.20, u_off, ri))
                world_p = head_pos + (Euler(rot_head, 'XYZ').to_matrix() @ local_p)
                add_box_clean(bms["flood_led"], world_p, (0.10, 0.40, 0.38), rot_euler=rot_head)

        # Slender lightning arrester spire & pulsing Red FAA aircraft warning beacon at top!
        add_cylinder(bms["steel"], (mx, my, lh + 0.25), (mx, my, lh + sh * 0.55), 0.14, 0.08, segs=10)
        add_cylinder(bms["white"], (mx, my, lh + sh * 0.55), (mx, my, lh + sh), 0.07, 0.025, segs=8)
        add_sphere(bms["red_beacon"], (mx, my, lh + sh + 0.14), 0.19, segs=12, rings=8)

    make_multi_mat_obj("LP_FloodlightMasts", bms, mats, col, uv_scales={"steel": 2.0, "conc_wall": 2.6})


def main():
    clear_scene()
    col = bpy.data.collections.new("AAA_LaunchComplex")
    bpy.context.scene.collection.children.link(col)
    mats = build_materials()

    build_pad_apron(mats, col)
    build_launch_pedestal(mats, col)
    build_strongback_clamps(mats, col)
    build_umbilical_tower(mats, col)
    build_umbilical_arms(mats, col)
    build_support_facilities(mats, col)
    build_floodlight_masts(mats, col)

    total_verts = sum(len(o.data.vertices) for o in col.objects if o.type == 'MESH')
    total_polys = sum(len(o.data.polygons) for o in col.objects if o.type == 'MESH')
    print(f"Built AAA Golden-Hour Launch Complex: {len(col.objects)} objects | {total_verts:,} verts | {total_polys:,} tris")

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format='GLB',
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_materials='EXPORT',
    )
    print(f"Exported -> {OUT_GLB} ({os.path.getsize(OUT_GLB) / 1024.0:.1f} KB)")


if __name__ == "__main__":
    main()
