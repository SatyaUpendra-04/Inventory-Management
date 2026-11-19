import QtQuick
import QtQuick.Controls.Basic

// A read-only report table: headers, rows of text, right-aligned number columns, and an
// optional twelve-month sparkline per row.
//
// Each column is as wide as its widest text (capped). When the columns fit, spare room is
// shared in proportion; when they do not, nothing is squeezed: the table scrolls sideways
// and the header row scrolls with it, staying pinned to the top.
Item {
    id: root

    property var headers: []
    property var rows: []
    property var numeric: []
    property var spark: []          // one list of twelve numbers per row (optional)
    property var sparkLabels: []
    property string emptyText: qsTr("Nothing to report for this period.")
    readonly property bool hasSpark: spark.length === rows.length && spark.length > 0
    readonly property real sparkWidth: hasSpark ? 150 : 0
    readonly property real gutter: Theme.space.md

    Txt { id: probe; visible: false; variant: "bodyStrong" }
    FontMetrics { id: metrics; font: probe.font }

    readonly property var natural: {
        var w = []
        for (var c = 0; c < headers.length; ++c) {
            var widest = metrics.advanceWidth(String(headers[c]))
            for (var r = 0; r < Math.min(rows.length, 80); ++r)
                widest = Math.max(widest, metrics.advanceWidth(String(rows[r][c])))
            w.push(Math.min(300, widest) + Theme.space.sm + 8)
        }
        return w
    }
    readonly property real available: Math.max(0, width - gutter * 2 - sparkWidth)
    readonly property real naturalSum: natural.reduce(function (a, b) { return a + b }, 0)
    readonly property var widths: naturalSum > 0 && naturalSum < available
                                  ? natural.map(function (w) { return w * available / naturalSum })
                                  : natural
    readonly property real tableWidth: Math.max(width, (naturalSum < available ? available : naturalSum)
                                                + sparkWidth + gutter * 2)
    function colWidth(c) { return widths[c] || 0 }
    function isNumeric(c) { return numeric.indexOf(c) >= 0 }

    // Header row: outside the list so it stays put vertically; follows sideways scrolling.
    Item {
        id: head
        width: parent.width
        height: 39
        clip: true
        Row {
            x: root.gutter - list.contentX
            height: 38
            Repeater {
                model: root.headers
                delegate: Txt {
                    required property string modelData
                    required property int index
                    width: root.colWidth(index)
                    height: 38
                    text: modelData
                    variant: "caption"
                    font.weight: Theme.type.semibold
                    muted: true
                    elide: Text.ElideRight
                    horizontalAlignment: root.isNumeric(index) ? Text.AlignRight : Text.AlignLeft
                    rightPadding: Theme.space.sm
                }
            }
            Txt { visible: root.hasSpark; width: root.sparkWidth; height: 38; text: qsTr("By month"); variant: "caption"
                  font.weight: Theme.type.semibold; muted: true; leftPadding: Theme.space.sm }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.colors.divider }
    }

    ListView {
        id: list
        anchors.fill: parent
        anchors.topMargin: 39
        clip: true
        model: root.rows
        contentWidth: root.tableWidth
        flickableDirection: Flickable.AutoFlickIfNeeded
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        ScrollBar.horizontal: ScrollBar { policy: list.contentWidth > list.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }

        delegate: Item {
            id: line
            required property var modelData
            required property int index
            width: root.tableWidth
            height: 40
            Rectangle { anchors.fill: parent; color: line.index % 2 ? Theme.colors.element : "transparent"; opacity: 0.5 }
            Row {
                x: root.gutter
                height: parent.height
                Repeater {
                    model: line.modelData
                    delegate: Txt {
                        required property string modelData
                        required property int index
                        width: root.colWidth(index)
                        height: 40
                        text: modelData
                        elide: Text.ElideRight
                        variant: index === 0 ? "bodyStrong" : "body"
                        muted: modelData === "—"
                        horizontalAlignment: root.isNumeric(index) ? Text.AlignRight : Text.AlignLeft
                        rightPadding: Theme.space.sm
                        font.features: { "tnum": 1 }
                    }
                }
                // twelve-month sparkline
                Item {
                    id: sparkCell
                    visible: root.hasSpark
                    width: root.sparkWidth
                    height: 40
                    readonly property var values: root.hasSpark ? root.spark[line.index] : []
                    readonly property real peak: Math.max.apply(null, values.concat([0.0001]))
                    Row {
                        id: sparkBars
                        x: Theme.space.sm
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 10
                        height: 20
                        spacing: 2
                        Repeater {
                            model: sparkCell.values
                            delegate: Rectangle {
                                required property real modelData
                                required property int index
                                width: 9
                                height: Math.max(2, 20 * modelData / sparkCell.peak)
                                anchors.bottom: sparkBars.bottom
                                radius: 2
                                color: modelData > 0 ? Theme.colors.accent : Theme.colors.divider
                                ToolTip.visible: hover.containsMouse
                                ToolTip.text: (root.sparkLabels[index] || "") + ": " + modelData + " h"
                                MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                            }
                        }
                    }
                }
            }
        }
    }
    Txt { visible: root.rows.length === 0; anchors.centerIn: parent; text: root.emptyText; muted: true }
}
