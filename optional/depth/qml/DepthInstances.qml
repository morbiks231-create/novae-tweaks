pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services

// The native widget schema has no per-card identifier. Keep one shared list
// for every screen and wallpaper; never put private fields into shell.json.
Singleton {
    id: registry
    property var records: []
    property var objects: []
    property bool initialized: false
    readonly property var entries: GlobalConfig.background.desktopWidgets.entries.values
    readonly property var layout: entries.map(e=>({
        kind:e.id, type:e.type, col:e.col, row:e.row, right:e.right, w:e.w, h:e.h
    }))
    readonly property var ids: records.map(r=>r.uid)
    function key(index) {return ids[index] ?? ""}
    function locate(previous, refs, next, nodes) {
        const used=new Set()
        const result=next.map(()=>null)
        function assign(i,j) {
            if(j<0 || used.has(j) || !previous[j]?.uid)return
            used.add(j)
            result[i]=previous[j].uid
        }
        // QObjects survive movement, resize and removal of other cards.
        nodes.forEach((obj,i)=>{
            const j=refs.indexOf(obj)
            if(obj && previous[j]?.kind===next[i].kind)assign(i,j)
        })
        // A restart or config reload can reconstruct all the QObjects.
        next.forEach((item,i)=>{
            if(result[i])return
            const j=previous.findIndex((r,k)=>!used.has(k) && r.kind===item.kind
                && r.row===item.row && r.col===item.col && r.right===item.right && r.type===item.type)
            assign(i,j)
        })
        if(previous.length===next.length)
            next.forEach((item,i)=>{
                if(!result[i] && previous[i]?.kind===item.kind)assign(i,i)
            })
        return result.map(uid=>uid??("card-"+Date.now().toString(36)+"-"+Math.random().toString(36).slice(2)))
    }
    function sync(preferred) {
        if(!initialized)return
        const current=entries.slice()
        const next=layout
        if(!next.length && !objects.length)return
        const chosen=preferred?.length===next.length && preferred.every(id=>!!id) ?
            preferred : locate(records,objects,next,current)
        const updated=next.map((e,i)=>Object.assign({},e,{uid:chosen[i]}))
        objects=current
        if(JSON.stringify(records)===JSON.stringify(updated))return
        records=updated
        database.setText(JSON.stringify(updated))
    }
    function reconcile() {sync(null)}
    onLayoutChanged:Qt.callLater(registry.reconcile)
    Component.onCompleted:{
        let saved=[]
        try { saved=JSON.parse(database.text()||"[]") } catch(e) {}
        records=Array.isArray(saved)?saved:[]
        initialized=true
        reconcile()
    }
    FileView {
        id:database
        path:"@DEPTH_HOME@/instances.json"
        blockLoading:true
        atomicWrites:true
        printErrors:false
    }
}
