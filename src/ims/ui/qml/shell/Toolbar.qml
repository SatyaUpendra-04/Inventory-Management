import QtQuick
import QtQuick.Controls.Basic
import "../components"

// Page title, search and quick actions.
Rectangle {
    id: toolbar

    signal toggleTheme()

    implicitHeight: 60
    color: Theme.colors.window

    // The toolbar is the title bar: drag to move the window, double-click to maximise.
    WindowDragArea { anchors.fill: parent }

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Theme.colors.divider
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: Theme.space.lg
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: actions.left
        anchors.rightMargin: Theme.space.md
        spacing: 1
        Txt {
            text: Shell.currentSection.title
            variant: "title3"
            elide: Text.ElideRight
            width: parent.width
        }
        Txt {
            text: Shell.currentSection.summary
            variant: "caption"
            muted: true
            elide: Text.ElideRight
            width: parent.width
        }
    }

    Row {
        id: actions
        anchors.right: parent.right
        anchors.rightMargin: Theme.space.lg
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.space.xs

        AppTextField {
            id: searchBox
            objectName: "globalSearch"
            width: 280
            placeholder: qsTr("Search everything  (Ctrl+K)")
            iconName: "search"
            navigable: true
            anchors.verticalCenter: parent.verticalCenter
            property int selected: 0
            onTextChanged: { selected = 0; Search.setQuery(text) }
            onAccepted: toolbar.choose(selected)
            onNavigate: function (key) {
                if (key === Qt.Key_Escape) { text = ""; return }
                var n = Search.results.length
                if (n) selected = (selected + (key === Qt.Key_Down ? 1 : n - 1)) % n
            }
            field.onActiveFocusChanged: if (field.activeFocus) Search.prepare()
        }
        IconButton {
            iconName: "help"
            tip: qsTr("Help for this page (F1)")
            anchors.verticalCenter: parent.verticalCenter
            onClicked: toolbar.openHelp()
        }
        IconButton {
            iconName: "bell"
            tip: qsTr("Alerts")
            anchors.verticalCenter: parent.verticalCenter
            Accessible.name: Alerts.count ? (Alerts.count === 1 ? qsTr("Alerts, 1 needs attention") : qsTr("Alerts, %1 need attention").arg(Alerts.count)) : qsTr("Alerts")
            onClicked: alertsSheet.show()
            Badge { count: Alerts.count; kind: Alerts.urgentCount ? "danger" : "accent"
                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: -2 }
        }
        IconButton {
            iconName: Theme.dark ? "sun" : "moon"
            tip: Theme.dark ? qsTr("Switch to light") : qsTr("Switch to dark")
            anchors.verticalCenter: parent.verticalCenter
            onClicked: toolbar.toggleTheme()
        }
    }

    AlertsSheet { id: alertsSheet }

    // ------------------------------------------------------------------ search
    function focusSearch() { searchBox.field.forceActiveFocus(); searchBox.field.selectAll() }
    function openHelp() { Shell.open("help", Help.contextFor(Shell.current)) }
    function choose(index) {
        if (!Search.results.length) return
        Search.choose(Math.max(0, Math.min(index, Search.results.length - 1)))
        searchBox.text = ""   // hides the results (they follow the text)
        searchBox.field.focus = false
    }

    Popup {
        id: results
        objectName: "searchResults"
        x: actions.x + searchBox.x + searchBox.width - width
        y: toolbar.height - 6
        width: 440
        height: Search.results.length ? Math.min(460, list.contentHeight + Theme.space.sm * 2) : 64
        padding: Theme.space.sm
        // Shown while there is text in a focused search box; never opened or closed by hand.
        visible: searchBox.text !== "" && searchBox.field.activeFocus
        closePolicy: Popup.NoAutoClose
        focus: false
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.micro
                              easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
            NumberAnimation { property: "scale"; from: Theme.reducedMotion ? 1 : 0.97; to: 1; duration: Theme.motion.standard
                              easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
        }
        background: Card { elevation: "high"; radius: Theme.radius.md; fill: Theme.colors.surfaceRaised }

        ListView {
            id: list
            anchors.fill: parent
            clip: true
            model: Search.results
            currentIndex: searchBox.selected
            boundsBehavior: Flickable.StopAtBounds
            section.property: "group"
            section.delegate: Txt {
                required property string section
                width: ListView.view.width
                height: 26
                leftPadding: Theme.space.xs
                topPadding: 6
                text: section
                variant: "caption"
                font.weight: Theme.type.semibold
                muted: true
            }
            delegate: AbstractButton {
                id: hit
                required property var modelData
                required property int index
                readonly property bool active: index === searchBox.selected
                width: ListView.view.width
                height: 46
                hoverEnabled: true
                onHoveredChanged: if (hovered) searchBox.selected = index
                onClicked: toolbar.choose(index)
                Accessible.name: modelData.title
                background: Rectangle {
                    radius: Theme.radius.sm
                    color: hit.active ? Theme.colors.accentSubtle : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                }
                contentItem: Row {
                    leftPadding: Theme.space.xs
                    spacing: Theme.space.sm
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: hit.modelData.icon; size: 18
                           color: hit.active ? Theme.colors.accentText : Theme.colors.textMuted }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: hit.width - 44
                        Txt { width: parent.width; text: hit.modelData.title; variant: "bodyStrong"; elide: Text.ElideRight }
                        Txt { width: parent.width; text: hit.modelData.subtitle; variant: "caption"; muted: true; elide: Text.ElideRight }
                    }
                }
            }
        }
        Txt {
            visible: Search.results.length === 0
            anchors.centerIn: parent
            text: qsTr("Nothing found. Try a tag, a name, or a few words of a question.")
            muted: true
        }
    }
}
