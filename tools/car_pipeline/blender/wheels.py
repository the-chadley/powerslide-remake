"""Clean wheels to replace the generated ones: a lathe-turned tyre and rim, tread and all.
Made in the game's units with the axle along X, the outer face toward -X."""
import bpy, math
import numpy as np
def sm(x, a, b):
    t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
def profile(R, w, rim):
    """Points (x, r, part) from the hub cap across the tyre to the back. Parts: 0 rim face, 1 outer side of the tyre, 2 tread, 3 inner side."""
    h = w/2; q = R*rim; m = (q+.93*R)/2
    return [(-.68*h, 0, 0), (-.68*h, .1*q, 0), (-.62*h, .2*q, 0), (-.58*h, .28*q, 0), (-.68*h, .55*q, 0), (-.62*h, .8*q, 0), (-.66*h, .87*q, 0), (-.84*h, .93*q, 0), (-.9*h, .97*q, 0), (-.87*h, q, 0),
            (-.9*h, q*1.03, 1), (-.99*h, m, 1), (-.98*h, .91*R, 1), (-.9*h, .965*R, 1),
            (-.7*h, .99*R, 2), (-.35*h, R, 2), (0, R, 2), (.35*h, R, 2), (.7*h, .99*R, 2), (.9*h, .965*R, 2),
            (.98*h, .91*R, 3), (.99*h, m, 3), (.9*h, q*1.02, 3), (.84*h, .95*q, 3), (.1*h, .86*q, 3), (0, .3*q, 3), (0, 0, 3)]
def mesh(name, V, Fc):
    me = bpy.data.meshes.new(name); me.from_pydata(V.tolist(), [], Fc.tolist()); me.update(); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); return o
def lathe(name, X, Rr, N):
    n = X.shape[1] if X.ndim == 2 else len(X); th = np.arange(N)/N*2*math.pi
    X = np.broadcast_to(X, (N, n)); Rr = np.broadcast_to(Rr, (N, n))
    V = np.c_[X.ravel(), (Rr*np.cos(th)[:, None]).ravel(), (Rr*np.sin(th)[:, None]).ravel()]
    i = np.arange(N)[:, None]; j = np.arange(n-1)[None]; a = i*n+j; b = ((i+1) % N)*n+j
    return mesh(name, V, np.stack([a, a+1, b+1, b], -1).reshape(-1, 4))
def low(name, R, w, rim, N=64):
    p = profile(R, w, rim); o = lathe(name, np.array([a[0] for a in p]), np.array([a[1] for a in p]), N); n = len(p)
    uv = o.data.uv_layers.new(name='UVMap').data; co = np.array([v.co for v in o.data.vertices])
    dx, dr = np.diff([a[0] for a in p]), np.diff([a[1] for a in p]); s = np.r_[0, np.cumsum(np.hypot(dx, dr))]; t0 = next(k for k in range(n) if p[k][2] == 2)-1; t1 = max(k for k in range(n) if p[k][2] == 2)
    for f in o.data.polygons:
        i, j = divmod(f.index, n-1)
        for l in f.loop_indices:
            v = o.data.loops[l].vertex_index; x, y, z = co[v]; vi, vj = divmod(v, n)
            if t0 <= j < t1:        # the tread, in two strips
                half = int(i >= N//2); u = ((vi-half*(N//2)) % N)/(N//2); u = 1.0 if vi in (N//2, 0) and i in (N//2-1, N-1) else u
                uv[l].uv = (.005+u*.99, .645+half*.18+(s[vj]-s[t0])/(s[t1]-s[t0])*.17)
            elif j < t0: uv[l].uv = (.315+y/R*.31, .315+z/R*.31)
            else: uv[l].uv = (.81-y/R*.18, .2+z/R*.18)
    import bmesh
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4); bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-4); bmesh.ops.triangulate(bm, faces=bm.faces); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(o.data); bm.free()
    for f in o.data.polygons: f.use_smooth = True
    return o
def high(name, R, w, rim, tread='offroad', N=1080):
    p = profile(R, w, rim); px = np.array([a[0] for a in p]); pr = np.array([a[1] for a in p]); part = np.array([a[2] for a in p])
    s = np.r_[0, np.cumsum(np.hypot(np.diff(px), np.diff(pr)))]; S = np.unique(np.r_[s, np.arange(0, s[-1], .016*R)])
    x = np.interp(S, s, px); r = np.interp(S, s, pr); th = (np.arange(N)/N)[:, None]; h = w/2; xx = x[None]/h
    d = np.zeros((N, len(S))); tyre = np.interp(S, s, part) >= 1; tyre &= r > R*rim*1.01
    edge = lambda u, g: sm(u, 0, g)*sm(1-u, 0, g)            # 0 in the gap, 1 on the block
    outer = (r > .86*R)*sm(r, .86*R, .9*R)[None]; ax = abs(xx)
    if tread == 'offroad':
        K = 26; sg = np.sign(xx)
        mid = edge((th*K+xx*.55+.25*sg) % 1, .22)*sm(ax, .03, .1)*(1-sm(ax, .36, .43)); sh = edge((th*K-xx*.3+.5+.25*sg) % 1, .2)*sm(ax, .47, .54); d = outer*(1-np.maximum(mid, sh))*.055*R
        d += outer*(ax > .55)*(edge((th*K*2-xx*.6) % 1, .1) < .5)*.008*R
    elif tread == 'road':
        K = 48; gr = np.minimum.reduce([sm(abs(ax-g), .03, .06) for g in (.22, .62)]); sip = edge((th*K+xx*1.2) % 1, .16); d = outer*(1-np.minimum(gr, np.maximum(sip, 1-sm(ax, .24, .3))))*.03*R
    side = tyre & (r < .9*R); d -= side[None]*.006*R*(np.exp(-((r-R*(rim+.08))/(.012*R))**2)+np.exp(-((r-.85*R)/(.012*R))**2))[None]      # ribs round the sidewall
    q = r/(R*rim); bolts = (~tyre & (x < -.2*h))[None]*np.exp(-((q-.2)/.04)**2)[None]*(np.cos(th*2*math.pi*8) > .5); rr = np.maximum(r[None]-d, 0)
    xo = x[None]-bolts*.02*R
    o = lathe(name, xo, rr, N)
    at = o.data.attributes.new('mask', 'FLOAT', 'POINT'); at.data.foreach_set('value', np.tile(~tyre, N).astype(np.float32))
    for f in o.data.polygons: f.use_smooth = True
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; a = nt.nodes.new('ShaderNodeAttribute'); a.attribute_name = 'mask'; nt.links.new(a.outputs['Fac'], nt.nodes['Principled BSDF'].inputs['Base Color']); nt.links.new(a.outputs['Fac'], nt.nodes['Principled BSDF'].inputs['Metallic']); o.data.materials.append(m)
    import bmesh
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(o.data); bm.free(); return o
