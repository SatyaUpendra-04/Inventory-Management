import QtQuick
import QtQuick.Controls.Basic
import "../components"

// Help: the user guide. Topics (or search results) on the left, the article on the right.
// Articles come from ui/help/*.txt through the Help view-model; links inside them open other
// articles ("help:") or app pages ("go:").
Item {
    id: page

    property var section: ({})
    readonly property var a: Help.current
    readonly property bool searching: Help.query.trim() !== ""

    function openTopic(topicId) {
        if (!topicId) return
        Help.open(topicId)
        article.contentY = 0
    }
    function follow(link) {
        if (link.indexOf("help:") === 0) page.openTopic(link.slice(5))
        else if (link.indexOf("go:") === 0) Shell.navigate(link.slice(3))
    }
    function takeOpen() {
        var wanted = Shell.takeOpen("help")
        if (wanted) page.openTopic(wanted)
    }

    Component.onCompleted: {
        Help.setQuery("")
        if (!Help.current.id) Help.open("")
        takeOpen()
    }
    Connections {
        target: Shell
        function onOpenRequested(key) { if (key === "help") page.takeOpen() }
    }

    // ------------------------------------------------------------------ topic list
    Rectangle {
        id: index
        width: 300
        height: parent.height
        color: Theme.colors.sidebar
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Theme.colors.divider }

        AppTextField {
            id: helpSearch
            objectName: "helpSearch"
            x: Theme.space.md
            y: Theme.space.md
            width: parent.width - Theme.space.md * 2
            placeholder: qsTr("Search help, e.g. return a drone")
            iconName: "search"
            onTextChanged: Help.setQuery(text)
            onAccepted: if (Help.results.length) page.openTopic(Help.results[0].id)
        }

        ListView {
            id: topics
            anchors.top: helpSearch.bottom
            anchors.topMargin: Theme.space.sm
            anchors.bottom: parent.bottom
            width: parent.width
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            model: page.searching ? Help.results : flat
            readonly property var flat: {
                var out = []
                for (var g = 0; g < Help.groups.length; ++g)
                    for (var t = 0; t < Help.groups[g].topics.length; ++t)
                        out.push(Help.groups[g].topics[t])
                return out
            }
            section.property: page.searching ? "" : "group"
            section.delegate: Txt {
                required property string section
                width: ListView.view.width
                height: 32
                leftPadding: Theme.space.md
                topPadding: 12
                text: section
                variant: "caption"
                font.weight: Theme.type.semibold
                muted: true
            }
            delegate: AbstractButton {
                id: row
                required property var modelData
                readonly property bool current: page.a.id === modelData.id
                x: Theme.space.xs
                width: ListView.view.width - Theme.space.xs * 2
                height: page.searching ? Math.max(56, body.implicitHeight + 14) : 32
                hoverEnabled: true
                onClicked: page.openTopic(modelData.id)
                Accessible.name: modelData.title
                background: Rectangle {
                    radius: Theme.radius.sm
                    color: row.current ? Theme.colors.accentSubtle : row.hovered ? Theme.colors.element : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                }
                contentItem: Column {
                    id: body
                    leftPadding: Theme.space.sm
                    topPadding: page.searching ? 7 : 0
                    spacing: 2
                    Txt {
                        width: row.width - Theme.space.md
                        height: page.searching ? implicitHeight : 32
                        verticalAlignment: Text.AlignVCenter
                        text: row.modelData.title
                        elide: Text.ElideRight
                        color: row.current ? Theme.colors.accentText : Theme.colors.text
                        font.weight: row.current ? Theme.type.semibold : Theme.type.regular
                    }
                    Txt {
                        visible: page.searching
                        width: row.width - Theme.space.md
                        text: row.modelData.snippet || ""
                        variant: "caption"
                        muted: true
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }
            Txt {
                visible: page.searching && Help.results.length === 0
                x: Theme.space.md
                y: Theme.space.md
                width: parent.width - Theme.space.md * 2
                wrapMode: Text.WordWrap
                muted: true
                text: qsTr("No article matches. Try fewer or simpler words, such as \"battery\" or \"check out\".")
            }
        }
    }

    // ------------------------------------------------------------------ article
    Flickable {
        id: article
        objectName: "helpArticle"
        anchors.left: index.right
        anchors.right: parent.right
        height: parent.height
        contentHeight: column.height + Theme.space.xxl * 2
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: column
            readonly property real measure: Math.min(760, article.width - Theme.space.xl * 2)
            x: Math.max(Theme.space.xl, (article.width - measure) / 2)
            y: Theme.space.xl
            width: measure
            spacing: Theme.space.md

            // The article slides in softly whenever it changes.
            opacity: 1
            transform: Translate { id: slide; y: 0 }
            Connections {
                target: Help
                function onCurrentChanged() {
                    if (Theme.reducedMotion) return
                    column.opacity = 0; slide.y = 10; reveal.restart()
                }
            }
            ParallelAnimation {
                id: reveal
                NumberAnimation { target: column; property: "opacity"; to: 1; duration: Theme.motion.page
                                  easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                NumberAnimation { target: slide; property: "y"; to: 0; duration: Theme.motion.page
                                  easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
            }

            Txt { text: (page.a.group || "") + "  ·  " + qsTr("%1 of %2").arg(page.a.position || 0).arg(page.a.count || 0)
                  variant: "caption"; muted: true }
            Txt { width: parent.width; text: page.a.title || ""; variant: "title1"; wrapMode: Text.WordWrap }
            Txt { width: parent.width; text: page.a.summary || ""; muted: true; wrapMode: Text.WordWrap; font.pixelSize: Theme.type.headline }
            Rectangle { width: parent.width; height: 1; color: Theme.colors.divider }

            Repeater {
                model: page.a.blocks || []
                delegate: Loader {
                    id: block
                    required property var modelData
                    width: column.width
                    sourceComponent: ({ h2: heading2, h3: heading3, p: paragraph, steps: steps, bullets: bullets,
                                        callout: callout, button: goButton })[modelData.type] || paragraph
                }
            }

            // Previous / next, so the guide can be read straight through.
            Row {
                width: parent.width
                spacing: Theme.space.md
                topPadding: Theme.space.lg
                Repeater {
                    model: [{ key: "previous", label: qsTr("Previous") }, { key: "next", label: qsTr("Next") }]
                    delegate: AbstractButton {
                        id: step
                        required property var modelData
                        readonly property var target: page.a[modelData.key] || ({})
                        visible: !!target.id
                        width: (column.width - Theme.space.md) / 2
                        height: 64
                        hoverEnabled: true
                        onClicked: page.openTopic(target.id)
                        Accessible.name: modelData.label + ": " + (target.title || "")
                        background: Rectangle {
                            radius: Theme.radius.md
                            color: step.hovered ? Theme.colors.elementHover : Theme.colors.element
                            border.width: 1
                            border.color: Theme.colors.divider
                            Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                        }
                        contentItem: Column {
                            leftPadding: Theme.space.md
                            rightPadding: Theme.space.md
                            topPadding: 12
                            spacing: 2
                            Txt { width: step.width - Theme.space.md * 2; text: step.modelData.label; variant: "caption"; muted: true
                                  horizontalAlignment: step.modelData.key === "next" ? Text.AlignRight : Text.AlignLeft }
                            Txt { width: step.width - Theme.space.md * 2; text: step.target.title || ""; variant: "bodyStrong"
                                  elide: Text.ElideRight; color: Theme.colors.accentText
                                  horizontalAlignment: step.modelData.key === "next" ? Text.AlignRight : Text.AlignLeft }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ block kinds
    component Rich: Txt {
        textFormat: Text.StyledText
        wrapMode: Text.WordWrap
        linkColor: Theme.colors.accentText
        lineHeight: 1.18
        onLinkActivated: function (link) { page.follow(link) }
        HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor }
    }

    Component {
        id: heading2
        Txt { text: parent ? parent.modelData.text : ""; variant: "title3"; wrapMode: Text.WordWrap
              topPadding: Theme.space.md; textFormat: Text.StyledText }
    }
    Component {
        id: heading3
        Txt { text: parent ? parent.modelData.text : ""; variant: "headline"; wrapMode: Text.WordWrap
              topPadding: Theme.space.xs; textFormat: Text.StyledText }
    }
    Component {
        id: paragraph
        Rich { text: parent ? parent.modelData.text : "" }
    }
    Component {
        id: steps
        Column {
            id: list
            readonly property var items: parent ? parent.modelData.items : []
            spacing: Theme.space.sm
            Repeater {
                model: list.items
                delegate: Item {
                    required property string modelData
                    required property int index
                    width: list.width
                    height: Math.max(26, stepText.implicitHeight)
                    Rectangle {
                        width: 24; height: 24; radius: 12
                        color: Theme.colors.accentSubtle
                        border.width: 1
                        border.color: Theme.colors.accentBorder
                        Txt { anchors.centerIn: parent; text: index + 1; variant: "caption"
                              font.weight: Theme.type.semibold; color: Theme.colors.accentText }
                    }
                    Rich { id: stepText; x: 36; y: 2; width: parent.width - 36; text: modelData }
                }
            }
        }
    }
    Component {
        id: bullets
        Column {
            id: list
            readonly property var items: parent ? parent.modelData.items : []
            spacing: Theme.space.xs
            Repeater {
                model: list.items
                delegate: Item {
                    required property string modelData
                    width: list.width
                    height: bulletText.implicitHeight
                    Rectangle { x: 8; y: 9; width: 6; height: 6; radius: 3; color: Theme.colors.textMuted }
                    Rich { id: bulletText; x: 24; width: parent.width - 24; text: modelData }
                }
            }
        }
    }
    Component {
        id: callout
        Rectangle {
            id: box
            readonly property string tone: parent ? parent.modelData.tone : "note"
            readonly property var look: ({
                tip: { icon: "bulb", label: qsTr("Tip"), bg: Theme.colors.accentSubtle, edge: Theme.colors.accentBorder, ink: Theme.colors.accentText },
                note: { icon: "info", label: qsTr("Good to know"), bg: Theme.colors.element, edge: Theme.colors.border, ink: Theme.colors.text },
                warning: { icon: "alert", label: qsTr("Careful"), bg: Theme.colors.warningBg, edge: Theme.colors.warningBorder, ink: Theme.colors.warningText },
                admin: { icon: "users", label: qsTr("Administrators"), bg: Theme.colors.element, edge: Theme.colors.border, ink: Theme.colors.text }
            })[tone] || ({ icon: "info", label: "", bg: Theme.colors.element, edge: Theme.colors.border, ink: Theme.colors.text })
            height: calloutBody.implicitHeight + Theme.space.md * 2
            radius: Theme.radius.md
            color: look.bg
            border.width: 1
            border.color: look.edge
            Icon { x: Theme.space.md; y: Theme.space.md + 1; name: box.look.icon; size: 18; color: box.look.ink }
            Column {
                id: calloutBody
                x: Theme.space.md + 28
                y: Theme.space.md
                width: box.width - Theme.space.md * 2 - 28
                spacing: 2
                Txt { text: box.look.label; variant: "bodyStrong"; color: box.look.ink }
                Rich { width: parent.width; text: box.parent ? box.parent.modelData.text : "" }
            }
        }
    }
    Component {
        id: goButton
        Item {
            height: 44
            readonly property var b: parent ? parent.modelData : ({})
            AppButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "primary"
                iconName: parent.b.target && parent.b.target.indexOf("help:") === 0 ? "book" : "chevron-right"
                text: parent.b.text || ""
                onClicked: page.follow(parent.b.target)
            }
        }
    }
}
