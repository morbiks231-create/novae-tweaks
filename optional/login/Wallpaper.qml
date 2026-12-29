import QtQuick
import QtMultimedia

VideoOutput {
    id: output
    fillMode: VideoOutput.PreserveAspectCrop
    MediaPlayer {
        source: Qt.resolvedUrl("wall.mp4")
        videoOutput: output
        loops: MediaPlayer.Infinite
        autoPlay: true
    }
}
