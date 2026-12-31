"""Small deterministic tests for cut detection, constraints, orientation and masks."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import numpy as np
import cv2 as cv
import matte

def test_shape(h,w):
    im=np.zeros((h,w,3),np.uint8)
    m=np.zeros((h,w),np.uint8)
    cv.circle(m,(w//2,h//2),min(w,h)//4,255,-1)
    im[m>0]=(11,165,222)
    assert matte.loop_compatible(im,im)
    assert not matte.loop_compatible(im,255-im)
    a=matte.Anchor(im,m)
    assert np.array_equal(a.update(im,m)>127,m>127)
    z=np.zeros_like(m)
    assert not (a.update(255-im,z)>127).any()
    assert not matte.refine(im,z).any()
    # Keys must not move, cuts must not be cross-faded.
    seen={}
    def seal(keys,frame):
        matte.close_loop(frame,12,keys,lambda i:True,lambda i:m.copy(),seen.__setitem__)
    seal({0,11},lambda i:im)
    seal({0},lambda i:im if i==0 else 255-im)
    assert not seen
    seal({0,9},lambda i:im)
    assert set(seen)=={10,11}
    seen.clear()
    seal({2,11},lambda i:im)
    assert set(seen)=={0,1}
    print(w,h,'PASS')
for size in [(384,216),(117,237),(126,126)]:test_shape(*size)
