pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils

Rectangle {
    id:panel
    required property var page
    color:Colours.palette.surfaceContainerHigh
    radius:9
    readonly property var mode:page.easing
    readonly property var points:Array.isArray(mode)?mode:DepthMotion.handles[mode]??DepthMotion.handles[0]
    readonly property var prev:page.segment
    readonly property var next:page.nextSegment
    readonly property bool available:page.channel!=="all"&&!!prev&&!!next&&prev.at!==next.at
    readonly property real fraction:{
        if(!available)return 0
        const n=page.countFrames
        return ((page.playhead-prev.at+n)%n)/((next.at-prev.at+n)%n)
    }
    function adjust(index,value,drag){
        const c=points.slice()
        c[index]=Math.round(1000*Math.max(0,Math.min(1,value)))/1000
        page.setEase(c,drag)
    }
    StyledText{
        x:12;y:5;width:parent.width-24;elide:Text.ElideRight;font:Tokens.font.label.large
        text:DepthMotion.labels[panel.page.channel]+(panel.available?"    "+(panel.prev.at+1)+" → "+(panel.next.at+1):"")
    }
    StyledText {
        anchors.centerIn:parent;width:parent.width-28;wrapMode:Text.WordWrap;horizontalAlignment:Text.AlignHCenter
        visible:!panel.available
        text:panel.page.channel==="all"?"Выберите параметр":panel.page.keys.length<2?"Нужны два ключа":"Выберите интервал между ключами"
        color:Colours.palette.onSurfaceVariant
    }
    Item {
        id:plot
        x:19;y:40;width:parent.width-38;height:Math.max(30,parent.height-94)
        visible:panel.available
        Canvas {
            id:graph
            anchors.fill:parent
            property var curve:panel.points
            property bool hold:panel.mode===4
            property color grid:Colours.palette.outlineVariant
            property color line:Colours.palette.primary
            onCurveChanged:requestPaint()
            onHoldChanged:requestPaint()
            onLineChanged:requestPaint()
            onPaint:{
                const c=getContext("2d"),p=curve,w=width,h=height
                c.clearRect(0,0,w,h)
                c.strokeStyle=grid;c.lineWidth=1;c.beginPath()
                for(let i=0;i<=4;i++){
                    c.moveTo(i*w/4,0);c.lineTo(i*w/4,h)
                    c.moveTo(0,i*h/4);c.lineTo(w,i*h/4)
                }
                c.stroke()
                c.strokeStyle=line;c.beginPath()
                c.moveTo(0,h);c.lineTo(w*p[0],h*(1-p[1]))
                c.moveTo(w,0);c.lineTo(w*p[2],h*(1-p[3]));c.stroke()
                c.lineWidth=3;c.beginPath();c.moveTo(0,h)
                if(hold){c.lineTo(w,h);c.lineTo(w,0)}
                else c.bezierCurveTo(w*p[0],h*(1-p[1]),w*p[2],h*(1-p[3]),w,0)
                c.stroke()
            }
        }
        Rectangle{
            x:panel.fraction*parent.width-4;y:(1-DepthMotion.curve(panel.fraction,panel.mode))*parent.height-4
            height:8;width:8;radius:4;color:Colours.palette.onSurface
        }
        Repeater{
            model:2
            delegate:Item{
                id:knob
                required property int index
                x:panel.points[index*2]*plot.width-13
                y:(1-panel.points[index*2+1])*plot.height-13
                width:26;height:26
                Rectangle{
                    anchors.centerIn:parent;width:15;height:15;radius:8
                    color:knob.index?Colours.palette.primary:panel.color
                    border.width:2;border.color:Colours.palette.primary
                }
                MouseArea{
                    anchors.fill:parent;cursorShape:Qt.SizeAllCursor;preventStealing:true
                    onPressed:{panel.page.finishField();panel.page.running=false}
                    onPositionChanged:m=>{
                        if(!pressed)return
                        const pos=mapToItem(plot,m.x,m.y),c=panel.points.slice()
                        c[knob.index*2]=Math.max(0,Math.min(1,pos.x/plot.width))
                        c[knob.index*2+1]=Math.max(0,Math.min(1,1-pos.y/plot.height))
                        panel.page.setEase(c,true)
                    }
                }
            }
        }
    }
    RowLayout{
        x:8;y:parent.height-37;width:parent.width-16;spacing:4
        visible:panel.available
        Repeater{
            model:4
            delegate:Rectangle{
                id:coord
                required property int index
                Layout.fillWidth:true;implicitHeight:30;radius:5;color:Colours.palette.surfaceContainerHighest
                border.width:entry.activeFocus?1:0;border.color:Colours.palette.primary
                TextInput{
                    id:entry
                    property string savedText:Number(panel.points[coord.index]).toFixed(2)
                    Accessible.name:["X1","Y1","X2","Y2"][coord.index]
                    anchors.fill:parent;verticalAlignment:TextInput.AlignVCenter;horizontalAlignment:TextInput.AlignHCenter
                    color:Colours.palette.onSurface;font:Tokens.font.label.medium;selectByMouse:true;clip:true;maximumLength:6
                    Component.onCompleted:text=savedText
                    onSavedTextChanged:if(!activeFocus)text=savedText
                    onActiveFocusChanged:{
                        if(activeFocus){panel.page.running=false;panel.page.focusField=entry;selectAll()}
                        else{
                            if(panel.page.focusField===entry)panel.page.focusField=null
                            const v=Number(text.replace(",","."))
                            if(text!==savedText&&text.trim()&&isFinite(v))panel.adjust(coord.index,v,false)
                            text=savedText
                        }
                    }
                    onAccepted:focus=false
                    Keys.onEscapePressed:{text=savedText;focus=false}
                }
            }
        }
    }
}
