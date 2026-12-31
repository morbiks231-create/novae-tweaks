"""Private regression tests for restartable drafts, local transfers and forced rebuilds."""
import tempfile, os, shutil, sys
from pathlib import Path
import cv2 as cv
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))

with tempfile.TemporaryDirectory() as temp:
    root=Path(temp).resolve()
    os.environ['DEPTH_HOME']=str(root)
    import worker
    worker.send=lambda **kw:None
    worker.TMP.mkdir()
    worker.DATA.mkdir()
    path=root/'static.avi'
    video=cv.VideoWriter(str(path), cv.VideoWriter_fourcc(*'MJPG'),15,(320,160))
    image=np.random.default_rng(42).integers(50,235,(160,320,3),dtype='uint8')
    for _ in range(13):video.write(image)
    video.release()
    s=worker.Session(str(path))
    opts=dict(s.opts,precise=False)
    def mark(i,x,y=70,tool='paint',diameter=1,single=False):
        return dict(tool=tool,xy=[(x+.5)/320,(y+.5)/160],i=i,diameter=diameter,single=single)
    original=[mark(i,150,diameter=35) for i in [2,10]]
    s.build(original,opts)
    assert not s.dest.exists()
    savedraft=s.draft
    shutil.rmtree(s.folder)
    s=worker.Session(str(path))
    assert s.drafts.recover()['draft'] and s.last_actions==original and s.draft==savedraft
    s.save(opts)
    assert not s.drafts.index.exists()
    s=worker.Session(str(path))
    old=s.dest.read_bytes()
    base=[s.previous(j) for j in range(s.n)]
    def fail(*args):raise AssertionError('unexpected full inference')
    s.walk=s.precise=s.predict=fail
    edits=original+[mark(6,250),mark(6,150,tool='erase'),mark(7,79,single=True)]
    s.build(edits,opts)
    for j in range(s.n):
        want=base[j].copy()
        if 2<j<10:
            want[70,250]=255
            want[70,150]=0
        if j==7:want[70,79]=255
        assert np.array_equal(s.previous(j),want),j
    # Failed checkpoint cannot replace or unlink the last verified draft.
    checkpoint=s.drafts.index.read_bytes()
    orig_replace=os.replace
    def fail_index(src,dst):
        if dst==s.drafts.index:raise OSError("simulated write error")
        orig_replace(src,dst)
    os.replace=fail_index
    try:
        try:s.build(edits+[mark(0,11,single=True)],opts)
        except OSError:pass
        else:raise AssertionError('Missing write error')
    finally:os.replace=orig_replace
    assert s.drafts.index.read_bytes()==checkpoint
    s=worker.Session(str(path))
    assert s.drafts.recover()['draft'] and s.last_actions==edits
    corr=dict(marks=[mark(0,34)],erase=False,fixed=True,radius=13)
    s.follow(0,corr,opts)
    s=worker.Session(str(path))
    assert s.drafts.recover()['draft'] and all(s.previous(j)[70,34]==255 for j in range(13))
    assert s.dest.read_bytes()==old
    # Full pass ignores cached mattes, including a previous detail correction.
    calls=[]
    walk=s.walk
    def count(*args):
        calls.append(args[:3])
        yield from walk(*args)
    s.walk=count
    s.build(original,opts,full=True)
    assert calls and all(s.previous(j)[70,34]==0 for j in range(13))
    assert s.dest.read_bytes()==old
    s.drafts.discard()
    assert not worker.Session(str(path)).drafts.recover()
    print('PASS: full, recovery before first apply, scoped paint + erase, one frame, failure, follow, force, discard')
