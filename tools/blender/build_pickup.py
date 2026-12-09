"""Builds the HD Pickup for the remake, entirely from code.

Run with Blender 4.2 or later (tested on 5.3):

    blender -b --python tools/blender/build_pickup.py -- [out.glb] [out.blend]

Defaults write assets/cars/pickup/pickup.glb next to this repository's root.

This is original work. It matches the original Pickup's gameplay dimensions
(wheel positions and radii from its params.str, overall length, width and
height), but no mesh or texture of the original game is used.

Conventions every HD car follows (see docs/hd_cars.md):
  * 1 Blender unit = 1 game unit. Blender +Y is the car's front, +Z up,
    +X the car's right. The glTF export turns this into Godot's -Z forward.
  * The origin is the origin of the original body mesh (the car's centre of
    gravity in the game's layout), so the model sits exactly where the
    original body sat.
  * Objects: "Body" (everything that doesn't turn), "WheelFront" and
    "WheelRear" (one right-hand wheel each, centred on its own origin, axle
    along X, outer face towards +X). The game places and spins the wheels.
  * Materials named "Paint" and "Accent" are recoloured per driver.
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# --- the original Pickup's gameplay points (params.str, mesh frame) --------
# Wheel centres relative to the body origin: wheelbase minus centre of
# gravity; Y here is the game's Z (forward).
COG = Vector((0.0, -1.3, -0.15))           # game x, y, z
WHEEL_FRONT = Vector((3.8246, -2.068, 6.627)) - COG
WHEEL_BACK = Vector((3.8246, -2.068, -6.720)) - COG
WHEEL_RADIUS = 1.8584
WHEEL_WIDTH = 1.62


def game_to_blender(v: Vector) -> Vector:
    return Vector((v.x, v.z, v.y))


FW = game_to_blender(WHEEL_FRONT)   # front right wheel centre
RW = game_to_blender(WHEEL_BACK)    # rear right wheel centre


# --- helpers ---------------------------------------------------------------

def smoothstep(a, b, t):
    t = max(0.0, min(1.0, (t - a) / (b - a)))
    return t * t * (3 - 2 * t)


def interp(keys, y):
    """Smooth curve through [(y, value), ...] sorted by y (monotone cubic,
    so it never overshoots between keys)."""
    if y <= keys[0][0]:
        return keys[0][1]
    if y >= keys[-1][0]:
        return keys[-1][1]
    xs = [k[0] for k in keys]
    vs = [k[1] for k in keys]
    n = len(keys)
    d = [(vs[i + 1] - vs[i]) / (xs[i + 1] - xs[i]) for i in range(n - 1)]
    m = [d[0]] + [0.0 if d[i - 1] * d[i] <= 0 else (d[i - 1] + d[i]) / 2 for i in range(1, n - 1)] + [d[-1]]
    for i in range(n - 1):
        if abs(d[i]) < 1e-9:
            m[i] = m[i + 1] = 0.0
            continue
        a, b = m[i] / d[i], m[i + 1] / d[i]
        h = a * a + b * b
        if h > 9:
            t = 3 / math.sqrt(h)
            m[i], m[i + 1] = t * a * d[i], t * b * d[i]
    for i in range(n - 1):
        if y <= xs[i + 1]:
            hh = xs[i + 1] - xs[i]
            t = (y - xs[i]) / hh
            h00 = 2 * t ** 3 - 3 * t ** 2 + 1
            h10 = t ** 3 - 2 * t ** 2 + t
            h01 = -2 * t ** 3 + 3 * t ** 2
            h11 = t ** 3 - t ** 2
            return h00 * vs[i] + h10 * hh * m[i] + h01 * vs[i + 1] + h11 * hh * m[i + 1]
    return vs[-1]


def material(name, color, metallic=0.0, roughness=0.5, emission=None, emission_strength=0.0,
             coat=0.0, alpha=1.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        m.surface_render_method = "BLENDED"
    m.diffuse_color = (*color, alpha)
    return m


def new_object(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def apply_modifiers(ob):
    bpy.context.view_layer.objects.active = ob
    for mod in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def boolean(ob, cutter, operation="DIFFERENCE"):
    mod = ob.modifiers.new("bool", "BOOLEAN")
    mod.operation = operation
    mod.solver = "EXACT"
    mod.object = cutter
    apply_modifiers(ob)
    bpy.data.objects.remove(cutter, do_unlink=True)


def join(objs, name):
    objs = [o for o in objs if o is not None]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


def set_material(ob, mat):
    ob.data.materials.clear()
    ob.data.materials.append(mat)


def box(name, center, size, mat, bevel=0.0, segments=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    ob = new_object(name, bm, [mat])
    if bevel > 0:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = segments
        mod.limit_method = "NONE"
        apply_modifiers(ob)
    return ob


def cylinder(name, center, radius, depth, mat, axis="X", segments=32, cap_bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius, depth=depth)
    rot = {"X": Matrix.Rotation(math.pi / 2, 4, "Y"), "Y": Matrix.Rotation(math.pi / 2, 4, "X"),
           "Z": Matrix.Identity(4)}[axis]
    bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    ob = new_object(name, bm, [mat])
    if cap_bevel > 0:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width = cap_bevel
        mod.segments = 2
        mod.limit_method = "ANGLE"
        apply_modifiers(ob)
    return ob


def tube(name, points, radius, mat, closed=False, resolution=6, sides=12):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = max(1, sides // 4 - 1)
    cu.use_fill_caps = True
    sp = cu.splines.new("POLY")
    sp.points.add(len(points) - 1)
    for p, co in zip(sp.points, points):
        p.co = (*co, 1.0)
    sp.use_cyclic_u = closed
    ob = bpy.data.objects.new(name, cu)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.object.convert(target="MESH")
    ob = bpy.context.view_layer.objects.active
    set_material(ob, mat)
    return ob


def rounded_path(points, radius, steps=6):
    """Rounds the corners of a polyline (for bars and cages)."""
    out = [Vector(points[0])]
    for i in range(1, len(points) - 1):
        p0, p1, p2 = Vector(points[i - 1]), Vector(points[i]), Vector(points[i + 1])
        a = (p0 - p1).normalized()
        b = (p2 - p1).normalized()
        r = min(radius, (p0 - p1).length / 2, (p2 - p1).length / 2)
        s = p1 + a * r
        e = p1 + b * r
        for k in range(steps + 1):
            t = k / steps
            q = (1 - t) ** 2 * s + 2 * (1 - t) * t * p1 + t * t * e
            out.append(q)
    out.append(Vector(points[-1]))
    return [tuple(p) for p in out]


def section_ring(hw, zb, zt, tumble, n=5.0, count=48, top_round=1.0):
    """A closed cross-section (x, z) around the car's long axis: a
    superellipse of half-width hw from zb to zt whose upper half pulls in
    to tumble * hw (the inward lean of the sides towards the roof)."""
    pts = []
    zc = (zb + zt) / 2
    hh = (zt - zb) / 2
    for i in range(count):
        a = 2 * math.pi * i / count - math.pi / 2   # start at the bottom
        c, s = math.cos(a), math.sin(a)
        x = hw * math.copysign(abs(c) ** (2 / n), c)
        e = n * (top_round if s > 0 else 1.0)
        z = zc + hh * math.copysign(abs(s) ** (2 / e), s)
        k = smoothstep(zc, zt, z)
        x *= 1 + (tumble - 1) * k
        pts.append((x, z))
    return pts


def loft(name, stations, mats, cap=True):
    """stations: [(y, [(x, z), ...]), ...] with equal ring sizes."""
    bm = bmesh.new()
    rings = []
    for y, ring in stations:
        rings.append([bm.verts.new((x, y, z)) for x, z in ring])
    n = len(rings[0])
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    if cap:
        f0 = bm.faces.new(list(reversed(rings[0])))
        f1 = bm.faces.new(rings[-1])
        bmesh.ops.triangulate(bm, faces=[f0, f1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_object(name, bm, mats)


def shade(ob, angle=40):
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle))


def assign_faces(ob, rule):
    """rule(center, normal) -> material index or None."""
    me = ob.data
    for p in me.polygons:
        idx = rule(Vector(p.center), Vector(p.normal))
        if idx is not None:
            p.material_index = idx


# --- materials ---------------------------------------------------------------

def make_materials():
    return {
        "Paint": material("Paint", (0.62, 0.50, 0.32), metallic=0.35, roughness=0.32, coat=1.0),
        "Accent": material("Accent", (0.08, 0.08, 0.09), metallic=0.3, roughness=0.35, coat=1.0),
        "Trim": material("Trim", (0.035, 0.035, 0.038), roughness=0.75),
        "Chrome": material("Chrome", (0.85, 0.86, 0.88), metallic=1.0, roughness=0.12),
        "Steel": material("Steel", (0.32, 0.33, 0.35), metallic=1.0, roughness=0.35),
        "Glass": material("Glass", (0.02, 0.025, 0.03), roughness=0.05),
        "Headlight": material("Headlight", (0.9, 0.9, 0.85), roughness=0.1,
                              emission=(1.0, 0.95, 0.85), emission_strength=2.0),
        "Taillight": material("Taillight", (0.5, 0.02, 0.02), roughness=0.15,
                              emission=(1.0, 0.05, 0.03), emission_strength=1.5),
        "Indicator": material("Indicator", (0.9, 0.45, 0.05), roughness=0.15,
                              emission=(1.0, 0.45, 0.05), emission_strength=0.6),
        "Grille": material("Grille", (0.015, 0.015, 0.017), metallic=0.5, roughness=0.6),
        "Engine": material("Engine", (0.16, 0.16, 0.17), metallic=0.8, roughness=0.5),
        "Rubber": material("Rubber", (0.025, 0.025, 0.025), roughness=0.9),
        "Rim": material("Rim", (0.55, 0.56, 0.58), metallic=1.0, roughness=0.25),
    }


# --- body --------------------------------------------------------------------

# Proportions of the original Pickup (overall length, width and height at
# each station), keyed along Y (front = +Y). Heights are Blender Z.
LOWER_TOP = [(-10.75, 1.15), (-10.45, 1.58), (-10.0, 1.63), (-4.3, 1.65), (-3.9, 1.78), (4.3, 1.86),
             (5.2, 2.1), (5.9, 1.95), (7.0, 1.76), (8.0, 1.58), (9.0, 1.42), (10.0, 1.25), (10.8, 1.0),
             (11.2, 0.62), (11.42, 0.0)]
LOWER_BOT = [(-10.75, -1.5), (-10.3, -2.25), (-8.0, -2.55), (-6.0, -2.62), (4.0, -2.57), (6.0, -2.48),
             (8.0, -2.32), (10.0, -2.02), (11.0, -1.9), (11.42, -1.3)]
LOWER_HW = [(-10.75, 3.7), (-10.0, 4.15), (-9.0, 4.4), (-8.0, 4.5), (8.5, 4.5), (9.3, 4.42), (10.0, 4.15),
            (10.8, 3.7), (11.42, 3.0)]

# Cab: the roof line along Y.
CAB_TOP = [(-3.95, 1.75), (-3.0, 2.25), (-2.0, 2.85), (-1.35, 3.7), (0.0, 3.87), (1.0, 3.74), (2.5, 3.72),
           (3.0, 3.56), (4.0, 2.96), (5.0, 2.36), (6.0, 1.86), (6.15, 1.7)]


def build_lower(m):
    stations = []
    y0, y1 = -10.72, 11.38
    count = 140
    for i in range(count + 1):
        # More stations near the ends, where the shape turns fastest.
        t = i / count
        t = 0.5 - 0.5 * math.cos(t * math.pi)
        y = y0 + (y1 - y0) * t
        zt = interp(LOWER_TOP, y)
        zb = interp(LOWER_BOT, y)
        hw = interp(LOWER_HW, y)
        stations.append((y, section_ring(hw, zb, zt, tumble=0.95, n=8.0, count=72, top_round=0.85)))
    ob = loft("Lower", stations, [m["Paint"], m["Trim"], m["Accent"], m["Grille"]])

    # Open load bed behind the cab, with a raised floor.
    bed = box("bed_cut", (0, -7.15, 2.55), (7.5, 6.1, 3.8), m["Trim"], bevel=0.2)
    boolean(ob, bed)

    # Wheel arches: big openings down to the sill, so the wheels stand
    # proud, as on the original; dark wheel wells.
    for c in (FW, RW):
        for sx in (1, -1):
            cut = cylinder("arch", (sx * 4.6, c.y, c.z + 0.1), WHEEL_RADIUS + 0.4, 3.2, m["Trim"], segments=64)
            boolean(ob, cut)
            below = box("arch_low", (sx * 4.6, c.y, c.z - 2.0), (3.2, 2 * (WHEEL_RADIUS + 0.4), 4.0), m["Trim"])
            boolean(ob, below)

    # The underside is dark trim.
    def rule(c, n):
        return 1 if n.z < -0.6 else None
    assign_faces(ob, rule)
    return ob


def build_cab(m):
    stations = []
    y0, y1 = -3.95, 6.15
    count = 140
    for i in range(count + 1):
        y = y0 + (y1 - y0) * i / count
        zt = interp(CAB_TOP, y)
        zb = 1.3
        hw = 4.2
        # The ring only needs its top half; the bottom hides in the lower body.
        stations.append((y, section_ring(hw, zb - (zt - zb), zt, tumble=0.74, n=6.0, count=64, top_round=0.7)))
    return loft("Cab", stations, [m["Paint"]])


def build_flares(m):
    """Bolt-on fender flares around each arch: a rounded strip swept round
    the top of the wheel, standing proud of the body like the original's."""
    parts = []
    for c in (FW, RW):
        for sx in (1, -1):
            pts = []
            r = WHEEL_RADIUS + 0.52
            for k in range(61):
                a = math.radians(-8 + 196 * k / 60)
                pts.append((sx * 4.62, c.y + r * math.cos(a), c.z + 0.1 + r * math.sin(a)))
            flare = tube("flare", pts, 0.26, m["Trim"], sides=16)
            flare.scale = (1.6, 1.0, 1.0)
            flare.location.x = sx * 4.62 * (1 - 1.6)
            bpy.context.view_layer.objects.active = flare
            bpy.ops.object.select_all(action="DESELECT")
            flare.select_set(True)
            bpy.ops.object.transform_apply(location=True, scale=True, rotation=False)
            parts.append(flare)
    return parts


def beam(name, p0, p1, width, height, mat, bevel=0.05):
    """A rectangular bar from p0 to p1, its height along the world's Z."""
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    ob = box(name, (0, 0, 0), (width, d.length, height), mat, bevel=bevel)
    rot = Vector((0, 1, 0)).rotation_difference(d.normalized()).to_matrix().to_4x4()
    ob.data.transform(Matrix.Translation((p0 + p1) / 2) @ rot)
    return ob


def rotated_box(name, center, size, mat, rot_axis, angle, bevel=0.03):
    ob = box(name, (0, 0, 0), size, mat, bevel=bevel)
    ob.data.transform(Matrix.Translation(center) @ Matrix.Rotation(angle, 4, rot_axis))
    return ob


def build_engine(m):
    """The supercharged engine that sits in the load bed."""
    p = []
    y0, y1 = -9.5, -4.45
    yc = (y0 + y1) / 2
    ln = y1 - y0
    p.append(box("block", (0, yc, 1.05), (2.5, ln, 1.1), m["Engine"], bevel=0.12, segments=3))
    p.append(box("sump", (0, yc - 0.2, 0.55), (1.9, ln - 0.8, 0.3), m["Engine"], bevel=0.08))
    # Valve covers in a V, with bolts.
    for sx in (1, -1):
        p.append(rotated_box("valve_cover", (sx * 0.95, yc - 0.3, 1.72), (0.62, ln - 1.4, 0.32), m["Rim"],
                             "Y", -sx * math.radians(32), bevel=0.1))
        for k in range(5):
            y = y0 + 1.0 + k * (ln - 2.0) / 4
            p.append(cylinder("vc_bolt", (sx * 1.08, y, 1.92), 0.06, 0.1, m["Chrome"], axis="Z", segments=8))
    # Blower on the intake, with ribs and a belt drive at the cab end.
    p.append(box("intake", (0, yc + 0.6, 1.75), (1.1, ln - 1.6, 0.45), m["Engine"], bevel=0.06))
    by0, by1 = -7.3, -4.55
    p.append(box("blower", (0, (by0 + by1) / 2, 2.2), (1.7, by1 - by0, 0.62), m["Rim"], bevel=0.18, segments=4))
    for k in range(9):
        y = by0 + 0.25 + k * (by1 - by0 - 0.5) / 8
        p.append(box("rib", (0, y, 2.2), (1.78, 0.06, 0.66), m["Rim"], bevel=0.02))
    p.append(box("scoop", (0, -5.3, 2.62), (1.5, 1.4, 0.36), m["Paint"], bevel=0.1, segments=3))
    p.append(box("scoop_mouth", (0, -4.62, 2.62), (1.2, 0.06, 0.22), m["Grille"]))
    for sx in (1, -1):
        p.append(cylinder("butterfly", (sx * 0.35, -5.6, 2.83), 0.22, 0.05, m["Chrome"], axis="Z", segments=20))
    p.append(cylinder("pulley_top", (0, -4.4, 2.2), 0.35, 0.18, m["Steel"], axis="Y", segments=28))
    p.append(cylinder("pulley_crank", (0, -4.4, 0.95), 0.42, 0.18, m["Steel"], axis="Y", segments=28))
    for sx in (1, -1):
        p.append(beam("belt", (sx * 0.38, -4.38, 2.2), (sx * 0.45, -4.38, 0.95), 0.06, 0.16, m["Rubber"], bevel=0.0))
    # Cooling fins down each side of the block, like the original's teeth.
    for sx in (1, -1):
        for k in range(7):
            y = -9.0 + k * 0.62
            p.append(rotated_box("fin", (sx * 1.85, y, 1.25), (1.2, 0.09, 0.9), m["Steel"], "Y",
                                 sx * math.radians(28), bevel=0.02))
        p.append(beam("fin_rail", (sx * 2.2, -9.3, 1.0), (sx * 2.2, -5.0, 1.0), 0.12, 0.16, m["Steel"]))
    # Headers: four pipes a side into a collector, out under the tailgate.
    for sx in (1, -1):
        for k in range(4):
            y = -8.6 + k * 0.95
            p.append(tube("header", rounded_path([(sx * 1.25, y, 0.95), (sx * 1.7, y, 0.95), (sx * 2.0, y - 0.35, 0.7),
                                                  (sx * 2.0, -9.6, 0.7)], 0.3), 0.1, m["Chrome"], sides=10))
        p.append(tube("tailpipe", [(sx * 2.0, -9.6, 0.7), (sx * 2.0, -10.1, 0.7), (sx * 2.2, -10.4, -1.9),
                                   (sx * 2.2, -11.0, -1.9)], 0.16, m["Steel"], sides=12))
        p.append(cylinder("tip", (sx * 2.2, -10.95, -1.9), 0.22, 0.25, m["Chrome"], axis="Y", segments=20))
    return p


def build_details(m):
    p = []
    # Bull bar.
    for sx in (1, -1):
        p.append(tube("bull_side", rounded_path([(sx * 2.0, 10.9, -1.9), (sx * 2.0, 11.85, -1.65),
                                                  (sx * 2.0, 11.95, 0.45), (sx * 2.0, 11.0, 0.85)], 0.35),
                      0.17, m["Chrome"]))
    p.append(tube("bull_top", [(-2.0, 11.9, 0.28), (2.0, 11.9, 0.28)], 0.15, m["Chrome"]))
    p.append(tube("bull_mid", [(-2.0, 11.93, -0.65), (2.0, 11.93, -0.65)], 0.13, m["Chrome"]))
    p.append(box("skid_plate", (0, 10.75, -2.1), (3.8, 1.4, 0.16), m["Steel"], bevel=0.05))
    # Grille: dark backing with slats and a mesh of studs, like the original's.
    p.append(box("grille_back", (0, 11.12, -0.55), (4.4, 0.5, 1.5), m["Grille"], bevel=0.06))
    for z in (-1.1, -0.8, -0.5, -0.2, 0.1):
        p.append(box("grille_slat", (0, 11.38, z), (4.0, 0.1, 0.08), m["Chrome"], bevel=0.02))
    for k in range(9):
        p.append(cylinder("stud", (-1.6 + k * 0.4, 11.3, 0.45), 0.06, 0.1, m["Chrome"], axis="Y", segments=8))
    # Headlights and indicators.
    for sx in (1, -1):
        p.append(box("lamp_bezel", (sx * 3.25, 10.95, -0.3), (1.0, 0.6, 0.55), m["Trim"], bevel=0.08))
        p.append(box("lamp", (sx * 3.25, 11.26, -0.3), (0.85, 0.06, 0.4), m["Headlight"], bevel=0.04))
        p.append(box("indicator", (sx * 3.6, 10.6, -1.25), (0.45, 0.3, 0.2), m["Indicator"], bevel=0.04))
    # Rear: tail lamps, bumper, a slotted diffuser, tailgate trim.
    for sx in (1, -1):
        p.append(box("taillight", (sx * 3.35, -10.72, 0.35), (0.7, 0.16, 1.1), m["Taillight"], bevel=0.05))
        p.append(box("tailgate_strip", (sx * 2.2, -10.76, 0.2), (0.28, 0.08, 1.9), m["Accent"], bevel=0.02))
    p.append(box("rear_bumper", (0, -10.85, -1.2), (8.0, 0.55, 0.55), m["Trim"], bevel=0.12, segments=3))
    p.append(box("diffuser", (0, -10.55, -1.95), (6.2, 0.9, 0.5), m["Grille"], bevel=0.05))
    for k in range(7):
        p.append(box("diffuser_fin", (-2.7 + k * 0.9, -10.6, -1.95), (0.08, 0.95, 0.55), m["Trim"]))
    p.append(box("tailgate_handle", (0, -10.78, 1.25), (1.0, 0.1, 0.16), m["Chrome"], bevel=0.03))
    # Struts from the cab's roof down to the bed rails.
    for sx in (1, -1):
        p.append(beam("strut", (sx * 2.85, -1.45, 3.25), (sx * 3.8, -6.4, 1.6), 0.34, 0.42, m["Paint"], bevel=0.12))
    # Roof vents.
    for sx in (1, -1):
        p.append(box("roof_vent", (sx * 1.05, 0.6, 3.92), (1.1, 1.2, 0.3), m["Paint"], bevel=0.08))
        p.append(box("roof_vent_mouth", (sx * 1.05, 1.2, 3.92), (0.9, 0.05, 0.18), m["Grille"]))
    # Mirrors, door handles, fuel cap.
    for sx in (1, -1):
        p.append(box("mirror_arm", (sx * 3.95, 4.55, 2.2), (0.45, 0.12, 0.12), m["Trim"]))
        p.append(box("mirror", (sx * 4.2, 4.45, 2.35), (0.2, 0.4, 0.55), m["Paint"], bevel=0.07))
        p.append(box("door_handle", (sx * 4.5, -0.5, 1.2), (0.1, 0.65, 0.14), m["Chrome"], bevel=0.03))
    p.append(cylinder("fuel_cap", (4.42, -8.6, 1.0), 0.3, 0.08, m["Chrome"], axis="X", segments=24))
    return p + build_engine(m)


# --- overlays: windows, stripes and panel seams ----------------------------------
# Drawn as thin shells laid onto the body by ray casting, so their edges are
# clean whatever the body's mesh density.

def outline_patch(boundary, cuts=5):
    """Triangulated, evenly subdivided fill of a closed 2D outline."""
    bm = bmesh.new()
    vs = [bm.verts.new((u, v, 0)) for u, v in boundary]
    bm.faces.new(vs)
    bmesh.ops.triangulate(bm, faces=bm.faces[:], ngon_method="BEAUTY")
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    return bm


def densify(points, step=0.2, closed=True):
    out = []
    pts = list(points) + ([points[0]] if closed else [])
    for (u0, v0), (u1, v1) in zip(pts, pts[1:]):
        n = max(1, int(math.hypot(u1 - u0, v1 - v0) / step))
        for k in range(n):
            t = k / n
            out.append((u0 + (u1 - u0) * t, v0 + (v1 - v0) * t))
    if not closed:
        out.append(pts[-1])
    return out


def project_patch(name, boundary, axis, sign, bvh, mat, offset=0.02, cuts=3):
    """Lays a 2D outline onto the body. axis: the direction the rays travel
    ("X", "Y" or "Z"); sign: +1 or -1. Outline coordinates are the other two
    axes in x, y, z order. Vertices whose ray misses are dropped."""
    bm = outline_patch(densify(boundary), cuts)
    ai = "XYZ".index(axis)
    others = [i for i in range(3) if i != ai]
    d = Vector((0, 0, 0))
    d[ai] = sign
    drop = []
    for v in bm.verts:
        u, w = v.co.x, v.co.y
        o = Vector((0, 0, 0))
        o[others[0]] = u
        o[others[1]] = w
        o[ai] = -sign * 30
        hit, normal, _, _ = bvh.ray_cast(o, d, 80)
        if hit is None:
            drop.append(v)
        else:
            if normal.dot(d) > 0:
                normal = -normal
            v.co = hit + normal * offset
    bmesh.ops.delete(bm, geom=drop, context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # Face outwards (against the ray).
    for f in bm.faces:
        if f.normal.dot(d) > 0:
            f.normal_flip()
    return new_object(name, bm, [mat])


def strip(p0, p1, width):
    (u0, v0), (u1, v1) = p0, p1
    du, dv = u1 - u0, v1 - v0
    ln = math.hypot(du, dv)
    nu, nv = -dv / ln * width / 2, du / ln * width / 2
    return [(u0 + nu, v0 + nv), (u1 + nu, v1 + nv), (u1 - nu, v1 - nv), (u0 - nu, v0 - nv)]


def side_window_outline(y0, y1, z_bottom=2.15, margin=0.4, step=0.1):
    """The window opening on the cab side between y0 and y1: bottom at the
    sill, top following the roof line down the pillars."""
    top = []
    y = y0
    while y <= y1 + 1e-6:
        top.append((y, max(z_bottom + 0.05, interp(CAB_TOP, y) - margin)))
        y += step
    pts = [(y0, z_bottom), (y1, z_bottom)] + list(reversed(top))
    # Trim the pointed ends where the roof line meets the sill.
    return [(u, v) for u, v in pts if v >= z_bottom]


def build_overlays(shell, m):
    deps = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(shell, deps)
    p = []
    # Windscreen (dark seal behind the glass).
    ws = [(-2.75, 5.5), (2.75, 5.5), (2.45, 3.15), (-2.45, 3.15)]
    p.append(project_patch("windscreen_seal", [(x * 1.05, y + (0.07 if y > 4 else -0.07)) for x, y in ws],
                           "Z", -1, bvh, m["Trim"], 0.012))
    p.append(project_patch("windscreen", ws, "Z", -1, bvh, m["Glass"], 0.024))
    # Cab back: a vented grille panel instead of a window, as on the original.
    cb = [(-2.4, 2.35), (2.4, 2.35), (2.2, 3.35), (-2.2, 3.35)]
    p.append(project_patch("cab_grille", cb, "Y", 1, bvh, m["Grille"], 0.02))
    for k in range(6):
        z = 2.45 + k * 0.17
        p.append(project_patch("cab_slat", strip((-2.3, z), (2.3, z), 0.06), "Y", 1, bvh, m["Steel"], 0.04, cuts=1))
    # Side windows: door glass and rear quarter, either side of the B-pillar.
    for sx in (1, -1):
        for y0, y1 in ((0.45, 5.2), (-2.7, -0.25)):
            o = side_window_outline(y0, y1)
            if len(o) >= 3:
                p.append(project_patch("side_window", o, "X", -sx, bvh, m["Glass"], 0.024))
    for sx in (1, -1):
        # Door seams.
        for a, b in (((-0.05, -2.3), (-0.05, 1.8)), ((4.3, -2.3), (4.3, 1.9)), ((-0.05, -2.3), (4.3, -2.3))):
            p.append(project_patch("seam", strip(a, b, 0.05), "X", -sx, bvh, m["Trim"], 0.01, cuts=1))
        # Rivet lines along the sills and bed sides.
        for y in [(-10.2 + k * 0.5) for k in range(int(20.6 / 0.5))]:
            if abs(y - RW.y) < 2.9 or abs(y - FW.y) < 2.9:
                continue
            p.append(project_patch("rivet", [(y - 0.05, -2.0), (y + 0.05, -2.0), (y + 0.05, -1.9), (y - 0.05, -1.9)],
                                   "X", -sx, bvh, m["Steel"], 0.03, cuts=0))
    p.append(project_patch("bonnet_seam", strip((-3.9, 6.1), (3.9, 6.1), 0.05), "Z", -1, bvh, m["Trim"], 0.01, cuts=1))
    p.append(project_patch("tailgate_seam", strip((-3.8, 1.3), (3.8, 1.3), 0.05), "Y", 1, bvh, m["Trim"], 0.01, cuts=1))
    for o in p:
        shade(o, 30)
    return p


# --- wheels -------------------------------------------------------------------

def build_wheel(name, m):
    """One right-hand wheel at the origin: axle along X, outer face +X."""
    r = WHEEL_RADIUS
    w = WHEEL_WIDTH
    parts = []

    # Tyre: a lathed profile with rounded shoulders.
    rim_r = 1.18
    prof = [(w * 0.46, rim_r), (w * 0.5, rim_r + 0.18), (w * 0.52, r - 0.35), (w * 0.47, r - 0.13),
            (w * 0.38, r - 0.04), (-w * 0.38, r - 0.04), (-w * 0.47, r - 0.13), (-w * 0.52, r - 0.35),
            (-w * 0.5, rim_r + 0.18), (-w * 0.46, rim_r)]
    bm = bmesh.new()
    seg = 72
    rings = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        rings.append([bm.verts.new((x, rr * math.cos(a), rr * math.sin(a))) for x, rr in prof])
    for i in range(seg):
        r0, r1 = rings[i], rings[(i + 1) % seg]
        for j in range(len(prof) - 1):
            bm.faces.new((r0[j], r0[j + 1], r1[j + 1], r1[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    tyre = new_object(name + "_tyre", bm, [m["Rubber"]])
    shade(tyre, 50)
    parts.append(tyre)

    # Tread blocks: two staggered rows of chunky off-road lugs.
    for i in range(30):
        a = 2 * math.pi * i / 30
        for row, off in ((-1, 0.0), (1, math.pi / 30)):
            aa = a + off
            lug = box("lug", (row * w * 0.22, 0, 0), (w * 0.36, 0.42, 0.16), m["Rubber"], bevel=0.04)
            lug.data.transform(Matrix.Translation((0, 0, r - 0.06)))
            lug.data.transform(Matrix.Rotation(aa, 4, "X"))
            parts.append(lug)

    # Rim: barrel, beadlock ring with bolts, deep dish, eight spokes, hub,
    # wheel nuts and a brake disc behind.
    parts.append(cylinder(name + "_barrel", (0, 0, 0), rim_r + 0.02, w * 0.9, m["Steel"], segments=64))
    parts.append(cylinder(name + "_beadlock", (w * 0.44, 0, 0), rim_r + 0.06, 0.1, m["Rim"], segments=64, cap_bevel=0.03))
    parts.append(cylinder(name + "_dish", (w * 0.3, 0, 0), rim_r - 0.12, 0.2, m["Grille"], segments=64))
    for k in range(16):
        a = 2 * math.pi * k / 16
        parts.append(cylinder("bead_bolt", (w * 0.5, (rim_r - 0.04) * math.cos(a), (rim_r - 0.04) * math.sin(a)),
                              0.045, 0.08, m["Chrome"], segments=6))
    for k in range(8):
        a = 2 * math.pi * k / 8
        spoke = box("spoke", (w * 0.38, 0, rim_r * 0.52), (0.18, 0.2, rim_r * 0.82), m["Rim"], bevel=0.06)
        spoke.data.transform(Matrix.Rotation(math.radians(8), 4, "Y"))
        spoke.data.transform(Matrix.Rotation(a, 4, "X"))
        parts.append(spoke)
    parts.append(cylinder(name + "_hub", (w * 0.42, 0, 0), 0.42, 0.22, m["Rim"], segments=32, cap_bevel=0.06))
    parts.append(cylinder(name + "_cap", (w * 0.5, 0, 0), 0.2, 0.12, m["Chrome"], segments=24, cap_bevel=0.05))
    for k in range(6):
        a = 2 * math.pi * k / 6 + math.pi / 6
        parts.append(cylinder("nut", (w * 0.52, 0.3 * math.cos(a), 0.3 * math.sin(a)), 0.06, 0.12,
                              m["Chrome"], segments=6))
    parts.append(cylinder(name + "_disc", (w * 0.05, 0, 0), 0.95, 0.08, m["Steel"], segments=48))
    for k in range(12):
        a = 2 * math.pi * k / 12
        parts.append(cylinder("disc_hole", (w * 0.05 + 0.03, 0.75 * math.cos(a), 0.75 * math.sin(a)), 0.05, 0.06,
                              m["Grille"], segments=8))
    # Sidewall lettering band.
    sw = cylinder(name + "_sidewall", (w * 0.5, 0, 0), r - 0.45, 0.04, m["Steel"], segments=72)
    inner = cylinder("sw_in", (w * 0.5, 0, 0), r - 0.6, 0.2, m["Steel"], segments=72)
    boolean(sw, inner)
    parts.append(sw)
    ob = join(parts, name)
    return ob



# --- wear: a baked dirt and shadow map over the body --------------------------

def bake_wear(body, size=2048, samples=24):
    """Unwraps the body and bakes a colour map of ambient occlusion, mud low
    down, grime in creases and rain streaks, then multiplies every body
    material's colour by it (so the game's per-driver paint keeps it)."""
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.002, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")

    img = bpy.data.images.new("PickupWear", size, size)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples

    # Bake from a copy that wears a single emission material.
    bake = body.copy()
    bake.data = body.data.copy()
    sc.collection.objects.link(bake)
    mat = bpy.data.materials.new("WearBake")
    mat.use_nodes = True
    nt = mat.node_tree
    n = nt.nodes
    L = nt.links.new
    for node in list(n):
        n.remove(node)
    out = n.new("ShaderNodeOutputMaterial")
    emit = n.new("ShaderNodeEmission")
    L(emit.outputs[0], out.inputs[0])
    tex = n.new("ShaderNodeTexImage")
    tex.image = img
    n.active = tex
    coord = n.new("ShaderNodeTexCoord")
    sep = n.new("ShaderNodeSeparateXYZ")
    L(coord.outputs["Object"], sep.inputs[0])
    ao = n.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.2

    def math_node(op, a, b=None, clamp=False):
        m_ = n.new("ShaderNodeMath")
        m_.operation = op
        m_.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                m_.inputs[i].default_value = v
            else:
                L(v, m_.inputs[i])
        return m_.outputs[0]

    def noise(scale, stretch=(1, 1, 1), detail=4.0):
        mp = n.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = stretch
        L(coord.outputs["Object"], mp.inputs["Vector"])
        nz = n.new("ShaderNodeTexNoise")
        nz.inputs["Scale"].default_value = scale
        nz.inputs["Detail"].default_value = detail
        L(mp.outputs[0], nz.inputs["Vector"])
        return nz.outputs["Fac"]

    crease = math_node("POWER", math_node("SUBTRACT", 1.0, ao.outputs["AO"]), 0.8)
    # Mud: strong at the sills and arches, fading by half height, patchy.
    low = math_node("SUBTRACT", 1.0, math_node("MULTIPLY", math_node("ADD", sep.outputs["Z"], 2.6), 0.42, True))
    mud = math_node("MULTIPLY", math_node("POWER", low, 1.6),
                    math_node("MULTIPLY", math_node("SUBTRACT", noise(0.35), 0.25), 2.2, True))
    streak = math_node("MULTIPLY", math_node("SUBTRACT", noise(2.5, (1, 1, 0.08), 2.0), 0.55), 3.0, True)
    blotch = math_node("MULTIPLY", math_node("SUBTRACT", noise(1.4), 0.5), 1.2, True)
    dirt = math_node("ADD", math_node("ADD", math_node("MULTIPLY", crease, 1.3), mud),
                     math_node("ADD", math_node("MULTIPLY", streak, 0.6), math_node("MULTIPLY", blotch, 0.55)), True)
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs[6].default_value = (1, 1, 1, 1)
    mix.inputs[7].default_value = (0.36, 0.28, 0.2, 1)
    L(math_node("MULTIPLY", dirt, 1.0, True), mix.inputs[0])
    shade_ao = n.new("ShaderNodeMix")
    shade_ao.data_type = "RGBA"
    shade_ao.blend_type = "MULTIPLY"
    shade_ao.inputs[0].default_value = 0.35
    L(mix.outputs[2], shade_ao.inputs[6])
    L(ao.outputs["Color"], shade_ao.inputs[7])
    L(shade_ao.outputs[2], emit.inputs["Color"])

    bake.data.materials.clear()
    bake.data.materials.append(mat)
    bpy.ops.object.select_all(action="DESELECT")
    bake.select_set(True)
    bpy.context.view_layer.objects.active = bake
    body.hide_render = True
    sc.render.bake.margin = 6
    bpy.ops.object.bake(type="EMIT")
    body.hide_render = False
    bpy.data.objects.remove(bake, do_unlink=True)
    img.pack()

    skip = {"Glass", "Headlight", "Taillight", "Indicator"}
    for mt in body.data.materials:
        if mt.name in skip:
            continue
        bsdf = mt.node_tree.nodes["Principled BSDF"]
        col = tuple(bsdf.inputs["Base Color"].default_value)
        it = mt.node_tree.nodes.new("ShaderNodeTexImage")
        it.image = img
        mm = mt.node_tree.nodes.new("ShaderNodeMix")
        mm.data_type = "RGBA"
        mm.blend_type = "MULTIPLY"
        mm.inputs[0].default_value = 1.0
        L2 = mt.node_tree.links.new
        L2(it.outputs["Color"], mm.inputs[6])
        mm.inputs[7].default_value = col
        L2(mm.outputs[2], bsdf.inputs["Base Color"])
    return img


# --- main -----------------------------------------------------------------------

def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    out_glb = argv[0] if len(argv) > 0 else os.path.join(repo, "assets", "cars", "pickup", "pickup.glb")
    out_blend = argv[1] if len(argv) > 1 else ""

    bpy.ops.wm.read_factory_settings(use_empty=True)
    m = make_materials()
    # The wheels get their own materials, without the body's wear map.
    wm = {k: v.copy() for k, v in m.items()}
    for k, v in wm.items():
        v.name = "Wheel" + k

    lower = build_lower(m)
    cab = build_cab(m)
    shell = join([lower, cab], "Shell")
    shade(shell, 38)
    overlays = build_overlays(shell, m)
    flares = build_flares(m)
    for f in flares:
        shade(f, 60)
    details = build_details(m)
    for d in details:
        shade(d, 45)
    body = join([shell] + overlays + flares + details, "Body")
    # Tidy materials so each appears once.
    body.data.validate()
    if os.environ.get("PS_NO_BAKE") != "1":
        bake_wear(body)

    front = build_wheel("WheelFront", wm)
    rear = build_wheel("WheelRear", wm)
    # Shown in place for previews; the game positions wheels itself.
    front.location = FW
    rear.location = RW

    for ob in (body, front, rear):
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.select_all(action="DESELECT")
        ob.select_set(True)
        bpy.ops.object.material_slot_remove_unused()

    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=out_glb, export_format="GLB", use_selection=False, export_apply=True,
                              export_yup=True, export_texcoords=True, export_normals=True,
                              export_materials="EXPORT")
    if out_blend:
        bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    def tris(ob):
        return sum(len(p.vertices) - 2 for p in ob.data.polygons)
    print("HD pickup: body %d triangles, wheel %d -> %s" % (tris(body), tris(front), out_glb))


if __name__ == "__main__":
    main()
