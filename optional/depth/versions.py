"""Per-source immutable snapshots. Only small manifests change for style edits."""
import hashlib
import json
import os
import shutil
import struct
import tempfile
import zlib
from datetime import datetime
from pathlib import Path
import cv2 as cv
import numpy as np


def identity(meta):
    return hashlib.sha256(json.dumps(meta,sort_keys=True,separators=(',',':')).encode()).hexdigest()


def validate(meta,folder,source,full=False):
    if 'sizes' in source and (meta.get('width'),meta.get('height')) not in source['sizes']:
        raise ValueError('Разрешение не соответствует исходнику')
    if any(meta.get(k)!=v for k,v in source.items() if k!='sizes'):
        raise ValueError('Версия относится к другому файлу')
    name=meta['pack']
    if not name.endswith('.bin') or Path(name).name!=name:
        raise ValueError('Некорректный файл маски')
    path=folder/name
    offsets=meta['offsets']
    if (path.is_symlink() or not path.is_file() or len(offsets)!=len(source['times'])+1
        or offsets[0]!=0 or offsets[-1]!=path.stat().st_size
        or any(not 4<b-a<=5000000 for a,b in zip(offsets,offsets[1:]))):
        raise ValueError('Версия маски повреждена')
    if full:
        pixels=meta['width']*meta['height']
        with path.open('rb') as f:
            for a,b in zip(offsets,offsets[1:]):
                buf=f.read(b-a)
                dec=zlib.decompressobj()
                if (buf[:4]!=struct.pack('>I',pixels) or len(dec.decompress(buf[4:],pixels+1))!=pixels
                    or not dec.eof or dec.unused_data):
                    raise ValueError('Не удалось прочитать все кадры версии')
    return path


def snapshot(dest,meta,folder,stamp,space):
    target=dest/identity(meta)
    if target.exists():
        if json.loads((target/'mask.json').read_text())!=meta or not (target/meta['pack']).is_file():
            raise ValueError('Не удалось проверить существующую версию')
        return
    blob=json.dumps(meta,ensure_ascii=False).encode()
    if space()<len(blob)+16384:
        raise ValueError('Лимит 12 ГБ. Освободите место в истории масок.')
    dest.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest,prefix='.pending-') as name:
        tmp=Path(name)
        os.link(folder/meta['pack'],tmp/meta['pack'])
        manifest=tmp/'mask.json'
        manifest.write_bytes(blob)
        os.utime(manifest,(stamp,stamp))
        tmp.rename(target)


class History:
    def __init__(self,session,root,defaults,space,read):
        self.s=session
        self.root=root
        self.folder=root/'history'/session.key
        self.defaults=defaults
        self.space=space
        self.read=read
        self.entries={}

        self.threshold=100_000_000
        self.removed=0

    # Notes follow a snapshot's content, even after it becomes current again.
    # Never modify the manifests read by the playback plugin or backup tools.
    def note_path(self,meta):
        key=hashlib.sha256(meta['path'].encode()).hexdigest()
        return self.root/'labels'/key/(identity(meta)+'.json')

    def note(self,meta):
        path=self.note_path(meta)
        if path.is_symlink():return {'name':'','pinned':True}
        if not path.exists():return {'name':'','pinned':False}
        try:
            value=json.loads(path.read_text())
            if isinstance(value,dict) and isinstance(value.get('name'),str) and type(value.get('pinned')) is bool:
                return value
        except (ValueError,OSError):
            pass
        # Invalid metadata must never make a favorite eligible for cleanup.
        return {'name':'','pinned':True}

    def annotate(self,key,field,value):
        meta,folder,kind=self.get(key)
        if kind=='draft':raise ValueError('Сначала примените черновик')
        if field=='name' and isinstance(value,str):
            value=' '.join(value.split())
            if len(value)>60:raise ValueError('Название длиннее 60 символов')
        elif field!='pinned' or type(value) is not bool:
            raise ValueError('Неизвестный параметр версии')
        note=self.note(meta)
        note[field]=value
        file=self.note_path(meta)
        file.parent.mkdir(parents=True,exist_ok=True)
        if not note['name'] and not note['pinned']:
            file.unlink(missing_ok=True)
        else:
            temp=self.s.folder/'label.tmp'
            temp.write_text(json.dumps(note,ensure_ascii=False))
            os.replace(temp,file)
        return self.catalog()

    def candidates(self,protected):
        # The editor owns the global session lock. Unknown or damaged manifests
        # are not candidates. An unreadable active/backup index blocks eviction.
        protected=set(protected)
        for folder in ('data','backups'):
            for path in (self.root/folder).rglob('?'*64+'.json'):
                try:
                    record=json.loads(path.read_text())
                    if not isinstance(record,dict) or 'pack' not in record:return []
                    protected.add(identity(record))
                except (ValueError,OSError):return []
        result=[]
        base=self.root/'history'
        if base.is_symlink():return []
        for f in base.glob('*/*/mask.json'):
            folder=f.parent
            if any(p.is_symlink() for p in (f,folder,folder.parent)):continue
            try:
                meta=json.loads(f.read_text())
                fp=identity(meta)
                if fp in protected or fp!=folder.name:continue
                if folder.parent.name!=hashlib.sha256(meta['path'].encode()).hexdigest():continue
                if self.note(meta)['pinned']:continue
                pack=validate(meta,folder,{'times':meta['times']})
                if set(folder.iterdir())!={f,pack}:continue
                result.append((f.stat().st_mtime_ns,folder,meta))
            except (OSError,ValueError,TypeError,IndexError,KeyError):continue
        return sorted(result,key=lambda item:(item[0],str(item[1])))

    def remove_archive(self,folder,meta):
        if self.note(meta)['pinned']:
            raise ValueError('Сначала открепите версию')
        if folder.parent.parent!=self.root/'history' or folder.name!=identity(meta):
            raise ValueError('Неверная запись истории')
        # Detach the snapshot atomically. Its pack may have other links.
        tmp=self.s.folder/('removed-'+folder.name)
        os.replace(folder,tmp)
        (tmp/'mask.json').unlink()
        (tmp/meta['pack']).unlink()
        tmp.rmdir()
        self.note_path(meta).unlink(missing_ok=True)

    def reserve(self,needed=0,protect=()):
        free=self.space()
        if free>=needed+self.threshold:return free
        if free>=shutil.disk_usage(self.root).free-300_000_000:return free
        pool=self.candidates(protect)
        if not pool:return free
        # Estimate savings conservatively. A shared pack only counts when its
        # last link is removed. Never discard an archive for an impossible write.
        links={}
        planned=[]
        gain=0
        for _,folder,meta in pool:
            st=(folder/meta['pack']).stat()
            inode=st.st_dev,st.st_ino
            links[inode]=links.get(inode,st.st_nlink)-1
            if not links[inode]:gain+=st.st_size
            gain+=(folder/'mask.json').stat().st_size
            planned.append((folder,meta))
            if free+gain>=needed+self.threshold:break
        if free+gain<needed:return free
        for folder,meta in planned:
            self.remove_archive(folder,meta)
        self.removed+=len(planned)
        return self.space()

    def source(self):
        src=self.s.ident.copy()
        if hasattr(self.s,'sizes'):
            src.pop('width')
            src.pop('height')
            src['sizes']=self.s.sizes
        return src

    def catalog(self):
        s=self.s
        self.entries={}
        rows=[]
        seen=set()
        def add(kind,meta,folder,stamp):
            path=validate(meta,folder,self.source())
            fingerprint=identity(meta)
            if fingerprint in seen:return
            seen.add(fingerprint)
            key=kind if kind in ('current','draft') else fingerprint
            self.entries[key]=(meta,folder,kind)
            rows.append(dict(key=key,kind=kind,stamp=stamp,width=meta["width"],height=meta["height"],pack=meta["pack"],**self.note(meta),
                manifest=str(folder/({"backup":s.dest.name,"draft":meta["pack"]+".json","version":"mask.json"}.get(kind,s.dest.name))) if kind!="current" else "",
                date=datetime.fromtimestamp(stamp).strftime('%d.%m.%Y  %H:%M:%S'),
                mb=round(path.stat().st_size/1e6,2),shared=path.stat().st_nlink>1,
                options={k:meta.get(k,v) for k,v in self.defaults.items()}))
        if s.saved:add('current',s.saved,s.dest.parent,s.dest.stat().st_mtime)
        if s.draft:add('draft',s.draft,s.folder,(s.folder/s.draft['pack']).stat().st_mtime)
        for kind,paths in [('backup',(self.root/'backups').glob('*/'+s.dest.name)),
                           ('version',self.folder.glob('*/mask.json'))]:
            for manifest in paths:
                try:
                    meta=json.loads(manifest.read_text())
                    if kind=='version' and manifest.parent.name!=identity(meta):continue
                    add(kind,meta,manifest.parent,manifest.stat().st_mtime)
                except (ValueError,KeyError,OSError,TypeError,IndexError):
                    continue
        rows.sort(key=lambda r:(r['kind'] not in ('current','draft'),not r['pinned'],-r['stamp']))
        return dict(versions=rows,room=max(0,self.space()),removed=self.removed,ready=True)

    def archive(self):
        s=self.s
        if not s.saved:return
        # A standalone backup already has a permanent copy, even after rollback.
        for f in (self.root/'backups').glob('*/'+s.dest.name):
            try:
                meta=json.loads(f.read_text())
                if meta==s.saved and validate(meta,f.parent,s.ident,True):return
            except (OSError,ValueError,KeyError,zlib.error):continue
        snapshot(self.folder,s.saved,s.dest.parent,s.dest.stat().st_mtime,self.space)

    def get(self,key):
        if key not in self.entries:raise ValueError('Обновите список версий')
        return self.entries[key]

    def forget(self,key):
        meta,folder,kind=self.get(key)
        if kind!='version' or folder!=self.folder/identity(meta):
            raise ValueError('Эту версию нельзя удалить')
        self.remove_archive(folder,meta)
        return self.catalog()

    def compare(self,left,right,i):
        s=self.s
        if not 0<=i<s.n:raise ValueError('Кадр вне диапазона')
        im=s.frame(i,False)
        s.rev+=1
        prefix=s.folder/f'compare{s.rev%2}'
        for suffix,key in [('a',left),('b',right)]:
            meta,folder,_=self.get(key)
            alpha=self.read(meta,folder,i)
            # Show the raw cutout on a plain background, even for disabled effects.
            size=(meta['width'],meta['height'])
            frame=im if im.shape[:2]==alpha.shape else cv.resize(im,size,interpolation=cv.INTER_AREA)
            cut=cv.cvtColor(frame,cv.COLOR_BGR2BGRA)
            cut[:,:,3]=alpha
            if not cv.imwrite(str(prefix)+suffix+'.png',cut,[cv.IMWRITE_PNG_COMPRESSION,1]):
                raise ValueError('Не удалось записать предпросмотр')
        return dict(pair=prefix.as_uri(),i=i,ready=True)

    def publish(self,meta,folder):
        s=self.s
        st=s.path.stat()
        if st.st_size!=meta['size'] or st.st_mtime_ns//1000000!=meta['mtime']:
            raise ValueError('Обои изменились. Откройте редактор заново.')
        if s.saved and (not s.dest.exists() or json.loads(s.dest.read_text())!=s.saved):
            raise ValueError('Маска уже изменена. Откройте редактор заново.')
        if not s.saved and s.dest.exists():
            raise ValueError('По этому пути уже есть маска другого файла.')
        path=validate(meta,folder,self.source(),True)
        if s.saved==meta:return
        blob=json.dumps(meta,ensure_ascii=False).encode()
        required=len(blob)+32768+(len(json.dumps(s.saved).encode()) if s.saved else 0)
        if self.reserve(required,{identity(meta)})<required:
            raise ValueError('Лимит 12 ГБ. Не хватает места после очистки. Проверьте закреплённые версии.')
        self.archive()
        target=s.dest.parent/meta['pack']
        if target.exists() and not target.samefile(path):
            with target.open('rb') as current, path.open('rb') as incoming:
                if hashlib.file_digest(current,'sha256').digest()!=hashlib.file_digest(incoming,'sha256').digest():
                    raise ValueError('Конфликт имён масок')
        temp=s.folder/'publish.json'
        temp.write_bytes(blob)
        linked=False
        try:
            if not target.exists():
                os.link(path,target)
                linked=True
            os.replace(temp,s.dest)
        except Exception:
            if linked:target.unlink(missing_ok=True)
            raise
        if s.saved and s.saved['pack']!=meta['pack']:
            (s.dest.parent/s.saved['pack']).unlink(missing_ok=True)
        s.saved=meta
        s.draft=None

    def restore(self,key):
        meta,folder,kind=self.get(key)
        if kind not in ('backup','version'):raise ValueError('Выберите сохранённую версию')
        self.publish(meta,folder)
        return dict(saved=True,ready=True,status='Версия восстановлена')

    def deactivate(self):
        s=self.s
        if s.saved:
            self.reserve(len(json.dumps(s.saved).encode())+16384)
            self.archive()
            s.dest.unlink()
            (s.dest.parent/s.saved['pack']).unlink(missing_ok=True)
        return dict(saved=True,ready=True,status='Маска перенесена в историю')
