"""
Skyward KSP-Grade Rocket Parts, VAB Hangar Vista & 3D Studio Icon Pipeline (Blender 5.3)
- Wires real PBR Normal, Roughness, and Albedo textures (sRGB & Non-Color)
- Models 27 KSP-inspired modular rocket parts (0.625m, 1.25m Mk1, and 1.875m Heavy Mk2)
- Models full enclosed VAB Hangar Interior + Open Hangar Door Space Center Crawlerway Vista
- Exports clean +Y-up GLB assets for Godot 4.8 Forward+
- Renders 27 transparent 3D studio part icons (192x192 PNG) for the KSP 4-column VAB part grid!
"""
import math
import os
import json
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures")
PARTS_OUT = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ENV_OUT = os.path.join(PROJECT_DIR, "assets", "models", "env")
ICONS_OUT = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
BLEND_OUT = os.path.join(SCRIPT_DIR, "rocket_parts.blend")
MANIFEST_OUT = os.path.join(SCRIPT_DIR, "asset_manifest.json")

os.makedirs(PARTS_OUT, exist_ok=True)
os.makedirs(ENV_OUT, exist_ok=True)
os.makedirs(ICONS_OUT, exist_ok=True)

R_SM = 0.34    # 0.68m top node
R_STD = 0.625  # 1.25m Mk1 standard stack radius
R_HVY = 0.94   # 1.88m Mk2 heavy stack radius


# ---------------------------------------------------------------------------
# PBR Material & Texture Loader (Blender 5.3 compliant)
# ---------------------------------------------------------------------------

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "METRIC"
    sc.unit_settings.scale_length = 1.0


def load_tex(filename, is_data=False):
    path = os.path.join(TEX_DIR, filename)
    if not os.path.exists(path):
        return None
    for im in bpy.data.images:
        if im.filepath_raw == path:
            return im
    im = bpy.data.images.load(path, check_existing=True)
    im.filepath_raw = path
    im.colorspace_settings.name = "Non-Color" if is_data else "sRGB"
    return im


def make_material(name, base_color, metallic=0.0, roughness=0.38,
                  emission=None, emission_strength=0.0, coat=0.0,
                  albedo_tex=None, rough_tex=None, normal_tex=None, normal_strength=0.45):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None) or nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    rgba = (*base_color[:3], 1.0)
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Metallic"].default_value = float(metallic)
    bsdf.inputs["Roughness"].default_value = float(roughness)
    if "Coat Weight" in bsdf.inputs and coat > 0.0:
        bsdf.inputs["Coat Weight"].default_value = float(coat)
        bsdf.inputs["Coat Roughness"].default_value = 0.14
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = float(emission_strength)

    if albedo_tex:
        im = load_tex(albedo_tex, is_data=False)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage")
            tn.image = im
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])

    if rough_tex:
        im = load_tex(rough_tex, is_data=True)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage")
            tn.image = im
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Roughness"])

    if normal_tex:
        im = load_tex(normal_tex, is_data=True)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage")
            tn.image = im
            nm = nt.nodes.new("ShaderNodeNormalMap")
            nm.inputs["Strength"].default_value = float(normal_strength)
            nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
            nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])

    mat.diffuse_color = rgba
    return mat


def build_palette():
    return {
        "white_hull":   make_material("M_WhiteHull",   (0.86, 0.87, 0.89), metallic=0.04, roughness=0.30, coat=0.18,
                                      rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png", normal_strength=0.38),
        "off_white":    make_material("M_OffWhite",    (0.74, 0.75, 0.78), metallic=0.08, roughness=0.38,
                                      rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png", normal_strength=0.32),
        "charcoal":     make_material("M_Charcoal",    (0.08, 0.09, 0.11), metallic=0.14, roughness=0.46,
                                      rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png", normal_strength=0.30),
        "heatshield":   make_material("M_HeatShield",  (0.06, 0.042, 0.032), metallic=0.06, roughness=0.68,
                                      normal_tex="T_AeroHull_Normal.png", normal_strength=0.25),
        "ablator":      make_material("M_Ablator",     (0.16, 0.085, 0.045), metallic=0.08, roughness=0.64,
                                      normal_tex="T_AeroHull_Normal.png", normal_strength=0.35),
        "steel":        make_material("M_Steel",       (0.62, 0.65, 0.70), metallic=0.92, roughness=0.26,
                                      rough_tex="T_AeroHull_Roughness.png"),
        "dark_metal":   make_material("M_DarkMetal",   (0.20, 0.22, 0.25), metallic=0.88, roughness=0.36,
                                      rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png", normal_strength=0.25),
        "nozzle_ext":   make_material("M_NozzleExt",   (0.14, 0.14, 0.16), metallic=0.92, roughness=0.32),
        "nozzle_in":    make_material("M_NozzleIn",    (0.30, 0.15, 0.08), metallic=0.82, roughness=0.42,
                                      emission=(0.45, 0.16, 0.05), emission_strength=0.30),
        "copper":       make_material("M_Copper",      (0.82, 0.45, 0.22), metallic=0.96, roughness=0.24),
        "gold_foil":    make_material("M_GoldFoil",    (0.95, 0.70, 0.14), metallic=0.96, roughness=0.22,
                                      normal_tex="T_GoldFoil_Normal.png", normal_strength=0.85),
        "orange":       make_material("M_AeroOrange",  (0.88, 0.30, 0.06), metallic=0.03, roughness=0.36, coat=0.12,
                                      rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png", normal_strength=0.32),
        "cryo_orange":  make_material("M_CryoOrange",  (0.82, 0.36, 0.10), metallic=0.02, roughness=0.52,
                                      normal_tex="T_GoldFoil_Normal.png", normal_strength=0.22),
        "red_stripe":   make_material("M_AeroRed",     (0.80, 0.09, 0.07), metallic=0.03, roughness=0.34),
        "yellow_haz":   make_material("M_HazardYellow",(0.94, 0.70, 0.05), metallic=0.04, roughness=0.38),
        "glass_cyan":   make_material("M_CockpitGlass",(0.06, 0.26, 0.38), metallic=0.15, roughness=0.06,
                                      emission=(0.14, 0.56, 0.80), emission_strength=0.75, coat=0.8),
        "led_green":    make_material("M_LedGreen",    (0.12, 0.95, 0.38), metallic=0.0, roughness=0.18,
                                      emission=(0.18, 1.0, 0.45), emission_strength=2.5),
        "led_red":      make_material("M_LedRed",      (0.95, 0.12, 0.08), metallic=0.0, roughness=0.18,
                                      emission=(1.0, 0.15, 0.08), emission_strength=3.0),
        "warm_light":   make_material("M_WarmLight",   (1.0, 0.95, 0.84), metallic=0.0, roughness=0.2,
                                      emission=(1.0, 0.94, 0.80), emission_strength=4.5),
        "skylight":     make_material("M_Skylight",    (0.78, 0.90, 1.0), metallic=0.0, roughness=0.2,
                                      emission=(0.72, 0.86, 1.0), emission_strength=2.2),
        "solar_blue":   make_material("M_SolarCell",   (0.04, 0.12, 0.36), metallic=0.35, roughness=0.12, coat=0.6,
                                      albedo_tex="T_SolarCell_Albedo.png", normal_tex="T_SolarCell_Normal.png", normal_strength=0.55),
        "helium_blue":  make_material("M_HeliumBlue",  (0.15, 0.40, 0.72), metallic=0.18, roughness=0.30),
        "concrete":     make_material("M_Concrete",    (0.36, 0.37, 0.38), metallic=0.0, roughness=0.68,
                                      albedo_tex="T_HangarFloor_Albedo.png", rough_tex="T_HangarFloor_Roughness.png",
                                      normal_tex="T_HangarFloor_Normal.png", normal_strength=0.55),
        "concrete_dark":make_material("M_ConcreteDark",(0.17, 0.18, 0.20), metallic=0.0, roughness=0.82),
        "hangar_wall":  make_material("M_HangarWall",  (0.24, 0.27, 0.31), metallic=0.45, roughness=0.54,
                                      normal_tex="T_AeroHull_Normal.png", normal_strength=0.35),
        "hangar_beam":  make_material("M_HangarBeam",  (0.15, 0.17, 0.20), metallic=0.72, roughness=0.44),
        "tower_red":    make_material("M_TowerRed",    (0.76, 0.12, 0.09), metallic=0.28, roughness=0.46),
        "grass":        make_material("M_Grass",       (0.22, 0.44, 0.14), metallic=0.0, roughness=0.92,
                                      albedo_tex="T_Grass_Albedo.png"),
        "tree_green":   make_material("M_TreeFoliage", (0.14, 0.34, 0.11), metallic=0.0, roughness=0.90),
        "tree_trunk":   make_material("M_TreeTrunk",   (0.26, 0.18, 0.11), metallic=0.0, roughness=0.92),
        "asphalt":      make_material("M_Asphalt",     (0.18, 0.19, 0.21), metallic=0.0, roughness=0.84,
                                      albedo_tex="T_Asphalt_Albedo.png"),
        "road_white":   make_material("M_RoadWhite",   (0.88, 0.89, 0.88), metallic=0.0, roughness=0.72),
        "chute_fabric": make_material("M_ChuteOrange", (0.94, 0.34, 0.06), metallic=0.0, roughness=0.78),
        "chute_white":  make_material("M_ChuteWhite",  (0.92, 0.92, 0.90), metallic=0.0, roughness=0.78),
        "chute_cord":   make_material("M_ChuteCord",   (0.75, 0.75, 0.72), metallic=0.0, roughness=0.82),
    }


# ---------------------------------------------------------------------------
# BMesh Builder with World-Scale Cylindrical/Box UVs & Clean Normals
# ---------------------------------------------------------------------------

class PartMeshBuilder:
    def __init__(self, name, mat_list, uv_scale=0.55):
        self.name = name
        self.mat_list = list(mat_list)
        self.mat_map = {m.name: idx for idx, m in enumerate(self.mat_list)}
        self.bm = bmesh.new()
        self.uv_scale = uv_scale

    def _mat_idx(self, mat):
        if mat.name not in self.mat_map:
            self.mat_map[mat.name] = len(self.mat_list)
            self.mat_list.append(mat)
        return self.mat_map[mat.name]

    def add_lathe(self, profile_rz, segments=36, mat=None, cap_bottom=True,
                  cap_top=True, offset=(0, 0, 0), rot_euler=(0, 0, 0), mat_per_band=None):
        off = Vector(offset)
        rmat = Euler(rot_euler, 'XYZ').to_matrix().to_4x4()
        xform = Matrix.Translation(off) @ rmat

        rings = []
        for r, z in profile_rz:
            ring = []
            for s in range(segments):
                ang = (2.0 * math.pi * s) / segments
                p = xform @ Vector((r * math.cos(ang), r * math.sin(ang), z))
                ring.append(self.bm.verts.new(p))
            rings.append(ring)

        default_mi = self._mat_idx(mat) if mat else 0
        for bi in range(len(rings) - 1):
            r0, r1 = rings[bi], rings[bi + 1]
            mi = self._mat_idx(mat_per_band[bi]) if (mat_per_band and bi < len(mat_per_band) and mat_per_band[bi]) else default_mi
            for s in range(segments):
                sn = (s + 1) % segments
                try:
                    f = self.bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
                    f.material_index = mi
                    f.smooth = True
                except ValueError:
                    pass

        if cap_bottom and profile_rz[0][0] > 1e-4:
            mi = self._mat_idx(mat_per_band[0]) if (mat_per_band and mat_per_band[0]) else default_mi
            c_vert = self.bm.verts.new(xform @ Vector((0, 0, profile_rz[0][1])))
            r0 = rings[0]
            for s in range(segments):
                sn = (s + 1) % segments
                try:
                    f = self.bm.faces.new((c_vert, r0[sn], r0[s]))
                    f.material_index = mi
                    f.smooth = False
                except ValueError:
                    pass

        if cap_top and profile_rz[-1][0] > 1e-4:
            mi = self._mat_idx(mat_per_band[-1]) if (mat_per_band and mat_per_band[-1]) else default_mi
            c_vert = self.bm.verts.new(xform @ Vector((0, 0, profile_rz[-1][1])))
            r1 = rings[-1]
            for s in range(segments):
                sn = (s + 1) % segments
                try:
                    f = self.bm.faces.new((c_vert, r1[s], r1[sn]))
                    f.material_index = mi
                    f.smooth = False
                except ValueError:
                    pass

    def add_cylinder(self, r_bottom, r_top, z0, z1, segments=28, mat=None,
                     cap_bottom=True, cap_top=True, offset=(0, 0, 0), rot_euler=(0, 0, 0)):
        self.add_lathe([(r_bottom, z0), (r_top, z1)], segments=segments, mat=mat,
                       cap_bottom=cap_bottom, cap_top=cap_top, offset=offset, rot_euler=rot_euler)

    def add_checkered_cylinder(self, radius, z0, z1, segments=36, bands=4,
                               mat_a=None, mat_b=None, offset=(0, 0, 0)):
        off = Vector(offset)
        rings = []
        for zi in range(2):
            z = z0 if zi == 0 else z1
            ring = []
            for s in range(segments):
                ang = (2.0 * math.pi * s) / segments
                ring.append(self.bm.verts.new(off + Vector((radius * math.cos(ang), radius * math.sin(ang), z))))
            rings.append(ring)
        mia = self._mat_idx(mat_a)
        mib = self._mat_idx(mat_b)
        seg_per_quad = max(1, segments // bands)
        for s in range(segments):
            sn = (s + 1) % segments
            f = self.bm.faces.new((rings[0][s], rings[0][sn], rings[1][sn], rings[1][s]))
            f.material_index = mia if ((s // seg_per_quad) % 2 == 0) else mib
            f.smooth = True

    def add_box(self, size_xyz, center=(0, 0, 0), rot_euler=(0, 0, 0), mat=None, bevel_amt=0.0):
        mi = self._mat_idx(mat) if mat else 0
        rmat = Euler(rot_euler, 'XYZ').to_matrix().to_4x4()
        sx, sy, sz = size_xyz
        xform = Matrix.Translation(Vector(center)) @ rmat @ Matrix.Diagonal((sx, sy, sz, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=xform)
        verts = set(res["verts"])
        faces = [f for f in self.bm.faces if all(v in verts for v in f.verts)]
        for f in faces:
            f.material_index = mi
            f.smooth = False
        if bevel_amt > 0.0:
            edges = list({e for f in faces for e in f.edges})
            bmesh.ops.bevel(self.bm, geom=edges, offset=bevel_amt, segments=1,
                            affect='EDGES', clamp_overlap=True)

    def add_sphere(self, radius, center=(0, 0, 0), segments=16, rings=10, mat=None, scale=(1, 1, 1)):
        mi = self._mat_idx(mat) if mat else 0
        xform = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segments, v_segments=rings,
                                        radius=radius, matrix=xform)
        verts = set(res["verts"])
        for f in self.bm.faces:
            if all(v in verts for v in f.verts):
                f.material_index = mi
                f.smooth = True

    def add_strut(self, p0, p1, radius, segments=10, mat=None):
        v0, v1 = Vector(p0), Vector(p1)
        diff = v1 - v0
        length = diff.length
        if length < 1e-5:
            return
        mid = (v0 + v1) * 0.5
        quat = Vector((0, 0, 1)).rotation_difference(diff.normalized())
        self.add_cylinder(radius, radius, -length * 0.5, length * 0.5,
                          segments=segments, mat=mat, offset=mid, rot_euler=quat.to_euler())

    def add_ring_bolts(self, radius, z, count, bolt_r=0.016, bolt_h=0.022, mat=None):
        for i in range(count):
            ang = 2.0 * math.pi * i / count
            self.add_cylinder(bolt_r, bolt_r, z - bolt_h * 0.5, z + bolt_h * 0.5,
                              segments=6, mat=mat, offset=(radius * math.cos(ang), radius * math.sin(ang), 0))

    def finalize(self, collection, location=(0, 0, 0), sharp_angle_deg=34.0):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)

        uv_layer = self.bm.loops.layers.uv.verify()
        sc = self.uv_scale
        for f in self.bm.faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    u, v = co.x * sc, co.y * sc
                elif ax >= ay:
                    u, v = co.y * sc, co.z * sc
                else:
                    u, v = co.x * sc, co.z * sc
                loop[uv_layer].uv = (u, v)

        used_idx = sorted({f.material_index for f in self.bm.faces})
        remap = {old_i: new_i for new_i, old_i in enumerate(used_idx)}
        for f in self.bm.faces:
            f.material_index = remap[f.material_index]
        pruned_mats = [self.mat_list[i] for i in used_idx]

        mesh = bpy.data.meshes.new(self.name + "_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()

        for m in pruned_mats:
            mesh.materials.append(m)

        thresh = math.radians(sharp_angle_deg)
        bm2 = bmesh.new()
        bm2.from_mesh(mesh)
        bm2.edges.ensure_lookup_table()
        sharp_flags = [(e.calc_face_angle(0.0) > thresh if len(e.link_faces) == 2 else True) for e in bm2.edges]
        bm2.free()

        if len(mesh.edges) > 0:
            sh_attr = mesh.attributes.get("sharp_edge") or mesh.attributes.new("sharp_edge", "BOOLEAN", "EDGE")
            for idx, is_sharp in enumerate(sharp_flags):
                if idx < len(sh_attr.data):
                    sh_attr.data[idx].value = is_sharp

        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = Vector(location)
        collection.objects.link(obj)
        return obj


def make_collection(name):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


# ---------------------------------------------------------------------------
# 27 KSP Rocket Parts Builders
# ---------------------------------------------------------------------------

def build_command_pod(col, P):
    """Mk1 Command Pod: H=1.50m (-0.75..+0.75), bottom R=0.625, top R=0.34."""
    b = PartMeshBuilder("CommandPod", [P["charcoal"], P["heatshield"], P["steel"]])
    profile = [
        (0.625, -0.75), (0.636, -0.72), (0.636, -0.60), (0.618, -0.58),
        (0.560, -0.25), (0.455,  0.22), (0.365,  0.58), (0.355,  0.64), (0.340,  0.75),
    ]
    bands = [P["heatshield"], P["heatshield"], P["dark_metal"], P["charcoal"],
             P["charcoal"], P["charcoal"], P["dark_metal"], P["steel"]]
    b.add_lathe(profile, segments=36, mat=P["charcoal"], mat_per_band=bands)
    b.add_lathe([(0.470, 0.16), (0.432, 0.34)], segments=36, mat=P["off_white"], cap_bottom=False, cap_top=False)
    b.add_lathe([(0.625, -0.57), (0.612, -0.50)], segments=36, mat=P["orange"], cap_bottom=False, cap_top=False)
    for i in range(8):
        ang = i * (2.0 * math.pi / 8.0) + math.pi / 8.0
        b.add_strut((0.605 * math.cos(ang), 0.605 * math.sin(ang), -0.52),
                    (0.372 * math.cos(ang), 0.372 * math.sin(ang),  0.54), 0.014, segments=6, mat=P["dark_metal"])
    ht = math.radians(17.0)
    b.add_box((0.32, 0.08, 0.50), center=(0.0, -0.50, -0.10), rot_euler=(ht, 0, 0), mat=P["off_white"], bevel_amt=0.015)
    b.add_box((0.26, 0.05, 0.44), center=(0.0, -0.525, -0.10), rot_euler=(ht, 0, 0), mat=P["charcoal"], bevel_amt=0.01)
    b.add_box((0.09, 0.04, 0.025), center=(0.08, -0.555, -0.10), rot_euler=(ht, 0, 0), mat=P["orange"])
    b.add_cylinder(0.135, 0.125, -0.05, 0.05, segments=20, mat=P["steel"], offset=(0.0, -0.445, 0.25), rot_euler=(math.pi * 0.5 + ht, 0, 0))
    b.add_cylinder(0.102, 0.102, -0.02, 0.055, segments=20, mat=P["glass_cyan"], offset=(0.0, -0.445, 0.25), rot_euler=(math.pi * 0.5 + ht, 0, 0))
    for sx in (-1, 1):
        b.add_cylinder(0.085, 0.075, -0.04, 0.04, segments=16, mat=P["steel"], offset=(sx * 0.44, 0.0, 0.24), rot_euler=(0, sx * (math.pi * 0.5 - ht), 0))
        b.add_cylinder(0.062, 0.062, -0.01, 0.045, segments=16, mat=P["glass_cyan"], offset=(sx * 0.44, 0.0, 0.24), rot_euler=(0, sx * (math.pi * 0.5 - ht), 0))
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        b.add_box((0.08, 0.08, 0.09), center=(0.39 * math.cos(ang), 0.39 * math.sin(ang), 0.48), rot_euler=(0, 0, ang), mat=P["off_white"])
        b.add_cylinder(0.014, 0.024, 0.0, 0.05, segments=10, mat=P["dark_metal"], offset=(0.43 * math.cos(ang), 0.43 * math.sin(ang), 0.48), rot_euler=(0, math.pi * 0.5, ang))
    return [b.finalize(col)]


def build_command_pod_heavy(col, P):
    """Mk1-3 Apollo 3-Crew Heavy Command Pod: H=1.70m (-0.85..+0.85), bottom R=0.94, top R=0.34."""
    b = PartMeshBuilder("CommandPodHeavy", [P["white_hull"], P["charcoal"], P["steel"], P["glass_cyan"]])
    profile = [
        (0.94, -0.85), (0.955, -0.81), (0.955, -0.68), (0.92, -0.62),
        (0.76, -0.10), (0.55,   0.42), (0.39,   0.72), (0.35,  0.78), (0.34, 0.85),
    ]
    bands = [P["heatshield"], P["dark_metal"], P["charcoal"], P["white_hull"],
             P["white_hull"], P["charcoal"], P["dark_metal"], P["steel"]]
    b.add_lathe(profile, segments=40, mat=P["white_hull"], mat_per_band=bands)
    # 3 Apollo crew observation windows across -Y front arc
    ht = math.radians(24.0)
    for ang_deg in (-22.0, 0.0, 22.0):
        a = math.radians(ang_deg) - math.pi * 0.5
        wx, wy = 0.63 * math.cos(a), 0.63 * math.sin(a)
        b.add_box((0.16, 0.07, 0.14), center=(wx, wy, 0.16), rot_euler=(ht, 0, a + math.pi * 0.5), mat=P["dark_metal"], bevel_amt=0.01)
        b.add_box((0.12, 0.08, 0.10), center=(wx, wy, 0.16), rot_euler=(ht, 0, a + math.pi * 0.5), mat=P["glass_cyan"])
    # Heavy crew side hatch
    b.add_box((0.40, 0.08, 0.54), center=(0.0, -0.78, -0.26), rot_euler=(ht, 0, 0), mat=P["off_white"], bevel_amt=0.015)
    b.add_box((0.12, 0.05, 0.04), center=(0.12, -0.82, -0.26), rot_euler=(ht, 0, 0), mat=P["orange"])
    # 4 recessed RCS pods
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        b.add_box((0.11, 0.11, 0.14), center=(0.52 * math.cos(ang), 0.52 * math.sin(ang), 0.50), rot_euler=(0, 0, ang), mat=P["dark_metal"])
    return [b.finalize(col)]


def build_probe_core(col, P):
    """OKTO Autonomous Probe Core: H=0.44m (-0.22..+0.22), R=0.625 octagonal gold-foil satellite bus."""
    b = PartMeshBuilder("ProbeCore", [P["gold_foil"], P["dark_metal"], P["steel"], P["glass_cyan"], P["led_green"]])
    b.add_cylinder(0.60, 0.60, -0.22, -0.17, segments=32, mat=P["dark_metal"])
    b.add_cylinder(0.60, 0.60,  0.17,  0.22, segments=32, mat=P["dark_metal"])
    b.add_cylinder(0.625, 0.625, -0.17, 0.17, segments=8, mat=P["gold_foil"])
    for i in range(8):
        ang = i * (2.0 * math.pi / 8.0)
        b.add_box((0.06, 0.10, 0.36), center=(0.60 * math.cos(ang), 0.60 * math.sin(ang), 0.0), rot_euler=(0, 0, ang), mat=P["dark_metal"])
        if i % 2 == 0:
            a2 = ang + math.pi / 8.0
            b.add_cylinder(0.055, 0.050, 0.0, 0.05, segments=14, mat=P["steel"],
                           offset=(0.57 * math.cos(a2), 0.57 * math.sin(a2), 0.0), rot_euler=(0, math.pi * 0.5, a2))
            b.add_cylinder(0.038, 0.038, 0.04, 0.055, segments=14, mat=P["glass_cyan"],
                           offset=(0.57 * math.cos(a2), 0.57 * math.sin(a2), 0.0), rot_euler=(0, math.pi * 0.5, a2))
        else:
            a2 = ang + math.pi / 8.0
            b.add_sphere(0.024, center=(0.585 * math.cos(a2), 0.585 * math.sin(a2), 0.08), segments=8, rings=6, mat=P["led_green"])
    return [b.finalize(col)]


def build_fuel_tank_tiny(col, P):
    """FL-T100 Compact Tank: H=0.70m (-0.35..+0.35), R=0.625."""
    b = PartMeshBuilder("FuelTankTiny", [P["white_hull"], P["orange"], P["dark_metal"], P["steel"]])
    profile = [(0.625, -0.35), (0.636, -0.33), (0.636, -0.27), (0.622, -0.25),
               (0.622,  0.25), (0.636,  0.27), (0.636,  0.33), (0.625,  0.35)]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["white_hull"], P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["white_hull"], mat_per_band=bands)
    b.add_lathe([(0.625, -0.10), (0.625, 0.10)], segments=36, mat=P["orange"], cap_bottom=False, cap_top=False)
    b.add_cylinder(0.030, 0.030, -0.26, 0.26, segments=10, mat=P["steel"], offset=(0.642, 0.0, 0.0))
    return [b.finalize(col)]


def build_fuel_tank_small(col, P):
    """FL-T200 Fuel Tank: H=1.20m (-0.60..+0.60), R=0.625."""
    b = PartMeshBuilder("FuelTankSmall", [P["white_hull"], P["orange"], P["dark_metal"], P["steel"]])
    profile = [
        (0.625, -0.60), (0.638, -0.58), (0.638, -0.51), (0.620, -0.49),
        (0.620, -0.18), (0.624, -0.17), (0.624,  0.17), (0.620,  0.18),
        (0.620,  0.49), (0.638,  0.51), (0.638,  0.58), (0.625,  0.60),
    ]
    bands = [P["dark_metal"], P["dark_metal"], P["steel"], P["white_hull"], P["charcoal"],
             P["orange"], P["charcoal"], P["white_hull"], P["steel"], P["dark_metal"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["white_hull"], mat_per_band=bands)
    b.add_cylinder(0.036, 0.036, -0.52, 0.52, segments=12, mat=P["steel"], offset=(0.648, 0.0, 0.0))
    for zc in (-0.36, 0.0, 0.36):
        b.add_box((0.08, 0.11, 0.045), center=(0.635, 0.0, zc), mat=P["dark_metal"])
    b.add_box((0.22, 0.04, 0.24), center=(0.0, -0.622, 0.0), mat=P["off_white"], bevel_amt=0.008)
    b.add_cylinder(0.032, 0.032, -0.02, 0.02, segments=12, mat=P["copper"], offset=(0.0, -0.645, 0.0), rot_euler=(math.pi * 0.5, 0, 0))
    return [b.finalize(col)]


def build_fuel_tank_large(col, P):
    """FL-T800 Jumbo Tank: H=2.80m (-1.40..+1.40), R=0.625."""
    b = PartMeshBuilder("FuelTankLarge", [P["white_hull"], P["charcoal"], P["dark_metal"], P["steel"]])
    profile = [
        (0.625, -1.40), (0.642, -1.37), (0.642, -1.26), (0.622, -1.23),
        (0.622, -0.65), (0.638, -0.63), (0.638, -0.57), (0.622, -0.55),
        (0.622,  0.55), (0.638,  0.57), (0.638,  0.63), (0.622,  0.65),
        (0.622,  1.23), (0.642,  1.26), (0.642,  1.37), (0.625,  1.40),
    ]
    bands = [P["dark_metal"], P["dark_metal"], P["steel"], P["white_hull"],
             P["steel"], P["dark_metal"], P["steel"], P["white_hull"],
             P["steel"], P["dark_metal"], P["steel"], P["white_hull"],
             P["steel"], P["dark_metal"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["white_hull"], mat_per_band=bands)
    b.add_checkered_cylinder(0.626, 0.68, 1.18, segments=36, bands=4, mat_a=P["charcoal"], mat_b=P["white_hull"])
    b.add_checkered_cylinder(0.626, -1.18, -0.68, segments=36, bands=4, mat_a=P["white_hull"], mat_b=P["charcoal"])
    b.add_lathe([(0.626, -0.14), (0.626, 0.14)], segments=36, mat=P["orange"], cap_bottom=False, cap_top=False)
    for sx in (-1, 1):
        b.add_cylinder(0.038, 0.038, -1.28, 1.28, segments=12, mat=P["steel"], offset=(sx * 0.652, 0.0, 0.0))
        for zc in (-1.0, -0.35, 0.35, 1.0):
            b.add_box((0.08, 0.10, 0.05), center=(sx * 0.635, 0.0, zc), mat=P["dark_metal"])
    b.add_box((0.09, 0.06, 2.52), center=(0.0, 0.635, 0.0), mat=P["off_white"], bevel_amt=0.01)
    return [b.finalize(col)]


def build_fuel_tank_heavy(col, P):
    """Rockomax X200-32 Heavy Cryo Core Tank: H=2.60m (-1.30..+1.30), R=0.94."""
    b = PartMeshBuilder("FuelTankHeavy", [P["cryo_orange"], P["white_hull"], P["charcoal"], P["dark_metal"], P["steel"]])
    profile = [
        (0.94,  -1.30), (0.96,  -1.26), (0.96,  -1.14), (0.935, -1.10),
        (0.935, -0.82), (0.942, -0.80), (0.942,  0.80), (0.935,  0.82),
        (0.935,  1.10), (0.96,   1.14), (0.96,   1.26), (0.94,   1.30),
    ]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["white_hull"], P["charcoal"],
             P["cryo_orange"], P["charcoal"], P["white_hull"], P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=40, mat=P["cryo_orange"], mat_per_band=bands)
    for sx in (-1, 1):
        b.add_cylinder(0.052, 0.052, -1.18, 1.18, segments=14, mat=P["steel"], offset=(sx * 0.975, 0.0, 0.0))
        for zc in (-0.85, 0.0, 0.85):
            b.add_box((0.10, 0.14, 0.07), center=(sx * 0.955, 0.0, zc), mat=P["dark_metal"])
    b.add_checkered_cylinder(0.942, 0.84, 1.08, segments=40, bands=8, mat_a=P["charcoal"], mat_b=P["white_hull"])
    return [b.finalize(col)]


def build_tank_adapter(col, P):
    """FL-A10 Conical Interstage Fuel Adapter: H=1.10m (-0.55..+0.55), bottom R=0.94 -> top R=0.625."""
    b = PartMeshBuilder("TankAdapter", [P["white_hull"], P["charcoal"], P["dark_metal"], P["steel"]])
    profile = [
        (0.94,  -0.55), (0.955, -0.52), (0.955, -0.44), (0.935, -0.40),
        (0.78,   0.00), (0.630,  0.40), (0.640,  0.44), (0.640,  0.52), (0.625, 0.55),
    ]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["white_hull"],
             P["charcoal"], P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=40, mat=P["white_hull"], mat_per_band=bands)
    for i in range(8):
        ang = i * (2.0 * math.pi / 8.0)
        b.add_strut((0.92 * math.cos(ang), 0.92 * math.sin(ang), -0.38),
                    (0.64 * math.cos(ang), 0.64 * math.sin(ang),  0.38), 0.018, segments=8, mat=P["steel"])
    return [b.finalize(col)]


def build_rcs_tank(col, P):
    """FL-R25 Monopropellant Tank: H=0.56m (-0.28..+0.28), R=0.625."""
    b = PartMeshBuilder("RCSTank", [P["off_white"], P["yellow_haz"], P["dark_metal"], P["steel"]])
    profile = [
        (0.625, -0.28), (0.636, -0.25), (0.636, -0.19), (0.618, -0.17),
        (0.618, -0.07), (0.626, -0.06), (0.626,  0.06), (0.618,  0.07),
        (0.618,  0.17), (0.636,  0.19), (0.636,  0.25), (0.625,  0.28),
    ]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["off_white"],
             P["charcoal"], P["yellow_haz"], P["charcoal"], P["off_white"],
             P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["off_white"], mat_per_band=bands)
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        b.add_box((0.06, 0.14, 0.22), center=(0.625 * math.cos(ang), 0.625 * math.sin(ang), 0.0), rot_euler=(0, 0, ang), mat=P["dark_metal"], bevel_amt=0.008)
    return [b.finalize(col)]


def build_engine_main(col, P):
    """LV-T45 Swivel Main Engine: H=1.30m (-0.65..+0.65), Top R=0.625."""
    b = PartMeshBuilder("EngineMain", [P["dark_metal"], P["steel"], P["nozzle_ext"], P["nozzle_in"], P["copper"]])
    b.add_lathe([(0.56, 0.40), (0.625, 0.44), (0.625, 0.65)], segments=32, mat=P["dark_metal"], mat_per_band=[P["steel"], P["dark_metal"]])
    b.add_lathe([(0.18, 0.14), (0.26, 0.22), (0.28, 0.38), (0.32, 0.44)], segments=24, mat=P["steel"])
    bell_closed = [
        (0.15, 0.14), (0.18, 0.16), (0.23, 0.05), (0.32, -0.14), (0.39, -0.34), (0.44, -0.52),
        (0.47, -0.65), (0.44, -0.65), (0.41, -0.52), (0.36, -0.34), (0.29, -0.14), (0.20, 0.04), (0.15, 0.14),
    ]
    bell_mats = [P["nozzle_ext"]]*6 + [P["steel"]] + [P["nozzle_in"]]*5
    b.add_lathe(bell_closed, segments=32, mat=P["nozzle_ext"], mat_per_band=bell_mats, cap_bottom=False, cap_top=False)
    for r_band, z_band in [(0.445, -0.56), (0.396, -0.38), (0.328, -0.18)]:
        b.add_lathe([(r_band - 0.008, z_band - 0.018), (r_band + 0.022, z_band), (r_band - 0.008, z_band + 0.018)],
                    segments=32, mat=P["steel"], cap_bottom=False, cap_top=False)
    for sx in (-1, 1):
        b.add_cylinder(0.11, 0.11, 0.14, 0.42, segments=16, mat=P["dark_metal"], offset=(sx * 0.38, 0.0, 0.0))
        b.add_sphere(0.11, center=(sx * 0.38, 0.0, 0.14), segments=14, rings=8, mat=P["steel"])
        b.add_strut((sx * 0.38, 0.0, 0.14), (sx * 0.31, 0.18, -0.05), 0.042, segments=10, mat=P["copper"])
        b.add_strut((sx * 0.31, 0.18, -0.05), (sx * 0.24, 0.0, -0.12), 0.038, segments=10, mat=P["copper"])
    for sy in (-1, 1):
        b.add_strut((0.0, sy * 0.48, 0.44), (0.0, sy * 0.28, 0.08), 0.026, segments=10, mat=P["steel"])
    return [b.finalize(col)]


def build_engine_vacuum(col, P):
    """LV-909 Terrier Vacuum Lander Engine: H=0.90m (-0.45..+0.45), Top R=0.625."""
    b = PartMeshBuilder("EngineVacuum", [P["gold_foil"], P["dark_metal"], P["nozzle_ext"], P["helium_blue"]])
    b.add_lathe([(0.60, 0.22), (0.625, 0.25), (0.625, 0.45)], segments=32, mat=P["dark_metal"], mat_per_band=[P["gold_foil"], P["dark_metal"]])
    b.add_cylinder(0.32, 0.36, 0.08, 0.28, segments=20, mat=P["gold_foil"])
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        cx, cy = 0.42 * math.cos(ang), 0.42 * math.sin(ang)
        b.add_sphere(0.125, center=(cx, cy, 0.14), segments=14, rings=10, mat=P["helium_blue"])
        b.add_strut((cx * 0.72, cy * 0.72, 0.14), (cx * 0.40, cy * 0.40, 0.14), 0.022, segments=8, mat=P["copper"])
    vac_closed = [
        (0.12, 0.08), (0.14, 0.10), (0.18, 0.02), (0.28, -0.14), (0.35, -0.32), (0.38, -0.45),
        (0.355, -0.45), (0.325, -0.32), (0.255, -0.14), (0.155, 0.01), (0.12, 0.08),
    ]
    b.add_lathe(vac_closed, segments=32, mat=P["nozzle_ext"],
                mat_per_band=[P["nozzle_ext"]]*5 + [P["steel"]] + [P["nozzle_in"]]*4, cap_bottom=False, cap_top=False)
    b.add_lathe([(0.350, -0.38), (0.376, -0.36), (0.350, -0.34)], segments=32, mat=P["steel"], cap_bottom=False, cap_top=False)
    return [b.finalize(col)]


def build_engine_heavy(col, P):
    """RE-M3 'Mainsail' Heavy Lift Engine: H=1.80m (-0.90..+0.90), Top R=0.94."""
    b = PartMeshBuilder("EngineHeavy", [P["dark_metal"], P["steel"], P["nozzle_ext"], P["nozzle_in"], P["copper"], P["orange"]])
    b.add_lathe([(0.86, 0.56), (0.94, 0.62), (0.94, 0.90)], segments=40, mat=P["dark_metal"], mat_per_band=[P["orange"], P["dark_metal"]])
    b.add_cylinder(0.46, 0.54, 0.24, 0.62, segments=28, mat=P["steel"])
    # Giant F-1 style regeneratively cooled bell
    bell = [
        (0.24, 0.24), (0.28, 0.26), (0.38, 0.08), (0.54, -0.22), (0.68, -0.56), (0.76, -0.90),
        (0.72, -0.90), (0.64, -0.56), (0.50, -0.22), (0.34, 0.06), (0.24, 0.24),
    ]
    b.add_lathe(bell, segments=40, mat=P["nozzle_ext"],
                mat_per_band=[P["nozzle_ext"]]*5 + [P["steel"]] + [P["nozzle_in"]]*4, cap_bottom=False, cap_top=False)
    # Prominent turbine exhaust manifold wrap around mid-bell (signature Saturn-V F-1 ring!)
    b.add_lathe([(0.53, -0.34), (0.61, -0.30), (0.61, -0.18), (0.51, -0.14)],
                segments=40, mat=P["steel"], cap_bottom=False, cap_top=False)
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        tx, ty = 0.62 * math.cos(ang), 0.62 * math.sin(ang)
        b.add_cylinder(0.14, 0.14, 0.18, 0.58, segments=16, mat=P["dark_metal"], offset=(tx, ty, 0.0))
        b.add_strut((tx, ty, 0.18), (0.52 * math.cos(ang), 0.52 * math.sin(ang), -0.22), 0.065, segments=12, mat=P["copper"])
    return [b.finalize(col)]


def build_srb_booster(col, P):
    """RT-10 'Hammer' Compact SRB (Radial): Origin X=0, core X=+0.44, H=3.25m."""
    b = PartMeshBuilder("SRBBooster", [P["white_hull"], P["red_stripe"], P["dark_metal"], P["nozzle_ext"]])
    cx, r = 0.44, 0.31
    profile = [
        (r * 0.92, -1.18), (r, -1.14), (r, -0.42), (r + 0.016, -0.40), (r + 0.016, -0.34),
        (r, -0.32), (r, 0.38), (r + 0.016, 0.40), (r + 0.016, 0.46), (r, 0.48), (r, 1.10), (r * 0.96, 1.15),
    ]
    bands = [P["dark_metal"], P["white_hull"], P["dark_metal"], P["red_stripe"], P["dark_metal"],
             P["white_hull"], P["dark_metal"], P["red_stripe"], P["dark_metal"], P["white_hull"], P["dark_metal"]]
    b.add_lathe(profile, segments=28, mat=P["white_hull"], mat_per_band=bands, offset=(cx, 0, 0), cap_top=False)
    nose = [(r * 0.96, 1.15), (r * 0.80, 1.32), (r * 0.50, 1.49), (r * 0.18, 1.61), (0.012, 1.65)]
    b.add_lathe(nose, segments=28, mat=P["white_hull"], mat_per_band=[P["red_stripe"], P["white_hull"], P["white_hull"], P["steel"]],
                offset=(cx, 0, 0), cap_bottom=False)
    srb_noz = [(0.13, -1.18), (0.24, -1.18), (0.22, -1.24), (0.25, -1.42), (0.28, -1.60),
               (0.25, -1.60), (0.22, -1.42), (0.16, -1.24), (0.13, -1.18)]
    b.add_lathe(srb_noz, segments=24, mat=P["nozzle_ext"],
                mat_per_band=[P["nozzle_ext"]]*4 + [P["steel"]] + [P["nozzle_in"]]*3, cap_bottom=False, cap_top=False, offset=(cx, 0, 0))
    for zb in (-0.65, 0.65):
        b.add_box((0.05, 0.24, 0.22), center=(0.025, 0.0, zb), mat=P["dark_metal"], bevel_amt=0.008)
        b.add_box((0.20, 0.14, 0.12), center=(0.155, 0.0, zb), mat=P["yellow_haz"], bevel_amt=0.006)
    return [b.finalize(col)]


def build_srb_heavy(col, P):
    """BACC 'Thumper' Tall White Side Booster (matches Reference Image side boosters!): Core X=+0.50, H=4.60m."""
    b = PartMeshBuilder("SRBHeavy", [P["white_hull"], P["charcoal"], P["yellow_haz"], P["dark_metal"], P["nozzle_ext"]])
    cx, r = 0.50, 0.38
    profile = [
        (r * 0.94, -1.75), (r, -1.70), (r, -0.85), (r + 0.015, -0.83), (r + 0.015, -0.75), (r, -0.73),
        (r,  0.55), (r + 0.015,  0.57), (r + 0.015,  0.65), (r,  0.67), (r,  1.58), (r * 0.96, 1.64),
    ]
    bands = [P["charcoal"], P["white_hull"], P["dark_metal"], P["charcoal"], P["dark_metal"],
             P["white_hull"], P["dark_metal"], P["yellow_haz"], P["dark_metal"], P["white_hull"], P["charcoal"]]
    b.add_lathe(profile, segments=32, mat=P["white_hull"], mat_per_band=bands, offset=(cx, 0, 0), cap_top=False)
    # Sleek inward-canted aerodynamic nose cone (+1.64..+2.30)
    nose = [(r * 0.96, 1.64), (r * 0.78, 1.86), (r * 0.48, 2.08), (r * 0.18, 2.24), (0.015, 2.30)]
    b.add_lathe(nose, segments=32, mat=P["white_hull"], mat_per_band=[P["white_hull"], P["white_hull"], P["white_hull"], P["charcoal"]],
                offset=(cx, 0, 0), cap_bottom=False)
    noz = [(0.16, -1.75), (0.31, -1.75), (0.28, -1.84), (0.33, -2.06), (0.36, -2.30),
           (0.33, -2.30), (0.29, -2.06), (0.20, -1.84), (0.16, -1.75)]
    b.add_lathe(noz, segments=28, mat=P["nozzle_ext"],
                mat_per_band=[P["nozzle_ext"]]*4 + [P["steel"]] + [P["nozzle_in"]]*3, cap_bottom=False, cap_top=False, offset=(cx, 0, 0))
    for zb in (-1.05, 1.05):
        b.add_box((0.06, 0.26, 0.24), center=(0.03, 0.0, zb), mat=P["dark_metal"], bevel_amt=0.008)
        b.add_box((0.22, 0.15, 0.14), center=(0.17, 0.0, zb), mat=P["charcoal"], bevel_amt=0.006)
    return [b.finalize(col)]


def build_decoupler(col, P):
    """TR-18A 1.25m Stack Decoupler: H=0.36m (-0.18..+0.18), R=0.625."""
    b = PartMeshBuilder("Decoupler", [P["dark_metal"], P["yellow_haz"], P["steel"], P["charcoal"]])
    profile = [(0.625, -0.18), (0.640, -0.16), (0.640, -0.10), (0.602, -0.09),
               (0.602,  0.09), (0.640,  0.10), (0.640,  0.16), (0.625,  0.18)]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["yellow_haz"], P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["dark_metal"], mat_per_band=bands)
    b.add_checkered_cylinder(0.607, -0.085, 0.085, segments=36, bands=12, mat_a=P["yellow_haz"], mat_b=P["charcoal"])
    for i in range(8):
        ang = i * (2.0 * math.pi / 8.0)
        cx, cy = 0.635 * math.cos(ang), 0.635 * math.sin(ang)
        b.add_box((0.06, 0.09, 0.22), center=(cx, cy, 0.0), rot_euler=(0, 0, ang), mat=P["steel"], bevel_amt=0.008)
        b.add_box((0.075, 0.035, 0.05), center=(cx, cy, 0.0), rot_euler=(0, 0, ang), mat=P["red_stripe"])
    return [b.finalize(col)]


def build_decoupler_heavy(col, P):
    """TR-2V 1.875m Heavy Stack Decoupler: H=0.42m (-0.21..+0.21), R=0.94."""
    b = PartMeshBuilder("DecouplerHeavy", [P["dark_metal"], P["yellow_haz"], P["steel"], P["charcoal"]])
    profile = [(0.94, -0.21), (0.96, -0.18), (0.96, -0.11), (0.91, -0.10),
               (0.91,  0.10), (0.96,  0.11), (0.96,  0.18), (0.94,  0.21)]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["yellow_haz"], P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=40, mat=P["dark_metal"], mat_per_band=bands)
    b.add_checkered_cylinder(0.916, -0.095, 0.095, segments=40, bands=16, mat_a=P["yellow_haz"], mat_b=P["charcoal"])
    for i in range(10):
        ang = i * (2.0 * math.pi / 10.0)
        b.add_box((0.07, 0.11, 0.26), center=(0.95 * math.cos(ang), 0.95 * math.sin(ang), 0.0), rot_euler=(0, 0, ang), mat=P["steel"], bevel_amt=0.008)
    return [b.finalize(col)]


def build_radial_decoupler(col, P):
    """TT-38K Radial Decoupler Manifold: Mounts at X=0, exposes outer attachment saddle at X=+0.22."""
    b = PartMeshBuilder("RadialDecoupler", [P["dark_metal"], P["yellow_haz"], P["steel"], P["red_stripe"]])
    # Inboard base bolted to parent hull
    b.add_box((0.05, 0.26, 1.15), center=(0.025, 0.0, 0.0), mat=P["dark_metal"], bevel_amt=0.008)
    # Explosive manifold spine + twin hydraulic standoff arms
    b.add_box((0.12, 0.14, 0.92), center=(0.11, 0.0, 0.0), mat=P["steel"], bevel_amt=0.008)
    for zb in (-0.38, 0.38):
        b.add_box((0.18, 0.20, 0.14), center=(0.13, 0.0, zb), mat=P["yellow_haz"], bevel_amt=0.006)
        b.add_cylinder(0.032, 0.032, -0.11, 0.11, segments=10, mat=P["red_stripe"],
                       offset=(0.16, 0.0, zb), rot_euler=(math.pi * 0.5, 0, 0))
    # Outboard saddle bracket at X=0.22 ready to hold a side fuel tank!
    b.add_box((0.04, 0.30, 1.05), center=(0.205, 0.0, 0.0), mat=P["dark_metal"], bevel_amt=0.006)
    return [b.finalize(col)]


def build_reaction_wheel(col, P):
    """Inline SAS Gyro Module: H=0.44m (-0.22..+0.22), R=0.625."""
    b = PartMeshBuilder("ReactionWheel", [P["charcoal"], P["gold_foil"], P["steel"], P["led_green"]])
    profile = [(0.625, -0.22), (0.638, -0.20), (0.638, -0.14), (0.590, -0.13),
               (0.590,  0.13), (0.638,  0.14), (0.638,  0.20), (0.625,  0.22)]
    bands = [P["dark_metal"], P["steel"], P["dark_metal"], P["charcoal"], P["dark_metal"], P["steel"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["charcoal"], mat_per_band=bands)
    for i in range(6):
        ang = i * (2.0 * math.pi / 6.0)
        b.add_box((0.065, 0.08, 0.30), center=(0.618 * math.cos(ang), 0.618 * math.sin(ang), 0.0), rot_euler=(0, 0, ang), mat=P["off_white"], bevel_amt=0.008)
        ang2 = ang + math.pi / 6.0
        gx, gy = 0.595 * math.cos(ang2), 0.595 * math.sin(ang2)
        b.add_cylinder(0.095, 0.095, -0.04, 0.04, segments=16, mat=P["gold_foil"], offset=(gx, gy, 0.0), rot_euler=(0, math.pi * 0.5, ang2))
        b.add_cylinder(0.045, 0.045, -0.055, 0.055, segments=12, mat=P["copper"], offset=(gx, gy, 0.0), rot_euler=(0, math.pi * 0.5, ang2))
        b.add_box((0.025, 0.035, 0.025), center=(0.642 * math.cos(ang), 0.642 * math.sin(ang), 0.09), rot_euler=(0, 0, ang), mat=P["led_green"])
    return [b.finalize(col)]


def build_rcs_block(col, P):
    """RV-105 Quad RCS Attitude Thruster Block (Radial)."""
    b = PartMeshBuilder("RCSBlock", [P["off_white"], P["dark_metal"], P["steel"]])
    b.add_box((0.08, 0.14, 0.20), center=(0.04, 0.0, 0.0), mat=P["dark_metal"], bevel_amt=0.008)
    b.add_box((0.10, 0.12, 0.14), center=(0.11, 0.0, 0.0), mat=P["off_white"], bevel_amt=0.010)
    # 4 directional Vernier thruster bells (+Z, -Z, +Y, -Y)
    b.add_cylinder(0.018, 0.036, 0.06, 0.14, segments=12, mat=P["nozzle_ext"], offset=(0.12, 0.0, 0.0))
    b.add_cylinder(0.036, 0.018, -0.14, -0.06, segments=12, mat=P["nozzle_ext"], offset=(0.12, 0.0, 0.0))
    b.add_cylinder(0.018, 0.036, 0.05, 0.13, segments=12, mat=P["nozzle_ext"], offset=(0.12, 0.0, 0.0), rot_euler=(-math.pi * 0.5, 0, 0))
    b.add_cylinder(0.018, 0.036, 0.05, 0.13, segments=12, mat=P["nozzle_ext"], offset=(0.12, 0.0, 0.0), rot_euler=( math.pi * 0.5, 0, 0))
    return [b.finalize(col)]


def build_nose_cone(col, P):
    """Aerodynamic Nose Cone: H=1.00m (-0.50..+0.50), base R=0.625."""
    b = PartMeshBuilder("NoseCone", [P["white_hull"], P["charcoal"], P["dark_metal"], P["steel"]])
    profile = [(0.625, -0.50), (0.625, -0.44)]
    bands = [P["dark_metal"]]
    steps = 12
    for i in range(1, steps + 1):
        t = i / steps
        r = max(0.625 * (1.0 - t ** 1.65) ** 0.78, 0.025)
        z = -0.44 + t * 0.90
        profile.append((r, z))
        bands.append(P["charcoal"] if i >= steps - 1 else P["white_hull"])
    profile.append((0.004, 0.50))
    bands.append(P["steel"])
    b.add_lathe(profile, segments=32, mat=P["white_hull"], mat_per_band=bands)
    b.add_ring_bolts(0.628, -0.47, 16, bolt_r=0.014, bolt_h=0.018, mat=P["steel"])
    return [b.finalize(col)]


def build_heat_shield(col, P):
    """1.25m Ablative Reentry Heat Shield: H=0.24m (-0.12..+0.12), R=0.64."""
    b = PartMeshBuilder("HeatShield", [P["ablator"], P["heatshield"], P["dark_metal"], P["gold_foil"]])
    profile = [
        (0.18, -0.12), (0.38, -0.105), (0.54, -0.07), (0.645, -0.01),
        (0.645, 0.05), (0.625, 0.08), (0.625, 0.12),
    ]
    bands = [P["ablator"], P["ablator"], P["ablator"], P["heatshield"], P["gold_foil"], P["dark_metal"]]
    b.add_lathe(profile, segments=36, mat=P["ablator"], mat_per_band=bands)
    return [b.finalize(col)]


def build_fin(col, P):
    """AV-R8 Aerodynamic Stabilizer Fin (Radial)."""
    b = PartMeshBuilder("AeroFin", [P["white_hull"], P["charcoal"], P["orange"], P["dark_metal"]])
    stations = [
        (0.00,  0.50,  0.16, -0.50, 0.055),
        (0.32,  0.30,  0.04, -0.49, 0.044),
        (0.68,  0.06, -0.10, -0.48, 0.030),
        (0.95, -0.14, -0.24, -0.46, 0.016),
    ]
    bm = b.bm
    mi_white, mi_dark, mi_orange = b._mat_idx(P["white_hull"]), b._mat_idx(P["charcoal"]), b._mat_idx(P["orange"])
    loops = []
    for x, zl, zm, zt, ht in stations:
        loops.append([bm.verts.new((x, 0.0, zl)), bm.verts.new((x, ht, zm)),
                      bm.verts.new((x, 0.0, zt)), bm.verts.new((x, -ht, zm))])
    for i in range(len(loops) - 1):
        a, c = loops[i], loops[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            f = bm.faces.new((a[k], c[k], c[kn], a[kn]))
            f.material_index = mi_dark if k in (0, 3) else (mi_orange if i == len(loops) - 2 else mi_white)
            f.smooth = False
    bm.faces.new(list(reversed(loops[0]))).material_index = mi_dark
    bm.faces.new(loops[-1]).material_index = mi_orange
    b.add_box((0.08, 0.14, 0.88), center=(0.02, 0.0, 0.0), mat=P["dark_metal"], bevel_amt=0.012)
    return [b.finalize(col)]


def build_landing_leg(col, P):
    """LT-2 Articulated Telescopic Landing Strut (LegMount + LegStrut)."""
    mount_b = PartMeshBuilder("LegMount", [P["dark_metal"], P["white_hull"], P["steel"]])
    mount_b.add_box((0.12, 0.20, 0.44), center=(0.055, 0.0, 0.0), mat=P["white_hull"], bevel_amt=0.012)
    mount_b.add_box((0.145, 0.225, 0.115), center=(0.062, 0.0, 0.14), mat=P["dark_metal"], bevel_amt=0.008)
    mount_b.add_box((0.145, 0.225, 0.115), center=(0.062, 0.0, -0.14), mat=P["dark_metal"], bevel_amt=0.008)
    mount_b.add_cylinder(0.036, 0.036, -0.13, 0.13, segments=14, mat=P["steel"], offset=(0.12, 0.0, 0.0), rot_euler=(math.pi * 0.5, 0, 0))
    mount_obj = mount_b.finalize(col, location=(0, 0, 0))

    strut_b = PartMeshBuilder("LegStrut", [P["white_hull"], P["steel"], P["dark_metal"], P["orange"]])
    strut_b.add_strut((0.0, 0.0, 0.0), (0.38, 0.0, -0.74), 0.052, segments=14, mat=P["white_hull"])
    strut_b.add_strut((0.34, 0.0, -0.66), (0.41, 0.0, -0.80), 0.060, segments=14, mat=P["orange"])
    strut_b.add_strut((0.38, 0.0, -0.74), (0.68, 0.0, -1.28), 0.034, segments=12, mat=P["steel"])
    for sy in (-0.09, 0.09):
        strut_b.add_strut((0.0, sy, 0.10), (0.36, 0.0, -0.68), 0.020, segments=8, mat=P["dark_metal"])
    strut_b.add_sphere(0.05, center=(0.68, 0.0, -1.27), segments=12, rings=8, mat=P["dark_metal"])
    strut_b.add_lathe([(0.20, -1.34), (0.21, -1.31), (0.15, -1.27), (0.06, -1.26)], segments=18, mat=P["dark_metal"], offset=(0.68, 0.0, 0.0))
    strut_b.add_cylinder(0.18, 0.18, -1.345, -1.33, segments=18, mat=P["heatshield"], offset=(0.68, 0.0, 0.0))
    strut_obj = strut_b.finalize(col, location=(0.12, 0.0, 0.0))
    strut_obj.parent = mount_obj
    return [mount_obj, strut_obj]


def build_parachute(col, P):
    """Mk16 Parachute Cap: H=0.42m (-0.21..+0.21), base R=0.35."""
    b = PartMeshBuilder("ParachuteCap", [P["white_hull"], P["red_stripe"], P["dark_metal"], P["steel"]])
    profile = [(0.35, -0.21), (0.36, -0.18), (0.36, -0.11), (0.34, -0.09),
               (0.31,  0.08), (0.24,  0.17), (0.12,  0.205), (0.02, 0.21)]
    bands = [P["dark_metal"], P["dark_metal"], P["steel"], P["red_stripe"], P["white_hull"], P["white_hull"], P["dark_metal"]]
    b.add_lathe(profile, segments=28, mat=P["white_hull"], mat_per_band=bands)
    b.add_box((0.36, 0.032, 0.024), center=(0, 0, 0.202), mat=P["dark_metal"])
    b.add_box((0.032, 0.36, 0.028), center=(0, 0, 0.206), mat=P["dark_metal"])
    b.add_ring_bolts(0.362, -0.15, 8, bolt_r=0.012, bolt_h=0.018, mat=P["steel"])
    return [b.finalize(col)]


def build_parachute_canopy(col, P):
    """Deployed Parachute Canopy + Shroud Lines."""
    b = PartMeshBuilder("ParachuteCanopy", [P["chute_fabric"], P["chute_white"], P["chute_cord"]])
    bm = b.bm
    mi_o, mi_w = b._mat_idx(P["chute_fabric"]), b._mat_idx(P["chute_white"])
    segs = 24
    dome = [(2.55, 4.00), (2.48, 4.48), (2.12, 4.96), (1.48, 5.34), (0.55, 5.54)]
    for side in (0, 1):
        sr = 1.0 if side == 0 else 0.985
        dz = 0.0 if side == 0 else -0.02
        rings = []
        for r, z in dome:
            ring = []
            for s in range(segs):
                ang = 2.0 * math.pi * s / segs
                sc = 1.0 + 0.025 * abs(math.sin(ang * 6.0))
                ring.append(bm.verts.new((r * sr * sc * math.cos(ang), r * sr * sc * math.sin(ang), z + dz)))
            rings.append(ring)
        for bi in range(len(rings) - 1):
            r0, r1 = rings[bi], rings[bi + 1]
            for s in range(segs):
                sn = (s + 1) % segs
                verts = (r0[s], r0[sn], r1[sn], r1[s]) if side == 0 else (r0[sn], r0[s], r1[s], r1[sn])
                f = bm.faces.new(verts)
                f.material_index = mi_o if ((s // 2) % 2 == 0) else mi_w
                f.smooth = True
    for i in range(12):
        ang = 2.0 * math.pi * i / 12.0
        b.add_strut((0, 0, 0), (2.52 * math.cos(ang), 2.52 * math.sin(ang), 4.02), 0.015, segments=6, mat=P["chute_cord"])
    return [b.finalize(col)]


def build_battery_bank(col, P):
    """Z-200 Radial Lithium Battery Pack with glowing charge indicators."""
    b = PartMeshBuilder("BatteryBank", [P["charcoal"], P["yellow_haz"], P["led_green"], P["dark_metal"]], uv_scale=1.2)
    b.add_box((0.04, 0.24, 0.42), center=(0.02, 0.0, 0.0), mat=P["dark_metal"], bevel_amt=0.006)
    b.add_box((0.14, 0.22, 0.38), center=(0.10, 0.0, 0.0), mat=P["charcoal"], bevel_amt=0.014)
    b.add_box((0.15, 0.18, 0.06), center=(0.105, 0.0, -0.10), mat=P["yellow_haz"])
    for kz in (0.02, 0.07, 0.12):
        b.add_box((0.02, 0.12, 0.025), center=(0.172, 0.0, kz), mat=P["led_green"])
    return [b.finalize(col)]


def build_solar_panel(col, P):
    """OX-4L Deployable Photovoltaic Solar Array (SolarHousing + SolarWing)."""
    h_b = PartMeshBuilder("SolarHousing", [P["white_hull"], P["gold_foil"]])
    h_b.add_box((0.14, 0.22, 0.56), center=(0.07, 0.0, 0.0), mat=P["white_hull"], bevel_amt=0.012)
    h_b.add_box((0.16, 0.16, 0.16), center=(0.09, 0.0, 0.0), mat=P["gold_foil"], bevel_amt=0.008)
    h_obj = h_b.finalize(col, location=(0, 0, 0))

    w_b = PartMeshBuilder("SolarWing", [P["steel"], P["solar_blue"], P["gold_foil"], P["copper"]], uv_scale=1.8)
    w_b.add_strut((0.0, 0.0, 0.0), (0.20, 0.0, 0.0), 0.025, segments=8, mat=P["steel"])
    seg_len, seg_w = 0.39, 0.56
    for si in range(4):
        x0 = 0.20 + si * (seg_len + 0.025)
        cx = x0 + seg_len * 0.5
        w_b.add_box((seg_len, 0.022, seg_w), center=(cx, 0.0, 0.0), mat=P["steel"], bevel_amt=0.003)
        w_b.add_box((seg_len * 0.93, 0.028, seg_w * 0.92), center=(cx, 0.0, 0.0), mat=P["solar_blue"])
        w_b.add_box((seg_len * 0.96, 0.034, 0.014), center=(cx, 0.0, 0.0), mat=P["copper"])
        if si > 0:
            for hz in (-0.18, 0.18):
                w_b.add_box((0.032, 0.042, 0.044), center=(x0 - 0.012, 0.0, hz), mat=P["gold_foil"])
    w_obj = w_b.finalize(col, location=(0.14, 0.0, 0.0))
    w_obj.parent = h_obj
    return [h_obj, w_obj]


def build_science_dish(col, P):
    """Communotron High-Gain Telemetry Dish & Optical Spectrometer."""
    b = PartMeshBuilder("ScienceDish", [P["gold_foil"], P["white_hull"], P["steel"], P["glass_cyan"], P["dark_metal"]])
    b.add_box((0.055, 0.32, 0.36), center=(0.028, 0.0, 0.0), mat=P["dark_metal"], bevel_amt=0.008)
    b.add_box((0.18, 0.27, 0.31), center=(0.125, 0.0, 0.0), mat=P["gold_foil"], bevel_amt=0.010)
    for sy in (-0.075, 0.075):
        b.add_cylinder(0.042, 0.038, 0.0, 0.22, segments=14, mat=P["dark_metal"], offset=(0.18, sy, -0.09), rot_euler=(0, math.pi * 0.5, 0))
        b.add_cylinder(0.030, 0.030, 0.20, 0.23, segments=14, mat=P["glass_cyan"], offset=(0.18, sy, -0.09), rot_euler=(0, math.pi * 0.5, 0))
    b.add_strut((0.18, 0.0, 0.08), (0.44, 0.0, 0.12), 0.032, segments=10, mat=P["steel"])
    b.add_sphere(0.055, center=(0.44, 0.0, 0.12), segments=12, rings=8, mat=P["dark_metal"])
    dish_rot = (0.0, math.radians(72.0), 0.0)
    dish_pos = (0.46, 0.0, 0.13)
    dish_prof = [(0.05, 0.00), (0.14, 0.02), (0.24, 0.06), (0.34, 0.13), (0.36, 0.14),
                 (0.34, 0.155), (0.24, 0.085), (0.14, 0.042), (0.05, 0.025)]
    b.add_lathe(dish_prof, segments=28, mat=P["white_hull"],
                mat_per_band=[P["steel"], P["white_hull"], P["white_hull"], P["orange"],
                              P["white_hull"], P["white_hull"], P["white_hull"], P["gold_foil"]],
                offset=dish_pos, rot_euler=dish_rot)
    rmat = Euler(dish_rot, 'XYZ').to_matrix()
    dpos = Vector(dish_pos)
    tip = dpos + rmat @ Vector((0, 0, 0.34))
    for i in range(3):
        ang = i * 2.0 * math.pi / 3.0
        b.add_strut(dpos + rmat @ Vector((0.30 * math.cos(ang), 0.30 * math.sin(ang), 0.12)), tip, 0.010, segments=6, mat=P["steel"])
    b.add_sphere(0.038, center=tip, segments=12, rings=8, mat=P["gold_foil"])
    b.add_sphere(0.026, center=(0.12, 0.0, 0.18), segments=10, rings=6, mat=P["led_green"])
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# Full KSP Vehicle Assembly Building Hangar + Open Door Space Center Vista!
# ---------------------------------------------------------------------------

def build_vab_hangar(col, P):
    """
    Matches the Reference Image's Vehicle Assembly 3D environment!
    Blender +Y -> Godot -Z (looking out through the giant open hangar bay doors onto
    green Space Center grass, asphalt crawlerway road with painted lines, trees, and distant pad!).
    """
    # 1. Hangar Concrete Floor & Yellow Circular Pad Markings (uv_scale=0.18 -> 5.5m slab tiles)
    fl = PartMeshBuilder("VABHangarFloor", [P["concrete"], P["concrete_dark"], P["yellow_haz"], P["charcoal"]], uv_scale=0.18)
    # Main indoor hangar slab (X: -12.5..+12.5, Y: -16..+15) + outdoor concrete apron (Y: +15..+25)
    fl.add_box((25.0, 31.0, 0.40), center=(0.0, -0.5, -0.20), mat=P["concrete"])
    fl.add_box((18.0, 10.0, 0.38), center=(0.0, 20.0, -0.20), mat=P["concrete"])
    # Subtle circular raised assembly pad + crisp HOLLOW KSP yellow safety ring (cap_top=False!)
    fl.add_cylinder(4.2, 4.2, -0.01, 0.014, segments=64, mat=P["concrete"])
    fl.add_cylinder(1.55, 1.55, -0.005, 0.018, segments=48, mat=P["concrete_dark"])
    fl.add_lathe([
        (3.65, 0.015), (3.82, 0.015), (3.82, 0.024), (3.65, 0.024), (3.65, 0.015)
    ], segments=64, mat=P["yellow_haz"], cap_bottom=False, cap_top=False)
    # Subtle center alignment crosshairs inside dark pad
    fl.add_box((2.8, 0.06, 0.012), center=(0, 0, 0.016), mat=P["yellow_haz"])
    fl.add_box((0.06, 2.8, 0.012), center=(0, 0, 0.016), mat=P["yellow_haz"])
    # Crawlerway yellow guide tracks leading from center pad straight out the open hangar doors!
    for sx in (-2.4, 2.4):
        fl.add_box((0.14, 21.0, 0.02), center=(sx, 12.5, 0.015), mat=P["yellow_haz"])
    # Side floor service trench grates at X = +-6.8m
    for sx in (-6.8, 6.8):
        fl.add_box((0.95, 24.0, 0.03), center=(sx, -1.0, 0.01), mat=P["concrete_dark"])
    floor_obj = fl.finalize(col)

    # 2. Hangar Walls, Steel I-Beams, 3-Story Scaffolding Catwalks, Overhead Bridge Crane & Open Doorway!
    st = PartMeshBuilder("VABHangarStructure", [
        P["hangar_wall"], P["hangar_beam"], P["steel"], P["yellow_haz"],
        P["tower_red"], P["warm_light"], P["skylight"], P["white_hull"], P["orange"]
    ], uv_scale=0.25)

    hw_x = 9.4   # Half-width of hangar so industrial shelving & catwalk bays frame the viewport like Reference Image!
    ceil_z = 21.0
    door_half_w = 5.4   # 10.8m wide open bay door framing the rocket & crawlerway!
    door_h = 16.8       # 16.8m tall open bay door!

    # Left & Right Outer Hangar Walls + High Translucent Clerestory Windows
    for sx in (-1, 1):
        wx = sx * hw_x
        # Lower & mid corrugated wall (Z: 0..14.5)
        st.add_box((0.45, 30.0, 14.5), center=(wx, -0.5, 7.25), mat=P["hangar_wall"])
        # Clerestory daylight window band (Z: 14.5..18.0)
        st.add_box((0.20, 28.0, 3.5), center=(wx, -0.5, 16.25), mat=P["skylight"])
        # Upper wall header (Z: 18.0..22.5)
        st.add_box((0.45, 30.0, 4.5), center=(wx, -0.5, 20.25), mat=P["hangar_wall"])

        # Heavy Vertical Steel I-Beam Columns every 5.0m along Y
        for yc in (-14.0, -9.0, -4.0, 1.0, 6.0, 11.0, 14.2):
            st.add_box((0.65, 0.45, ceil_z), center=(sx * (hw_x - 0.35), yc, ceil_z * 0.5), mat=P["hangar_beam"])
            # Yellow/black safety base bumper
            st.add_box((0.72, 0.52, 1.1), center=(sx * (hw_x - 0.35), yc, 0.55), mat=P["yellow_haz"])

        # 3-Tier Industrial Service Catwalks & Scaffolding Bays (like the right/left bays in Reference Image!)
        for lv_z in (4.2, 8.6, 13.0):
            # Catwalk steel deck protruding 2.3m inward
            cx_cat = sx * (hw_x - 1.35)
            st.add_box((2.3, 25.0, 0.16), center=(cx_cat, -1.0, lv_z), mat=P["hangar_beam"])
            # Inboard yellow safety handrail + posts
            rx_rail = sx * (hw_x - 2.45)
            st.add_box((0.07, 25.0, 0.07), center=(rx_rail, -1.0, lv_z + 1.05), mat=P["yellow_haz"])
            st.add_box((0.06, 25.0, 0.05), center=(rx_rail, -1.0, lv_z + 0.55), mat=P["yellow_haz"])
            for yp in range(-13, 12, 4):
                st.add_box((0.07, 0.07, 1.08), center=(rx_rail, float(yp), lv_z + 0.54), mat=P["yellow_haz"])
                # Diagonal support bracket under catwalk
                st.add_strut((sx * (hw_x - 0.4), float(yp), lv_z - 1.4), (rx_rail, float(yp), lv_z - 0.05), 0.07, segments=6, mat=P["hangar_beam"])

        # Stored spare rocket tanks & equipment crates on ground/mezzanines for authentic VAB life!
        st.add_cylinder(0.55, 0.55, 0.3, 2.9, segments=20, mat=P["white_hull"], offset=(sx * 9.8, -5.5, 0.0))
        st.add_cylinder(0.56, 0.56, 1.3, 1.8, segments=20, mat=P["orange"], offset=(sx * 9.8, -5.5, 0.0))
        st.add_box((1.4, 1.8, 1.2), center=(sx * 9.9, 3.2, 0.6), mat=P["steel"])
        # Warm glowing bay worklights along catwalk underside
        for yl in (-8.0, 0.0, 8.0):
            st.add_box((0.35, 1.4, 0.12), center=(sx * (hw_x - 2.1), yl, 8.48), mat=P["warm_light"])

    # Back Wall behind camera (Y = -15.5)
    st.add_box((24.0, 0.5, ceil_z), center=(0.0, -15.5, ceil_z * 0.5), mat=P["hangar_wall"])

    # Front Open Hangar Door Wall (Y = +14.4): Left wing, Right wing, and Upper Lintel framing the giant open doorway!
    wing_w = hw_x - door_half_w  # 5.0m on each side
    for sx in (-1, 1):
        # Fixed outer wall wing
        st.add_box((wing_w, 0.55, door_h), center=(sx * (door_half_w + wing_w * 0.5), 14.4, door_h * 0.5), mat=P["hangar_wall"])
        # Heavy Sliding Hangar Door Leaf parked just outside the opening
        st.add_box((3.6, 0.35, door_h - 0.2), center=(sx * (door_half_w + 1.65), 14.05, (door_h - 0.2) * 0.5), mat=P["hangar_beam"])
        # Vertical door jamb steel frame + yellow hazard stripe
        st.add_box((0.45, 0.75, door_h), center=(sx * door_half_w, 14.4, door_h * 0.5), mat=P["hangar_beam"])
        st.add_box((0.50, 0.80, 1.8), center=(sx * door_half_w, 14.4, 0.9), mat=P["yellow_haz"])
    # Upper Lintel spanning above the open doorway (Z: door_h .. ceil_z)
    st.add_box((24.0, 0.65, ceil_z - door_h), center=(0.0, 14.4, (ceil_z + door_h) * 0.5), mat=P["hangar_wall"])
    st.add_box((door_half_w * 2.0 + 0.8, 0.85, 0.55), center=(0.0, 14.4, door_h + 0.25), mat=P["hangar_beam"])

    # Hangar Ceiling Roof Deck + Steel Trusses + Yellow Overhead Bridge Crane!
    st.add_box((24.4, 30.6, 0.4), center=(0.0, -0.5, ceil_z + 0.2), mat=P["hangar_beam"])
    for yt in (-13.0, -7.0, -1.0, 5.0, 11.0):
        st.add_box((23.4, 0.35, 0.75), center=(0.0, yt, ceil_z - 0.4), mat=P["hangar_beam"])
        # Ceiling LED light banks
        for xl in (-5.5, 0.0, 5.5):
            st.add_box((1.8, 0.45, 0.12), center=(xl, yt, ceil_z - 0.82), mat=P["warm_light"])

    # Overhead Yellow Double-Girder Bridge Crane at Y = +2.5, Z = 19.8m
    for dy_cr in (-0.65, 0.65):
        st.add_box((22.4, 0.38, 0.65), center=(0.0, 2.5 + dy_cr, 19.8), mat=P["yellow_haz"])
    st.add_box((2.2, 1.8, 0.75), center=(2.8, 2.5, 19.5), mat=P["hangar_beam"])

    struct_obj = st.finalize(col)

    # 3. Sunny Exterior Space Center Vista (Green Meadows, Crawlerway Runway, Trees & Distant Launchpad!)
    ex = PartMeshBuilder("VABExteriorVista", [
        P["grass"], P["asphalt"], P["road_white"], P["yellow_haz"],
        P["tree_green"], P["tree_trunk"], P["off_white"], P["tower_red"], P["concrete"]
    ], uv_scale=0.06)

    # Wide lush green Space Center meadow stretching to horizon (Y: +14..+290, X: -220..+220)
    ex.add_box((440.0, 280.0, 0.30), center=(0.0, 154.0, -0.22), mat=P["grass"])

    # Straight Two-Lane Paved Asphalt Crawlerway / Runway leading from Hangar Door to Distant Launchpad!
    ex.add_box((10.4, 240.0, 0.08), center=(0.0, 144.0, -0.02), mat=P["asphalt"])
    # Concrete shoulders
    for sx in (-5.55, 5.55):
        ex.add_box((0.7, 240.0, 0.07), center=(sx, 144.0, -0.025), mat=P["concrete"])
    # Yellow outer lane lines
    for sx in (-4.85, 4.85):
        ex.add_box((0.18, 236.0, 0.02), center=(sx, 144.0, 0.025), mat=P["yellow_haz"])
    # White dashed centerline markings along crawlerway
    for yd in range(28, 250, 9):
        ex.add_box((0.18, 4.5, 0.02), center=(0.0, float(yd), 0.026), mat=P["road_white"])

    # 3D Trees & Shrub Clusters flanking both sides of the Crawlerway (like Reference Image background!)
    tree_spots = [
        (-14, 38, 1.1), (-22, 46, 1.3), (-17, 62, 1.0), (-28, 75, 1.4), (-19, 96, 1.2),
        (-34, 115, 1.5), (-16, 132, 1.1), (-26, 158, 1.3), (-42, 68, 1.4), (-48, 102, 1.6),
        ( 15, 42, 1.2), ( 24, 52, 1.4), ( 18, 68, 1.0), ( 30, 84, 1.3), ( 17, 105, 1.2),
        ( 35, 124, 1.5), ( 20, 148, 1.1), ( 44, 74, 1.5), ( 52, 112, 1.6),
    ]
    for tx, ty, tsc in tree_spots:
        ex.add_cylinder(0.28 * tsc, 0.22 * tsc, 0.0, 2.2 * tsc, segments=7, mat=P["tree_trunk"], offset=(tx, ty, 0.0))
        ex.add_sphere(1.85 * tsc, center=(tx, ty, 3.1 * tsc), segments=10, rings=7, mat=P["tree_green"], scale=(1.1, 1.1, 1.25))
        ex.add_sphere(1.35 * tsc, center=(tx + 0.7 * tsc, ty - 0.4 * tsc, 2.6 * tsc), segments=8, rings=6, mat=P["tree_green"])

    # Space Center Tracking Building & Propellant Spheres on Right Lawn
    ex.add_box((14.0, 10.0, 5.5), center=(36.0, 92.0, 2.75), mat=P["off_white"])
    ex.add_sphere(2.8, center=(26.0, 88.0, 2.8), segments=14, rings=10, mat=P["white_hull"])

    # Distant Launchpad Mound, Rolling Green Hills & Red Launch Gantry Tower at horizon (Y = +252m)!
    ex.add_cylinder(16.0, 11.0, 0.0, 2.6, segments=16, mat=P["concrete"], offset=(0.0, 252.0, 0.0))
    ex.add_box((2.2, 2.2, 22.0), center=(-4.5, 252.0, 13.6), mat=P["tower_red"])
    for hx, hy, hr, hh_hill in [(-115, 275, 68, 14), (-35, 285, 55, 11), (65, 280, 72, 15), (145, 270, 64, 13)]:
        ex.add_sphere(1.0, center=(hx, hy, -2.0), segments=14, rings=8, mat=P["tree_green"], scale=(hr, 24.0, hh_hill))

    ext_obj = ex.finalize(col)
    return [floor_obj, struct_obj, ext_obj]


def build_launchpad(col, P):
    """Terra Space Center Launch Pad (for Flight scene)."""
    b = PartMeshBuilder("LaunchPad", [P["concrete"], P["concrete_dark"], P["yellow_haz"], P["tower_red"], P["steel"]], uv_scale=0.2)
    b.add_box((15.0, 15.0, 1.4), center=(0, 0, -1.7), mat=P["concrete"])
    b.add_box((4.8, 12.6, 1.0), center=(-3.9, 0, -0.5), mat=P["concrete"])
    b.add_box((4.8, 12.6, 1.0), center=( 3.9, 0, -0.5), mat=P["concrete"])
    b.add_box((3.2, 12.6, 0.12), center=(0, 0, -0.94), mat=P["concrete_dark"])
    b.add_box((2.6, 3.6, 0.48), center=(0, 0, -0.72), rot_euler=(0, math.radians(14), 0), mat=P["dark_metal"])
    for sy in (-2.4, 2.4):
        b.add_box((3.4, 1.3, 0.14), center=(0, sy, -0.07), mat=P["steel"])
    b.add_checkered_cylinder(3.2, 0.005, 0.07, segments=32, bands=16, mat_a=P["yellow_haz"], mat_b=P["charcoal"])
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        b.add_box((0.45, 0.45, 0.65), center=(2.2 * math.cos(ang), 2.2 * math.sin(ang), 0.30), rot_euler=(0, 0, ang), mat=P["dark_metal"], bevel_amt=0.02)
    tx, ty, tw, levels, lv_h = -5.2, -1.2, 1.8, 6, 2.4
    corners = [(tx - tw * 0.5, ty - tw * 0.5), (tx + tw * 0.5, ty - tw * 0.5),
               (tx + tw * 0.5, ty + tw * 0.5), (tx - tw * 0.5, ty + tw * 0.5)]
    for cx, cy in corners:
        b.add_strut((cx, cy, 0.0), (cx, cy, levels * lv_h), 0.11, segments=8, mat=P["tower_red"])
    for lv in range(levels):
        z0, z1 = lv * lv_h, (lv + 1) * lv_h
        mat_lv = P["tower_red"] if (lv % 2 == 0) else P["off_white"]
        b.add_box((tw + 0.3, tw + 0.3, 0.12), center=(tx, ty, z1), mat=P["dark_metal"])
        for ci in range(4):
            c0, c1 = corners[ci], corners[(ci + 1) % 4]
            b.add_strut((c0[0], c0[1], z0), (c1[0], c1[1], z1), 0.055, segments=6, mat=mat_lv)
            b.add_strut((c1[0], c1[1], z0), (c0[0], c0[1], z1), 0.055, segments=6, mat=mat_lv)
    b.add_box((3.2, 0.28, 0.28), center=(tx + 2.4, ty + 0.5, 8.6), mat=P["off_white"])
    b.add_box((3.0, 0.24, 0.24), center=(tx + 2.3, ty + 0.5, 4.8), mat=P["tower_red"])
    b.add_strut((tx, ty, levels * lv_h), (tx, ty, levels * lv_h + 2.8), 0.05, segments=8, mat=P["steel"])
    b.add_sphere(0.18, center=(tx, ty, levels * lv_h + 2.85), segments=12, rings=8, mat=P["led_red"])
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# Export GLB & Render Crisp 3D Transparent Studio Icons for VAB Palette!
# ---------------------------------------------------------------------------

def export_glb(objs, out_path):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        use_selection=True,
        export_format='GLB',
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
        export_materials='EXPORT',
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )
    size_kb = round(os.path.getsize(out_path) / 1024.0, 1)
    tris = 0
    for o in objs:
        if o.type == "MESH":
            o.data.calc_loop_triangles()
            tris += len(o.data.loop_triangles)
    return {"file": os.path.basename(out_path), "size_kb": size_kb, "tris": tris}


def render_part_icons(part_groups):
    """Renders 192x192 transparent studio 3D icons of every rocket part for the KSP 4-column palette!"""
    sc = bpy.context.scene
    r = sc.render
    sh = sc.display.shading
    r.engine = "BLENDER_WORKBENCH"
    r.resolution_x = 192
    r.resolution_y = 192
    r.resolution_percentage = 100
    r.film_transparent = True
    r.image_settings.media_type = "IMAGE"
    r.image_settings.file_format = "PNG"
    r.image_settings.color_mode = "RGBA"
    sh.light = "STUDIO"
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_object_outline = True
    sh.object_outline_color = (0.04, 0.06, 0.10)
    sh.show_specular_highlight = True
    sh.color_type = "MATERIAL"

    cam_data = bpy.data.cameras.new("IconCam")
    cam_data.lens = 55
    cam = bpy.data.objects.new("IconCam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam

    all_scene_objs = list(sc.objects)
    view_dir = Vector((0.72, -0.82, 0.44)).normalized()
    fov = 2.0 * math.atan(cam_data.sensor_width / (2.0 * cam_data.lens))

    for part_id, objs in part_groups.items():
        for o in all_scene_objs:
            o.hide_render = (o not in objs)
        bpy.context.view_layer.update()
        pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
        lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        center = (lo + hi) * 0.5
        radius = max((hi - lo).length * 0.5, 0.15)
        dist = (radius / math.sin(fov * 0.5)) * 1.06
        cam.location = center + view_dir * dist
        cam.rotation_euler = (-view_dir).to_track_quat("-Z", "Y").to_euler()
        cam_data.clip_start = 0.05
        cam_data.clip_end = dist * 5.0

        icon_path = os.path.join(ICONS_OUT, f"icon_{part_id}.png")
        r.filepath = icon_path
        bpy.ops.render.render(write_still=True)

    for o in all_scene_objs:
        o.hide_render = False
    bpy.data.objects.remove(cam)
    bpy.data.cameras.remove(cam_data)
    print(f"[ICONS] Rendered {len(part_groups)} studio 3D part thumbnails to {ICONS_OUT}")


def main():
    clear_scene()
    P = build_palette()

    # (glb_base, part_id_for_icon_or_None, builder_fn, out_dir)
    builders = [
        ("part_command_pod",       "command_pod",       build_command_pod,       PARTS_OUT),
        ("part_command_pod_heavy", "command_pod_heavy", build_command_pod_heavy, PARTS_OUT),
        ("part_probe_core",        "probe_core",        build_probe_core,        PARTS_OUT),
        ("part_fuel_tank_tiny",    "fuel_tank_tiny",    build_fuel_tank_tiny,    PARTS_OUT),
        ("part_fuel_tank_small",   "fuel_tank_small",   build_fuel_tank_small,   PARTS_OUT),
        ("part_fuel_tank_large",   "fuel_tank_large",   build_fuel_tank_large,   PARTS_OUT),
        ("part_fuel_tank_heavy",   "fuel_tank_heavy",   build_fuel_tank_heavy,   PARTS_OUT),
        ("part_tank_adapter",      "tank_adapter",      build_tank_adapter,      PARTS_OUT),
        ("part_rcs_tank",          "rcs_tank",          build_rcs_tank,          PARTS_OUT),
        ("part_engine_main",       "engine_main",       build_engine_main,       PARTS_OUT),
        ("part_engine_vacuum",     "engine_vacuum",     build_engine_vacuum,     PARTS_OUT),
        ("part_engine_heavy",      "engine_heavy",      build_engine_heavy,      PARTS_OUT),
        ("part_srb_booster",       "srb_booster",       build_srb_booster,       PARTS_OUT),
        ("part_srb_heavy",         "srb_heavy",         build_srb_heavy,         PARTS_OUT),
        ("part_decoupler",         "decoupler",         build_decoupler,         PARTS_OUT),
        ("part_decoupler_heavy",   "decoupler_heavy",   build_decoupler_heavy,   PARTS_OUT),
        ("part_radial_decoupler",  "radial_decoupler",  build_radial_decoupler,  PARTS_OUT),
        ("part_reaction_wheel",    "reaction_wheel",    build_reaction_wheel,    PARTS_OUT),
        ("part_rcs_block",         "rcs_block",         build_rcs_block,         PARTS_OUT),
        ("part_nose_cone",         "nose_cone",         build_nose_cone,         PARTS_OUT),
        ("part_heat_shield",       "heat_shield",       build_heat_shield,       PARTS_OUT),
        ("part_fin",               "fin",               build_fin,               PARTS_OUT),
        ("part_landing_leg",       "landing_leg",       build_landing_leg,       PARTS_OUT),
        ("part_parachute",         "parachute",         build_parachute,         PARTS_OUT),
        ("part_parachute_canopy",  None,                build_parachute_canopy,  PARTS_OUT),
        ("part_battery_bank",      "battery_bank",      build_battery_bank,      PARTS_OUT),
        ("part_solar_panel",       "solar_panel",       build_solar_panel,       PARTS_OUT),
        ("part_science_dish",      "science_dish",      build_science_dish,      PARTS_OUT),
        ("env_vab_hangar",         None,                build_vab_hangar,        ENV_OUT),
        ("env_launchpad",          None,                build_launchpad,         ENV_OUT),
    ]

    manifest = {}
    icon_groups = {}
    all_groups = {}

    for asset_name, icon_id, fn, out_dir in builders:
        col = make_collection(asset_name)
        objs = fn(col, P)
        bpy.context.view_layer.update()
        out_glb = os.path.join(out_dir, f"{asset_name}.glb")
        info = export_glb(objs, out_glb)
        manifest[asset_name] = info
        all_groups[asset_name] = objs
        if icon_id is not None:
            icon_groups[icon_id] = objs
        print(f"[EXPORT] {asset_name:24s} -> {info['size_kb']:6.1f} KB | {info['tris']:5d} tris")

    # Render 3D studio part thumbnails while each part sits cleanly at world origin!
    render_part_icons(icon_groups)

    # Space parts out neatly for master .blend file inspection
    idx = 0
    for asset_name, icon_id, _, _ in builders:
        roots = [o for o in all_groups[asset_name] if o.parent is None]
        if icon_id is not None:
            gx = (idx % 7) * 3.4 - 10.2
            gy = (idx // 7) * 3.6 - 5.4
            for r in roots:
                r.location = Vector((gx, gy, 0.0))
            idx += 1
        elif asset_name == "env_vab_hangar":
            for r in roots:
                r.location = Vector((0.0, -55.0, 0.0))
        elif asset_name == "env_launchpad":
            for r in roots:
                r.location = Vector((-35.0, 0.0, 0.0))
        else:
            for r in roots:
                r.location = Vector((25.0, 0.0, 0.0))

    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    with open(MANIFEST_OUT, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
    print(f"[DONE] Saved {BLEND_OUT}, {len(manifest)} GLBs, and {len(icon_groups)} 3D icons.")


if __name__ == "__main__":
    main()
