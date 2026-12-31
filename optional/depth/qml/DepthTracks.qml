pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils

Item {
    id:timeline
    required property var page
    readonly property int labelWidth:Math.min(225,Math.max(150,width*.22))
    readonly property int lineHeight:height>235?31:27
    readonly property int end:page.countFrames-1
    readonly property int span:Math.min(end,Math.max(8,Math.ceil(end/page.magnification)))
    property int origin:0
    property int moving:-1
    property int destination:-1
    property var collapsed:({})
    readonly property real extent:Math.max(10,width-labelWidth-26)
    readonly property var rows:{
        const out=[]
        for(const i of page.stackOrder){
            const data=i<0?page.options.fx:page.layers[i]
            const lanes=DepthMotion.split(data,i<0)
            out.push({i,id:"all",keys:DepthMotion.summary(lanes)})
            if(collapsed[i])continue
            const ids=i<0?["fx"]:DepthMotion.basic
            for(const id of ids)out.push({i,id,keys:lanes[id]?.keys??[]})
            const extras=Object.keys(lanes).filter(id=>id.startsWith("fx."))
            if(i===page.layerIndex&&page.channel.startsWith("fx.")&&!extras.includes(page.channel))extras.push(page.channel)
            for(const id of extras)out.push({i,id,keys:lanes[id]?.keys??[]})
        }
        return out
    }
    function pos(frame){return (frame-origin)*extent/span}
    function pick(x){return origin+Math.round(Math.max(0,Math.min(1,x/extent))*span)}
    function zoom(w){
        if(w.modifiers&Qt.ControlModifier)page.magnification=Math.max(1,Math.min(16,page.magnification*(w.angleDelta.y>0?2:.5)))
        else page.scrub(page.playhead+(w.angleDelta.y>0?1:-1))
    }
    function reveal(){
        if(page.playhead<origin||page.playhead>origin+span)
            origin=Math.max(0,Math.min(end-span,page.playhead-Math.round(span/2)))
    }
    function focusRow(){
        const n=rows.findIndex(r=>r.i===page.layerIndex&&r.id===page.channel)
        if(n>=0)list.positionViewAtIndex(n,ListView.Contain)
    }
    onSpanChanged:origin=Math.max(0,Math.min(end-span,page.playhead-Math.round(span/2)))
    onVisibleChanged:if(visible)Qt.callLater(focusRow)
    Connections{
        target:timeline.page
        function onPlayheadChanged(){timeline.reveal()}
        function onLayerIndexChanged(){Qt.callLater(timeline.focusRow)}
        function onChannelChanged(){
            const i=timeline.page.layerIndex
            if(timeline.page.channel!=="all"&&timeline.collapsed[i])timeline.toggle(i)
            Qt.callLater(timeline.focusRow)
        }
    }
    function toggle(i){
        const next=Object.assign({},collapsed)
        next[i]=!next[i]
        collapsed=next
    }
    StyledText{
        x:9;y:2;width:timeline.labelWidth-15;elide:Text.ElideRight
        text:"Слои и параметры";font:Tokens.font.label.medium;color:Colours.palette.onSurfaceVariant
    }
    Item{
        x:timeline.labelWidth;y:0;width:timeline.extent;height:26
        Repeater{
            id:ticks
            model:Math.max(2,Math.min(timeline.span+1,Math.floor(timeline.extent/68)+1))
            delegate:Item{
                required property int index
                readonly property int mark:timeline.origin+Math.round(index*timeline.span/(ticks.count-1))
                x:timeline.pos(mark)
                Rectangle{width:1;y:20;height:timeline.height-20;color:Qt.alpha(Colours.palette.outlineVariant,.45)}
                StyledText{anchors.horizontalCenter:parent.horizontalCenter;text:parent.mark+1;color:Colours.palette.onSurfaceVariant;font:Tokens.font.label.small}
            }
        }
        MouseArea{
            anchors.fill:parent;cursorShape:Qt.PointingHandCursor
            onPressed:m=>timeline.page.scrub(timeline.pick(m.x))
            onPositionChanged:m=>{if(pressed)timeline.page.scrub(timeline.pick(m.x))}
            onWheel:w=>timeline.zoom(w)
        }
    }
    ListView{
        id:list
        anchors.fill:parent;anchors.topMargin:26
        clip:true;boundsBehavior:Flickable.StopAtBounds
        QQC.ScrollBar.vertical:QQC.ScrollBar{}
        model:timeline.rows.length
        delegate:Rectangle{
            id:row
            required property int index
            readonly property var rowData:timeline.rows[index]
            readonly property int layerId:rowData?.i??-1
            readonly property string channel:rowData?.id??"all"
            readonly property bool header:channel==="all"
            readonly property var marks:rowData?.keys??[]
            readonly property bool selected:timeline.page.layerIndex===layerId&&timeline.page.channel===channel
            function select(){
                timeline.page.finishField()
                timeline.page.selectChannel(layerId,channel)
            }
            width:list.width;height:timeline.lineHeight-1
            color:selected?Qt.alpha(Colours.palette.primary,.19):header?Colours.palette.surfaceContainerHighest:"transparent"
            Item{
                width:timeline.labelWidth-10;height:parent.height
                MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:row.select()}
                MaterialIcon{
                    visible:row.header;anchors.verticalCenter:parent.verticalCenter;x:2
                    text:timeline.collapsed[row.layerId]?"chevron_right":"expand_more"
                    MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:timeline.toggle(row.layerId)}
                }
                StyledText{
                    x:row.channel.startsWith("fx.")?39:25;width:parent.width-x-32
                    anchors.verticalCenter:parent.verticalCenter;elide:Text.ElideMiddle
                    text:row.header?timeline.page.layerName(row.layerId):DepthMotion.labels[row.channel]??row.channel
                    font:row.header?Tokens.font.label.large:Tokens.font.label.medium
                    color:row.selected?Colours.palette.primary:row.header?Colours.palette.onSurface:Colours.palette.onSurfaceVariant
                }
                Item{
                    anchors.right:parent.right;width:28;height:parent.height
                    Rectangle{
                        anchors.centerIn:parent;width:10;height:10;rotation:45
                        color:row.marks.some(k=>k.at===timeline.page.playhead)?Colours.palette.primary:"transparent"
                        border.color:row.marks.length?Colours.palette.primary:Colours.palette.onSurfaceVariant
                    }
                    MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:{row.select();timeline.page.toggleKey()}}
                }
            }
            Item{
                id:strip
                x:timeline.labelWidth;width:timeline.extent;height:row.height
                Rectangle{
                    visible:row.marks.length>1
                    x:Math.max(0,timeline.pos(row.marks[0]?.at??0))
                    width:Math.max(0,Math.min(timeline.extent,timeline.pos(row.marks[row.marks.length-1]?.at??0))-x)
                    anchors.verticalCenter:parent.verticalCenter;height:row.header?14:3;radius:2
                    color:Qt.alpha(Colours.palette.primary,row.selected?.65:.3)
                }
                MouseArea{
                    anchors.fill:parent;cursorShape:Qt.PointingHandCursor;preventStealing:true
                    onPressed:m=>{row.select();timeline.page.scrub(timeline.pick(m.x))}
                    onPositionChanged:m=>{if(pressed)timeline.page.scrub(timeline.pick(m.x))}
                    onDoubleClicked:m=>{if(!timeline.page.exact)timeline.page.putKey()}
                    onWheel:w=>{if(w.modifiers&Qt.ControlModifier)timeline.zoom(w);else w.accepted=false}
                }
                Repeater{
                    model:row.marks.length
                    delegate:Item{
                        id:mark
                        required property int index
                        readonly property int at:row.marks[index]?.at??-1
                        readonly property bool held:row.selected&&timeline.moving===at
                        visible:at>=timeline.origin&&at<=timeline.origin+timeline.span
                        width:17;height:strip.height;x:timeline.pos(held?timeline.destination:at)-8.5
                        Rectangle{
                            anchors.centerIn:parent;rotation:45;width:row.header?9:11;height:width;radius:1
                            color:mark.at===timeline.page.playhead||mark.held?Colours.palette.primary:Colours.palette.onSurface
                            border.color:Colours.palette.surfaceContainerLowest
                        }
                        MouseArea{
                            anchors.fill:parent;cursorShape:Qt.SizeHorCursor;preventStealing:true
                            onPressed:{row.select();timeline.page.scrub(mark.at);timeline.destination=mark.at;timeline.moving=mark.at}
                            onPositionChanged:m=>{if(pressed)timeline.destination=timeline.pick(mapToItem(strip,m.x,m.y).x)}
                            onReleased:{const old=timeline.moving;timeline.moving=-1;timeline.page.moveKey(old,timeline.destination)}
                            onCanceled:timeline.moving=-1
                        }
                    }
                }
            }
        }
    }
    Rectangle{
        x:timeline.labelWidth+timeline.pos(timeline.page.playhead)-1;width:2;height:parent.height-17;y:17
        color:Colours.palette.primary
        Rectangle{anchors.horizontalCenter:parent.horizontalCenter;width:10;height:7;radius:2;color:parent.color}
    }
}
