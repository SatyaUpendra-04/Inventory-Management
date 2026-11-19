import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "components"
import "shell"

ApplicationWindow {
    id: window

    width: 1360
    height: 860
    minimumWidth: 1024
    minimumHeight: 640
    // Shown by Component.onCompleted, already maximised, so it never flashes small first.
    visible: false
    title: qsTr("Inventory Management")
    // No system title bar: the toolbar and sidebar are the window's chrome (macOS style).
    flags: Qt.Window | Qt.FramelessWindowHint
    readonly property bool maximised: visibility === Window.Maximized || visibility === Window.FullScreen
    color: Theme.colors.window
    font.family: Theme.type.family
    font.pixelSize: Theme.type.body

    // Changes the theme with a cross-fade instead of an abrupt flash.
    function transitionTheme(change) {
        if (Theme.reducedMotion || !window.inApp) { change(); return }
        shellLayout.grabToImage(function (result) {
            fade.source = result.url
            fade.opacity = 1
            fade.visible = true
            change()
            fadeOut.restart()
        })
    }

    function showPage(section) {
        stack.replace(Qt.resolvedUrl("pages/" + section.page + ".qml"), { section: section })
    }

    readonly property bool inApp: Session.stage === "app"
    readonly property var gatePages: ({
        setup: "pages/SetupPage.qml", signIn: "pages/LoginPage.qml",
        changePassword: "pages/ChangePasswordPage.qml", completeProfile: "pages/CompleteProfilePage.qml"
    })

    RowLayout {
        id: shellLayout
        anchors.fill: parent
        spacing: 0
        visible: window.inApp
        opacity: window.inApp ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }

        Sidebar { Layout.fillHeight: true }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Toolbar {
                id: toolbar
                Layout.fillWidth: true
                onToggleTheme: window.transitionTheme(function () { Theme.setMode(Theme.dark ? "light" : "dark") })
            }

            StackView {
                id: stack
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                Component.onCompleted: stack.push(Qt.resolvedUrl("pages/" + Shell.currentSection.page + ".qml"),
                                                  { section: Shell.currentSection }, StackView.Immediate)

                // macOS-like: the new page fades in while settling from a hair larger, the old
                // one fades and recedes a little at the same time. No sliding.
                replaceEnter: Transition {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.page
                                      easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                    NumberAnimation { property: "scale"; from: Theme.reducedMotion ? 1 : 1.012; to: 1; duration: Theme.motion.page
                                      easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                }
                replaceExit: Transition {
                    NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.motion.standard
                                      easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                    NumberAnimation { property: "scale"; from: 1; to: Theme.reducedMotion ? 1 : 0.992; duration: Theme.motion.standard
                                      easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                }
            }
        }
    }

    Connections {
        target: Shell
        function onCurrentChanged() { window.showPage(Shell.currentSection) }
    }

    Component.onCompleted: StartMaximized ? showMaximized() : show()

    Shortcut { sequence: "Ctrl+,"; onActivated: Shell.navigate("settings") }
    // F1: help for the page you are on. Ctrl+K / Ctrl+F: the search box.
    Shortcut { sequence: "F1"; enabled: window.inApp; onActivated: toolbar.openHelp() }
    Shortcut { sequences: ["Ctrl+K", "Ctrl+F"]; enabled: window.inApp; onActivated: toolbar.focusSearch() }
    // F11: true full screen (no title bar or taskbar) and back to a maximised window.
    Shortcut {
        sequences: ["F11"]
        onActivated: window.visibility === Window.FullScreen ? window.showMaximized() : window.showFullScreen()
    }
    Shortcut { sequence: "Ctrl+Shift+L"; onActivated: window.transitionTheme(function () { Theme.setMode(Theme.dark ? "light" : "dark") }) }

    ToastHost {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.bottomMargin: Theme.space.lg
        anchors.rightMargin: Theme.space.lg
        z: 900
    }

    // Setup, sign-in, password and profile screens shown before the app.
    Loader {
        id: gate
        objectName: "gate"
        anchors.fill: parent
        active: !window.inApp
        source: window.gatePages[Session.stage] || ""
        z: 800
        onLoaded: {
            item.opacity = 0
            gateFade.restart()
        }
        NumberAnimation { id: gateFade; target: gate.item; property: "opacity"; to: 1; duration: Theme.motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
    }

    // Before sign-in there is no toolbar: the top of the window moves it.
    WindowDragArea {
        visible: !window.inApp
        width: parent.width
        height: 44
        z: 850
    }

    WindowControls {
        window: window
        x: 18
        y: 18
        z: 1500
    }

    // A hairline edge when the window floats (a maximised window needs none).
    Rectangle {
        anchors.fill: parent
        visible: !window.maximised
        color: "transparent"
        border.width: 1
        border.color: Theme.colors.border
        z: 1400
    }

    // Resize from any edge or corner while the window is not maximised.
    component ResizeGrip: MouseArea {
        required property int edges
        visible: !window.maximised
        z: 1600
        acceptedButtons: Qt.LeftButton
        onPressed: window.startSystemResize(edges)
    }
    readonly property int grip: 6
    ResizeGrip { edges: Qt.LeftEdge; x: 0; y: window.grip; width: window.grip; height: parent.height - 2 * window.grip; cursorShape: Qt.SizeHorCursor }
    ResizeGrip { edges: Qt.RightEdge; x: parent.width - window.grip; y: window.grip; width: window.grip; height: parent.height - 2 * window.grip; cursorShape: Qt.SizeHorCursor }
    ResizeGrip { edges: Qt.TopEdge; x: window.grip; y: 0; width: parent.width - 2 * window.grip; height: 4; cursorShape: Qt.SizeVerCursor }
    ResizeGrip { edges: Qt.BottomEdge; x: window.grip; y: parent.height - window.grip; width: parent.width - 2 * window.grip; height: window.grip; cursorShape: Qt.SizeVerCursor }
    ResizeGrip { edges: Qt.TopEdge | Qt.LeftEdge; x: 0; y: 0; width: window.grip; height: window.grip; cursorShape: Qt.SizeFDiagCursor }
    ResizeGrip { edges: Qt.BottomEdge | Qt.RightEdge; x: parent.width - window.grip; y: parent.height - window.grip; width: window.grip; height: window.grip; cursorShape: Qt.SizeFDiagCursor }
    ResizeGrip { edges: Qt.TopEdge | Qt.RightEdge; x: parent.width - window.grip; y: 0; width: window.grip; height: window.grip; cursorShape: Qt.SizeBDiagCursor }
    ResizeGrip { edges: Qt.BottomEdge | Qt.LeftEdge; x: 0; y: parent.height - window.grip; width: window.grip; height: window.grip; cursorShape: Qt.SizeBDiagCursor }

    // Snapshot of the previous theme, faded out after a theme change.
    Image {
        id: fade
        anchors.fill: parent
        visible: false
        z: 1000
        NumberAnimation on opacity {
            id: fadeOut
            running: false
            to: 0
            duration: Theme.motion.standard + 60
            easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing
            onFinished: { fade.visible = false; fade.source = "" }
        }
    }
}
