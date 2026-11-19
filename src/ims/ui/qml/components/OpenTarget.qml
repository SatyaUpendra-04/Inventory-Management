import QtQuick

// Lets a page open one of its items when asked from elsewhere: a search result, an alert,
// or a help link. Put one on the page with the page's sidebar key and say how to open:
//
//     OpenTarget { key: "equipment"; onOpen: function (id) { assetSheet.show(id) } }
Item {
    id: root

    required property string key
    signal open(string itemId)

    function take() {
        var wanted = Shell.takeOpen(root.key)
        if (wanted) root.open(wanted)
    }

    // After the page has finished building (its sheets must exist first).
    Component.onCompleted: Qt.callLater(root.take)
    Connections {
        target: Shell
        function onOpenRequested(key) { if (key === root.key) root.take() }
    }
}
