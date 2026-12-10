"""Stage 4: two generated meshes + six pictures -> a game-ready car.
  blender -b --python finish.py -- cars/<car>.json <build folder>
Works in Blender axes with the car as in the game: +Y front, +Z up, +X right,
one unit = one game unit."""
import bpy, bmesh, json, sys, os, math
import numpy as np
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import wheels as WM
cfgp, B = sys.argv[sys.argv.index('--')+1:][:2]
cfg = json.load(open(cfgp)); car = json.load(open(B+'/1_game/car.json')); OUT = B+'/4_final'
BODY_TRIS = cfg.get('body_tris', 50000); WHEEL_TRIS = cfg.get('wheel_tris', 5000); BTEX = cfg.get('body_texture', 2048); WTEX = 1024
def g2b(p): return Vector((p[0], -p[2], p[1]))
b = car['box']; LO = Vector((b[0], -(b[2]+b[5]), b[1])); HI = Vector((b[0]+b[3], -b[2], b[1]+b[4]))
WH = [g2b(w) for w in car['wheels']]          # rear right, rear left, front right, front left
RAD = {'front': car['radii'][0], 'rear': car['radii'][-1]}
def say(*a): print('>>', *a, flush=True)
bpy.ops.wm.read_factory_settings(use_empty=True); S = bpy.context.scene
S.render.engine = 'CYCLES'
def only(o):
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o
def arr(me):
    a = np.empty(len(me.vertices)*3); me.vertices.foreach_get('co', a); return a.reshape(-1, 3)
def load(f):
    old = set(S.objects); bpy.ops.import_scene.gltf(filepath=f); new = [o for o in S.objects if o not in old]
    o = next(x for x in new if x.type == 'MESH'); only(o); bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM'); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for x in new:
        if x != o: bpy.data.objects.remove(x)
    # the file splits the surface along texture seams: weld it whole again
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5); bm.to_mesh(o.data); bm.free()
    o.data.transform(Matrix.Rotation(math.pi, 4, 'Z'))       # TRELLIS.2 faces -Y
    p = arr(o.data); lo = np.percentile(p, .02, 0); hi = np.percentile(p, 99.98, 0)
    sc = [(HI[i]-LO[i])/(hi[i]-lo[i]) for i in range(3)]
    o.data.transform(Matrix.Translation(LO) @ Matrix.Diagonal((*sc, 1)) @ Matrix.Translation(Vector(-lo)))
    say(os.path.basename(f), len(o.data.polygons), 'faces, stretch x/y/z', [round(float(x/sc[1]), 3) for x in sc]); return o
def keep(o, test):
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.delete(bm, geom=[f for f in bm.faces if not test(f.calc_center_median(), f.normal)], context='FACES'); bm.to_mesh(o.data); bm.free()
def slice_at(o, planes):      # clean edges for keep() to cut along
    bm = bmesh.new(); bm.from_mesh(o.data)
    for co, no in planes: bmesh.ops.bisect_plane(bm, geom=bm.verts[:]+bm.edges[:]+bm.faces[:], plane_co=co, plane_no=no, dist=1e-5)
    bm.to_mesh(o.data); bm.free()
# --- wheels: the tyre is the ellipse standing on the lowest point whose outline has most surface on it
# (a plain circle fit also catches the arch around it)
def fit_wheel(o, c, r0):
    p = arr(o.data); sx = math.copysign(1, c.x); ax = p[:, 0]*sx
    nv = np.empty(len(p)*3); o.data.vertex_normals.foreach_get('vector', nv); nv = nv.reshape(-1, 3)
    sel = (ax > abs(c.x)-.4) & (ax < abs(c.x)+1.2) & (abs(p[:, 1]-c.y) < 3.5); q = p[sel]; nq = nv[sel]
    z0 = np.percentile(q[:, 2], .02); y0 = float(np.median(q[q[:, 2] < z0+.08][:, 1]))
    best = (-1,)
    for rz in np.arange(.7, 1.4, .02)*r0:
        for ry in np.arange(cfg.get("wheel_squash", .85), 1.2, .025)*rz:
            for y in np.arange(y0-.5, y0+.51, .1):
                u = (q[:, 1]-y)/ry; v = (q[:, 2]-z0-rz)/rz; h = np.hypot(u, v); on = (abs(h-.985) < .022) & ((nq[:, 1]*u+nq[:, 2]*v)/np.maximum(h, .1) > .8)
                n = len(np.unique((np.arctan2(v[on], u[on])/math.pi*60).astype(int)))
                if n > best[0]: best = (n, float(y), float(z0+rz), float(ry), float(rz))
    # where the tyre begins on the inside
    foot = p[(ax > 0) & (abs(p[:, 1]-best[1]) < .4) & (p[:, 2] < z0+.15)]; inner = float(np.percentile(foot[:, 0]*sx, 1))-cfg.get('tyre_inset', .42)
    say('wheel at', [round(x, 2) for x in c], 'found y z ry rz', [round(x, 2) for x in best[1:]], 'inner', round(inner, 2), 'outline hit %d/121' % best[0]); return best[1:]+(inner,)
CLEAN0 = not cfg.get('wheels', {}).get('generated')
F = load(B+'/3_mesh/front34.glb'); gy = cfg.get('graft_y'); gs = cfg.get('graft_above')
fit = {'front': fit_wheel(F, WH[3], RAD['front']), 'rear': fit_wheel(F, WH[1], RAD['rear'])}
if gy is not None and os.path.exists(B+'/3_mesh/rear34.glb'):
    R = load(B+'/3_mesh/rear34.glb')
    if cfg.get('graft_match', CLEAN0):      # stretch the second model lengthways so its wheels stand where the first one's do
        rf_, rr = fit_wheel(R, WH[3], RAD['front']), fit_wheel(R, WH[1], RAD['rear']); p = arr(R.data); k = (fit['front'][0]-fit['rear'][0])/(rf_[0]-rr[0]); p[:, 1] = fit['rear'][0]+(p[:, 1]-rr[0])*k; R.data.vertices.foreach_set('co', p.ravel()); R.data.update()
        rr = (fit['rear'][0], rr[1], rr[2]*k, rr[3], rr[4]); say('second model lengthways x%.3f' % k)
    else: rr = fit_wheel(R, WH[1], RAD['rear'])
    if cfg.get('graft_fit'):      # the second model made as wide and as tall as the first where they meet
        def girth(o): p = arr(o.data); p = p[np.abs(p[:, 1]-gy) < .12]; return np.percentile(np.abs(p[:, 0]), 99), np.percentile(p[np.abs(p[:, 0]) < 1.2][:, 2], 99.5)
        (xf, zf), (xr, zr) = girth(F), girth(R); kx, kz = xf/xr, (zf-rr[1])/(zr-rr[1]); p = arr(R.data); p[:, 0] *= kx; p[:, 2] = rr[1]+(p[:, 2]-rr[1])*kz; R.data.vertices.foreach_set('co', p.ravel()); R.data.update()
        rr = (rr[0], rr[1], rr[2], rr[3]*kz, rr[4]*kx); say('second model across x%.3f, up x%.3f to meet the first' % (kx, kz))
    gx, gside = cfg.get('graft_sides') or (99, gy)      # outside |x| > gx the join is at gside instead
    gb = cfg.get('graft_below', 99)      # only the part lower than this comes from the second model
    cut = lambda c: -99 if c.z > gb else gside if abs(c.x) > gx else gy
    for o in (F, R): slice_at(o, [((0, gy, 0), (0, 1, 0)), ((0, gside, 0), (0, 1, 0)), ((gx, 0, 0), (1, 0, 0)), ((-gx, 0, 0), (1, 0, 0)), ((0, 0, gb), (0, 0, 1))])
    keep(F, lambda c, n: c.y > cut(c)); keep(R, lambda c, n: c.y < cut(c) or (gs and c.y < gs[0] and c.z > gs[1] and abs(c.x) < gx))
    if gside > -90: fit['rear'] = rr      # whose back wheels are kept
    only(F); R.select_set(True); bpy.ops.object.join()
# --- a part modelled by itself from a close-up, in place of the softer one ("detail")
dt = cfg.get('detail') or {}
if dt.get('at') and os.path.exists(B+'/3_mesh/detail.glb'):
    def inbox(c, b): return all(b[2*i] <= c[i] <= b[2*i+1] for i in range(3))
    for b_ in dt.get('cut', []): keep(F, lambda c, n: not inbox(c, b_))
    old = set(S.objects); bpy.ops.import_scene.gltf(filepath=B+'/3_mesh/detail.glb'); new = [o for o in S.objects if o not in old]; E_ = next(o for o in new if o.type == 'MESH')
    only(E_); bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM'); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in new:
        if o != E_: bpy.data.objects.remove(o)
    bm = bmesh.new(); bm.from_mesh(E_.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5); bm.to_mesh(E_.data); bm.free()
    E_.data.transform(Matrix.Rotation(math.radians(dt.get('turn', 0)), 4, 'Z')); p = arr(E_.data); lo, hi = p.min(0), p.max(0)
    E_.data.transform(Matrix.Diagonal((*(1/(hi-lo)), 1)) @ Matrix.Translation(Vector(-lo)))      # 0 to 1 each way
    for b_ in dt.get('trim', []): keep(E_, lambda c, n: not inbox(c, b_))
    if dt.get('mirror'):      # the left half, seen in the picture, for both sides
        mx_ = dt['mirror']; slice_at(E_, [((mx_, 0, 0), (1, 0, 0))]); keep(E_, lambda c, n: c.x < mx_)
        E2 = E_.copy(); E2.data = E_.data.copy(); S.collection.objects.link(E2); E2.data.transform(Matrix.Translation((2*mx_, 0, 0)) @ Matrix.Diagonal((-1, 1, 1, 1))); E2.data.flip_normals(); only(E_); E2.select_set(True); bpy.ops.object.join()
    p = arr(E_.data); lo, hi = p.min(0), p.max(0); at = dt['at']
    E_.data.transform(Matrix.Translation((at[0], at[2], at[4])) @ Matrix.Diagonal((*[(at[2*i+1]-at[2*i])/(hi[i]-lo[i]) for i in range(3)], 1)) @ Matrix.Translation(Vector(-lo)))
    say('detail part', len(E_.data.polygons), 'faces'); only(F); E_.select_set(True)
    for p0, p1, r_ in dt.get('bars', []):      # plain tubes, from p0 to p1
        p0, p1 = Vector(p0), Vector(p1); bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=r_, depth=(p1-p0).length, location=(p0+p1)/2, rotation=(p1-p0).to_track_quat('Z', 'Y').to_euler()); b_ = bpy.context.object
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True); bm = bmesh.new(); bm.from_mesh(b_.data); bmesh.ops.triangulate(bm, faces=bm.faces); bmesh.ops.subdivide_edges(bm, edges=bm.edges, cuts=3, use_grid_fill=True); bm.to_mesh(b_.data); bm.free()
        for f_ in b_.data.polygons: f_.use_smooth = True
        m = bpy.data.materials.get('bar') or bpy.data.materials.new('bar'); m.use_nodes = True; m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (.1, .07, .045, 1); m.node_tree.nodes['Principled BSDF'].inputs['Metallic'].default_value = 1; b_.data.materials.append(m); F_bars = globals().setdefault('BARS', []); F_bars.append(b_)
    only(F); E_.select_set(True)
    for b_ in globals().get('BARS', []): b_.select_set(True)
    bpy.ops.object.join()
H = F; H.name = 'High'
# --- cut the wheels off; keep the left pair (the side the pictures show) as the pattern
cy = [(fit['front'], WH[3]), (fit['rear'], WH[1])]
def in_wheel(c, nrm, side=None, only=None):
    for k, ((y, z, ry, rz, xi), w) in enumerate(cy):
        if only not in (None, k): continue
        u, v = (c.y-y)/ry, (c.z-z)/rz; h = math.hypot(u, v)
        if abs(c.x) < xi-.06 or h > 1.03 or (side is not None and c.x*side < 0): continue
        if h > cfg.get('arch_from', .97) and (nrm.y*u+nrm.z*v)/h < -.25: continue      # faces the axle: the arch, not the tyre
        return True
    return False
W = {}
for wi, name in enumerate(('front', 'rear')):
    o = H.copy(); o.data = H.data.copy(); S.collection.objects.link(o); o.name = 'Wheel'+name.title()+'_high'
    keep(o, lambda c, n: in_wheel(c, n, -1, wi))
    # drop stray bits (arch lips, axle ends)
    only(o); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.separate(type='LOOSE'); bpy.ops.object.mode_set(mode='OBJECT')
    parts = sorted(bpy.context.selected_objects, key=lambda x: -len(x.data.polygons)); o = parts[0]; o.name = 'Wheel'+name.title()+'_high'
    for x in parts[1:]: bpy.data.objects.remove(x)
    W[name] = o
def scrap(c, n):      # rags of generated tyre left round a wheel, low down where there is no bodywork
    for y, z, ry, rz, xi in (fit['front'], fit['rear']):
        u, v = (c.y-y)/ry, (c.z-z)/rz; h = math.hypot(u, v)
        if abs(c.x) > xi-.06 and h < 1.1 and (n.y*u+n.z*v)/max(h, .1) > .6: return True
        if abs(c.x) > xi-.9 and c.z < z-.1*rz and math.hypot((c.y-y)/ry, (c.z-z)/rz) < 1.16: return True
    return False
keep(H, lambda c, n: not in_wheel(c, n) and (cfg.get('wheels', {}).get('generated') or not scrap(c, n)))
# drop floating specks off the body
only(H); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.separate(type='LOOSE'); bpy.ops.object.mode_set(mode='OBJECT')
parts = list(bpy.context.selected_objects); big = [x for x in parts if len(x.data.polygons) >= 400]; H = max(big, key=lambda x: len(x.data.polygons))
for x in parts:
    if x not in big: bpy.data.objects.remove(x)
bpy.ops.object.select_all(action='DESELECT')
for x in big: x.select_set(True)
bpy.context.view_layer.objects.active = H
if len(big) > 1: bpy.ops.object.join()
H.name = 'High'
# --- the low meshes
def low(h, tris, name):
    o = h.copy(); o.data = h.data.copy(); S.collection.objects.link(o); o.name = o.data.name = name; only(o)
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.004); bmesh.ops.triangulate(bm, faces=bm.faces); bm.to_mesh(o.data); bm.free()
    m = o.modifiers.new('d', 'DECIMATE'); m.ratio = min(1, tris/max(1, len(o.data.polygons))); bpy.ops.object.modifier_apply(modifier='d')
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=.001); bm.to_mesh(o.data); bm.free()
    while o.data.uv_layers: o.data.uv_layers.remove(o.data.uv_layers[0])
    o.data.uv_layers.new(name='UVMap'); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=.002); bpy.ops.object.mode_set(mode='OBJECT')
    bpy.ops.object.shade_auto_smooth(angle=math.radians(40)) if hasattr(bpy.ops.object, 'shade_auto_smooth') else bpy.ops.object.shade_smooth()
    for md in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=md.name)
    say(name, len(o.data.polygons), 'triangles'); return o
L = {'Body': (low(H, BODY_TRIS, 'Body'), H, BTEX), 'WheelFront': (low(W['front'], WHEEL_TRIS, 'WheelFront'), W['front'], WTEX), 'WheelRear': (low(W['rear'], WHEEL_TRIS, 'WheelRear'), W['rear'], WTEX)}
# --- clean made wheels instead of the generated ones ("wheels": {"generated": true} keeps those), where the generated ones stood
wc = cfg.get('wheels', {}); CLEAN = not wc.get('generated')
RIM = dict(zip(('front', 'rear'), wc.get('rim', (.62, .62))))
if CLEAN:
    for k, n in (('front', 'WheelFront'), ('rear', 'WheelRear')):
        y, z, ry, rz = fit[k][:4]; R = RAD[k]; wd_ = wc.get('width', (.9*RAD['front'], .9*RAD['rear']))[k == 'rear']; tr = wc.get('tread', 'offroad')
        for x in (bpy.data.objects[n], W[k]): bpy.data.objects.remove(x)
        lo_ = WM.low(n, R, wd_, RIM[k]); hi_ = WM.high(n+'_high', R, wd_, RIM[k], tr); W[k] = hi_
        for x in (lo_, hi_): x.data.transform(Matrix.Translation((-abs(WH[2 if k == 'front' else 0].x), y, z)) @ Matrix.Diagonal((1, ry/R, rz/R, 1)))
        L[n] = (lo_, hi_, WTEX); say(n, 'made clean,', len(lo_.data.polygons), 'triangles')
# --- bake: source colour, roughness, normals from the dense mesh; positions from the low one
def sources(o):
    r = []
    for s in o.material_slots:
        nt = s.material.node_tree; bs = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); r.append((nt, bs))
    return r
def emit(o, on):
    for nt, bs in sources(o):
        out = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL')
        if on:
            e = nt.nodes.get('E') or nt.nodes.new('ShaderNodeEmission'); e.name = 'E'; k = bs.inputs['Base Color'].links
            if k: nt.links.new(k[0].from_socket, e.inputs['Color'])
            else: e.inputs['Color'].default_value = bs.inputs['Base Color'].default_value
            nt.links.new(e.outputs[0], out.inputs['Surface'])
        else: nt.links.new(bs.outputs[0], out.inputs['Surface'])
def spread_ao(o, sz):
    """Corner shading, with thin panels' two skins eased apart first: where they touch, it comes out blotchy."""
    me = o.data; keep = np.zeros(len(me.vertices)*3, np.float32); me.vertices.foreach_get('co', keep); nr = np.zeros(len(me.vertices)*3, np.float32); me.vertices.foreach_get('normal', nr)
    if o.name.startswith('Body'): me.vertices.foreach_set('co', keep+nr*cfg.get('ao_gap', .08)); me.update()
    r = bake(o, None, sz, 'AO', samples=48); me.vertices.foreach_set('co', keep); me.update(); return r
def swap_metal(o, on):
    for nt, bs in sources(o):
        out = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL')
        if on:
            e = nt.nodes.get('M') or nt.nodes.new('ShaderNodeEmission'); e.name = 'M'; k = bs.inputs['Metallic'].links; v = bs.inputs['Metallic'].default_value
            if k: nt.links.new(k[0].from_socket, e.inputs['Color'])
            else: e.inputs['Color'].default_value = (v, v, v, 1)
            nt.links.new(e.outputs[0], out.inputs['Surface'])
        else: nt.links.new(bs.outputs[0], out.inputs['Surface'])
def bake(o, hi, sz, kind, **kw):
    im = bpy.data.images.new(o.name+kind, sz, sz, float_buffer=True, alpha=False); im.colorspace_settings.name = 'Non-Color'
    m = bpy.data.materials.new('bk'); m.use_nodes = True; n = m.node_tree.nodes.new('ShaderNodeTexImage'); n.image = im; m.node_tree.nodes.active = n
    o.data.materials.clear(); o.data.materials.append(m); S.cycles.samples = kw.get('samples', 4)
    only(o)
    if hi: hi.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.bake(type=kind, use_selected_to_active=bool(hi), cage_extrusion=.08, max_ray_distance=.25, margin=0 if not hi else 6, use_clear=True, normal_space=kw.get('space', 'TANGENT'))
    a = np.empty(sz*sz*4, np.float32); im.pixels.foreach_get(a); return a.reshape(-1, 4)[:, :3].copy()
D = {}
for n, (o, hi, sz) in L.items():
    P = bake(o, None, sz, 'POSITION', samples=1); N = bake(o, None, sz, 'NORMAL', samples=1, space='OBJECT')*2-1
    emit(hi, True); base = bake(o, hi, sz, 'EMIT'); emit(hi, False)
    rough = bake(o, hi, sz, 'ROUGHNESS'); swap_metal(hi, True); metal = bake(o, hi, sz, 'EMIT'); swap_metal(hi, False); ao = spread_ao(o, sz); tn = bake(o, hi, sz, 'NORMAL')
    ok = np.abs(P).sum(1) > 0; N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    say(n, 'generated metalness mean %.2f, roughness %.2f' % (metal[ok].mean(), rough[ok].mean())); D[n] = dict(P=P[ok], N=N[ok], ok=ok, base=np.clip(base, 0, 1), rough=rough, metal=metal, ao=ao, tn=tn, sz=sz)
# the emission bake comes back linear; pictures are sRGB
def srgb(x): return np.where(x <= .0031308, x*12.92, 1.055*np.maximum(x, 1e-6)**(1/2.4)-.055)
for d in D.values(): d['base'] = srgb(d['base'])
# --- paint the pictures on, hiding each part behind the others
AP = np.concatenate([d['P'] for d in D.values()]); mir = AP[D['Body']['P'].shape[0]:]*np.array([-1, 1, 1]); AP = np.concatenate([AP, mir])
VI = {'front': ('front', (0, -1), (2, 1), (0, 1, 0)), 'left': ('left', (1, -1), (2, 1), (-1, 0, 0)), 'right': ('left', (1, -1), (2, 1), (1, 0, 0)), 'back': ('rear', (0, 1), (2, 1), (0, -1, 0)), 'top': ('top', (1, -1), (0, 1), (0, 0, 1))}
def blur(a, r):
    c = np.cumsum(np.pad(a, ((r+1, r), (0, 0))+((0, 0),)*(a.ndim-2)), 0); a = c[2*r+1:]-c[:-2*r-1]
    c = np.cumsum(np.pad(a, ((0, 0), (r+1, r))+((0, 0),)*(a.ndim-2)), 1); return c[:, 2*r+1:]-c[:, :-2*r-1]
def dull_highlights(c, m):
    """Shiny spots in a picture are its studio lamps: fill bright, colourless ones from around them."""
    L = c.mean(2); w = m.astype(np.float64); n = np.maximum(blur(w, 14), 1); ml = blur(L*w, 14)/n; sat = c.max(2)-c.min(2)
    hot = m & (L > ml*1.35+.05) & (sat < .22); k = w*~hot; fill = blur(c.astype(np.float64)*k[..., None], 14)/np.maximum(blur(k, 14), 1)[..., None]
    a = np.clip((L-ml*1.35-.05)/.1, 0, 1)*hot; return (c*(1-a[..., None]*.8)+fill*a[..., None]*.8).astype(np.float32)
def inbox(P, bx, soft):
    return np.min([np.clip((P[:, i]-bx[2*i])/soft+.5, 0, 1)*np.clip((bx[2*i+1]-P[:, i])/soft+.5, 0, 1) for i in range(3)], 0)
def touch_up(t, d):
    """Small repairs from the car's settings: "tint" (box, colour, spare anything paler than) and "decals" (a pale mark copied off a picture, on both sides)."""
    ok = d['ok'].reshape(t.shape[:2]); P = d['P']; q = t[ok]
    for x in cfg.get('tint', []):
        l = q.mean(1); w = inbox(P, x['box'], x.get('soft', .15))*np.clip((x.get('spare', 9)-l)/.06+.5, 0, 1)*x.get('amount', .8)*np.clip((d['N'][:, 2]-x.get('up', -2))/.2+.5, 0, 1)
        if x.get('grey'): w = w*np.clip((x['grey']-(q.max(1)-q.min(1)))/.05+.5, 0, 1)      # only what isn't paint, such as a window
        c = np.array(x['color']); q = q+(c/c.mean()*l[:, None]*x.get('gain', 1)-q)*w[:, None]
    d['plain'] = q.copy()
    for x in cfg.get('decals', []):
        im = bpy.data.images.load(B+'/../'+x['picture']); W, H = im.size; px = np.empty(W*H*4, np.float32); im.pixels.foreach_get(px); px = px.reshape(H, W, 4)[::-1, :, :3]; l_, t_, r_, b_ = x['crop']; m = px[t_:b_, l_:r_].min(2)
        h, w = m.shape; u = (x['y'][0]-P[:, 1])/(x['y'][0]-x['y'][1])*(w-1); v = (x['z'][1]-P[:, 2])/(x['z'][1]-x['z'][0])*(h-1); near = inbox(P, [-99, 99, x['y'][1]-.1, x['y'][0]+.1, x['z'][0]-.1, x['z'][1]+.1], .2)
        l = q.mean(1, keepdims=True); q = q+(q*np.minimum(1, x.get('dim', .2)/np.maximum(l, .01))-q)*near[:, None]
        u0 = np.clip(np.floor(u), 0, w-2).astype(int); v0 = np.clip(np.floor(v), 0, h-2).astype(int); fu = np.clip(u-u0, 0, 1); fv = np.clip(v-v0, 0, 1)
        mk = (m[v0, u0]*(1-fu)+m[v0, u0+1]*fu)*(1-fv)+(m[v0+1, u0]*(1-fu)+m[v0+1, u0+1]*fu)*fv; mk = np.clip((mk-x['pale'])/.08+.5, 0, 1)*((u >= 0) & (u < w) & (v >= 0) & (v < h))*(np.abs(d['P'][:, 0]) > x.get('off_centre', .5))
        q = q+(np.array(x.get('color', [.62, .72, .8]))-q)*mk[:, None]
    t[ok] = q
def paint(V):
    """The textures for one set of pictures, as {part: pixels}."""
    out = {}
    for d in D.values(): d['acc'] = np.zeros_like(d['P']); d['w'] = np.zeros(len(d['P']), np.float32)
    pics = []; wpics = {}; wcol = {}
    def picture_wheels(px, m, y_of_col):
        """The wheels in the side picture: a circle through each tyre's lower edge."""
        h, w = m.shape; low = np.where(m.any(0), m.argmax(0), 10**6); res = {}
        for n, k in (('WheelFront', 'front'), ('WheelRear', 'rear')):
            c0 = y_of_col(fit[k][0]); r = y_of_col(fit[k][0]-fit[k][2])-c0; a_, b_ = max(0, int(c0-1.1*r)), min(w, int(c0+1.1*r)); lw = low[a_:b_]; c0 = a_+float(np.median(np.where(lw <= lw.min()+.05*r)[0]));
            yb = float(np.percentile(low[int(c0-.15*r):int(c0+.15*r)], 30)); best = (9e9,)
            for R in np.arange(.7, 1.16, .02)*r:
                for cx in np.arange(c0-.35*r, c0+.36*r, r*.03):
                    cols = np.arange(max(0, int(cx-.8*R)), min(w, int(cx+.8*R))); er_ = np.abs(low[cols]-(yb+R-np.sqrt(np.maximum(R*R-(cols-cx)**2, 0))))/R; sc = float(np.minimum(er_, .12).mean())
                    if sc < best[0]: best = (sc, cx, yb+R, R)
            sol = best[1:3]; R = best[3]
            say(n, 'in the side picture at', [round(float(x)) for x in (sol[0], sol[1], R)]); res[n] = (sol[0], sol[1], R, k)
            yy, xx = np.ogrid[:h, :w]; hy = np.hypot(xx-sol[0], yy-sol[1])/R; wpics[n] = px[hy < .97][:, :3]; wcol[n] = (np.minimum(np.median(px[(hy > .8) & (hy < .94) & (yy < sol[1])][:, :3], 0), .13), np.median(px[hy < RIM[k]*.95][:, :3], 0))
        return res
    warp = cfg.get('warp', {})
    for name, (f, (ua, us), (va, vs), dr) in VI.items():
        im = bpy.data.images.load(V+'/%s_cut.png' % f); w, h = im.size; px = np.empty(w*h*4, np.float32); im.pixels.foreach_get(px); px = px.reshape(h, w, 4)
        # the pale backdrop showing through windows and mesh would paint on as white: darken it
        mx = px[..., :3].max(2); mn = px[..., :3].min(2); px[..., :3] = np.where(((mx > .68) & (mx-mn < .05))[..., None], px[..., :3]*.12, px[..., :3])
        m = px[..., 3] > .5; px[..., :3] = dull_highlights(px[..., :3], m); ys, xs = np.where(m); x0, x1 = np.percentile(xs, (.1, 99.9)); y0, y1 = np.percentile(ys, (.1, 99.9)); er = m.copy()
        for _ in range(4): er = er & np.roll(er, 1, 0) & np.roll(er, -1, 0) & np.roll(er, 1, 1) & np.roll(er, -1, 1)
        pics.append(px[er][:, :3][::11]); dr = np.array(dr, np.float32); lo = [AP[:, ua]*us, AP[:, va]*vs]
        ul, uh, vl, vh = lo[0].min(), lo[0].max(), lo[1].min(), lo[1].max(); RS = 800
        def uv(P): return (P[:, ua]*us-ul)/(uh-ul), (P[:, va]*vs-vl)/(vh-vl)
        fu, fv = uv(AP); zb = np.full(RS*RS, -99, np.float32); np.maximum.at(zb, (fv*(RS-1)).astype(int)*RS+(fu*(RS-1)).astype(int), (AP@dr).astype(np.float32)); z2 = zb.reshape(RS, RS).copy()
        for s in ((1, 0), (-1, 0), (0, 1), (0, -1)): z2 = np.maximum(z2, np.roll(z2, s, (0, 1)))
        z2 = z2.ravel()
        if name == 'left':
            PW = picture_wheels(px, m, lambda y: x0+(y*us-ul)/(uh-ul)*(x1-x0))
            LEN = [float((PW[q][0]-x0)/(x1-x0)) for q in ('WheelFront', 'WheelRear')]
        for n, d in D.items():
            if n != 'Body' and name != 'left': continue      # wheels are painted from the side only
            fu, fv = uv(d['P']); gi = (fv*(RS-1)).astype(int)*RS+(fu*(RS-1)).astype(int); vis = d['P']@dr > z2[gi]-.5
            if f in warp: fv = np.interp(fv, (0, warp[f][0], 1), (0, warp[f][1], 1))      # a height in the model -> the same height in the picture
            if name in ('left', 'right', 'top'):      # line the wheels up lengthways
                fk = [(-fit[k][0]-ul)/(uh-ul) for k in ('front', 'rear')]; fu = np.interp(fu, (0, *fk, 1), (0, *LEN, 1))
            X = x0+fu*(x1-x0); Y = y0+fv*(y1-y0)
            if n != 'Body':
                cx, cyy, R, k = PW[n]; y, z, ry, rz = fit[k][:4]; X = cx-(d['P'][:, 1]-y)/ry*R; Y = cyy+(d['P'][:, 2]-z)/rz*R; vis = d['P']@dr > -1e9
            X = np.clip(X, 0, w-1.01); Y = np.clip(Y, 0, h-1.01); xi = X.astype(int); yi = Y.astype(int); tx = (X-xi)[:, None]; ty = (Y-yi)[:, None]
            col = (px[yi, xi, :3]*(1-tx)+px[yi, xi+1, :3]*tx)*(1-ty)+(px[yi+1, xi, :3]*(1-tx)+px[yi+1, xi+1, :3]*tx)*ty
            lim = cfg.get('paint_from_to', {}).get(f, (-99, 99)); wt = np.clip(d['N']@dr, 0, 1)**cfg.get('view_power', 6)*vis*er[yi, xi]*((d['P'][:, 1] > lim[0]) & (d['P'][:, 1] < lim[1])); d['acc'] += col*wt[:, None]; d['w'] += wt.astype(np.float32)
    ref = np.concatenate(pics); own = None
    if dt.get('at'):      # the close-up part keeps its own colours
        a6 = dt['at']; own = np.all([(D['Body']['P'][:, i] > a6[2*i]-.05) & (D['Body']['P'][:, i] < a6[2*i+1]+.05) for i in range(3)], 0) & (D['Body']['P'][:, 2] > a6[4]+.12); D['Body']['w'][own] = 0; D['Body']['acc'][own] = 0
    d = D['Body']; on = d['w'] > .1
    if on.sum() > 5000 and cfg.get('relight', .6):
        c = d['acc'][on]/d['w'][on][:, None]; Nn = d['N']; G = lambda N: np.c_[np.ones(len(N)), N, N[:, 0]**2, N[:, 1]**2, N[:, 0]*N[:, 2], N[:, 1]*N[:, 2]]
        lum = np.log(np.maximum(c.mean(1), .02)); la = np.log(np.clip(d['ao'][d['ok']][:, 0], .15, 1)); X = np.c_[G(Nn[on]), la[on]]; sol = np.linalg.lstsq(X[::5], lum[::5], rcond=None)[0]
        sh = np.c_[G(Nn), la]@sol; sh -= np.median(sh[on]); say('picture lighting taken out: %.2f to %.2f' % tuple(np.exp(np.percentile(sh[on], (5, 95)))))
        d['acc'] = np.minimum(d['acc']/np.exp(np.clip(sh, -.7, .7)*cfg.get('relight', .6))[:, None], d['w'][:, None])
    for n, d in D.items():
        k = np.clip(d['w']/.0005, 0, 1)[:, None]*(cfg.get('pictures', 1) if n == 'Body' else 1); made = n != 'Body' and CLEAN
        if n == 'Body':      # places where the pictures' paint is wanted more (or less) than elsewhere: [box, amount, soft edge]
            for bx, amt, soft in cfg.get('pictures_in', []):
                k = k+(np.clip(d['w']/.0005, 0, 1)[:, None]*amt-k)*inbox(d['P'], bx, soft)[:, None]
        if made:      # picture on the rim's face only; the rest plain, in the picture's colours
            kk = 'front' if n == 'WheelFront' else 'rear'; y_, z_, ry_, rz_ = fit[kk][:4]; rd = np.hypot((d['P'][:, 1]-y_)/ry_, (d['P'][:, 2]-z_)/rz_); mk = d['base'][d['ok']][:, 0:1]
            k = k*mk*(d['N'][:, :1] < -.1)*(1-np.clip((rd-RIM[kk]*.98)/.02, 0, 1))[:, None]
        seen = float((d['w'] > .02).mean())
        rf_ = wpics.get(n, ref); bo = d['base'][d['ok']]; ms = bo.mean(0), bo.std(0), rf_.mean(0), rf_.std(0)
        fitc = np.clip((bo-ms[0])/np.maximum(ms[1], 1e-3)*ms[3]*.9+ms[2], 0, 1)
        lit = d['w'] > .3
        if made:
            rubber, metal_ = wcol[n]; nz = 1+.1*np.sin(d['P']@np.array([[5., 1.3], [2.1, 6.1], [6.7, 3.3]])).mean(1, keepdims=True); fitc = np.clip((rubber*(1-mk)+metal_*mk*.8)*nz, 0, 1)
        if n == 'Body' and lit.sum() > 5000:      # pull the hues toward what the pictures show for the same generated colour
            X1 = np.c_[bo[lit][::7], np.ones(len(bo[lit][::7]))]; A = np.linalg.lstsq(X1, (d['acc'][lit]/d['w'][lit][:, None])[::7], rcond=None)[0]
            fitc = np.clip(fitc*.6+np.clip(np.c_[bo, np.ones(len(bo))]@A, 0, 1)*.4, 0, 1); fitc[:, 2] = np.minimum(fitc[:, 2], fitc[:, 0]*1.35+.02)
        if n == 'Body' and cfg.get('pictures', 1) < 1:      # mostly the generated model's own paint, which is all of a piece; its overall tint comes from the pictures
            rm, bm_ = ref.mean(0), bo.mean(0); fitc = np.clip(bo*(rm/rm.mean())/np.maximum(bm_/bm_.mean(), .05), 0, 1)
        if n == 'Body' and own is not None: fitc[own] = np.clip(bo[own]*dt.get('bright', 1.35), 0, 1)
        full = d['base'].copy(); full[d['ok']] = np.where(d['w'][:, None] > 0, d['acc']/np.maximum(d['w'], 1e-6)[:, None], 0)*k+fitc*(1-k)
        sz = d['sz']; t = full.reshape(sz, sz, 3).copy(); o2 = d['ok'].reshape(sz, sz).copy()
        for _ in range(6):
            for s, ax in ((1, 0), (-1, 0), (1, 1), (-1, 1)):
                g = np.roll(o2, s, ax) & ~o2; t[g] = np.roll(t, s, ax)[g]; o2 |= g
        say(n, 'painted from pictures: %.0f%%' % (seen*100))
        if n == 'Body':      # the pictures' own contrast and strength of colour, which blending the views together washes out
            qs = np.linspace(0, 100, 33); okm = d['ok'].reshape(sz, sz); l = t.mean(2); lm = np.interp(l, np.percentile(l[okm], qs), np.percentile(ref.mean(1), qs)); l2 = l+(lm-l)*cfg.get('contrast', .75)
            t = t*(l2/np.maximum(l, .01))[..., None]; ch = lambda a: float(np.mean(a.max(-1)-a.min(-1))); c1, c0_ = ch(t[okm]), ch(ref); g_ = c0_*cfg.get('saturation', 1.2)/max(c1, 1e-4); say('colour strength x%.2f' % g_)
            t = t.mean(2, keepdims=True)+(t-t.mean(2, keepdims=True))*np.clip(g_, .8, 2.2)
        else: t = t.mean(2, keepdims=True)+(t-t.mean(2, keepdims=True))*1.1
        if n == 'Body': touch_up(t, d)
        t = np.clip(t, 0, 1)**(1/(cfg.get('lift', 1.0) if n == 'Body' else 1.1 if made else .85))
        out[n] = t.reshape(-1, 3)
    return out
def png(a, sz, name, data):
    im = bpy.data.images.new(name, sz, sz, alpha=False); im.colorspace_settings.name = 'Non-Color' if data else 'sRGB'
    q = np.ones((sz*sz, 4), np.float32); q[:, :3] = np.clip(a, 0, 1); im.pixels.foreach_set(q.ravel()); im.filepath_raw = OUT+'/'+name+'.png'; im.file_format = 'PNG'; im.save(); im.pack(); return im
def plain(n, d):      # the paint without the decals, for the other drivers
    t = PAINT[n].astype(np.float32).copy()
    if 'plain' in d: t[d['ok']] = np.clip(d['plain'], 0, 1)**(1/cfg.get('lift', 1.0))
    return t
PAINT = {}
for n, t in paint(B+'/2_views').items():
    d = D[n]; sz = d['sz']; o = L[n][0]
    PAINT[n] = t
    if n != 'Body' and CLEAN:      # dents from the picture on the rim, then rubber and metal
        mk = np.where(d['ok'], d['base'][:, 0], 0); lum = t.mean(1).reshape(sz, sz); lum = blur(blur(np.pad(lum, 0), 2), 2)/625.; gx_ = np.gradient(lum, axis=1).ravel(); gy_ = np.gradient(lum, axis=0).ravel()
        inner = blur(mk.reshape(sz, sz), 3).ravel()/49 > .98; v = d['tn']*2-1; v[:, 0] -= gx_*inner*9; v[:, 1] -= gy_*inner*9; v /= np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-6); d['tn'] = v*.5+.5
        d['rough'] = np.repeat((.92-.42*mk)[:, None], 3, 1); d['metal'] = np.repeat(mk[:, None], 3, 1)
    m = bpy.data.materials.new(n); m.use_nodes = True; nt = m.node_tree; bs = nt.nodes['Principled BSDF']
    def tex(im):
        x = nt.nodes.new('ShaderNodeTexImage'); x.image = im; return x
    nt.links.new(tex(png(t, sz, n+'_albedo', False)).outputs[0], bs.inputs['Base Color'])
    # glTF wants roughness in G, metalness in B
    # bare metal from the generated model, held back where the paint is strongly coloured; tyres never
    sat = t.max(1)-t.min(1); met = np.clip(np.clip((d['metal'][:, 0]-.5)*2, 0, 1)*cfg.get('metal', .35 if n == 'Body' else .45)*np.clip(1.4-sat*4, 0, 1), 0, 1); met *= np.clip((t.mean(1)-.06)/.1, 0, 1)
    ao = np.clip(d['ao'][:, 0], 0, 1)*.7+.3
    mr = np.c_[np.where(d['ok'], ao, 1), np.clip((.55+.4*d['rough'][:, 0]-.15*np.where(d['ok'], met, 0) if n == 'Body' else d['rough'][:, 0]), .5, .95), np.where(d['ok'], met, 0)].astype(np.float32)
    sp = nt.nodes.new('ShaderNodeSeparateColor'); nt.links.new(tex(png(mr, sz, n+'_rough', True)).outputs[0], sp.inputs[0]); nt.links.new(sp.outputs[1], bs.inputs['Roughness']); nt.links.new(sp.outputs[2], bs.inputs['Metallic'])
    gt = bpy.data.node_groups.get('glTF Material Output') or bpy.data.node_groups.new('glTF Material Output', 'ShaderNodeTree')
    if not gt.interface.items_tree: gt.interface.new_socket('Occlusion', in_out='INPUT', socket_type='NodeSocketFloat')
    gn = nt.nodes.new('ShaderNodeGroup'); gn.node_tree = gt; nt.links.new(sp.outputs[0], gn.inputs['Occlusion'])
    nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tex(png(d['tn'], sz, n+'_normal', True)).outputs[0], nm.inputs['Color']); nt.links.new(nm.outputs[0], bs.inputs['Normal'])
    o.data.materials.clear(); o.data.materials.append(m)
# --- the other drivers' paint jobs, on the same model
drv = B+'/../../drivers/'+cfg['folder']
for who in sorted(os.listdir(drv)) if os.path.isdir(drv) else []:
    V = drv+'/'+who+'/2_views'
    if not all(os.path.exists(V+'/%s_cut.png' % v) for v in ('front', 'left', 'rear', 'top')): continue
    os.makedirs(OUT+'/skins', exist_ok=True)
    for n, t in paint(V).items():
        sz = D[n]['sz']; im = bpy.data.images.new('skin', sz, sz, alpha=False); q = np.ones((sz*sz, 4), np.float32); q[:, :3] = np.clip(t, 0, 1); im.pixels.foreach_set(q.ravel())
        im.file_format = 'JPEG'; im.filepath_raw = OUT+'/skins/%s_%s.jpg' % (who, n); im.save(quality=90); bpy.data.images.remove(im)
    say('painted for', who)
# --- to the game's measurements: body lengthways so its wheel arches meet the wheels; wheels to size, outer face +X
(yf, zf, _, rf, _), (yr, zr, _, rr, _) = fit['front'], fit['rear']; a = (WH[2].y-WH[0].y)/(yf-yr); bt = WH[2].y-a*yf; dz = (WH[2].z+WH[0].z)/2-(zf+zr)/2
# what liveries.py needs: where every texel is on the finished car, and its paint
np.savez(OUT+'/paint.npz', **{n+k: v for n, d in D.items() for k, v in (('_P', (d['P']*[1, a, 1]+[0, bt, dz]).astype(np.float32)), ('_N', d['N'].astype(np.float32)), ('_ok', d['ok']), ('_t', plain(n, d)), ('_m', d['base'][:, 0].astype(np.float32)))}, rim=np.array([[*fit[k][:4], RIM[k]] for k in ('front', 'rear')]), off=[a, bt, dz])
L['Body'][0].data.transform(Matrix.Translation((0, bt, dz)) @ Matrix.Diagonal((1, a, 1, 1)))
say('body lengthways x%.3f, moved up %.2f; wheels found r %.2f/%.2f, game %.2f/%.2f' % (a, dz, rf, rr, RAD['front'], RAD['rear']))
for n, k, i in (('WheelFront', 'front', 2), ('WheelRear', 'rear', 0)):
    o = L[n][0]; y, z, ry, rz = fit[k][:4]; p = arr(o.data); xc = (np.percentile(p[:, 0], 2)+np.percentile(p[:, 0], 98))/2
    o.data.transform(Matrix.Rotation(math.pi, 4, 'Z') @ Matrix.Diagonal((1, RAD[k]/ry, RAD[k]/rz, 1)) @ Matrix.Translation((-xc, -y, -z)))
    o.location = WH[i]
for n, (o, hi, _) in L.items(): bpy.data.objects.remove(hi)
bpy.ops.object.select_all(action='DESELECT')
for o, _, _ in L.values(): o.select_set(True)
for m in list(bpy.data.materials):
    if m.users == 0: bpy.data.materials.remove(m)
bpy.ops.export_scene.gltf(filepath=OUT+'/%s.glb' % cfg['folder'], export_format='GLB', use_selection=True, export_yup=True)
say('wrote', OUT+'/%s.glb' % cfg['folder'])
# --- preview, with all four wheels on
for n, i, turn in (('WheelFront', 3, 1), ('WheelRear', 1, 1)):
    o = L[n][0]; c = o.copy(); S.collection.objects.link(c); c.location = WH[i]; c.rotation_mode = 'XYZ'; c.rotation_euler = (0, 0, math.pi*turn)
wd = bpy.data.worlds.new('w'); S.world = wd; wd.use_nodes = True; bg = wd.node_tree.nodes['Background']; bg.inputs[0].default_value = (.75, .78, .82, 1); bg.inputs[1].default_value = .7
su = bpy.data.objects.new('s', bpy.data.lights.new('s', 'SUN')); su.data.energy = 3; su.rotation_euler = (.7, .2, .6+math.pi); S.collection.objects.link(su)
cm = bpy.data.objects.new('c', bpy.data.cameras.new('c')); S.collection.objects.link(cm); S.camera = cm; cm.data.lens = 60
S.cycles.samples = 32; S.cycles.use_denoising = True; S.render.resolution_x = 1000; S.render.resolution_y = 700; S.view_settings.view_transform = 'Standard'
ct = (LO+HI)/2
for n, v in {'front34': (-.78, 1, .42), 'rear34': (-.6, -1, .6), 'left': (-1, 0, .08), 'front': (0, 1, .12), 'rear': (0, -1, .25), 'right34': (.8, .9, .4)}.items():
    d = Vector(v).normalized(); cm.location = ct+d*46; cm.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler(); S.render.filepath = OUT+'/preview_%s.png' % n; bpy.ops.render.render(write_still=True)
