pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Caelestia.Scheme
import Caelestia.Config
import qs.utils
import qs.services
import qs.components

ColumnLayout {
    id:picker
    required property color current
    required property var editor
    signal changed(string hex)
    property real hue:0
    property real saturation:0
    property real brightness:1
    property bool dragging:false
    function sync(){
        if(dragging)return
        if(current.hsvHue>=0)hue=current.hsvHue
        saturation=current.hsvSaturation
        brightness=current.hsvValue
        if(!hex.activeFocus)hex.text=current.toString().toUpperCase()
    }
    onCurrentChanged:sync()
    Component.onCompleted:sync()
    function update(){
        dragging=true
        changed(Qt.hsva(hue,saturation,brightness,1).toString())
        dragging=false
        hex.text=current.toString().toUpperCase()
    }
    Rectangle {
        id:field
        Layout.fillWidth:true;implicitHeight:124
        color:Qt.hsva(picker.hue,1,1,1)
        Rectangle {
            anchors.fill:parent
            gradient:Gradient{orientation:Gradient.Horizontal;GradientStop{position:0;color:"white"} GradientStop{position:1;color:"#00ffffff"}}
        }
        Rectangle {
            anchors.fill:parent
            gradient:Gradient{GradientStop{position:0;color:"transparent"} GradientStop{position:1;color:"black"}}
        }
        Rectangle{
            x:picker.saturation*parent.width-6;y:(1-picker.brightness)*parent.height-6
            width:12;height:12;radius:6;color:"transparent";border.width:2;border.color:picker.brightness>.75?"#252525":"white"
        }
        MouseArea{
            anchors.fill:parent;cursorShape:Qt.CrossCursor
            function move(m){
                picker.saturation=Math.max(0,Math.min(1,m.x/width))
                picker.brightness=1-Math.max(0,Math.min(1,m.y/height))
                picker.update()
            }
            onPressed:m=>{picker.editor.finishField();move(m)}
            onPositionChanged:m=>{if(pressed)move(m)}
        }
    }
    Rectangle {
        Layout.fillWidth:true;implicitHeight:19;Layout.topMargin:6;Layout.bottomMargin:6
        gradient:Gradient{
            orientation:Gradient.Horizontal
            GradientStop{position:0;color:"#f00"} GradientStop{position:.16667;color:"#ff0"}
            GradientStop{position:.33333;color:"#0f0"} GradientStop{position:.5;color:"#0ff"}
            GradientStop{position:.66667;color:"#00f"} GradientStop{position:.83333;color:"#f0f"}
            GradientStop{position:1;color:"#f00"}
        }
        Rectangle {x:picker.hue*parent.width-3;y:-2;width:6;height:parent.height+4;radius:2;border.color:"#303030";color:"white"}
        MouseArea{
            anchors.fill:parent;cursorShape:Qt.PointingHandCursor
            function move(m){picker.hue=Math.min(.99999,Math.max(0,m.x/width));picker.update()}
            onPressed:m=>{picker.editor.finishField();move(m)}
            onPositionChanged:m=>{if(pressed)move(m)}
        }
    }
    RowLayout{
        Rectangle{implicitWidth:48;implicitHeight:36;radius:6;color:picker.current}
        Rectangle{
            Layout.fillWidth:true;implicitHeight:36;radius:6;color:Colours.palette.surfaceContainerHighest
            border.color:hex.activeFocus?Colours.palette.primary:Colours.palette.outlineVariant
            TextInput {
                id:hex
                property string savedText:picker.current.toString()
                objectName:"layerHex"
                anchors.fill:parent;anchors.leftMargin:10;anchors.rightMargin:10
                verticalAlignment:TextInput.AlignVCenter
                color:Colours.palette.onSurface;font:Tokens.font.label.large
                maximumLength:7;selectByMouse:true;clip:true
                onActiveFocusChanged:{
                    if(activeFocus){picker.editor.focusField=hex;selectAll()}
                    else{
                        const input=text.trim().replace(/^#/,"")
                        if(/^[a-f0-9]{6}$/i.test(input)&&("#"+input.toLowerCase())!==picker.current.toString().toLowerCase())picker.changed("#"+input)
                        picker.sync()
                        if(picker.editor.focusField===hex)picker.editor.focusField=null
                    }
                }
                onAccepted:focus=false
                Keys.onEscapePressed:{text=picker.current.toString();focus=false}
            }
        }
    }
}
