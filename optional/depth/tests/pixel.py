from pathlib import Path
import sys
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import worker
s=worker.Session.__new__(worker.Session)
s.w,s.h=1920,1080
a=np.zeros((s.h,s.w),np.uint8)
for x,y in [(0,0),(1919,1079),(916,518)]:
    p=dict(tool='paint',diameter=1,xy=[(x+.5)/s.w,(y+.5)/s.h])
    s.edits(0,None,[p],a)
    assert a[y,x]==255 and np.count_nonzero(a)==1
    s.edits(0,None,[dict(p,tool='erase')],a)
    assert not a.any()
p=dict(tool='paint',diameter=1,xy=[.5,.5,970.5/1920,.5])
s.edits(0,None,[p],a)
assert a[540,960:971].min()==255 and np.count_nonzero(a)==11
a[:]=0
s.edits(0,None,[dict(p,xy=[1,1],diameter=5)],a)
assert a[-1,-1] and not a[-1,-4]
s.edits(0,None,[dict(tool='paint',radius=.01,xy=[.2,.3])],a)
assert a[324,384]==255
print('PASS: corners, click, erase, line, clipping and old strokes')
