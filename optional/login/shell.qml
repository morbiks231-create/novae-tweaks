import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Services.Greetd
import Quickshell.Io

FloatingWindow {
    id: win
    visible: true
    onVisibleChanged: if (preview && !visible) Qt.quit()
    color: "#17121e"
    implicitWidth: 1280
    implicitHeight: 720
    FileView {
        id: themeFile
        path: Quickshell.env("NOVAE_THEME")
        blockLoading: true
        printErrors: false
    }
    readonly property var theme: {
        try { return JSON.parse(themeFile.text()) || {} }
        catch (e) { return {} }
    }
    readonly property color accent: theme.primary ? "#" + theme.primary : "#d3beea"
    readonly property color onAccent: theme.onPrimary ? "#" + theme.onPrimary : "#32223f"
    readonly property bool preview: Quickshell.env("NOVAE_PREVIEW") === "1"
    readonly property string account: Quickshell.env("NOVAE_ACCOUNT")
    property string notice: ""
    property bool waiting: false
    property bool retrying: false
    property string power: ""

    function begin() {
        field.forceActiveFocus()
        if (!preview) {
            if (!win.account || !Greetd.available) { Qt.exit(1); return }
            Greetd.createSession(win.account)
        }
    }
    function submit() {
        if (!waiting || !field.length || preview) return
        waiting = false
        notice = "Checking…"
        Greetd.respond(field.text)
        field.clear()
    }
    Component.onCompleted: begin()
    Connections {
        target: Greetd
        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (!responseRequired) {
                if (error) win.notice = message
                return
            }
            win.waiting = true
            if (!win.retrying) win.notice = /password/i.test(message) ? "" : message
            win.retrying = false
            field.forceActiveFocus()
        }
        function onAuthFailure(message) {
            field.clear()
            win.notice = "Sign-in failed. Try again."
            win.retrying = true
            retry.start()
        }
        function onError(error) { Qt.exit(1) }
        function onReadyToLaunch() { Greetd.launch(["/usr/bin/start-hyprland"], ["XDG_SESSION_TYPE=wayland", "XDG_CURRENT_DESKTOP=Hyprland"]) }
    }
    Timer { id: retry; interval: 400; onTriggered: win.begin() }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    component Copy: Text {
        font.family: "Rubik"
        font.pixelSize: 17
        color: "#faf5ff"
    }
    component Round: Button {
        id: control
        property string glyph
        implicitWidth: 46
        implicitHeight: 46
        Accessible.name: text
        ToolTip.visible: hovered
        ToolTip.text: text
        background: Rectangle {
            radius: width / 2
            color: control.hovered || control.visualFocus || control.highlighted ? win.accent : "#bf312938"
        }
        contentItem: Text {
            text: control.glyph
            font.family: "Material Symbols Rounded"
            font.pixelSize: 23
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: control.hovered || control.visualFocus || control.highlighted ? win.onAccent : "#f4e6ff"
        }
    }
    Item {
        id: scene
        anchors.fill: parent
        Image { anchors.fill: parent; source: "wall.jpg"; fillMode: Image.PreserveAspectCrop }
        Loader { anchors.fill: parent; source: "Wallpaper.qml" }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#fa130e1c" }
                GradientStop { position: 0.28; color: "#dc191322" }
                GradientStop { position: 0.62; color: "#15191020" }
                GradientStop { position: 1; color: "#11191020" }
            }
        }
        readonly property real inset: Math.min(width * 0.1, 210)
        Row {
            x: scene.inset; y: 34; spacing: 10
            Copy { text: "✦"; font.pixelSize: 24; color: win.accent }
            Copy { text: "novae"; font.pixelSize: 22; font.weight: Font.Medium; font.letterSpacing: 1 }
        }
        Column {
            x: scene.inset
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(380, scene.width * 0.8)
            Copy {
                text: Qt.formatDateTime(clock.date, "HH:mm")
                font.pixelSize: Math.min(118, scene.height * 0.14)
                font.letterSpacing: -4
                font.weight: Font.Light
            }
            Copy {
                text: clock.date.toLocaleDateString(Qt.locale(), "dddd, d MMMM")
                font.pixelSize: 21; color: "#e1d1ef"
            }
            Item { width: 1; height: Math.min(74, scene.height * 0.073) }
            Row {
                spacing: 16
                Rectangle {
                    width: 58; height: 58; radius: 29; color: win.accent
                    Copy { anchors.centerIn: parent; text: win.account.charAt(0).toUpperCase(); color: win.onAccent; font.pixelSize: 24 }
                    Image { anchors.fill: parent; source: Quickshell.env("NOVAE_FACE"); mipmap: true }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    Copy { text: win.account; font.pixelSize: 23; font.weight: Font.Medium }
                    Copy { text: "Hyprland"; color: "#d9cbe4"; font.pixelSize: 15 }
                }
            }
            Item { width: 1; height: 22 }
            Rectangle {
                width: parent.width; height: 60; radius: 30
                color: "#df30283a"; border.color: field.activeFocus ? win.accent : "#8f829a"
                TextField {
                    id: field
                    anchors.fill: parent; anchors.leftMargin: 19; anchors.rightMargin: 60
                    background: null
                    font.family: "Rubik"; font.pixelSize: 18
                    color: "white"; placeholderText: "Password"; placeholderTextColor: "#cfc1d8"
                    focus: true
                    enabled: !win.preview
                    echoMode: TextInput.Password
                    onAccepted: win.submit()
                    Keys.onEscapePressed: { clear(); win.power = "" }
                }
                Round {
                    anchors.right: parent.right; anchors.rightMargin: 7; anchors.verticalCenter: parent.verticalCenter
                    text: "Sign in"; glyph: "arrow_forward"; highlighted: true
                    onClicked: win.submit()
                }
            }
            Copy { topPadding: 12; text: win.notice; font.pixelSize: 15; width: parent.width; wrapMode: Text.Wrap }
        }
        Row {
            x: scene.inset; anchors.bottom: parent.bottom; anchors.bottomMargin: 32; spacing: 12
            Round { text: "Other user (text login)"; glyph: "switch_account"; onClicked: Qt.exit(42) }
            Round { text: "Restart"; glyph: "restart_alt"; onClicked: win.power = "reboot" }
            Round { text: "Power off"; glyph: "power_settings_new"; onClicked: win.power = "poweroff" }
            Copy { anchors.verticalCenter: parent.verticalCenter; text: win.power === "" ? Quickshell.env("XKB_DEFAULT_LAYOUT").toUpperCase() : win.power === "reboot" ? "Restart?" : "Power off?"; font.pixelSize: 15 }
            Round { visible: !!win.power; text: "Yes"; glyph: "check"; onClicked: { if (!win.preview) Quickshell.execDetached(["systemctl", win.power]); win.power = "" } }
            Round { visible: !!win.power; text: "Cancel"; glyph: "close"; onClicked: win.power = "" }
        }
    }
    Timer {
        running: win.preview && !!Quickshell.env("NOVAE_SHOT"); interval: 900
        onTriggered: scene.grabToImage(result => { result.saveToFile(Quickshell.env("NOVAE_SHOT")); Qt.quit() })
    }
}
