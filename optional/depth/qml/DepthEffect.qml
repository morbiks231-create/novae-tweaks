pragma ComponentBehavior: Bound
import QtQuick

ShaderEffect {
    id: effect
    required property Item target
    required property var depth
    property var source
    property string instanceKey: ""
    readonly property var individual: instanceKey ? depth?.opts?.instances?.[instanceKey] : null
    readonly property var matte: depth?.texture ?? null
    readonly property vector4d area: {
        const d = depth
        if (!d || !target) return Qt.vector4d(0,0,0,0)
        const r = d.content
        target.x; target.y; target.width; target.height; target.scale; target.rotation
        const p=target.mapToItem(d,0,0),x=target.mapToItem(d,target.width,0)
        return Qt.vector4d((p.x-r.x)/r.width,(p.y-r.y)/r.height,(x.x-p.x)/r.width,(x.y-p.y)/r.height)
    }
    readonly property vector2d down: {
        if(!depth||!target)return Qt.vector2d(0,0)
        target.rotation;target.scale;target.height;area
        const p=target.mapToItem(depth,0,0),y=target.mapToItem(depth,0,target.height)
        return Qt.vector2d((y.x-p.x)/depth.content.width,(y.y-p.y)/depth.content.height)
    }
    readonly property vector4d style: Qt.vector4d((individual?.strength ?? depth?.opts?.strength ?? 100)/100, individual?.margin ?? depth?.opts?.margin ?? 0, individual?.feather ?? depth?.opts?.feather ?? 1, 0)
    readonly property vector2d pixel: Qt.vector2d(1/Math.max(1,depth?.content.width ?? 1),1/Math.max(1,depth?.content.height ?? 1))
    fragmentShader: "@DEPTH_URL@/runtime/cut.frag.qsb"
}
