from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import worker,detail
import cv2 as cv,numpy as np
s=worker.Session.__new__(worker.Session)
h,w=100,160
s.h,s.w=h,w
im=np.full((h,w,3),[229,243,250],np.uint8)
im[42:56,6:140]=[35,110,205]
im[44:48,35:60]=[40,132,211]
im[65:69,20:140]=im[50,10]
s.frame=lambda i:im
for tool in ('wand','smart'):
    p=dict(tool=tool,xy=[.12,.5,.75,.5],diameter=49,tolerance=25)
    a=s.edits(0,im,[p],np.zeros((h,w),np.uint8))
    assert a[45,41]==255 and not a[:42].any() and not a[56:].any()
    assert not s.edits(0,im,[dict(p,subtract=True)],a).any()
prior=np.zeros((h,w),np.uint8)
prior[32:57,:]=255
s.previous=lambda i:prior
cmd=dict(marks=[p],erase=False,clean=True)
m=detail.correction(s,0,cmd)
base=detail.merge(np.full((h,w),255,np.uint8),m,(0,0),False)
assert base[45,41]==255 and base[34,41]==0 and base[4,41]==255
patch,pos=detail.Follow(im,m).project(im,(0,0))
assert patch.ndim==3
print('PASS: tone, connectivity, subtract, two-plane cleanup and motion')
roi,cut,shape=detail.lasso(im,dict(tool='lasso',xy=[.01,.31,.94,.33,.94,.62,.01,.62]))
a=np.zeros_like(prior);a[roi]=cut
assert a[48,42] and not a[33,40] and not a[66,40]
print('PASS: closed freehand selection excludes light background')
