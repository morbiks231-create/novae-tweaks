"""One mark on the middle frame, track both ways, unchanged pixels elsewhere."""
import tempfile,sys,os
from pathlib import Path
import cv2 as cv,numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
with tempfile.TemporaryDirectory() as temp:
    root=Path(temp)
    os.environ['DEPTH_HOME']=temp
    import worker
    worker.send=lambda **kw:None
    for d in (worker.TMP,worker.DATA):d.mkdir()
    path=root/'moving.avi'
    video=cv.VideoWriter(str(path),cv.VideoWriter_fourcc(*'MJPG'),15,(320,160))
    patch=np.random.default_rng(42).integers(50,235,(30,30,3),dtype='uint8')
    for i in range(31):
        a=np.zeros((160,320,3),np.uint8)
        x=60+i*6
        a[65:95,x-15:x+15]=patch
        video.write(a)
    video.release()
    s=worker.Session(str(path))
    opts=dict(s.opts,media=[dict(url=path.as_uri(),start=1,end=2)])
    s.save(opts)
    s=worker.Session(str(path))
    assert s.opts['media']==opts['media']
    mark=dict(tool='paint',diameter=17,xy=[150/320,80/160])
    _,missed=s.follow(15,dict(radius=31,erase=False,marks=[mark]),opts)
    assert not missed,missed
    for i in range(31):
        a=s.previous(i)
        assert a[80,60+i*6]>128 and np.count_nonzero(a[:55])==0,i
    s.follow(15,dict(radius=0,erase=True,marks=[mark]),opts)
    assert s.previous(15)[80,150]==0 and s.previous(14)[80,144]>128
    print('PASS: media-only, motion both ways, single erase')
