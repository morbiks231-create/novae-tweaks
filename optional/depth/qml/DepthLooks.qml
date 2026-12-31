pragma ComponentBehavior: Bound
import QtQuick
import Caelestia.Scheme
import qs.services

Loader {
    id:root
    required property var depth
    property Item artwork:null
    property var fx:depth.characterFx
    property var track:depth.opts?.fx
    readonly property bool keyed:DepthMotion.animated(track)
    readonly property var clock:keyed?DepthMotion.clock(track,depth.durationFrames,depth.still?5:(depth.mask?.cycleSeconds||depth.durationFrames/30)):null
    readonly property bool media:!!artwork
    active:!!fx.enabled && (media ? artwork.visible : (depth.usable && !!depth.wall))
    sourceComponent:ShaderEffect {
        id:filter
        onStatusChanged:if(status===ShaderEffect.Error && root.depth.editor?.live)
            root.depth.editor.status="Не удалось показать эффект на видеокарте"
        readonly property var f:root.fx
        readonly property var d:root.depth
        readonly property rect area:root.media?Qt.rect(0,0,width,height):d.content
        readonly property color tint:(f.colorMode==="accent"||(!f.colorMode&&!f.color))?Colours.palette.primary:(f.color??"#ff9970")
        property real phase:0
        NumberAnimation on phase {
            from:0;to:6.2831853
            duration:Math.round(6000/(filter.f.speed??1))
            loops:Animation.Infinite
            running:!root.keyed && !!(filter.f.motionBits??filter.f.motion) && (filter.d.wall?.effectsPlaying??true)
        }
        property var backdrop:ShaderEffectSource {
            sourceItem:root.artwork??filter.d.wall
            hideSource:root.media && filter.status!==ShaderEffect.Error
            mipmap:root.media && !!(filter.f.glow||filter.f.shadow||filter.f.rim)
            visible:false
            live:true
        }
        property var matte:root.media?backdrop:d.texture
        property vector4d rectUv:Qt.vector4d(area.x/width,area.y/height,area.width/width,area.height/height)
        property vector4d texel:Qt.vector4d(1/area.width,1/area.height,root.media?1:d.mask.width/area.width,root.media?1:0)
        property vector4d ink:Qt.vector4d(tint.r,tint.g,tint.b,1)
        property vector4d line:Qt.vector4d(f.outline??0,(f.opacity??100)/100,0,0)
        property vector4d halo:Qt.vector4d((f.glow??0)/100,f.radius??18,(f.rim??0)/100,0)
        property vector4d shade:Qt.vector4d((f.shadow??0)/100,f.dx??8,f.dy??12,f.blur??12)
        property vector4d tones:Qt.vector4d((f.light??0)/100,(f.contrast??100)/100,(f.saturation??100)/100,(f.warmth??0)/100)
        readonly property var blend:f.transition??[]
        property vector4d blendCodes:Qt.vector4d(blend[1]??0,blend[3]??0,blend[4]??0,0)
        readonly property real clockPhase:root.keyed?DepthMotion.phase(root.clock,d.cursor,d.durationFrames):phase
        property vector4d filterParams:Qt.vector4d((f.hue??0)*Math.PI/180,blend[0]??f.lookBits??(f.look?1<<(f.look-1):0),(f.mix??100)/100,0)
        property vector4d motion:Qt.vector4d(clockPhase,blend[2]??f.motionBits??(f.motion?1<<(f.motion-1):0),(f.amount??50)/100,0)
        fragmentShader:"@DEPTH_URL@/runtime/portrait.frag.qsb"
    }
}
