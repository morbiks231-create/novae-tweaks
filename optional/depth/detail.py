"""Propagate only the selected correction, preserving the original matte elsewhere."""
import cv2 as cv
import numpy as np


def color_pick(image,p):
    """Fixed sample in Lab. Restrict connectivity to the swept brush footprint."""
    h,w=image.shape[:2]
    xy=np.clip(np.floor(np.array(p['xy']).reshape(-1,2)*[w,h]),0,[w-1,h-1]).astype('int32')
    sx,sy=p.get('seed',xy[0])
    wand=p['tool']=='wand'
    if wand:x,y,r,b=0,0,w,h
    else:
        radius=max(0,min(120,int(p.get('diameter',25))//2))
        left,top,a,bh=cv.boundingRect(xy)
        x,y=max(0,left-radius),max(0,top-radius)
        r,b=min(w,left+a+radius),min(h,top+bh+radius)
    roi=np.s_[y:b,x:r]
    lab=cv.cvtColor(image[roi],cv.COLOR_BGR2LAB)
    sample=lab[sy-y,sx-x].copy()
    tolerance=max(1,min(100,p.get('tolerance',24)))
    # OpenCV encodes L* as [0,255] and offsets a* and b* by 128.
    dist=np.zeros(lab.shape[:2],np.float32)
    for channel,scale in enumerate((100/255,1,1)):
        delta=(lab[:,:,channel].astype(np.float32)-float(sample[channel]))*scale
        dist+=delta*delta
    accepted=(dist<=tolerance*tolerance).astype(np.uint8)
    footprint=None
    if not wand:
        footprint=np.zeros_like(accepted)
        line=xy-np.array([x,y],np.int32)
        cv.polylines(footprint,[line],False,255,radius*2 or 1)
        cv.circle(footprint,tuple(line[0]),radius,255,-1)
        accepted &= footprint
    cv.floodFill(accepted,None,(int(sx-x),int(sy-y)),2,flags=8)
    selected=cv.compare(accepted,2,cv.CMP_EQ)
    return roi,selected,footprint


def lasso(image,p):
    """Fit foreground and background colors inside and around a freehand loop."""
    h,w=image.shape[:2]
    xy=np.clip(np.floor(np.array(p['xy']).reshape(-1,2)*[w,h]),0,[w-1,h-1]).astype('int32')
    x,y,a,b=cv.boundingRect(xy)
    if len(xy)<3 or a<3 or b<3:raise ValueError('Обведите область замкнутой петлёй')
    pad=max(10,min(90,max(a,b)//4))
    x0,y0=max(0,x-pad),max(0,y-pad)
    roi=np.s_[y0:y+b+pad,x0:x+a+pad]
    crop=image[roi]
    shape=np.zeros(crop.shape[:2],np.uint8)
    cv.fillPoly(shape,[xy-np.array([x0,y0],np.int32)],255)
    scale=min(1.,900/max(crop.shape[:2]))
    small=cv.resize(crop,None,fx=scale,fy=scale,interpolation=cv.INTER_AREA)
    label=cv.resize(shape,small.shape[:2][::-1],interpolation=cv.INTER_NEAREST)
    label[label>0]=cv.GC_PR_FGD
    if min(np.count_nonzero(label),np.count_nonzero(label==0))<6:
        raise ValueError('Оставьте вокруг детали немного фона')
    cv.setRNGSeed(11)
    cv.grabCut(small,label,None,None,None,3,cv.GC_INIT_WITH_MASK)
    selected=cv.resize((label&1)*255,shape.shape[::-1],interpolation=cv.INTER_LINEAR)
    selected=cv.bitwise_and(selected,shape)
    if not selected.any():raise ValueError('Нет контрастной детали. Попробуйте умную кисть')
    return roi,selected,shape


def background_pixels(image,base,roi,footprint,p):
    """Only erase colors supported by actual nearby background samples."""
    h,w=base.shape
    ys,xs=roi
    pad=min(75,max(18,p.get('diameter',25)))
    x,y=max(0,xs.start-pad),max(0,ys.start-pad)
    outer=np.s_[y:ys.stop+pad,x:xs.stop+pad]
    inner=np.s_[ys.start-y:ys.stop-y,xs.start-x:xs.stop-x]
    bg=(base[outer]<12).astype('uint8')
    # Ignore mixed edge pixels when collecting background colors.
    bg=cv.erode(bg,np.ones((3,3),np.uint8))
    if not bg.any():return np.zeros_like(footprint)
    colors=cv.cvtColor(image[outer],cv.COLOR_BGR2LAB)
    sx,sy=np.clip(np.floor(np.array(p['xy'][:2])*[w,h]),0,[w-1,h-1]).astype(int)
    sx,sy=p.get('seed',(sx,sy))
    seed=colors[sy-y,sx-x].astype('float32')
    distance,indices=cv.distanceTransformWithLabels(1-bg,cv.DIST_L2,5,labelType=cv.DIST_LABEL_PIXEL)
    samples=np.empty((indices.max()+1,3),np.uint8)
    samples[indices[bg>0]]=colors[bg>0]
    nearby=samples[indices[inner]]
    lab=colors[inner].astype('float32')
    def diff(other):
        d=lab-other
        d[:,:,0]*=100/255
        return np.sqrt(np.sum(d*d,axis=2))
    match=diff(nearby)
    separation=diff(seed)-match
    coverage=np.clip((18-match)/8,0,1)*np.clip((separation-7)/9,0,1)
    coverage[distance[inner]>pad]=0
    return (footprint*coverage).astype('uint8')


def correction(session,i,cmd):
    marks=cmd['marks']
    if cmd.get('clean') and not cmd['erase'] and any(p['tool'] in ('lasso','smart') for p in marks):
        base=session.previous(i)
        h,w=base.shape
        def anchor(p):
            if p['tool']!='smart':return p
            x,y=np.clip(np.floor(np.array(p['xy'][:2])*[w,h]),0,[w-1,h-1]).astype(int)
            radius=min(7,p.get('diameter',25)//2)
            if not radius or base[y,x]>=200:return p
            # A click on a mixed edge pixel samples the nearest reliable
            # foreground inside the brush. The wand always samples exactly.
            l,t=max(0,x-radius),max(0,y-radius)
            rows,cols=np.where(base[t:y+radius+1,l:x+radius+1]>=240)
            if not rows.size:return p
            d=(cols+l-x)**2+(rows+t-y)**2
            j=d.argmin()
            if d[j]>radius**2:return p
            return dict(p,seed=(cols[j]+l,rows[j]+t))
        marks=[anchor(p) for p in marks]
        alpha=selection(session,i,marks)
        # A second plane removes the previously selected background only
        # inside the brush. Keep both planes aligned during tracking.
        clear=np.zeros_like(alpha)
        for p in marks:
            if p['tool']=='lasso':
                roi,_,shape=lasso(session.frame(i),p)
                cv.max(clear[roi],shape,dst=clear[roi])
            elif p['tool']=='smart':
                roi,_,shape=color_pick(session.frame(i),p)
                bg=background_pixels(session.frame(i),base,roi,shape,p)
                cv.max(clear[roi],bg,dst=clear[roi])
        if clear.any():
            clear[alpha>0]=0
            return cv.merge([alpha,clear])
        return alpha
    return selection(session,i,marks)


def selection(session,i,actions):
    image=session.frame(i)
    h,w=image.shape[:2]
    region=np.zeros((h,w),np.uint8)
    prompts=[a for a in actions if a['tool'] in ('box','add','sub')]
    if prompts:
        if not any(a['tool'] in ('box','add') for a in prompts):
            raise ValueError('Сначала обведите деталь или поставьте точку внутри неё')
        box=next((a for a in reversed(prompts) if a['tool']=='box'),None)
        points=np.array((box or prompts[0])['xy']).reshape(-1,2)*[w,h]
        lo,hi=points.min(0),points.max(0)
        pad=np.maximum(48,(hi-lo)*.55) if box else np.array([w,h])*.14
        x,y=np.maximum(0,lo-pad).astype(int)
        r,b=np.minimum([w,h],hi+pad).astype(int)
        key=(i,x,y,r,b)
        local=[dict(p,xy=((np.array(p['xy']).reshape(-1,2)*[w,h]-[x,y])/[r-x,b-y]).flatten().tolist()) for p in prompts]
        part=session.predict(key,image[y:b,x:r],local)
        if box:
            # A local box must never replace the whole subject.
            a,c=np.maximum(0,lo-[x,y]-3).astype(int)
            d,e=np.minimum([r-x,b-y],hi-[x,y]+4).astype(int)
            region[y+c:y+e,x+a:x+d]=part[c:e,a:d]
        else:region[y:b,x:r]=part
    return session.edits(i,image,[p for p in actions if p['tool'] in ('paint','erase','smart','wand','lasso')],region)


class Follow:
    def __init__(self,image,mask):
        h,w=mask.shape[:2]
        x,y,a,b=cv.boundingRect(mask if mask.ndim==2 else mask.max(2))
        if not a:raise ValueError('Обведите деталь или закрасьте её кистью')
        pad=max(20,round(.16*max(a,b)))
        self.x,self.y=max(0,x-pad),max(0,y-pad)
        self.w,self.h=min(w,x+a+pad)-self.x,min(h,y+b+pad)-self.y
        rect=np.s_[self.y:self.y+self.h,self.x:self.x+self.w]
        self.alpha=mask[rect].copy()
        self.gray=cv.cvtColor(image[rect],cv.COLOR_BGR2GRAY)
        self.scale=min(1.,420/max(self.w,self.h))
        self.small=cv.resize(self.gray,None,fx=self.scale,fy=self.scale,interpolation=cv.INTER_AREA)
        self.flow=cv.DISOpticalFlow_create(cv.DISOPTICAL_FLOW_PRESET_MEDIUM)
        self.cols=np.arange(self.w,dtype=np.float32)
        self.rows=np.arange(self.h,dtype=np.float32)[:,None]

    def project(self,image,prior):
        h,w=image.shape[:2]
        x,y=prior
        # Identical local texture: do not introduce a subpixel shift on a static stroke.
        local=cv.cvtColor(image[y:y+self.h,x:x+self.w],cv.COLOR_BGR2GRAY)
        if cv.norm(local,self.gray,cv.NORM_INF)<=2:
            return self.alpha,prior
        pad=max(32,max(self.w,self.h)//3)
        l,t=max(0,x-pad),max(0,y-pad)
        search=image[t:y+self.h+pad,l:x+self.w+pad]
        gray=cv.cvtColor(search,cv.COLOR_BGR2GRAY)
        target=cv.resize(gray,None,fx=self.scale,fy=self.scale,interpolation=cv.INTER_AREA)
        scores=cv.matchTemplate(target,self.small,cv.TM_CCOEFF_NORMED)
        _,score,_,(u,v)=cv.minMaxLoc(scores)
        if score<.42:return None,prior
        x=min(w-self.w,l+round(u/self.scale))
        y=min(h-self.h,t+round(v/self.scale))
        local=gray[y-t:y-t+self.h,x-l:x-l+self.w]
        warped=self.alpha
        if min(self.small.shape)>=16:
            field=self.flow.calc(cv.resize(local,self.small.shape[::-1]),self.small,None)
            field=cv.resize(field,(self.w,self.h))/self.scale
            mx,my=self.cols+field[:,:,0],self.rows+field[:,:,1]
            warped=cv.remap(self.alpha,mx,my,cv.INTER_LINEAR)
            diff=cv.absdiff(local,cv.remap(self.gray,mx,my,cv.INTER_LINEAR))
            # Suppress occlusions and large appearance changes.
            confidence=cv.convertScaleAbs(np.clip((90.-cv.blur(diff,(5,5)))*5,0,255))
            warped=np.minimum(warped,confidence if warped.ndim==2 else confidence[:,:,None])
        return warped,(x,y)


def merge(base,patch,origin,erase):
    x,y=origin
    h,w=patch.shape[:2]
    roi=base[y:y+h,x:x+w]
    if patch.ndim==3:
        cv.min(roi,255-patch[:,:,1],dst=roi)
        patch=patch[:,:,0]
    if erase:cv.min(roi,255-patch,dst=roi)
    else:cv.max(roi,patch,dst=roi)
    return base
