import QtQuick

// Makes the item it fills act as the window's title bar: drag to move (Windows snap still
// works, since the system does the moving) and double-click to maximise or restore.
Item {
    id: root

    DragHandler {
        target: null
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onActiveChanged: if (active && root.Window.window) root.Window.window.startSystemMove()
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        onDoubleTapped: {
            var w = root.Window.window
            if (!w) return
            if (w.visibility === Window.Maximized) w.showNormal()
            else w.showMaximized()
        }
    }
}
