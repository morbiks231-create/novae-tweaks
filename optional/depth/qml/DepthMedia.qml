pragma ComponentBehavior: Bound
import QtQuick
import QtMultimedia

Item {
    id: layers
    required property var depth
    readonly property var items:depth.opts?.media??[]
    property int revision:0
    function displayed(i){return revision>=0 && !!tiles.itemAt(i)?.visible}
    function attach(){if(page)page.mediaHost=layers}
    onPageChanged:Qt.callLater(attach)
    Component.onCompleted:attach()
    function ratio(i) {return revision>=0?(tiles.itemAt(i)?.ratio??1):1}
    readonly property int frame:depth.cursor
    readonly property var page:depth.editor
    readonly property bool placing:!!page?.live && !!page?.editingMedia && !page?.historyMode && !page?.playInterval && !page?.running
    readonly property bool frozen:!!page?.trackVisible&&!page.running
    clip:true
    Repeater {
        id:tiles
        model:layers.items.length
        onItemAdded:layers.revision++
        onItemRemoved:layers.revision++
        delegate:Item {
            id:tile
            required property int index
            readonly property var original:layers.items[index]
            readonly property var spec:DepthMotion.animated(original)?DepthMotion.value(original,layers.frame,layers.depth.durationFrames):original
            rotation:spec?.angle??0
            readonly property string url:spec?.url?.startsWith("file:///")?spec.url:""
            readonly property bool movie:/\.(mp4|mov|webm|mkv|avi|m4v|ogv|mpeg|mpg|ts)$/i.test(url)
            // The loader resizes its child synchronously. Measure once Qt has
            // settled the source dimensions, outside the tile's geometry binding.
            function failed(){
                if(layers.page?.live)layers.page.status="Не удалось загрузить "+layers.page.layerName(index)
            }
            property real ratio:1
            function measure(){
                const child=asset.item
                if(!child)return
                const w=movie?child.sourceRect.width:child.implicitWidth
                const h=movie?child.sourceRect.height:child.implicitHeight
                if(w>0&&h>0&&Math.abs(ratio-w/h)>0.00001)ratio=w/h
            }
            Connections{
                target:asset.item
                ignoreUnknownSignals:true
                function onSourceRectChanged(){Qt.callLater(tile.measure)}
                function onImplicitWidthChanged(){if(!tile.movie)Qt.callLater(tile.measure)}
                function onImplicitHeightChanged(){if(!tile.movie)Qt.callLater(tile.measure)}
            }
            readonly property real side:layers.width*(spec?.size??.25)
            readonly property var fx:spec?.fx??({})
            readonly property int pad:!fx.enabled?0:Math.ceil(Math.max((fx.outline??0)+2,
                fx.glow?(fx.radius??18)*1.8:0,fx.shadow?Math.max(Math.abs(fx.dx??8),Math.abs(fx.dy??12))+(fx.blur??12)*1.8:0))
            width:side*Math.min(1,ratio)+pad*2
            height:side*Math.min(1,1/ratio)+pad*2
            z:(spec?.behind?0:layers.items.length)+index
            x:layers.width*(spec?.cx??.5)-width/2
            y:layers.height*(spec?.cy??.5)-height/2
            visible:!spec?.hidden && !!url && !!layers.depth.opts?.enabled && ((layers.placing && layers.page.layerIndex===index) || layers.depth.still || (layers.frame>=(spec?.start??0) && layers.frame<=(spec?.end??2147483647)))
            opacity:spec?.opacity??1
            layer.enabled:visible && !!spec?.behind && layers.depth.usable
            layer.effect:DepthEffect {target:tile;depth:layers.depth}
            DepthLooks {
                anchors.fill:parent
                depth:layers.depth
                artwork:art
                track:tile.original
                fx:tile.fx
            }
            Item {
                id:art
                anchors.fill:parent
                Loader {
                    id:asset
                    onLoaded:Qt.callLater(tile.measure)
                    anchors.fill:parent
                    anchors.margins:tile.pad
                    active:tile.visible
                    sourceComponent:tile.movie?video:/\.gif$/i.test(tile.url)?gif:still
                    Component {
                        id:still
                        Image {
                            source:tile.url
                            asynchronous:true
                            cache:false
                            fillMode:Image.PreserveAspectFit
                            sourceSize:Qt.size(1920,1920)
                            onStatusChanged:if(status===Image.Error)tile.failed()
                        }
                    }
                    Component {
                        id:gif
                        AnimatedImage {
                            source:tile.url
                            cache:false
                            fillMode:Image.PreserveAspectFit
                            playing:visible&&!layers.frozen
                            onStatusChanged:if(status===Image.Error)tile.failed()
                        }
                    }
                    Component {
                        id:video
                        VideoOutput {
                            id:out
                            fillMode:VideoOutput.PreserveAspectFit
                            MediaPlayer {
                                source:tile.url
                                videoOutput:out
                                loops:MediaPlayer.Infinite
                                autoPlay:true
                                id:videoPlayback
                                onErrorOccurred:tile.failed()
                                function sync(){
                                    if(!tile.visible)return
                                    if(layers.frozen){
                                        pause()
                                        if(seekable && duration>0)position=layers.page.playMs%duration
                                    }else play()
                                }
                                onDurationChanged:if(videoPlayback.duration>0&&layers.frozen)Qt.callLater(sync)
                            }
                            Connections{
                                target:layers
                                function onFrozenChanged(){Qt.callLater(videoPlayback.sync)}
                                function onFrameChanged(){if(layers.frozen)movieSeek.restart()}
                            }
                            Timer{id:movieSeek;interval:35;onTriggered:if(layers.frozen)videoPlayback.sync()}
                        }
                    }
                }
            }
        }
    }
}
