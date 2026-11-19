import QtQuick
import QtQuick.Controls.Basic
import "../components"

// macOS-style window buttons: close, minimise, zoom. The symbols appear when the pointer is
// over the group; the buttons turn grey while the window is in the background.
Row {
    id: root

    required property var window
    readonly property bool maximised: window.visibility === Window.Maximized
                                      || window.visibility === Window.FullScreen

    spacing: 8
    Accessible.role: Accessible.Grouping
    Accessible.name: qsTr("Window")

    HoverHandler { id: groupHover }

    component Light: Rectangle {
        id: light
        required property color tint
        required property string glyph   // close | minimise | zoom
        required property string label
        signal activated()

        width: 12
        height: 12
        radius: 6
        color: !root.window.active && !groupHover.hovered ? (Theme.dark ? "#3c3c3e" : "#d1d1d6")
             : press.pressed ? Qt.darker(tint, 1.18) : tint
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, Theme.dark ? 0.25 : 0.12)
        Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
        Accessible.role: Accessible.Button
        Accessible.name: label

        Canvas {
            id: glyphArt
            anchors.fill: parent
            opacity: groupHover.hovered ? 0.72 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.motion.micro; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }
            onPaint: {
                var g = getContext("2d")
                g.reset()
                g.strokeStyle = "#3b0d0c"
                g.fillStyle = "#3b0d0c"
                g.lineWidth = 1.2
                g.lineCap = "round"
                var c = width / 2
                if (light.glyph === "close") {
                    g.beginPath(); g.moveTo(c - 2.6, c - 2.6); g.lineTo(c + 2.6, c + 2.6)
                    g.moveTo(c + 2.6, c - 2.6); g.lineTo(c - 2.6, c + 2.6); g.stroke()
                } else if (light.glyph === "minimise") {
                    g.beginPath(); g.moveTo(c - 3, c); g.lineTo(c + 3, c); g.stroke()
                } else {
                    // two small triangles pointing apart (zoom)
                    g.beginPath(); g.moveTo(c - 3, c - 3); g.lineTo(c + 1, c - 3); g.lineTo(c - 3, c + 1); g.closePath(); g.fill()
                    g.beginPath(); g.moveTo(c + 3, c + 3); g.lineTo(c - 1, c + 3); g.lineTo(c + 3, c - 1); g.closePath(); g.fill()
                }
            }
        }
        MouseArea {
            id: press
            anchors.fill: parent
            anchors.margins: -3
            onClicked: light.activated()
        }
        ToolTip.visible: press.containsMouse && press.pressed === false && hoverTip.hovered
        ToolTip.delay: 700
        ToolTip.text: label
        HoverHandler { id: hoverTip }
    }

    Light { tint: "#ff5f57"; glyph: "close"; label: qsTr("Close"); onActivated: root.window.close() }
    Light { tint: "#febc2e"; glyph: "minimise"; label: qsTr("Minimise"); onActivated: root.window.showMinimized() }
    Light {
        tint: "#28c840"; glyph: "zoom"
        label: root.maximised ? qsTr("Restore") : qsTr("Maximise")
        onActivated: root.maximised ? root.window.showNormal() : root.window.showMaximized()
    }
}
