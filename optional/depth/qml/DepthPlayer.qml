pragma ComponentBehavior: Bound
import QtQuick
import QtMultimedia

// A private seekable preview keeps the live desktop player and other screens untouched.
Loader {
    id:preview
    required property var page
    required property var original
    active:!!page?.trackVisible && page.total>1 && !!original
    sourceComponent:Rectangle{
        id:scene
        color:"black"
        readonly property string sourcePath:preview.page?.startedPath??""
        readonly property bool settled:true
        readonly property bool ready:player.hasVideo
        readonly property bool isMovie:true
        readonly property bool effectsPlaying:!!preview.page?.running
        readonly property string mode:preview.original?.mode??"fit"
        readonly property int cursor:preview.page?.playhead??0
        function startPreview(){
            if(!preview.page)return
            if(effectsPlaying){seek();player.play()}
            else{player.pause();deferSeek.restart()}
        }
        function seek(){
            if(!player.seekable||!preview.page)return
            const target=Math.ceil((preview.page.stamps[cursor]??0)/1000)
            player.position=Math.min(target,Math.max(0,player.duration-1))
        }
        onCursorChanged:if(!effectsPlaying)deferSeek.restart()
        Timer{id:deferSeek;interval:24;onTriggered:if(!scene.effectsPlaying)scene.seek()}
        onEffectsPlayingChanged:{
            if(!player.seekable)return
            if(effectsPlaying){seek();player.play()}
            else{player.pause();deferSeek.restart()}
        }
        VideoOutput {
            id:screenVideo
            anchors.fill:parent
            fillMode:scene.mode==="stretch"?VideoOutput.Stretch:scene.mode==="crop"?VideoOutput.PreserveAspectCrop:VideoOutput.PreserveAspectFit
        }
        MediaPlayer{
            id:player
            source:scene.sourcePath?"file://"+scene.sourcePath.split("/").map(encodeURIComponent).join("/"):""
            videoOutput:screenVideo
            loops:MediaPlayer.Infinite
            property bool primed:false
            onMediaStatusChanged:if(!primed && mediaStatus===MediaPlayer.LoadedMedia){
                primed=true
                Qt.callLater(scene.startPreview)
            }
            onSeekableChanged:if(player.seekable)deferSeek.restart()
            onPositionChanged:if(scene.effectsPlaying&&preview.page&&!preview.page.mediaHost?.depth?.mask?.ready)preview.page.syncTime(player.position)
            onErrorOccurred:if(preview.page)preview.page.status="Не удалось открыть видео для перемотки"
        }
    }
}
