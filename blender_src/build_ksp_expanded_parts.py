"""
Expanded Aerospace Rocket Part Library Generator (Blender 5.3)
Builds 21 additional 100% original PBR rocket parts (expanding the VAB catalog from 27 -> 48 parts!)
across all 4 aerospace diameter profiles:
  - Size 0 (0.625m / R=0.34): Oscar-B Micro Tank, 48-7S Spark Engine
  - Size 1 (1.25m / R=0.625): LV-N Atomic Motor, Clamp-O-Tron Docking Port, SC-9001 Science Jr., Girder Truss
  - Size 2 (1.875m / R=0.94): Mk2 Lander Can, PPD-12 Cupola, PPD-10 Crew Habitat, Jumbo-64 Cryo Tank,
                              RE-L10 Poodle Twin-Bell, AE-FF2 Fairing Base, Heavy Nose Cone
  - Size 3 (2.60m / R=1.30):  S3-14400 Super-Heavy Tank, S3-S2 Super-Heavy Adapter, S3 KS-25x4 Mammoth Quad Cluster
  - Radial & Utility:         S1 Kickback Mega SRB, Launch Stability Clamp, Delta-Deluxe Fin, PB-NUK RTG, Gigantor XL Solar
Exports clean +Y-up GLB files to assets/models/parts/ and renders 192x192 transparent 3D icons to assets/icons/parts/.
"""
import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures")
PARTS_OUT = os.path.join(PROJECT_DIR, "assets", "models", "parts")
ICONS_OUT = os.path.join(PROJECT_DIR, "assets", "icons", "parts")
BLEND_OUT = os.path.join(SCRIPT_DIR, "rocket_parts_expanded.blend")

os.makedirs(PARTS_OUT, exist_ok=True)
os.makedirs(ICONS_OUT, exist_ok=True)

R_SM  = 0.34   # 0.625m Tiny
R_STD = 0.625  # 1.25m Standard
R_HVY = 0.94   # 1.875m Heavy
R_SUP = 1.30   # 2.60m Super-Heavy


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


def make_mat(name, color, metallic=0.0, roughness=0.38, emission=None, em_str=0.0, coat=0.0,
             rough_tex=None, normal_tex=None, nrm_str=0.38):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Metallic"].default_value = float(metallic)
    bsdf.inputs["Roughness"].default_value = float(roughness)
    if "Coat Weight" in bsdf.inputs and coat > 0.0:
        bsdf.inputs["Coat Weight"].default_value = float(coat)
        bsdf.inputs["Coat Roughness"].default_value = 0.14
    if emission is not None and em_str > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = float(em_str)
    if rough_tex:
        im = load_tex(rough_tex, True)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = im
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Roughness"])
    if normal_tex:
        im = load_tex(normal_tex, True)
        if im:
            tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = im
            nm = nt.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = float(nrm_str)
            nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
            nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_palette():
    return {
        "white_hull":  make_mat("M_WhiteHull",  (0.87, 0.88, 0.90), 0.05, 0.30, coat=0.16, rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png"),
        "off_white":   make_mat("M_OffWhite",   (0.74, 0.76, 0.79), 0.08, 0.38, rough_tex="T_AeroHull_Roughness.png", normal_tex="T_AeroHull_Normal.png"),
        "charcoal":    make_mat("M_Charcoal",   (0.09, 0.10, 0.12), 0.18, 0.44, normal_tex="T_AeroHull_Normal.png"),
        "orange_foam": make_mat("M_OrangeFoam", (0.76, 0.34, 0.09), 0.03, 0.64, normal_tex="T_MetalImperfection_Normal.png", nrm_str=0.45),
        "steel":       make_mat("M_Steel",      (0.46, 0.49, 0.54), 0.88, 0.34, normal_tex="T_BrushedMetal_Normal.png"),
        "dark_metal":  make_mat("M_DarkMetal",  (0.16, 0.17, 0.20), 0.85, 0.42, normal_tex="T_BrushedMetal_Normal.png"),
        "nozzle":      make_mat("M_Nozzle",     (0.18, 0.16, 0.15), 0.92, 0.30, normal_tex="T_BrushedMetal_Normal.png"),
        "gold_foil":   make_mat("M_GoldFoil",   (0.88, 0.66, 0.16), 0.94, 0.24, normal_tex="T_MetalImperfection_Normal.png"),
        "hazard":      make_mat("M_Hazard",     (0.92, 0.64, 0.06), 0.08, 0.38),
        "red_accent":  make_mat("M_RedAccent",  (0.78, 0.14, 0.10), 0.12, 0.34),
        "solar_blue":  make_mat("M_SolarBlue",  (0.06, 0.14, 0.36), 0.42, 0.18, coat=0.35),
        "glass":       make_mat("M_Glass",      (0.14, 0.28, 0.40), 0.12, 0.08, emission=(0.14, 0.38, 0.56), em_str=0.45, coat=0.60),
        "sci_teal":    make_mat("M_SciTeal",    (0.14, 0.52, 0.58), 0.16, 0.36),
        "nuke_green":  make_mat("M_NukeGreen",  (0.28, 0.42, 0.24), 0.32, 0.48),
    }


class PartBuilder:
    def __init__(self, name, mats):
        self.name = name
        self.mats = list(mats)
        self.bm = bmesh.new()

    def _mi(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def box(self, size, center=(0, 0, 0), rot=(0, 0, 0), mat=None, bevel=0.0):
        mi = self._mi(mat or self.mats[0])
        xf = Matrix.Translation(center) @ Euler(rot, 'XYZ').to_matrix().to_4x4() @ Matrix.Diagonal((*size, 1.0))
        ret = bmesh.ops.create_cube(self.bm, size=1.0, matrix=xf)
        verts = ret["verts"]
        vset = set(verts)
        for f in self.bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = mi; f.smooth = False
        if bevel > 0.0:
            edges = [e for e in self.bm.edges if e.verts[0] in vset and e.verts[1] in vset]
            bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, segments=2, affect='EDGES', clamp_overlap=True)

    def cyl(self, r_bot, r_top, z_bot, z_top, segs=32, mat=None, offset=(0, 0, 0), rot=(0, 0, 0)):
        mi = self._mi(mat or self.mats[0])
        h = abs(z_top - z_bot)
        mid = (z_bot + z_top) * 0.5
        xf = Matrix.Translation(offset) @ Euler(rot, 'XYZ').to_matrix().to_4x4() @ Matrix.Translation((0, 0, mid))
        ret = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r_bot, radius2=r_top, depth=h, matrix=xf)
        vset = set(ret["verts"])
        for f in self.bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = mi; f.smooth = (len(f.verts) == 4)

    def lathe(self, profile, segs=32, mat=None, offset=(0, 0, 0), cap_b=True, cap_t=True):
        mi = self._mi(mat or self.mats[0])
        ox, oy, oz = offset
        rings = []
        for r, z in profile:
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                ring.append(self.bm.verts.new((ox + r * math.cos(a), oy + r * math.sin(a), oz + z)))
            rings.append(ring)
        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for s in range(segs):
                sn = (s + 1) % segs
                try:
                    f = self.bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
                    f.material_index = mi; f.smooth = True
                except ValueError:
                    pass
        if cap_b and profile[0][0] > 1e-4:
            f = self.bm.faces.new(list(reversed(rings[0]))); f.material_index = mi; f.smooth = False
        if cap_t and profile[-1][0] > 1e-4:
            f = self.bm.faces.new(rings[-1]); f.material_index = mi; f.smooth = False

    def strut(self, p0, p1, r=0.04, segs=8, mat=None):
        v0, v1 = Vector(p0), Vector(p1)
        d = v1 - v0
        ln = d.length
        if ln < 1e-4:
            return
        q = Vector((0, 0, 1)).rotation_difference(d.normalized())
        self.cyl(r, r, -ln * 0.5, ln * 0.5, segs=segs, mat=mat, offset=(v0 + v1) * 0.5, rot=q.to_euler())

    def finalize(self, col):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        uv = self.bm.loops.layers.uv.verify()
        for f in self.bm.faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for l in f.loops:
                co = l.vert.co
                if az >= ax and az >= ay:
                    l[uv].uv = (co.x * 0.6 + 0.5, co.y * 0.6 + 0.5)
                else:
                    ang = math.atan2(co.y, co.x) / (2.0 * math.pi) + 0.5
                    l[uv].uv = (ang * 2.0, co.z * 0.5 + 0.5)
        me = bpy.data.meshes.new(self.name + "_Mesh")
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(self.name, me)
        col.objects.link(ob)
        return ob


# ---------------------------------------------------------------------------
# 21 New Original Aerospace Rocket Parts
# ---------------------------------------------------------------------------

def build_lander_can(col, P):
    """Mk2 Octagonal Lunar Lander Can (1.875m, h=1.40m)."""
    b = PartBuilder("PartLanderCan", [P["white_hull"], P["charcoal"], P["steel"], P["glass"], P["gold_foil"]])
    b.cyl(R_HVY, R_HVY, -0.70, -0.58, segs=32, mat=P["charcoal"])
    b.cyl(R_HVY, R_HVY,  0.58,  0.70, segs=32, mat=P["charcoal"])
    b.cyl(R_HVY * 0.96, R_HVY * 0.96, -0.58, 0.58, segs=8, mat=P["white_hull"])
    # Angled observation windows on front (+Y) & crew hatch
    for sx in (-0.36, 0.36):
        b.box((0.36, 0.14, 0.34), center=(sx, R_HVY * 0.88, 0.18), rot=(math.radians(-12), 0, sx * 0.28), mat=P["glass"])
        b.box((0.42, 0.10, 0.40), center=(sx, R_HVY * 0.85, 0.18), rot=(math.radians(-12), 0, sx * 0.28), mat=P["charcoal"])
    b.box((0.46, 0.12, 0.62), center=(0.0, -R_HVY * 0.88, -0.04), mat=P["steel"])
    # Corner thruster pods & gold foil lower thermal band
    b.cyl(R_HVY * 0.98, R_HVY * 0.98, -0.56, -0.34, segs=8, mat=P["gold_foil"])
    return [b.finalize(col)]


def build_cupola_module(col, P):
    """PPD-12 Panoramic Glass Orbital Cupola (bottom 1.875m, top 1.25m, h=1.10m)."""
    b = PartBuilder("PartCupola", [P["off_white"], P["charcoal"], P["glass"], P["steel"]])
    b.lathe([(R_HVY, -0.55), (R_HVY, -0.25), (0.82, 0.18), (R_STD, 0.55)], segs=8, mat=P["off_white"])
    b.cyl(R_HVY * 1.01, R_HVY * 1.01, -0.55, -0.44, segs=32, mat=P["charcoal"])
    b.cyl(R_STD * 1.01, R_STD * 1.01,  0.46,  0.55, segs=32, mat=P["charcoal"])
    # 7 panoramic tinted viewport panes
    for i in range(6):
        a = i * math.pi / 3.0
        b.box((0.42, 0.10, 0.38), center=(0.80 * math.cos(a), 0.80 * math.sin(a), 0.04),
              rot=(math.radians(-30), 0, a - math.pi * 0.5), mat=P["glass"])
    b.cyl(0.42, 0.42, 0.48, 0.565, segs=6, mat=P["glass"])
    return [b.finalize(col)]


def build_crew_hitchhiker(col, P):
    """PPD-10 4-Crew Orbital Habitat Module (1.875m, h=2.10m)."""
    b = PartBuilder("PartCrewHitchhiker", [P["white_hull"], P["charcoal"], P["steel"], P["glass"], P["hazard"]])
    b.cyl(R_HVY, R_HVY, -1.05, 1.05, segs=36, mat=P["white_hull"])
    for z in (-0.98, 0.0, 0.98):
        b.cyl(R_HVY * 1.015, R_HVY * 1.015, z - 0.07, z + 0.07, segs=36, mat=P["charcoal"])
    for i in range(4):
        a = i * math.pi * 0.5
        b.cyl(0.18, 0.18, -0.06, 0.06, segs=16, mat=P["glass"],
              offset=(R_HVY * 0.99 * math.cos(a), R_HVY * 0.99 * math.sin(a), 0.38),
              rot=(math.pi * 0.5, 0, a - math.pi * 0.5))
        b.box((0.06, 0.06, 1.45), center=(R_HVY * 1.03 * math.cos(a + 0.4), R_HVY * 1.03 * math.sin(a + 0.4), 0.0), mat=P["hazard"])
    return [b.finalize(col)]


def build_fuel_tank_oscar(col, P):
    """Oscar-B 0.625m Micro Propellant Tank (h=0.56m)."""
    b = PartBuilder("PartFuelTankOscar", [P["white_hull"], P["orange_foam"], P["charcoal"], P["steel"]])
    b.cyl(R_SM, R_SM, -0.28, 0.28, segs=24, mat=P["white_hull"])
    b.cyl(R_SM * 1.02, R_SM * 1.02, -0.10, 0.10, segs=24, mat=P["orange_foam"])
    for z in (-0.25, 0.25):
        b.cyl(R_SM * 1.03, R_SM * 1.03, z - 0.03, z + 0.03, segs=24, mat=P["charcoal"])
    return [b.finalize(col)]


def build_fuel_tank_jumbo(col, P):
    """Rockomax Jumbo-64 Extra-Tall Orange Cryo Tank (1.875m, h=4.80m)."""
    b = PartBuilder("PartFuelTankJumbo", [P["orange_foam"], P["charcoal"], P["steel"], P["white_hull"]])
    b.cyl(R_HVY, R_HVY, -2.40, 2.40, segs=36, mat=P["orange_foam"])
    for z in (-2.34, -0.80, 0.80, 2.34):
        b.cyl(R_HVY * 1.018, R_HVY * 1.018, z - 0.06, z + 0.06, segs=36, mat=P["charcoal"])
    b.cyl(R_HVY * 1.01, R_HVY * 1.01, -2.25, -2.05, segs=36, mat=P["white_hull"])
    b.cyl(R_HVY * 1.01, R_HVY * 1.01,  2.05,  2.25, segs=36, mat=P["white_hull"])
    for i in range(2):
        a = i * math.pi
        b.cyl(0.05, 0.05, -2.2, 2.2, segs=10, mat=P["steel"], offset=(R_HVY * 1.03 * math.cos(a), R_HVY * 1.03 * math.sin(a), 0.0))
    return [b.finalize(col)]


def build_fuel_tank_super(col, P):
    """S3-14400 Super-Heavy 2.60m Saturn-V Roll-Pattern Tank (h=4.60m)."""
    b = PartBuilder("PartFuelTankSuper", [P["white_hull"], P["charcoal"], P["steel"], P["hazard"]])
    b.cyl(R_SUP, R_SUP, -2.30, 2.30, segs=44, mat=P["white_hull"])
    # Iconic Saturn-V black-and-white roll calibration quadrants + corrugated interstage rings
    b.cyl(R_SUP * 1.015, R_SUP * 1.015, -2.30, -2.05, segs=44, mat=P["charcoal"])
    b.cyl(R_SUP * 1.015, R_SUP * 1.015,  2.05,  2.30, segs=44, mat=P["charcoal"])
    for i in range(4):
        a = i * math.pi * 0.5
        b.box((0.95, 0.14, 1.60), center=(R_SUP * 0.96 * math.cos(a), R_SUP * 0.96 * math.sin(a), 1.15),
              rot=(0, 0, a + math.pi * 0.5), mat=P["charcoal"])
    for z in (-1.0, 0.0, 1.0):
        b.cyl(R_SUP * 1.012, R_SUP * 1.012, z - 0.04, z + 0.04, segs=44, mat=P["steel"])
    return [b.finalize(col)]


def build_adapter_super(col, P):
    """S3-S2 Conical Super-Heavy Adapter (bottom 2.60m -> top 1.875m, h=1.40m)."""
    b = PartBuilder("PartAdapterSuper", [P["white_hull"], P["charcoal"], P["steel"]])
    b.lathe([(R_SUP, -0.70), (R_SUP, -0.58), (R_HVY, 0.58), (R_HVY, 0.70)], segs=40, mat=P["white_hull"])
    b.cyl(R_SUP * 1.01, R_SUP * 1.01, -0.70, -0.58, segs=40, mat=P["charcoal"])
    b.cyl(R_HVY * 1.01, R_HVY * 1.01,  0.58,  0.70, segs=36, mat=P["charcoal"])
    return [b.finalize(col)]


def build_engine_spark(col, P):
    """48-7S 'Spark' 0.625m Micro High-TWR Engine (h=0.64m)."""
    b = PartBuilder("PartEngineSpark", [P["dark_metal"], P["nozzle"], P["steel"], P["hazard"]])
    b.cyl(R_SM, R_SM, 0.16, 0.32, segs=24, mat=P["dark_metal"])
    b.lathe([(0.10, 0.16), (0.08, 0.04), (0.16, -0.14), (0.24, -0.32)], segs=24, mat=P["nozzle"], cap_b=False)
    for a in (0.0, math.pi):
        b.cyl(0.04, 0.04, -0.10, 0.18, segs=10, mat=P["steel"], offset=(0.18 * math.cos(a), 0.18 * math.sin(a), 0.0))
    return [b.finalize(col)]


def build_engine_poodle(col, P):
    """RE-L10 'Poodle' 1.875m Twin-Bell Vacuum Engine (h=1.10m)."""
    b = PartBuilder("PartEnginePoodle", [P["dark_metal"], P["nozzle"], P["gold_foil"], P["steel"]])
    b.cyl(R_HVY, R_HVY, 0.28, 0.55, segs=36, mat=P["dark_metal"])
    b.cyl(R_HVY * 0.90, R_HVY * 0.90, 0.12, 0.28, segs=32, mat=P["gold_foil"])
    for sx in (-0.42, 0.42):
        b.lathe([(0.16, 0.16), (0.13, 0.02), (0.28, -0.26), (0.38, -0.55)], segs=24, mat=P["nozzle"], offset=(sx, 0.0, 0.0), cap_b=False)
    return [b.finalize(col)]


def build_engine_nuclear(col, P):
    """LV-N 'Nerv' 1.25m Nuclear Thermal Rocket Motor (h=2.40m)."""
    b = PartBuilder("PartEngineNuclear", [P["nuke_green"], P["dark_metal"], P["nozzle"], P["hazard"], P["steel"]])
    b.cyl(R_STD, R_STD, 0.90, 1.20, segs=28, mat=P["dark_metal"])
    # Cylindrical reactor core housing + hazard radiation band
    b.cyl(0.42, 0.46, -0.20, 0.90, segs=24, mat=P["nuke_green"])
    b.cyl(0.47, 0.47,  0.48, 0.66, segs=24, mat=P["hazard"])
    # 6 longitudinal heat-rejection radiator fins around reactor core
    for i in range(6):
        a = i * math.pi / 3.0
        b.box((0.20, 0.04, 1.05), center=(0.48 * math.cos(a), 0.48 * math.sin(a), 0.35), rot=(0, 0, a), mat=P["steel"])
    # Long high-expansion vacuum bell
    b.lathe([(0.18, -0.20), (0.14, -0.36), (0.34, -0.82), (0.48, -1.20)], segs=28, mat=P["nozzle"], cap_b=False)
    return [b.finalize(col)]


def build_engine_cluster(col, P):
    """S3 KS-25x4 'Mammoth' 2.60m Quad-Bell Super-Heavy Cluster (h=2.20m)."""
    b = PartBuilder("PartEngineCluster", [P["white_hull"], P["charcoal"], P["nozzle"], P["steel"]])
    b.cyl(R_SUP, R_SUP, 0.45, 1.10, segs=44, mat=P["white_hull"])
    b.cyl(R_SUP * 1.01, R_SUP * 1.01, 0.35, 0.55, segs=44, mat=P["charcoal"])
    b.cyl(R_SUP * 0.92, R_SUP * 0.85, 0.05, 0.38, segs=36, mat=P["charcoal"])
    # 4 massive rocket engine bells arranged in quad symmetry!
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        ox, oy = 0.58 * math.cos(a), 0.58 * math.sin(a)
        b.lathe([(0.24, 0.10), (0.20, -0.10), (0.38, -0.62), (0.50, -1.10)], segs=24, mat=P["nozzle"], offset=(ox, oy, 0.0), cap_b=False)
    return [b.finalize(col)]


def build_srb_kickback(col, P):
    """S1 SRB-KD25k 'Kickback' 6.40m Mega Solid Rocket Booster (radial mount at X=0 -> body at X=+0.56)."""
    b = PartBuilder("PartSRBKickback", [P["white_hull"], P["charcoal"], P["red_accent"], P["nozzle"], P["steel"]])
    ox = 0.56
    r = 0.44
    b.cyl(r, r, -2.55, 2.35, segs=28, mat=P["white_hull"], offset=(ox, 0, 0))
    # Ogive aerodynamic nose cone
    b.lathe([(r, 2.35), (r * 0.82, 2.75), (r * 0.42, 3.05), (0.04, 3.20)], segs=28, mat=P["white_hull"], offset=(ox, 0, 0))
    for z in (-2.1, -0.8, 0.5, 1.8):
        b.cyl(r * 1.02, r * 1.02, z - 0.08, z + 0.08, segs=28, mat=P["charcoal"], offset=(ox, 0, 0))
    b.cyl(r * 1.02, r * 1.02, 2.15, 2.35, segs=28, mat=P["red_accent"], offset=(ox, 0, 0))
    b.lathe([(0.22, -2.55), (0.18, -2.72), (0.34, -3.20)], segs=24, mat=P["nozzle"], offset=(ox, 0, 0), cap_b=False)
    # Dual side attachment brackets back to X=0
    for z in (-1.5, 1.5):
        b.box((0.28, 0.16, 0.24), center=(0.14, 0, z), mat=P["steel"])
    return [b.finalize(col)]


def build_docking_port(col, P):
    """Clamp-O-Tron 1.25m Orbital Docking Port (h=0.34m)."""
    b = PartBuilder("PartDockingPort", [P["white_hull"], P["charcoal"], P["steel"], P["hazard"]])
    b.cyl(R_STD, R_STD * 0.92, -0.17, 0.04, segs=32, mat=P["white_hull"])
    b.cyl(R_STD * 0.78, R_STD * 0.78, 0.04, 0.17, segs=32, mat=P["steel"])
    b.cyl(R_STD * 0.58, R_STD * 0.58, 0.10, 0.175, segs=28, mat=P["charcoal"])
    for i in range(4):
        a = i * math.pi * 0.5
        b.box((0.12, 0.08, 0.10), center=(0.44 * math.cos(a), 0.44 * math.sin(a), 0.12), rot=(0, 0, a), mat=P["hazard"])
    return [b.finalize(col)]


def build_fairing_base(col, P):
    """AE-FF2 1.875m Aerodynamic Payload Fairing Base (h=0.46m)."""
    b = PartBuilder("PartFairingBase", [P["off_white"], P["charcoal"], P["steel"], P["hazard"]])
    b.cyl(R_HVY, R_HVY * 1.03, -0.23, 0.12, segs=36, mat=P["off_white"])
    b.cyl(R_HVY * 1.04, R_HVY * 1.04, 0.06, 0.23, segs=36, mat=P["charcoal"])
    b.cyl(R_HVY * 0.88, R_HVY * 0.88, 0.10, 0.235, segs=32, mat=P["steel"])
    b.cyl(R_HVY * 1.045, R_HVY * 1.045, -0.02, 0.04, segs=36, mat=P["hazard"])
    return [b.finalize(col)]


def build_girder_truss(col, P):
    """Modular Octagonal Structural Truss Girder (1.25m, h=1.80m)."""
    b = PartBuilder("PartGirderTruss", [P["steel"], P["dark_metal"], P["hazard"]])
    r = 0.52
    for z in (-0.86, 0.86):
        b.cyl(R_STD, R_STD, z - 0.04, z + 0.04, segs=24, mat=P["dark_metal"])
    corners = [(r * math.cos(i * math.pi * 0.5 + math.pi * 0.25), r * math.sin(i * math.pi * 0.5 + math.pi * 0.25)) for i in range(4)]
    for cx, cy in corners:
        b.strut((cx, cy, -0.84), (cx, cy, 0.84), r=0.045, segs=8, mat=P["steel"])
    for ci in range(4):
        c0, c1 = corners[ci], corners[(ci + 1) % 4]
        for z0, z1 in [(-0.82, 0.0), (0.0, 0.82)]:
            b.strut((c0[0], c0[1], z0), (c1[0], c1[1], z1), r=0.028, segs=6, mat=P["steel"])
            b.strut((c1[0], c1[1], z0), (c0[0], c0[1], z1), r=0.028, segs=6, mat=P["steel"])
    return [b.finalize(col)]


def build_launch_clamp(col, P):
    """TT18-A Launch Stability Clamp Pylon (radial mount at X=0 -> gantry arm extends outward +X)."""
    b = PartBuilder("PartLaunchClamp", [P["red_accent"], P["steel"], P["dark_metal"], P["hazard"]])
    # Clamp jaw at X=0
    b.box((0.32, 0.36, 0.42), center=(0.16, 0, 0.0), mat=P["dark_metal"])
    b.box((0.20, 0.40, 0.14), center=(0.12, 0, 0.22), mat=P["hazard"])
    # Horizontal boom to vertical lattice tower leg at X=+1.45
    b.box((1.35, 0.24, 0.28), center=(0.82, 0, 0.0), mat=P["red_accent"])
    b.strut((0.25, 0, -0.10), (1.35, 0, -1.20), r=0.055, segs=8, mat=P["red_accent"])
    # Vertical steel truss leg descending 3.2m
    for dy in (-0.18, 0.18):
        b.strut((1.42, dy, 0.35), (1.42, dy, -2.80), r=0.05, segs=8, mat=P["red_accent"])
    b.box((0.55, 0.55, 0.18), center=(1.42, 0, -2.85), mat=P["dark_metal"])
    return [b.finalize(col)]


def build_tail_fin_delta(col, P):
    """Delta-Deluxe Swept Aerodynamic Control Winglet (radial mount at X=0)."""
    b = PartBuilder("PartTailFinDelta", [P["white_hull"], P["charcoal"], P["red_accent"]])
    # Swept wing root + tapered delta blade extending +X
    b.box((0.12, 0.10, 1.35), center=(0.06, 0, 0.0), mat=P["charcoal"])
    # Stepped swept delta approximation with clean beveled leading edge
    for i in range(6):
        t = i / 5.0
        w = 1.25 * (1.0 - t * 0.78)
        b.box((0.24, 0.065 * (1.0 - t * 0.4), w), center=(0.18 + t * 1.15, 0.0, -t * 0.22), mat=P["white_hull"])
    b.box((0.95, 0.075, 0.18), center=(0.68, 0.0, -0.68), mat=P["red_accent"])
    return [b.finalize(col)]


def build_nose_cone_heavy(col, P):
    """Protective Heavy 1.875m Aerodynamic Nose Cone (h=1.50m)."""
    b = PartBuilder("PartNoseConeHeavy", [P["white_hull"], P["charcoal"], P["red_accent"]])
    b.lathe([(R_HVY, -0.75), (R_HVY * 0.96, -0.45), (R_HVY * 0.78, 0.05), (R_HVY * 0.44, 0.48), (0.06, 0.75)], segs=36, mat=P["white_hull"])
    b.cyl(R_HVY * 1.005, R_HVY * 1.005, -0.75, -0.62, segs=36, mat=P["charcoal"])
    b.cyl(0.26, 0.06, 0.56, 0.75, segs=24, mat=P["red_accent"])
    return [b.finalize(col)]


def build_rtg_generator(col, P):
    """PB-NUK Radioisotope Thermoelectric Generator (radial or stack, h=0.82m)."""
    b = PartBuilder("PartRTG", [P["dark_metal"], P["steel"], P["hazard"]])
    b.cyl(0.11, 0.11, -0.41, 0.41, segs=18, mat=P["dark_metal"])
    b.cyl(0.15, 0.15, -0.41, -0.34, segs=18, mat=P["steel"])
    b.cyl(0.125, 0.125, 0.26, 0.34, segs=18, mat=P["hazard"])
    # 8 radial aluminum cooling fins
    for i in range(8):
        a = i * math.pi * 0.25
        b.box((0.14, 0.018, 0.64), center=(0.14 * math.cos(a), 0.14 * math.sin(a), 0.0), rot=(0, 0, a), mat=P["steel"])
    return [b.finalize(col)]


def build_solar_gigantor(col, P):
    """Gigantor XL Massive Deployable Deep-Space Solar Array (radial mount at X=0)."""
    b = PartBuilder("PartSolarGigantor", [P["white_hull"], P["solar_blue"], P["steel"], P["gold_foil"]])
    # Stowed canister housing
    b.box((0.28, 0.34, 1.35), center=(0.14, 0, 0), mat=P["white_hull"], bevel=0.01)
    # Deployable SolarWing child object (found by name 'SolarWing' in VAB & Flight!)
    base_ob = b.finalize(col)

    wb = PartBuilder("SolarWing", [P["solar_blue"], P["steel"], P["gold_foil"]])
    wb.box((4.40, 0.035, 1.24), center=(2.25, 0.0, 0.0), mat=P["solar_blue"])
    for x in (0.6, 1.4, 2.2, 3.0, 3.8, 4.42):
        wb.box((0.04, 0.05, 1.26), center=(x, 0.0, 0.0), mat=P["steel"])
    wb.box((4.42, 0.05, 0.05), center=(2.25, 0.0, 0.0), mat=P["gold_foil"])
    wing_ob = wb.finalize(col)
    wing_ob.parent = base_ob
    wing_ob.location = Vector((0.22, 0.0, 0.0))
    return [base_ob, wing_ob]


def build_science_lab(col, P):
    """SC-9001 Science Jr. Inline Materials Study Bay (1.25m, h=1.10m)."""
    b = PartBuilder("PartScienceLab", [P["white_hull"], P["sci_teal"], P["charcoal"], P["steel"], P["glass"]])
    b.cyl(R_STD, R_STD, -0.55, 0.55, segs=32, mat=P["white_hull"])
    for z in (-0.51, 0.51):
        b.cyl(R_STD * 1.015, R_STD * 1.015, z - 0.04, z + 0.04, segs=32, mat=P["charcoal"])
    b.cyl(R_STD * 1.01, R_STD * 1.01, -0.36, 0.36, segs=32, mat=P["sci_teal"])
    # Recessed instrument bay doors & glowing spectrometer window
    for a in (0.0, math.pi):
        b.box((0.12, 0.52, 0.62), center=(R_STD * 0.96 * math.cos(a), R_STD * 0.96 * math.sin(a), 0.0), mat=P["steel"])
        b.box((0.13, 0.32, 0.24), center=(R_STD * 0.97 * math.cos(a), R_STD * 0.97 * math.sin(a), 0.12), mat=P["glass"])
    return [b.finalize(col)]


# ---------------------------------------------------------------------------
# Export GLB & Render Studio 3D Part Icons (192x192 Transparent PNG)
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


def render_icon(objs, icon_path):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = 192
    sc.render.resolution_y = 192
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'

    # Hide all other mesh objects
    obj_set = set(objs)
    for o in bpy.data.objects:
        if o.type == 'MESH':
            o.hide_render = (o not in obj_set)

    # Compute combined world bounding box
    pts = []
    for o in objs:
        if o.type == 'MESH':
            for c in o.bound_box:
                pts.append(o.matrix_world @ Vector(c))
    bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    center = (bmin + bmax) * 0.5
    radius = max((bmax - bmin).length * 0.5, 0.35)

    cam = bpy.data.objects.get("IconCam")
    if cam is None:
        cd = bpy.data.cameras.new("IconCam")
        cd.lens = 48
        cam = bpy.data.objects.new("IconCam", cd)
        sc.collection.objects.link(cam)
    sc.camera = cam

    dist = radius * 2.55
    cam_pos = center + Vector((0.68, -0.82, 0.42)).normalized() * dist
    cam.location = cam_pos
    cam.rotation_euler = (center - cam_pos).to_track_quat('-Z', 'Y').to_euler()

    if "IconKey" not in bpy.data.objects:
        for lname, energy, loc in [("IconKey", 4.5, (5, -6, 6)), ("IconFill", 1.8, (-5, -4, 2)), ("IconRim", 2.4, (0, 6, 5))]:
            ld = bpy.data.lights.new(lname, 'SUN')
            ld.energy = energy
            lo = bpy.data.objects.new(lname, ld)
            lo.location = loc
            lo.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
            sc.collection.objects.link(lo)

    sc.render.filepath = icon_path
    bpy.ops.render.render(write_still=True)


def main():
    clear_scene()
    P = build_palette()
    col = bpy.data.collections.new("ExpandedRocketParts")
    bpy.context.scene.collection.children.link(col)

    specs = [
        ("lander_can",       build_lander_can),
        ("cupola_module",    build_cupola_module),
        ("crew_hitchhiker",  build_crew_hitchhiker),
        ("fuel_tank_oscar",  build_fuel_tank_oscar),
        ("fuel_tank_jumbo",  build_fuel_tank_jumbo),
        ("fuel_tank_super",  build_fuel_tank_super),
        ("adapter_super",    build_adapter_super),
        ("engine_spark",     build_engine_spark),
        ("engine_poodle",    build_engine_poodle),
        ("engine_nuclear",   build_engine_nuclear),
        ("engine_cluster",   build_engine_cluster),
        ("srb_kickback",     build_srb_kickback),
        ("docking_port",     build_docking_port),
        ("fairing_base",     build_fairing_base),
        ("girder_truss",     build_girder_truss),
        ("launch_clamp",     build_launch_clamp),
        ("tail_fin_delta",   build_tail_fin_delta),
        ("nose_cone_heavy",  build_nose_cone_heavy),
        ("rtg_generator",    build_rtg_generator),
        ("solar_gigantor",   build_solar_gigantor),
        ("science_lab",      build_science_lab),
    ]

    for pid, fn in specs:
        objs = fn(col, P)
        bpy.context.view_layer.update()
        glb_p = os.path.join(PARTS_OUT, f"part_{pid}.glb")
        icon_p = os.path.join(ICONS_OUT, f"icon_{pid}.png")
        export_glb(objs, glb_p)
        render_icon(objs, icon_p)
        # Hide after export/render so next part is isolated
        for o in objs:
            o.hide_render = True
        print(f"[PART+ICON] {pid:18s} -> {os.path.getsize(glb_p)/1024.0:6.1f} KB")

    for o in bpy.data.objects:
        o.hide_render = False
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"[DONE] Built & rendered {len(specs)} expanded rocket parts -> {BLEND_OUT}")


if __name__ == "__main__":
    main()
