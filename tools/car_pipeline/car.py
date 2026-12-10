"""Rebuild an original Powerslide car as a modern model. See README.md.
  python car.py pickup [--from game|views|mesh|finish] [--only STAGE] [--steps 4|20] [--seed 42] [--build FOLDER]
  --source nanobanana (default): pictures cut from <car>/nanobanana/*sheet*, work in <car>/build_nb
  --source qwen: Qwen-Image-Edit-2511 repaints the original, work in <car>/build"""
import argparse,json,os,subprocess,sys,time,urllib.request,uuid
from PIL import Image,ImageChops
HERE=os.path.dirname(os.path.abspath(__file__)); REPO=os.path.dirname(os.path.dirname(HERE))
ROOT=os.environ.get('CAR_WORK',os.path.join(REPO,'out','cars')).replace(os.sep,'/')      # pictures and models: never in git
COMFY=os.environ.get('COMFY','http://127.0.0.1:8188')
GODOT=os.environ.get('GODOT','godot')
BLENDER=os.environ.get('BLENDER','blender')
VIEWS={'front':'straight-on front view','left':'exact left side view, side profile','rear':'straight-on rear view','top':'straight-down top view, the front of the vehicle pointing left','front34':'three-quarter front view','rear34':'three-quarter rear view from above'}
def http(path,data=None,ct='application/json'):
    return urllib.request.urlopen(urllib.request.Request(COMFY+path,data=data,headers={'Content-Type':ct} if data else {}),timeout=300).read()
def upload(p,name):
    b=uuid.uuid4().hex; d=open(p,'rb').read()
    body=('--%s\r\nContent-Disposition: form-data; name="image"; filename="%s"\r\nContent-Type: image/png\r\n\r\n'%(b,name)).encode()+d+('\r\n--%s\r\nContent-Disposition: form-data; name="overwrite"\r\n\r\ntrue\r\n--%s--\r\n'%(b,b)).encode()
    return json.loads(http('/upload/image',body,'multipart/form-data; boundary='+b))['name']
def workflow(name,**kw):
    s=open(os.path.join(HERE,'workflows',name+'_api.json')).read()
    for k,v in kw.items(): s=s.replace('"'+k+'"',json.dumps(v)).replace(k+'_',v+'_') if k=='PREFIX' else s.replace('"'+k+'"',json.dumps(v))
    return json.loads(s)
def run(g):
    pid=json.loads(http('/prompt',json.dumps({'prompt':g}).encode()))['prompt_id']; h={}
    while pid not in h: time.sleep(2); h=json.loads(http('/history/'+pid))
    h=h[pid]; ts={m[0]:m[1].get('timestamp') for m in h['status']['messages']}
    if h['status']['status_str']!='success': sys.exit('ComfyUI failed: '+str([m[1].get('exception_message') for m in h['status']['messages'] if 'error' in m[0]]))
    return h['outputs'],(ts['execution_success']-ts['execution_start'])/1000
def fetch(o,out):
    open(out,'wb').write(http('/view?filename=%s&subfolder=%s&type=output'%(o['filename'],o['subfolder'])))
def prompt(cfg,v):
    n=cfg.get('view_notes',{}).get(v,'')
    return ('Keep the exact camera angle, framing, vehicle outline and position of image 1 (%s). Make it a real photographed vehicle. Discard the blurry painted-on texture and repaint the whole body: %s. %s Soft studio light, plain light grey background.'%(VIEWS[v],cfg['look'],n)).replace('.  ','. ')
def game(cfg,B,a):
    """1: pictures and sizes of the original car, from the player's own install."""
    out=B+'/1_game'; os.makedirs(out,exist_ok=True); tmp=B+'/tmp_godot'; os.makedirs(tmp,exist_ok=True)
    # a throwaway copy of the remake's code, so the checkout is left alone
    tar=subprocess.run(['git','-C',REPO,'archive','HEAD'],capture_output=True,check=True).stdout
    subprocess.run(['tar','x','-C',tmp],input=tar,check=True)
    import shutil; shutil.copy(HERE+'/godot/refviews.gd',tmp+'/tools/refviews.gd')
    subprocess.run([GODOT,'--headless','--path',tmp,'--import'],capture_output=True,timeout=300)
    subprocess.run([GODOT,'--path',tmp,'--script','res://tools/refviews.gd','--','--car='+cfg['folder'],'--skin='+cfg['skin'],'--out='+out],check=True,capture_output=True,timeout=120)
    shutil.rmtree(tmp,ignore_errors=True)
def views(cfg,B,a):
    """2: Qwen-Image-Edit-2511 repaints each picture, then BiRefNet cuts it out."""
    out=B+'/2_views'; os.makedirs(out,exist_ok=True); log={}
    for v in a.views or VIEWS:
        im=Image.open(B+'/1_game/%s.png'%v).convert('RGB'); bg=im.getpixel((2,2))
        x0,y0,x1,y1=ImageChops.difference(im,Image.new('RGB',im.size,bg)).convert('L').point(lambda p:255*(p>12)).getbbox()
        s=int(max(x1-x0,y1-y0)*1.14); c=Image.new('RGB',(s,s),bg); c.paste(im.crop((x0,y0,x1,y1)),((s-x1+x0)//2,(s-y1+y0)//2)); p=out+'/%s_in.png'%v; c.resize((1024,1024),Image.LANCZOS).save(p)
        tag='ps_%s_%s'%(cfg['folder'].replace(' ','_'),v); t=prompt(cfg,v)
        g=workflow('qwen_edit_2511_%dstep'%a.steps,IMAGE=upload(p,tag+'.png'),PROMPT=t,PREFIX='powerslide/'+tag); g['8']['inputs']['seed']=a.seed
        o,sec=run(g); fetch(o['10']['images'][0],out+'/%s.png'%v)
        o,_=run(workflow('cutout',IMAGE=upload(out+'/%s.png'%v,tag+'_q.png'),PREFIX='powerslide/'+tag+'_cut')); fetch(o['6']['images'][0],out+'/%s_cut.png'%v)
        log[v]={'seed':a.seed,'steps':a.steps,'seconds':sec,'prompt':t}; print('view',v,sec,flush=True)
    json.dump(log,open(out+'/runs.json','w'),indent=1)
# where each view sits on a Nano Banana sheet (left, top, right, bottom as fractions); cars/<car>.json "sheet" overrides
SHEET={'front':(.015,.1,.27,.445),'left':(.275,.1,.725,.445),'rear':(.73,.1,.99,.445),'top':(.02,.51,.495,.925),'front34':(.505,.508,.995,.97)}
def sheet(cfg,B,a,cut=True):
    """2, instead of views: cut the views out of the car's Nano Banana sheet."""
    import glob
    out=B+'/2_views'; os.makedirs(out,exist_ok=True); fs=sorted(glob.glob(ROOT+'/'+cfg['folder']+'/nanobanana/*nanobanana3_sheet.*'),key=os.path.getmtime)
    if not fs: sys.exit('no sheet in '+cfg['folder']+'/nanobanana')
    im=Image.open(fs[-1]).convert('RGB'); W,H=im.size
    for x in cfg.get('sheet_blank',[(.8,.895,.96,.945)]):      # labels inside a view
        x=[int(q*z) for q,z in zip(x,(W,H,W,H))]; im.paste(im.crop((x[0],x[1]-4,x[2],x[1]-2)).resize((x[2]-x[0],x[3]-x[1])),x[:2])
    print('sheet',os.path.basename(fs[-1]),im.size,flush=True)
    for v,b in {**SHEET,'rear34':None,**cfg.get('sheet',{})}.items():
        # a full-frame picture of one view beats its crop from the sheet
        one=sorted(glob.glob(ROOT+'/'+cfg['folder']+'/nanobanana/*nanobanana3_'+{'left':'side'}.get(v,v)+'.*'))
        if one: c=Image.open(one[-1]).convert('RGB'); print(v,'from',os.path.basename(one[-1]),c.size,flush=True)
        elif b: c=im.crop((int(b[0]*W),int(b[1]*H),int(b[2]*W),int(b[3]*H)))
        else: continue
        n=max(c.size); sq=Image.new('RGB',(int(n*1.1),)*2,c.getpixel((2,2))); sq.paste(c,((sq.width-c.width)//2,(sq.height-c.height)//2)); sq.resize((1024,1024),Image.LANCZOS).save(out+'/%s.png'%v)
        if not cut: continue
        tag='ps_%s_%s_nb'%(cfg['folder'].replace(' ','_'),v); o,_=run(workflow('cutout',IMAGE=upload(out+'/%s.png'%v,tag+'.png'),PREFIX='powerslide/'+tag)); fetch(o['6']['images'][0],out+'/%s_cut.png'%v)
def mesh(cfg,B,a):
    """3: TRELLIS.2 makes a model from the 3/4 front picture and one from the 3/4 rear."""
    out=B+'/3_mesh'; os.makedirs(out,exist_ok=True)
    for v in a.meshes or [v for v in ('front34','rear34') if os.path.exists(B+'/2_views/%s.png'%v)]:
        tag='ps_%s_%s_m'%(cfg['folder'].replace(' ','_'),v); o,sec=run(workflow('trellis2',IMAGE=upload(B+'/2_views/%s.png'%v,tag+'.png'),PREFIX='powerslide/'+tag))
        fetch(o['322']['3d'][0],out+'/%s.glb'%v); print('mesh',v,sec,flush=True)
    if cfg.get('detail') and not a.meshes: detail(cfg,B)
def detail(cfg,B):
    """3b: one part of the car, modelled by itself from a close-up, so it comes out sharp (cfg "detail")."""
    from PIL import ImageDraw
    d=cfg['detail']; im=Image.open(ROOT+'/'+cfg['folder']+'/'+d['picture']).convert('RGB'); m=Image.new('L',im.size,0); ImageDraw.Draw(m).polygon([tuple(p) for p in d['polygon']],fill=255)
    b=m.getbbox(); c=Image.new('RGB',im.size,(235,235,235)); c.paste(im,(0,0),m); c=c.crop(b); n=max(c.size); sq=Image.new('RGB',(int(n*1.15),)*2,(235,235,235)); sq.paste(c,((sq.width-c.width)//2,(sq.height-c.height)//2))
    sq.resize((1024,1024),Image.LANCZOS).save(B+'/2_views/detail.png'); tag='ps_%s_detail'%cfg['folder'].replace(' ','_')
    o,sec=run(workflow('trellis2',IMAGE=upload(B+'/2_views/detail.png',tag+'.png'),PREFIX='powerslide/'+tag)); fetch(o['322']['3d'][0],B+'/3_mesh/detail.glb'); print('mesh detail',sec,flush=True)
def finish(cfg,B,a):
    """4: Blender joins, splits the wheels off, shrinks, paints and exports."""
    os.makedirs(B+'/4_final',exist_ok=True)
    json.dump(cfg,open(B+'/settings.json','w'),indent=1)
    r=subprocess.run([BLENDER,'-b','--factory-startup','--python-exit-code','1','--python',HERE+'/blender/finish.py','--',B+'/settings.json',B],capture_output=True,text=True)
    open(B+'/4_final/blender.log','w').write(r.stdout+r.stderr); print('\n'.join(l for l in r.stdout.splitlines() if l.startswith('>>')))
    if r.returncode: sys.exit(r.stderr[-2500:]+r.stdout[-800:])
    n=('front34','rear34','left','right34','front','rear'); s=Image.new('RGB',(3000,1400))
    for i,v in enumerate(n): s.paste(Image.open(B+'/4_final/preview_%s.png'%v).convert('RGB'),(i%3*1000,i//3*700))
    s.save(B+'/4_final/preview.png')
if __name__=='__main__':
    S={'game':game,'views':views,'sheet':sheet,'mesh':mesh,'finish':finish}
    p=argparse.ArgumentParser(); p.add_argument('car'); p.add_argument('--from',dest='start',choices=S); p.add_argument('--only',choices=S); p.add_argument('--steps',type=int,default=4,choices=(4,20)); p.add_argument('--source',choices=('qwen','nanobanana'),default='nanobanana'); p.add_argument('--build',help='work in this folder instead of <car>/build'); p.add_argument('--seed',type=int,default=42); p.add_argument('--views',nargs='*'); p.add_argument('--meshes',nargs='*'); a=p.parse_args()
    cfg=json.load(open(HERE+'/cars/%s.json'%a.car)); nb=a.source=='nanobanana'; own=cfg.pop('nanobanana',{})
    if nb: cfg={k:v for k,v in cfg.items() if not k.startswith(('graft','paint_from'))}|own
    B=os.path.abspath(a.build).replace(os.sep,'/') if a.build else ROOT+'/'+cfg['folder']+('/build_nb' if nb else '/build'); os.makedirs(B,exist_ok=True)
    names=[n for n in S if n!=('views' if nb else 'sheet')]; todo=[a.only] if a.only else names[names.index(a.start) if a.start else 0:]
    for n in todo: t=time.time(); S[n](cfg,B,a); print('%s done in %.0f s'%(n,time.time()-t),flush=True)
