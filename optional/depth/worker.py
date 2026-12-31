"""One local editor session. Normal wallpaper playback never starts Python."""
import hashlib, json, os, shutil, struct, subprocess, sys, tempfile, uuid, zlib, fcntl
from pathlib import Path
import cv2 as cv
import numpy as np
import matte, detail, patches
from drafts import Drafts
from versions import History
from concurrent.futures import ThreadPoolExecutor

cv.setNumThreads(3)
ROOT = Path(os.environ.get('DEPTH_HOME', Path.home()/'.local/share/novae-depth'))
DATA, TMP = ROOT/'data', ROOT/'tmp'
SAM = ROOT/'sam'
WEIGHTS = SAM/'small.pt'
HAS_SAM = (SAM/'ready').is_file() and WEIGHTS.is_file() and (SAM/'sam2').is_dir()
DEFAULTS = dict(precise=False,enabled=True, strength=100, feather=1, margin=0, targets=['clock','visualiser'],instances={},media=[],fx={})
LIMIT = 12_000_000_000

def send(**msg):
    print(json.dumps(msg, ensure_ascii=False), flush=True)

def space():
    def size(path, flag):
        return int(subprocess.check_output(['du',flag,path]).split()[0])
    used=max(size(ROOT,'-sb'),size(ROOT,'-sB1'))
    cache=ROOT/'cuda-cache'
    if HAS_SAM and (SAM/'ready').read_text().strip()=='cu130':
        used+=max(0,536870912-(size(cache,'-sb') if cache.exists() else 0))
    return min(LIMIT-used-160_000_000,shutil.disk_usage(ROOT).free-300_000_000)

def check_room(n):
    if n < 0:
        raise ValueError('Не хватает места после очистки. Активные, закреплённые и резервные маски сохранены.')

def pack(a):
    return struct.pack('>I',a.size)+zlib.compress(a.tobytes(),3)

def read(meta,folder,i):
    a,b=meta['offsets'][i:i+2]
    with (folder/meta['pack']).open('rb') as f:
        f.seek(a+4)
        return np.frombuffer(zlib.decompress(f.read(b-a-4)),np.uint8).reshape(meta['height'],meta['width']).copy()

def video_info(path,cap):
    if not cap.isOpened(): raise ValueError('Не удалось прочитать обои')
    fps=cap.get(cv.CAP_PROP_FPS) or 30
    n=max(1,round(cap.get(cv.CAP_PROP_FRAME_COUNT)))
    if n>100000: raise ValueError('Ролик длиннее 100 000 кадров')
    if n==1 and path.suffix.lower() not in ['.mp4','.webm','.mov','.mkv','.avi','.m4v']:
        return [0]
    cmd=['ffprobe','-v','error','-select_streams','v:0','-show_entries','packet=pts_time','-of','csv=p=0',str(path)]
    out=subprocess.check_output(cmd,text=True,timeout=60)
    times=sorted(round(float(v.split(',')[0])*1e6) for v in out.splitlines() if v and v[0] in '-0123456789')
    if not times or len(times)>100000: raise ValueError('Нет доступных кадров')
    return [t-times[0] for t in times]

class Session:
    def __init__(self,path):
        self.path=Path(path)
        st=self.path.stat()
        self.key=hashlib.sha256(path.encode()).hexdigest()
        self.dest=DATA/(self.key+'.json')
        self.folder=Path(tempfile.mkdtemp(dir=TMP))
        self.cap=cv.VideoCapture(path)
        self.times=video_info(self.path,self.cap)
        self.current=-1
        self.n=len(self.times)
        raw=self.frame(0,False)
        h,w=raw.shape[:2]
        s=min(1.,1920/max(h,w), (2073600/(w*h))**.5)
        if os.environ.get("DEPTH_NATIVE")=="1" and max(w,h)<=3840 and w*h<=8294400:s=1.
        self.w,self.h=max(1,round(w*s)),max(1,round(h*s))
        self.ident=dict(path=path,mtime=st.st_mtime_ns//1000000,size=st.st_size,width=self.w,height=self.h,times=self.times)
        self.sizes=[(self.w,self.h)]
        if max(w,h)<=3840 and w*h<=8294400:self.sizes.append((w,h))
        self.saved=None
        if self.dest.exists():
            obj=json.loads(self.dest.read_text())
            if (obj.get('width'),obj.get('height')) in self.sizes:
                self.w,self.h=obj['width'],obj['height']
                self.ident.update(width=self.w,height=self.h)
            if all(obj.get(k)==v for k,v in self.ident.items()) and (DATA/obj['pack']).exists():
                self.saved=obj
        self.draft=None
        self.device=None
        self.backend=""
        self.sam_video=None
        self.model=None
        self.embedded=-1
        self.rev=0
        self.history=History(self,ROOT,DEFAULTS,space,read)
        self.drafts=Drafts(self, ROOT)
        self.baseline=(self.saved or {}).get('actions',[])
        self.opts={k:(self.saved or {}).get(k,v) for k,v in DEFAULTS.items()}
        if HAS_SAM and not self.saved and self.n>1 and os.environ.get("DEPTH_CUDA_READY")=="1":
            self.opts["precise"]=True
        self.last_actions=self.baseline
        self.flow=cv.DISOpticalFlow_create(cv.DISOPTICAL_FLOW_PRESET_MEDIUM)
        factor=min(1,840/max(self.w,self.h))
        self.small=(max(16,round(self.w*factor)),max(16,round(self.h*factor)))
        self.x,self.y=np.meshgrid(np.arange(self.small[0],dtype=np.float32),np.arange(self.small[1],dtype=np.float32))

    def frame(self,i,resize=True):
        if self.current!=i:
            if i!=self.current+1:self.cap.set(cv.CAP_PROP_POS_FRAMES,i)
            ok,im=self.cap.read()
            if not ok: raise ValueError(f'Ошибка декодирования кадра {i+1}')
            self.image=im
            self.current=i
        if not resize or self.image.shape[:2]==(self.h,self.w):return self.image
        return cv.resize(self.image,(self.w,self.h),interpolation=cv.INTER_AREA)

    def select_device(self):
        if not HAS_SAM:
            raise ValueError('Для рамки и точек установите SAM 2.1. Без модели используйте умную кисть или лассо.')
        if self.device is not None:
            return
        import torch
        torch.set_num_threads(5)
        self.device='cpu'
        if os.environ.get('DEPTH_DEVICE')!='cpu' and torch.cuda.is_available():
            try:
                # The driver may be present even when other apps occupy all VRAM.
                if torch.cuda.mem_get_info()[0] >= 1_500_000_000:
                    self.device='cuda'
            except RuntimeError:
                pass
        self.report_device()

    def report_device(self):
        import torch
        label=torch.cuda.get_device_name(0) if self.device=='cuda' else 'CPU'
        self.backend=label.replace('NVIDIA GeForce ', '')
        send(backend=self.backend,status='SAM 2 · '+self.backend)

    def use_cpu(self):
        import torch, gc
        self.model=None
        self.embedded=-1
        self.sam_video=None
        self.device='cpu'
        gc.collect()
        torch.cuda.empty_cache()
        self.report_device()

    def gpu_failure(self,e):
        import torch
        return self.device=='cuda' and (isinstance(e,torch.cuda.OutOfMemoryError) or
            any(k in str(e).lower() for k in ('cuda','cublas','cudnn','nvidia','out of memory')))

    def precision(self):
        from contextlib import nullcontext
        import torch
        if self.device=='cuda' and torch.cuda.is_bf16_supported():
            return torch.autocast('cuda',dtype=torch.bfloat16)
        return nullcontext()

    def predict(self,i,im,points):
        self.select_device()
        try:
            return self._predict(i,im,points)
        except RuntimeError as err:
            if not self.gpu_failure(err):raise
        self.use_cpu()
        return self._predict(i,im,points)

    def _predict(self,i,im,points):
        if self.model is None:
            send(status='Загрузка SAM 2.1…')
            from sam2.build_sam import build_sam2
            from sam2.sam2_image_predictor import SAM2ImagePredictor
            net=build_sam2('configs/sam2.1/sam2.1_hiera_s.yaml',str(WEIGHTS),device=self.device)
            self.model=SAM2ImagePredictor(net)
        if self.embedded!=i:
            send(status='Выделяю объект…')
            with self.precision():
                self.model.set_image(im[:,:,::-1].copy())
            self.embedded=i
        boxes=[p for p in points if p['tool']=='box']
        dots=[p for p in points if p['tool']!='box']
        box=None
        if boxes:
            corners=np.array(boxes[-1]['xy']).reshape(2,2)*[im.shape[1],im.shape[0]]
            box=np.r_[corners.min(axis=0),corners.max(axis=0)].astype(np.float32)
        xy=np.array([p['xy'][:2] for p in dots])*[im.shape[1],im.shape[0]] if dots else None
        labels=np.array([int(p['tool']=='add') for p in dots]) if dots else None
        multi=not boxes and len(dots)==1
        with self.precision():
            masks,scores,_=self.model.predict(point_coords=xy,point_labels=labels,box=box,multimask_output=multi)
        if multi:
            area=masks.mean(axis=(1,2))
            order=np.argsort(area - (area>.92))[::-1]
            choice=order[int(dots[0].get('variant',0))%3]
        else:choice=scores.argmax()
        mask=masks[choice].astype(np.uint8)*255
        # A second pass on the prompt region increases sampling density without
        # inventing extra user points. Reject a crop that changes object identity.
        bounds=matte.scaled_box(mask,.13)
        if bounds:
            x,y,r,b=bounds
            local_box=None if box is None else box-[x,y,x,y]
            local_xy=None if xy is None else xy-[x,y]
            inside=local_xy is None or ((local_xy>=0)&(local_xy<[r-x,b-y])).all()
            valid=local_box is None or (min(local_box[:2])>=0 and local_box[2]<=r-x and local_box[3]<=b-y)
            if inside and valid:
                self.embedded=-1
                with self.precision():
                    self.model.set_image(im[y:b,x:r,::-1].copy())
                    detail,_,_=self.model.predict(point_coords=local_xy,point_labels=labels,
                                                  box=local_box,multimask_output=False)
                candidate=detail[0].astype(np.uint8)*255
                roi=mask[y:b,x:r]
                if matte.overlap(roi,candidate)>.74:
                    roi[:]=cv.addWeighted(roi,.37,candidate,.63,0)
        return matte.refine(im,matte.clean(mask),14)

    def edits(self,i,im,actions,a):
        prompts=[p for p in actions if p['tool'] in ('add','sub','box')]
        if prompts:
            if not any(p['tool'] in ('add','box') for p in prompts):raise ValueError('Сначала поставьте точку на объекте')
            a=self.predict(i,im,prompts)
        for p in actions:
            if p['tool'] in ('smart','wand','lasso'):
                roi,selected,_=(detail.lasso if p['tool']=='lasso' else detail.color_pick)(im,p)
                if p.get('subtract'):cv.min(a[roi],255-selected,dst=a[roi])
                else:cv.max(a[roi],selected,dst=a[roi])
                continue
            if p['tool'] not in ('paint','erase'):continue
            val=255 if p['tool']=='paint' else 0
            if 'diameter' in p:
                diameter=max(1,min(121,int(p['diameter'])))
                size=np.array([self.w,self.h])
                xy=np.floor(np.array(p['xy']).reshape(-1,2)*size).astype('int32')
                xy=np.clip(xy,0,size-1).astype('int32')
                # A single click and a dragged line use the same integer mask grid.
                if diameter==1:
                    cv.polylines(a,[xy],False,val,1,cv.LINE_8)
                    a[xy[:,1],xy[:,0]]=val
                else:
                    x,y,w,h=cv.boundingRect(xy)
                    pad=diameter//2+1
                    x0=max(0,x-pad); y0=max(0,y-pad)
                    tile=a[y0:y+h+pad,x0:x+w+pad]
                    line=np.zeros_like(tile)
                    local=xy-np.array([x0,y0],dtype=np.int32)
                    cv.polylines(line,[local],False,255,1,cv.LINE_8)
                    line[local[:,1],local[:,0]]=255
                    disk=cv.getStructuringElement(cv.MORPH_ELLIPSE,(diameter,diameter))
                    tile[cv.dilate(line,disk)>0]=val
                continue
            # Existing versions stored a radius relative to the frame width.
            r=max(1,round(p['radius']*self.w))
            xy=np.rint(np.array(p['xy']).reshape(-1,2)*[self.w,self.h]).astype('int32')
            cv.polylines(a,[xy],False,val,r*2,cv.LINE_AA)
            for q in (xy[0],xy[-1]):cv.circle(a,q,r,val,-1,cv.LINE_AA)
        return a

    def previous(self,i):
        if self.draft:return read(self.draft,self.folder,i)
        if self.saved:return read(self.saved,DATA,i)
        return np.zeros((self.h,self.w),np.uint8)

    def show(self,i,edits,correction=None,cut=False,**extra):
        actions=edits
        im=self.frame(i)
        a=self.previous(i)
        if actions!=self.last_actions:
            items=[p for p in actions if p['i']==i]
            if actions[:len(self.last_actions)]==self.last_actions:
                items=[p for p in actions[len(self.last_actions):] if p['i']==i]
                if any(p['tool'] in ('add','sub','box') for p in items):
                    items=[p for p in actions if p['i']==i]
            elif self.saved:a=read(self.saved,DATA,i)
            else:a[:]=0
            a=self.edits(i,im,items,a)
        if correction and correction['marks']:
            mask=detail.correction(self,i,correction)
            detail.merge(a,mask,(0,0),correction['erase'])
        self.rev+=1
        name=self.folder/f'view{self.rev%3}'
        color=np.zeros((self.h,self.w,4),np.uint8)
        color[:,:,:3]=im if cut else (233,201,40)
        color[:,:,3]=a
        if not cv.imwrite(str(name)+'-frame.png',im,[cv.IMWRITE_PNG_COMPRESSION,1]) or not cv.imwrite(str(name)+'.png',color):
            raise ValueError('Ошибка записи предпросмотра')
        send(view=name.as_uri(),i=i,cut=cut,ready=True,**extra)

    def gray(self,i):
        return cv.cvtColor(cv.resize(self.frame(i),self.small,interpolation=cv.INTER_AREA),cv.COLOR_BGR2GRAY)

    def walk(self,start,end,step,seed):
        # Warp from the original key, composing coordinates instead of blurring
        # the previous frame's mask on every step.
        prev=self.gray(start)
        x,y=self.x.copy(),self.y.copy()
        for i in range(start+step,end,step):
            cur=self.gray(i)
            f=self.flow.calc(cur,prev,None)
            u,v=self.x+f[:,:,0],self.y+f[:,:,1]
            x=cv.remap(x,u,v,cv.INTER_LINEAR,borderMode=cv.BORDER_REPLICATE)
            y=cv.remap(y,u,v,cv.INTER_LINEAR,borderMode=cv.BORDER_REPLICATE)
            dx=cv.resize(x-self.x,(self.w,self.h))*self.w/self.small[0]
            dy=cv.resize(y-self.y,(self.w,self.h))*self.h/self.small[1]
            dx+=np.arange(self.w,dtype=np.float32)
            dy+=np.arange(self.h,dtype=np.float32)[:,None]
            a=cv.remap(seed,dx,dy,cv.INTER_LINEAR,borderMode=cv.BORDER_REPLICATE)
            yield i,a
            prev=cur

    def precise(self,start,end,step,seed):
        # If VRAM runs out, retry only the unprocessed tail on the CPU.
        if not range(start+step,end,step):return
        self.select_device()
        try:
            for i,mask in self._track(start,end,step,seed):
                start,seed=i,mask
                yield i,mask
            return
        except RuntimeError as err:
            if not self.gpu_failure(err):raise
        self.use_cpu()
        yield from self._track(start,end,step,seed)

    def _track(self,start,end,step,seed):
        # Bound CPU memory and scratch space by keeping one short segment.
        indexes=range(start+step,end,step)
        if not indexes:return
        if self.sam_video is None:
            from sam2.build_sam import build_sam2_video_predictor
            send(status='Подготовка SAM 2 для видео…')
            self.sam_video=build_sam2_video_predictor('configs/sam2.1/sam2.1_hiera_s.yaml',
                    str(WEIGHTS),device=self.device,apply_postprocessing=False)
        last=start
        segment=8 if self.w*self.h>3000000 else 20
        for offset in range(0,len(indexes),segment):
            group=[last,*indexes[offset:offset+segment]]
            with tempfile.TemporaryDirectory(dir=self.folder) as temp:
                images={}
                for n,i in sorted(enumerate(group),key=lambda pair:pair[1]):
                    images[n]=self.frame(i)
                    if not cv.imwrite(str(Path(temp)/f'{n:04}.jpg'),images[n],[cv.IMWRITE_JPEG_QUALITY,96]):
                        raise ValueError('Не удалось подготовить видеокадры')
                with self.precision():
                    state=self.sam_video.init_state(temp,offload_video_to_cpu=True,offload_state_to_cpu=self.device=='cpu')
                    self.sam_video.add_new_mask(state,0,1,seed>127)
                    for n,ids,logits in self.sam_video.propagate_in_video(state):
                        if not n:continue
                        seed=np.clip(127.5+logits[0,0].float().cpu().numpy()*45,0,255).astype('uint8')
                        self.tracked_image=images.pop(n)
                        yield group[n],seed
                last=group[-1]
                del state

    def base_pack(self):
        return (self.draft, self.folder) if self.draft else (self.saved,DATA)

    def update_regions(self, actions, opts, groups, fixed):
        meta, folder = self.base_pack()
        scratch = None
        missed = set()
        try:
            for (i,single),items,semantic in groups:
                seed = patches.edit_seed(self,i,items,semantic,read(meta,folder,i))
                if not seed.any():
                    continue
                lo,hi = patches.bounds(i,self.n,0 if single else -1,actions)
                meta,skips = patches.apply(self,meta,folder,i,seed,lo,hi,fixed,False,pack,send)
                if scratch:
                    scratch.unlink()
                folder = self.folder
                scratch = folder/meta['pack']
                missed.update(skips)
            if scratch is None:
                # The keyframe can be unchanged even when its prompts have changed.
                name=uuid.uuid4().hex+'.bin'
                os.link(folder/meta['pack'],self.folder/name)
                meta=dict(meta,pack=name)
                scratch=self.folder/name
            result=self.drafts.commit(dict(meta,**opts,actions=actions),sorted(missed))
            scratch=None
            self.skipped=sorted(missed)
            return result
        finally:
            if scratch:
                scratch.unlink(missing_ok=True)

    def build(self,actions,opts,full=False,fixed=False):
        self.skipped=[]
        base=self.draft or self.saved
        if base and not full and (self.last_actions or base.get('detailEdits')):
            if opts['precise']!=base.get('precise',False):
                raise ValueError('Для смены алгоритма выберите «Пересчитать всё».')
            groups=list(patches.changed_groups(self.last_actions,actions))
            return self.update_regions(actions,opts,groups,fixed)
        if not HAS_SAM: opts=dict(opts,precise=False)
        keys=sorted({p['i'] for p in actions if not p.get('single')})
        if not keys:
            raise ValueError('Выберите персонажа на опорном кадре')
        parts=self.folder/'parts'
        parts.mkdir(exist_ok=True)
        for p in parts.glob('*.z'):p.unlink()
        room=self.history.reserve()
        check_room(room)
        # Recheck on pressure, not on every frame. The available budget
        # includes data already staged under tmp, including unfinished packs.
        recheck=room>=self.history.threshold
        def consume(cost):
            nonlocal room,recheck
            if room<cost or (recheck and room-cost<self.history.threshold):
                room=self.history.reserve(cost)
                recheck=room-cost>=self.history.threshold
            room-=cost
            check_room(room)
        count=0
        def put(i,a,replace=False):
            nonlocal room,count
            data=pack(a)
            if replace:room+=(parts/f'{i}.z').stat().st_size+4096
            consume(len(data)+4096)
            (parts/f'{i}.z').write_bytes(data)
            if replace:return
            count+=1
            if opts['precise'] or count%4==0 or count==1:send(progress=count,total=self.n,status=('SAM 2 · '+self.backend if opts['precise'] else 'Быстрый перенос'))
        for j,k in enumerate(keys):
            left=keys[j-1] if j else -1
            right=keys[j+1] if j+1<len(keys) else self.n
            a=self.edits(k,self.frame(k),[p for p in actions if p['i']==k and not p.get('single')],
                         np.zeros((self.h,self.w),np.uint8))
            if not a.any():raise ValueError('Пустое выделение. Добавьте точку на персонаже')
            # Apply the same edge pass on both sides of the key; otherwise
            # even two identical input frames can have visibly different edges.
            painted=any(p['i']==k and p['tool'] in ('paint','erase','smart','wand','lasso') for p in actions)
            put(k,matte.refine(self.frame(k),a) if not painted else a)
            for side,neighbor in [(-1,left),(1,right)]:
                stop=neighbor
                if 0<=neighbor<self.n:
                    stop=(k+neighbor)//2+(1 if side>0 else 0)
                track=self.precise if opts["precise"] else self.walk
                if not range(k+side,stop,side):continue
                anchor=matte.Anchor(self.frame(k),a)
                # One pending frame: overlap GPU inference with CPU edge work
                # without sharing the decoder, reordering frames or growing RAM.
                with ThreadPoolExecutor(max_workers=1) as pool:
                    pending=None
                    for i,b in track(k,stop,side,a):
                        image=self.tracked_image if opts['precise'] else self.frame(i)
                        if pending is not None:put(prev_i,pending.result())
                        pending=pool.submit(anchor.update,image,b)
                        prev_i=i
                    if pending is not None:put(prev_i,pending.result())
                self.tracked_image=None
        single={p['i'] for p in actions if p.get('single')}
        def piece_at(i):return parts/f'{i}.z'
        def load(i):
            data=piece_at(i).read_bytes()
            return np.frombuffer(zlib.decompress(data[4:]),np.uint8).reshape(self.h,self.w).copy()
        matte.close_loop(self.frame,self.n,set(keys)|single,lambda i:piece_at(i).exists(),load,
                         lambda i,a:put(i,a,replace=True))
        name=uuid.uuid4().hex+'.bin'
        offsets=[0]
        with (self.folder/name).open('wb') as out:
            for i in range(self.n):
                piece=parts/f'{i}.z'
                if piece.exists():
                    data=piece.read_bytes()
                    piece.unlink()
                    room+=len(data)
                else:raise ValueError(f"Не рассчитан кадр {i+1}")
                if i in single:
                    a=np.frombuffer(zlib.decompress(data[4:]),np.uint8).reshape(self.h,self.w).copy()
                    data=pack(self.edits(i,self.frame(i),[p for p in actions if p['i']==i and p.get('single')],a))
                consume(len(data))
                out.write(data)
                offsets.append(out.tell())
        meta=dict(self.ident,**opts,actions=actions,offsets=offsets,pack=name)
        return self.drafts.commit(meta)

    def follow(self,i,correction,opts):
        meta,folder=self.base_pack()
        if not meta:raise ValueError('Сначала подготовьте маску')
        seed=detail.correction(self,i,correction)
        lo,hi=patches.bounds(i,self.n,correction['radius'],self.last_actions)
        updated,missed=patches.apply(self,meta,folder,i,seed,lo,hi,
                                    correction.get('fixed',False),correction['erase'],pack,send)
        updated.update(opts)
        updated['detailEdits']=True
        try:
            return self.drafts.commit(updated,sorted(missed)),sorted(missed)
        except Exception:
            (self.folder/updated['pack']).unlink(missing_ok=True)
            raise

    def save(self,opts):
        meta=self.draft or self.saved
        if not meta and opts.get('media'):
            # No subject yet. Keep the same timing and history as masked layers.
            blank=pack(np.zeros((self.h,self.w),np.uint8))
            required=self.n*len(blank)
            check_room(self.history.reserve(required)-required)
            name=uuid.uuid4().hex+'.bin'
            with (self.folder/name).open('wb') as out:
                for _ in self.times:out.write(blank)
            self.draft=meta=dict(self.ident,actions=[],pack=name,offsets=[i*len(blank) for i in range(self.n+1)])
        if not meta:raise ValueError('Сначала обработайте обои')
        final=dict(meta,**opts)
        if not final.get('fx'):final.pop('fx',None)
        if not final.get('media'):final.pop('media',None)
        if not final.get('instances'):final.pop('instances',None)
        self.history.publish(final,self.folder if self.draft else DATA)
        self.drafts.discard()
        send(saved=True,ready=True,status='Сохранено')

def main():
    for d in (DATA,TMP):d.mkdir(parents=True,exist_ok=True)
    lock=(ROOT/'session.lock').open('w')
    try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    except BlockingIOError:raise ValueError('Редактор уже открыт на другом экране')
    for d in TMP.glob('tmp*'):
        if d.is_dir():shutil.rmtree(d)
    s=Session(sys.argv[1])
    try:
        restored=s.drafts.recover()
        s.show(0,s.last_actions,total=s.n,stamps=s.times,options=s.opts,actions=s.last_actions,
               existing=bool(s.saved),modelAvailable=HAS_SAM,**restored)
        for line in sys.stdin:
            try:
                cmd=json.loads(line)
                i=cmd.get('i',0)
                actions=cmd.get('actions',[])
                opts={k:cmd.get('options',{}).get(k,v) for k,v in DEFAULTS.items()}
                if cmd['op']=='build':
                    draft=s.build(actions,opts,cmd.get('full') is True,cmd.get('fixed') is True)
                    skipped={'missed':s.skipped} if s.skipped else {}
                    s.show(i,actions,draft=draft,removed=s.history.removed,status='Черновик сохранён',**skipped)
                elif cmd['op']=='show':s.show(i,actions,cmd.get('correction'),cmd.get('cut',False))
                elif cmd['op']=='follow':
                    draft,missed=s.follow(i,cmd['correction'],opts)
                    s.show(i,actions,draft=draft,missed=missed,status='Черновик сохранён')
                elif cmd['op']=='save':s.save(opts)
                elif cmd['op']=='history':send(**s.history.catalog())
                elif cmd['op']=='annotate':send(**s.history.annotate(cmd['key'],cmd['field'],cmd['value']))
                elif cmd['op']=='compare':send(**s.history.compare(cmd['left'],cmd['right'],i))
                elif cmd['op']=='restore':
                    result=s.history.restore(cmd['right'])
                    s.drafts.discard()
                    send(**result)
                elif cmd['op']=='forget':send(**s.history.forget(cmd['right']))
                elif cmd['op']=='delete':
                    result=s.history.deactivate()
                    s.drafts.discard()
                    send(**result)
                elif cmd['op']=='reset':
                    s.drafts.discard()
                    if s.draft:
                        (s.folder/s.draft['pack']).unlink(missing_ok=True)
                    s.draft=None;s.last_actions=s.baseline
                    s.opts={k:(s.saved or {}).get(k,v) for k,v in DEFAULTS.items()}
                    s.show(i,s.baseline,reset=True,options=s.opts,actions=s.baseline,existing=bool(s.saved))
            except Exception as e:
                send(error=str(e)[:250],ready=True)
    finally:shutil.rmtree(s.folder,ignore_errors=True)

if __name__=='__main__':
    try:main()
    except Exception as e:send(error=str(e)[:250],fatal=True)
