"""Refine a prompted matte using image edges and motion, independent of subject."""
import cv2 as cv
import numpy as np


def scaled_box(mask, padding=.18):
    h,w=mask.shape
    x,y,a,b=cv.boundingRect(mask)
    if not a or not b:return None
    dx=max(15,round(a*padding));dy=max(15,round(b*padding))
    left=max(0,x-dx);top=max(0,y-dy)
    right=min(w,x+a+dx);bottom=min(h,y+b+dy)
    if (right-left)*(bottom-top)>.86*h*w:return None
    return left,top,right,bottom


def overlap(a,b):
    common=cv.countNonZero(cv.bitwise_and(a,b))
    return common/max(1,cv.countNonZero(cv.bitwise_or(a,b)))


def smoothstep(x):
    t=np.clip(x,0.,1.)
    return t*t*(3.-2.*t)


def clean(mask):
    # Only remove isolated specks. Do not select only the largest component.
    threshold=max(3,round(mask.size/110000))
    n,labels,stats,_=cv.connectedComponentsWithStats(mask,connectivity=8)
    sizes=stats[:,cv.CC_STAT_AREA]
    sizes[0]=0
    return mask*(sizes>=threshold)[labels]


def refine(image,alpha,radius=7):
    """Project uncertain edge pixels onto local foreground/background colours."""
    h,w=alpha.shape
    box=scaled_box(alpha,.04)
    x,y,r,b=box or (0,0,w,h)
    region=np.s_[y:b,x:r]
    a=alpha[region].astype('float32')/255
    col=cv.split(image[region])
    def avg(v):return cv.blur(v,(radius*2+1,)*2)
    fg=smoothstep((a-.55)/.4)
    bg=smoothstep((.45-a)/.4)
    pf,pb=avg(fg),avg(bg)
    f_inv=1/np.maximum(.001,pf)
    b_inv=1/np.maximum(.001,pb)
    power=np.zeros_like(a)
    numerator=np.zeros_like(a)
    residual=np.zeros_like(a)
    for channel in col:
        F=avg(channel*fg)*f_inv
        B=avg(channel*bg)*b_inv
        axis=F-B
        delta=channel-B
        power+=axis*axis
        numerator+=delta*axis
        residual+=delta*delta
    projected=np.clip(numerator/(power+1.),0.,1.)
    err=np.maximum(0,residual-projected*(2*numerator-projected*power))
    trust=power/(power+600+err*2)*np.minimum(1,np.minimum(pf,pb)*12)
    support=cv.GaussianBlur(a,(0,0),min(2.4,radius*.25))
    trust*=np.minimum(1,np.minimum(support,1-support)*13)
    a=a+(.89*trust)*(projected-a)
    out=alpha.copy()
    out[region]=np.rint(smoothstep((cv.GaussianBlur(a,(3,3),.58)-.12)/.76)*255).astype('uint8')
    return out


class Anchor:
    """Map each frame to the same key instead of chaining resampled edges."""
    def __init__(self,image,mask):
        self.mask=mask
        h,w=mask.shape
        self.box=scaled_box(mask,.16) or (0,0,w,h)
        x,y,r,b=self.box
        self.roi=np.s_[y:b,x:r]
        self.image=image[self.roi].copy()
        self.gray=cv.cvtColor(self.image,cv.COLOR_BGR2GRAY)
        self.flow=cv.DISOpticalFlow_create(cv.DISOPTICAL_FLOW_PRESET_MEDIUM)
        self.flow.setFinestScale(1)
        self.size=(r-x,b-y)
        s=min(1.,800/max(self.size))
        self.small=tuple(max(24,round(v*s)) for v in self.size)
        self.reference=cv.resize(self.gray,self.small,interpolation=cv.INTER_AREA)
        self.previous=None

    def align(self,image):
        current=image[self.roi]
        gray=cv.cvtColor(current,cv.COLOR_BGR2GRAY)
        low=cv.resize(gray,self.small,interpolation=cv.INTER_AREA)
        field=self.flow.calc(low,self.reference,None)
        dx,dy=cv.split(cv.resize(field,self.size))
        dx*=self.size[0]/self.small[0]
        dy*=self.size[1]/self.small[1]
        dx+=np.arange(self.size[0],dtype=np.float32)
        dy+=np.arange(self.size[1],dtype=np.float32)[:,None]
        warped=cv.remap(self.mask[self.roi],dx,dy,cv.INTER_LINEAR,borderMode=cv.BORDER_REPLICATE)
        rgb=cv.remap(self.image,dx,dy,cv.INTER_LINEAR,borderMode=cv.BORDER_REPLICATE)
        diff=cv.cvtColor(cv.absdiff(current,rgb),cv.COLOR_BGR2GRAY)
        return warped,diff

    def update(self,image,tracked):
        # If the subject moved out of the key's neighbourhood or disappeared,
        # trust video segmentation, never paint the old subject back in.
        raw=(tracked>127).astype(np.uint8)
        confidence=smoothstep((overlap(raw,(self.mask>127).astype(np.uint8))-.35)/.48)
        mix=tracked.copy()
        if confidence>0:
            anchor,err=self.align(image)
            weight=confidence*(1-smoothstep((cv.blur(err.astype('float32'),(5,5))-6)/30))
            roi=mix[self.roi]
            roi[:]=np.rint(roi+(anchor.astype('float32')-roi)*weight)
        if self.previous is not None:
            old,prior=self.previous
            diff=cv.cvtColor(cv.absdiff(old,image[self.roi]),cv.COLOR_BGR2GRAY)
            same=1-smoothstep((cv.blur(diff.astype('float32'),(5,5))-2)/13)
            current=mix[self.roi]
            current[:]=np.rint(current+(prior.astype('float32')-current)*(.42*same))
        self.previous=image[self.roi].copy(),mix[self.roi].copy()
        return refine(image,mix)


def loop_compatible(first,last):
    # Reject cuts: closing an unrelated scene produces a ghost silhouette.
    a,b=[cv.resize(im,(192,108),interpolation=cv.INTER_AREA) for im in (first,last)]
    d=cv.cvtColor(cv.absdiff(a,b),cv.COLOR_BGR2GRAY)
    return d.mean()<13 and (d>35).mean()<.10


def close_loop(frame, count, keys, available, load, store):
    """Align the free end with its neighbour across a verified loop seam."""
    last=count-1
    if count<4 or not (available(0) and available(last)):return
    if 0 in keys and last in keys:return
    first,end=frame(0),frame(last)
    if not loop_compatible(first,end):return
    # Keep authored keys fixed. Work away from the seam with decreasing weight.
    reverse=last in keys
    ref=load(last if reverse else 0)
    anchor=Anchor(end if reverse else first,ref)
    length=min(10,count//3)
    for n in range(length):
        i=n if reverse else last-n
        if i in keys or not available(i):break
        current=load(i)
        if overlap((ref>127).astype('uint8'),(current>127).astype('uint8'))<.52:break
        warped,error=anchor.align(frame(i))
        w=smoothstep(1-n/length)*(1-smoothstep((cv.blur(error.astype('float32'),(5,5))-4)/25))
        v=current[anchor.roi]
        v[:]=np.rint(v+(warped.astype('float32')-v)*w)
        store(i,current)
