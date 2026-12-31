pragma ComponentBehavior: Bound
import QtQuick


Item {
    id: root
    property var wall
    property var editor
    property bool suppressed
    property var video: null
    readonly property var mask: bridge.item
    readonly property var opts: editor?.live ? editor.previewOptions : mask?.settings
    readonly property bool editing:!!editor?.trackVisible
    readonly property bool still:!wall?.isMovie
    readonly property int durationFrames:still?150:Math.max(1,editing?editor.total:(mask?.frameCount??1))
    readonly property bool animatedStill:still && !!(DepthMotion.animated(opts?.fx)||opts?.media?.some(v=>DepthMotion.animated(v)))
    property real stillTime:0
    NumberAnimation on stillTime{
        from:0;to:150;duration:5000;loops:Animation.Infinite
        running:root.animatedStill&&!root.editing&&root.usable&&(root.wall?.effectsPlaying??true)
    }
    readonly property int cursor:editing?editor.playhead:still?(Math.floor(stillTime)%150):Math.max(0,mask?.frame??0)
    readonly property var characterFx:DepthMotion.effect(opts?.fx,cursor,durationFrames)??({})
    readonly property bool usable: !!wall && wall.ready && wall.settled && !!mask?.ready && !suppressed && !!opts?.enabled
    readonly property alias texture: tex
    readonly property rect content: {
        if (video && video.contentRect.width>0) {
            const c=video.contentRect
            const p=video.mapToItem(wall,c.x,c.y)
            return Qt.rect(p.x,p.y,c.width,c.height)
        }
        const w=mask?.settings.width || width, h=mask?.settings.height || height
        if (wall?.mode==="stretch") return Qt.rect(0,0,width,height)
        const s=wall?.mode==="crop" ? Math.max(width/w,height/h) : Math.min(width/w,height/h)
        return Qt.rect((width-w*s)/2,(height-h*s)/2,Math.max(1,w*s),Math.max(1,h*s))
    }
    function covers(key,instance="") {
        if (!usable || !key) return false
        const rule=instance ? opts.instances?.[instance] : null
        if (rule && rule.enabled!==undefined)return rule.enabled
        const list=opts.targets ?? []
        return list.includes(key) || (list.includes("*") && !["@icons","@plugins"].includes(key) && !list.includes("!"+key))
    }
    function findVideo(item) {
        if (!item) return null
        if (item.videoSink !== undefined) return item
        for (const child of item.children) {
            const v=findVideo(child)
            if(v) return v
        }
        return null
    }
    function attach() { video=findVideo(wall) }
    onWallChanged: Qt.callLater(attach)
    Connections {
        target: root.wall ?? null
        function onReadyChanged() { Qt.callLater(root.attach) }
        function onSourcePathChanged() { root.video=null; Qt.callLater(root.attach) }
    }
    Connections {
        target:root.editor??null
        ignoreUnknownSignals:true
        function onPickingChanged(){
            if(root.editor?.picking)root.editor.pickWall=root.wall
        }
        function onSamplePoint(u,v){
            if(root.mask?.sampleWall && root.wall)root.mask.sampleWall(root.wall,u,v)
            else root.editor.acceptSample("")
        }
    }
    Connections {
        target:root.mask??null
        ignoreUnknownSignals:true
        function onFrameChanged(){
            if(root.editing && root.editor.running && !root.still && root.mask.frame>=0)
                root.editor.playhead=root.mask.frame
        }
        function onSampled(hex){if(root.editor?.picking)root.editor.acceptSample(hex)}
    }
    Timer {
        interval: 500
        running: !!root.wall && root.wall.isMovie && !root.video && !!mask?.settings.enabled
        repeat: true
        onTriggered: root.attach()
    }
    // A missing or incompatible native module leaves the ordinary wallpaper usable.
    Loader {
        id: bridge
        source: "@DEPTH_URL@/runtime/Mask.qml"
        onLoaded: {
            item.preview=Qt.binding(()=>!!root.editor?.live && !!root.opts?.enabled)
            item.path=Qt.binding(()=>root.wall?.sourcePath ?? "")
            item.output=Qt.binding(()=>root.video)
            item.draft=Qt.binding(()=>root.editor?.live ? root.editor.previewDraft : "")
        }
    }
    ShaderEffectSource {
        id: tex
        sourceItem: mask
        hideSource: true
        visible: false
        live: true
        smooth: true
        mipmap:root.usable && !!root.characterFx.enabled && !!(root.characterFx.glow||root.characterFx.rim||root.characterFx.shadow)
    }
}
