"""The other drivers' paint jobs on a finished car: the same model and wear, in each driver's own colours.
  python liveries.py pickup [driver ...] [--classes]
Where each colour goes comes from the original car in that driver's paint (drivers/<car>/<driver>/1_game),
or, with "map", from the model's own two colours. liveries/<car>.json says which colours. Writes
<car>/build_nb/4_final/skins/<driver>_<part>.jpg"""
import json, os, sys
import numpy as np
from PIL import Image, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.environ.get('CAR_WORK', os.path.join(HERE, '..', '..', 'out', 'cars'))
def lab(c):
    c = np.where(c <= .04045, c/12.92, ((c+.055)/1.055)**2.4); x = c@np.array([[.4124, .2126, .0193], [.3576, .7152, .1192], [.1805, .0722, .9505]])/np.array([.9505, 1, 1.089])
    f = np.where(x > .008856, np.cbrt(x), 7.787*x+16/116); return np.stack([116*f[..., 1]-16, 500*(f[..., 0]-f[..., 1]), 200*(f[..., 1]-f[..., 2])], -1)
LW = np.array([.55, 1, 1])      # lightness matters less than hue: shading is not paint
def near(q, seeds, soft):
    """How much each pixel belongs to each seed colour."""
    d = np.stack([(((q-lab(np.array(s)))*LW)**2).sum(-1) for s in seeds], -1); e = np.exp(-(d-d.min(-1, keepdims=True))/(2*soft*soft)); return e/e.sum(-1, keepdims=True)
def bil(im, X, Y):
    h, w = im.shape[:2]; X = np.clip(X, 0, w-1.01); Y = np.clip(Y, 0, h-1.01); x = X.astype(int); y = Y.astype(int); a = (X-x)[:, None]; b = (Y-y)[:, None]
    return (im[y, x]*(1-a)+im[y, x+1]*a)*(1-b)+(im[y+1, x]*(1-a)+im[y+1, x+1]*a)*b
def layout(V, P, N, seeds, favour, rough, flat=()):
    """Which of the seed colours the original has at each point of the car."""
    car = json.load(open(V+'/car.json')); b = car['box']; sp = car['view_span']; mid = np.array([b[0]+b[3]/2, -(b[2]+b[5]/2), b[1]+b[4]/2])      # Blender axes
    px = 1024/sp; acc = np.zeros((len(P), len(seeds))); tot = np.full(len(P), 1e-6); Q = P-mid; lf = -np.abs(Q[:, 0])
    # side, then: column, row, how far the surface faces it
    for v, X, Y, w in (('left', 512-Q[:, 1]*px, 512-Q[:, 2]*px, np.abs(N[:, 0])), ('top', 512-Q[:, 1]*px, 512-Q[:, 0]*px, N[:, 2]), ('front', 512-Q[:, 0]*px, 512-Q[:, 2]*px, N[:, 1]), ('rear', 512+Q[:, 0]*px, 512-Q[:, 2]*px, -N[:, 1])):
        im = Image.open(V+'/%s.png' % v).convert('RGB'); a = np.asarray(im, float)/255; bg = np.abs(a-a[2, 2]).max(2) < .02
        m = near(lab(np.asarray(im.filter(ImageFilter.MedianFilter(5)), float)/255), seeds, 9)*np.array(favour); m[bg] = 0
        if v != 'top': m[..., list(flat)] = 0      # colours that are only highlights on the sides
        m = np.stack([np.asarray(Image.fromarray((m[..., i]*200).clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(rough)), float)/200 for i in range(len(seeds))], -1)
        w = np.clip(w, 0, 1)**4; acc += bil(m, X, Y)*w[:, None]; tot += w
    acc = acc+np.array([.02]+[0]*(len(seeds)-1)); p = (acc/acc.sum(1, keepdims=True))**6; return p/p.sum(1, keepdims=True)
def main():
    a = [x for x in sys.argv[1:] if not x.startswith('--')]; key = a[0]; L = json.load(open(HERE+'/liveries/%s.json' % key)); folder = L['folder']; F = ROOT+'/'+folder+'/build_nb/4_final'
    Z = np.load(F+'/paint.npz'); ok = Z['Body_ok']; t = Z['Body_t']; P = Z['Body_P']; N = Z['Body_N']; q = t[ok].astype(float); lq = lab(q); sz = int(len(t)**.5)
    if '--classes' in sys.argv:      # the colours the model has, to choose seeds from
        r = np.random.default_rng(1); s = lq[r.integers(0, len(lq), 20000)]*LW; c = s[r.integers(0, len(s), 8)]
        for _ in range(30): k = ((s[:, None]-c)**2).sum(2).argmin(1); c = np.array([s[k == i].mean(0) if (k == i).any() else c[i] for i in range(8)])
        k = ((lq*LW)[::5, None]-c); k = (k**2).sum(2).argmin(1)
        for i in range(8): print('%.0f%%' % ((k == i).mean()*100), q[::5][k == i].mean(0).round(2))
        return
    own = L['own']; cl = near(lq, [c['color'] for c in own], L.get('soft', 8)); paint = np.array([c.get('paint', 0) for c in own], float); lum = q.mean(1); tone = np.array([np.mean(c['color']) for c in own])
    is_paint = cl@paint; det = np.clip(lum/np.maximum(cl@tone, .02), .3, 1.9)      # the wear and shading of the paint, whatever its colour
    for x in L.get('keep', []): is_paint = is_paint*(1-np.all([(P[:, i] > x[2*i]) & (P[:, i] < x[2*i+1]) for i in range(3)], 0))
    os.makedirs(F+'/skins', exist_ok=True)
    for who, d in L['drivers'].items():
        if a[1:] and who not in a[1:]: continue
        cols = np.array(d['colors'], float)
        if 'map' in d: w = cl@np.eye(len(cols))[[m if m is not None else 0 for m in d['map']]]
        else: w = layout(ROOT+'/drivers/'+folder+'/'+who+'/1_game', P, N, d.get('seeds', d['colors']), d.get('favour', [1]*len(cols)), d.get('rough', 3), d.get('top_only', []))
        c = w@cols; new = c*(det**1.25)[:, None]+np.array(d.get('wear', [0, 0, 0]))*np.clip(det-1.4, 0, .5)[:, None]
        k = np.clip(is_paint*d.get('cover', 1.15), 0, 1)[:, None]*L.get('strength', .9); out = q*(1-k)*d.get('rest', 1)+new*k; full = t.copy(); full[ok] = np.clip(out, 0, 1)
        # spread past the edges of each patch, so no old colour shows along the seams
        im = full.reshape(sz, sz, 3); o2 = ok.reshape(sz, sz).copy()
        for _ in range(6):
            for s, ax in ((1, 0), (-1, 0), (1, 1), (-1, 1)): g = np.roll(o2, s, ax) & ~o2; im[g] = np.roll(im, s, ax)[g]; o2 |= g
        Image.fromarray((np.clip(im[::-1], 0, 1)*255+.5).astype(np.uint8)).save(F+'/skins/%s_Body.jpg' % who, quality=92)
        for n in ('WheelFront', 'WheelRear'):
            if 'rim' not in d: continue
            tw = Z[n+'_t'].astype(float); mk = Z[n+'_m']*Z[n+'_ok']; l = tw.mean(1); r = l[mk > .9]; z = int(len(tw)**.5); c = np.array(d['rim'], float)*.6*np.clip(l/max(np.median(r), .03), .3, 2)[:, None]
            Image.fromarray((np.clip(tw*(1-mk[:, None])+c*mk[:, None], 0, 1).reshape(z, z, 3)[::-1]*255+.5).astype(np.uint8)).save(F+'/skins/%s_%s.jpg' % (who, n), quality=92)
        print('painted', folder, who, flush=True)
main()
