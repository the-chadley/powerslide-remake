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
    """Smooth (cosine) interpolation through [(y, value), ...] sorted by y."""
    if y <= keys[0][0]:
        return keys[0][1]
    for (y0, v0), (y1, v1) in zip(keys, keys[1:]):
        if y <= y1:
            t = (y - y0) / (y1 - y0)
            t = (1 - math.cos(t * math.pi)) / 2
            return v0 + (v1 - v0) * t
    return keys[-1][1]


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
        "Rubber": material("Rubber", (0.025, 0.025, 0.025), roughness=0.9),
        "Rim": material("Rim", (0.55, 0.56, 0.58), metallic=1.0, roughness=0.25),
    }


# --- body --------------------------------------------------------------------

# Lower body (everything below the windows), keyed along Y (front = +Y).
LOWER_TOP = [(-10.72, 1.05), (-10.45, 1.55), (-10.0, 1.66), (-4.6, 1.68), (-4.0, 1.78),
             (4.0, 1.86), (4.9, 2.05), (5.8, 2.0), (8.0, 1.62), (10.0, 1.22), (10.9, 0.95),
             (11.25, 0.55), (11.38, 0.1)]
LOWER_BOT = [(-10.72, -1.1), (-10.4, -2.1), (-9.5, -2.25), (9.5, -2.2), (10.6, -1.95),
             (11.2, -1.45), (11.38, -0.9)]
LOWER_HW = [(-10.72, 3.7), (-10.4, 4.15), (-9.0, 4.42), (-4.2, 4.5), (4.5, 4.52), (8.5, 4.5),
            (10.0, 4.22), (10.9, 3.8), (11.38, 3.2)]

# Cab greenhouse: the roof line along Y.
CAB_TOP = [(-4.25, 1.7), (-4.0, 1.95), (-2.15, 3.55), (-1.75, 3.76), (0.4, 3.86), (2.4, 3.8),
           (2.9, 3.62), (5.75, 2.1), (6.15, 1.8)]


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

    # Open load bed behind the cab.
    bed = box("bed_cut", (0, -7.35, 2.5), (7.3, 5.9, 3.6), m["Trim"], bevel=0.25)
    boolean(ob, bed)

    # Wheel arches, with dark wheel wells.
    for c in (FW, RW):
        for sx in (1, -1):
            cut = cylinder("arch", (sx * 4.2, c.y, c.z + 0.15), WHEEL_RADIUS + 0.42, 3.4, m["Trim"], segments=64)
            boolean(ob, cut)

    # The underside is dark trim.
    def rule(c, n):
        return 1 if n.z < -0.6 else None
    assign_faces(ob, rule)
    return ob


def build_cab(m):
    stations = []
    y0, y1 = -4.25, 6.15
    count = 120
    for i in range(count + 1):
        y = y0 + (y1 - y0) * i / count
        zt = interp(CAB_TOP, y)
        zb = 1.4
        hw = 4.38
        # The ring only needs its top half; the bottom hides in the lower body.
        stations.append((y, section_ring(hw, zb - (zt - zb), zt, tumble=0.70, n=7.0, count=56, top_round=0.75)))
    return loft("Cab", stations, [m["Paint"]])


def build_flares(m):
    """Bolt-on fender flares around each arch: a rounded strip swept round
    the top of the wheel, standing proud of the body like the original's."""
    parts = []
    for c in (FW, RW):
        for sx in (1, -1):
            pts = []
            r = WHEEL_RADIUS + 0.55
            for k in range(41):
                a = math.radians(-12 + 204 * k / 40)
                pts.append((sx * 4.55, c.y + r * math.cos(a), c.z + 0.15 + r * math.sin(a)))
            flare = tube("flare", pts, 0.26, m["Trim"], sides=16)
            flare.scale = (1.6, 1.0, 1.0)
            flare.location.x = sx * 4.55 * (1 - 1.6)
            bpy.context.view_layer.objects.active = flare
            bpy.ops.object.select_all(action="DESELECT")
            flare.select_set(True)
            bpy.ops.object.transform_apply(location=True, scale=True, rotation=False)
            parts.append(flare)
    return parts


def build_details(m):
    p = []
    # Bull bar.
    for sx in (1, -1):
        p.append(tube("bull_side", rounded_path([(sx * 2.0, 11.0, -1.75), (sx * 2.0, 11.85, -1.55),
                                                  (sx * 2.0, 11.95, 0.55), (sx * 2.0, 11.2, 0.95)], 0.35),
                      0.17, m["Chrome"]))
    p.append(tube("bull_top", [(-2.0, 11.9, 0.38), (2.0, 11.9, 0.38)], 0.15, m["Chrome"]))
    p.append(tube("bull_mid", [(-2.0, 11.93, -0.55), (2.0, 11.93, -0.55)], 0.13, m["Chrome"]))
    p.append(box("skid_plate", (0, 10.9, -1.95), (3.8, 1.2, 0.18), m["Steel"], bevel=0.05))

    # Grille slats.
    for z in (-0.65, -0.35, -0.05, 0.25):
        p.append(box("grille_slat", (0, 11.36, z), (3.9, 0.12, 0.09), m["Chrome"], bevel=0.03))

    # Headlights: round lamps in black bezels, plus indicators.
    for sx in (1, -1):
        p.append(cylinder("lamp_bezel", (sx * 2.7, 11.15, 0.05), 0.6, 0.6, m["Trim"], axis="Y", segments=40,
                          cap_bevel=0.05))
        p.append(cylinder("lamp", (sx * 2.7, 11.46, 0.05), 0.48, 0.06, m["Headlight"], axis="Y", segments=40))
        p.append(box("indicator", (sx * 3.65, 10.75, -0.85), (0.55, 0.3, 0.22), m["Indicator"], bevel=0.04))
    # Grille backing behind the slats.
    p.append(box("grille_back", (0, 11.22, -0.22), (4.3, 0.42, 1.25), m["Grille"], bevel=0.06))

    # Taillights and rear bumper.
    for sx in (1, -1):
        p.append(box("taillight", (sx * 3.45, -10.62, 0.55), (0.75, 0.2, 0.95), m["Taillight"], bevel=0.06))
    p.append(box("rear_bumper", (0, -10.75, -1.35), (8.0, 0.55, 0.6), m["Trim"], bevel=0.12, segments=3))
    p.append(box("tailgate_handle", (0, -10.73, 1.05), (1.0, 0.1, 0.18), m["Chrome"], bevel=0.03))
    p.append(cylinder("exhaust", (2.6, -10.75, -1.95), 0.2, 0.8, m["Steel"], axis="Y", segments=20))

    # Roll cage over the bed, with a light bar.
    for sx in (1, -1):
        p.append(tube("cage_hoop_side", rounded_path([(sx * 3.3, -4.75, 1.55), (sx * 3.1, -4.75, 3.85),
                                                      (0, -4.75, 3.95)], 0.5), 0.16, m["Trim"]))
        p.append(tube("cage_brace", [(sx * 3.15, -4.75, 3.7), (sx * 3.4, -9.6, 1.6)], 0.13, m["Trim"]))
    p.append(tube("cage_cross", [(-3.25, -4.75, 2.4), (3.25, -4.75, 2.4)], 0.12, m["Trim"]))
    p.append(box("light_bar", (0, -4.55, 4.12), (4.6, 0.45, 0.4), m["Trim"], bevel=0.06))
    for x in (-1.65, -0.55, 0.55, 1.65):
        p.append(cylinder("bar_lamp", (x, -4.3, 4.12), 0.17, 0.08, m["Headlight"], axis="Y", segments=20))

    # Spare wheel in the bed.
    p.append(cylinder("spare", (0, -7.6, 0.25), 1.3, 0.6, m["Rubber"], axis="Z", segments=40, cap_bevel=0.15))
    p.append(cylinder("spare_hub", (0, -7.6, 0.58), 0.6, 0.1, m["Rim"], axis="Z", segments=24))

    # Mirrors, door handles, rock sliders, fuel cap.
    for sx in (1, -1):
        p.append(box("mirror_arm", (sx * 4.55, 4.55, 2.15), (0.5, 0.15, 0.15), m["Trim"]))
        p.append(box("mirror", (sx * 4.85, 4.45, 2.3), (0.22, 0.45, 0.6), m["Paint"], bevel=0.08))
        p.append(box("door_handle", (sx * 4.5, -0.6, 1.25), (0.1, 0.65, 0.14), m["Chrome"], bevel=0.03))
        p.append(tube("slider", [(sx * 4.6, -3.8, -2.05), (sx * 4.6, 3.6, -2.05)], 0.2, m["Steel"]))
    p.append(cylinder("fuel_cap", (4.52, -8.6, 1.05), 0.3, 0.08, m["Chrome"], axis="X", segments=24))
    return p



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


def side_window_outline(y0, y1, z_bottom=2.1, margin=0.42, step=0.1):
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
    # Windscreen and rear window (dark seal behind the glass).
    ws = [(-2.95, 5.45), (2.95, 5.45), (2.6, 3.1), (-2.6, 3.1)]
    p.append(project_patch("windscreen_seal", [(x * 1.04, y + (0.06 if y > 4 else -0.06)) for x, y in ws],
                           "Z", -1, bvh, m["Trim"], 0.012))
    p.append(project_patch("windscreen", ws, "Z", -1, bvh, m["Glass"], 0.024))
    rw = [(-2.55, 2.35), (2.55, 2.35), (2.3, 3.3), (-2.3, 3.3)]
    p.append(project_patch("rear_window", rw, "Y", 1, bvh, m["Glass"], 0.024))
    # Side windows: door glass and rear quarter, either side of the B-pillar.
    for sx in (1, -1):
        for y0, y1 in ((0.5, 5.3), (-3.6, -0.25)):
            o = side_window_outline(y0, y1)
            if len(o) >= 3:
                p.append(project_patch("side_window", o, "X", -sx, bvh, m["Glass"], 0.024))
    # Twin stripes over bonnet and roof, and a side stripe between the arches.
    for sx in (1, -1):
        for y0, y1 in ((5.9, 11.0), (-1.55, 2.55)):
            p.append(project_patch("stripe", [(sx * 0.55, y0), (sx * 1.35, y0), (sx * 1.35, y1), (sx * 0.55, y1)],
                                   "Z", -1, bvh, m["Accent"], 0.015))
        for y0, y1 in ((-10.5, RW.y - 2.8), (RW.y + 2.8, FW.y - 2.8), (FW.y + 2.8, 10.7)):
            p.append(project_patch("side_stripe", [(y0, 0.5), (y1, 0.5), (y1, 0.95), (y0, 0.95)],
                                   "X", -sx, bvh, m["Accent"], 0.015))
        # Door seams and the bonnet shut line.
        for a, b in (((-0.05, -1.95), (-0.05, 1.9)), ((4.35, -1.95), (4.35, 1.95)), ((-0.05, -1.95), (4.35, -1.95))):
            p.append(project_patch("seam", strip(a, b, 0.05), "X", -sx, bvh, m["Trim"], 0.01, cuts=1))
    p.append(project_patch("bonnet_seam", strip((-3.9, 6.1), (3.9, 6.1), 0.05), "Z", -1, bvh, m["Trim"], 0.01, cuts=1))
    p.append(project_patch("tailgate_seam", strip((-3.8, 1.35), (3.8, 1.35), 0.05), "Y", 1, bvh, m["Trim"], 0.01, cuts=1))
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

    # Rim: barrel, dished face, six spokes, hub and wheel nuts.
    parts.append(cylinder(name + "_barrel", (0, 0, 0), rim_r + 0.02, w * 0.9, m["Steel"], segments=48))
    parts.append(cylinder(name + "_face", (w * 0.36, 0, 0), rim_r - 0.05, 0.12, m["Rim"], segments=48, cap_bevel=0.03))
    parts.append(cylinder(name + "_dish", (w * 0.33, 0, 0), rim_r - 0.3, 0.14, m["Grille"], segments=48))
    for k in range(6):
        a = 2 * math.pi * k / 6
        spoke = box("spoke", (w * 0.41, 0, rim_r * 0.5), (0.12, 0.3, rim_r * 0.85), m["Rim"], bevel=0.04)
        spoke.data.transform(Matrix.Rotation(a, 4, "X"))
        parts.append(spoke)
    parts.append(cylinder(name + "_hub", (w * 0.45, 0, 0), 0.32, 0.18, m["Chrome"], segments=24, cap_bevel=0.05))
    for k in range(6):
        a = 2 * math.pi * k / 6 + math.pi / 6
        parts.append(cylinder("nut", (w * 0.47, 0.45 * math.cos(a), 0.45 * math.sin(a)), 0.07, 0.12,
                              m["Chrome"], segments=8))
    # Brake disc behind the spokes.
    parts.append(cylinder(name + "_disc", (w * 0.12, 0, 0), 0.95, 0.08, m["Steel"], segments=40))
    ob = join(parts, name)
    return ob


# --- main -----------------------------------------------------------------------

def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    out_glb = argv[0] if len(argv) > 0 else os.path.join(repo, "assets", "cars", "pickup", "pickup.glb")
    out_blend = argv[1] if len(argv) > 1 else ""

    bpy.ops.wm.read_factory_settings(use_empty=True)
    m = make_materials()

    lower = build_lower(m)
    cab = build_cab(m)
    scoop = box("scoop", (0, 8.0, 1.6), (1.05, 2.5, 0.45), m["Paint"], bevel=0.16, segments=3)
    mouth = box("scoop_mouth", (0, 9.25, 1.7), (0.8, 0.08, 0.2), m["Grille"])
    shell = join([lower, cab, scoop], "Shell")
    shade(shell, 38)
    overlays = build_overlays(shell, m)
    flares = build_flares(m)
    for f in flares:
        shade(f, 60)
    details = build_details(m)
    for d in details:
        shade(d, 45)
    body = join([shell, mouth] + overlays + flares + details, "Body")
    # Tidy materials so each appears once.
    body.data.validate()

    front = build_wheel("WheelFront", m)
    rear = build_wheel("WheelRear", m)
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
