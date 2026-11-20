import QtQuick
import QtQuick.Controls.Basic

// One item of equipment, the same everywhere it is listed (kit checklist, check-out cart):
// a status mark, the tag, make and model, and the one thing worth knowing, coloured by
// its tone (success / warning / danger / neutral). The phone app draws the same row.
Rectangle {
    id: row

    property var item: ({})
    property var fitted: item.fitted || []
    property string actionText: ""
    property bool showAction: actionText !== ""
    property bool prominent: false        // e.g. "Swap for …": always fully visible, outlined
    signal action()
    // a long note (usually a problem) goes on its own line so the item stays readable
    readonly property bool noteBelow: (item.note || "").length > 22

    readonly property color toneColor: item.tone === "danger" ? Theme.colors.dangerText
                                     : item.tone === "warning" ? Theme.colors.warningText
                                     : item.tone === "success" ? Theme.colors.successText
                                     : Theme.colors.textMuted
    readonly property string mark: item.tone === "danger" ? "circle-x"
                                 : item.tone === "warning" ? "alert"
                                 : item.tone === "success" ? "circle-check" : "circle-minus"

    width: parent ? parent.width : 400
    height: body.implicitHeight + Theme.space.sm * 2
    radius: Theme.radius.sm
    color: hover.hovered ? Theme.colors.elementHover : Theme.colors.element
    Behavior on color { ColorAnimation { duration: Theme.motion.micro } }

    HoverHandler { id: hover }

    Row {
        id: body
        x: Theme.space.sm
        y: Theme.space.sm
        width: parent.width - Theme.space.sm * 2
        spacing: Theme.space.sm

        Icon { name: row.mark; color: row.toneColor; size: 18; anchors.verticalCenter: parent.verticalCenter }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 18 - parent.spacing * 2 - (actionButton.visible ? actionButton.width + parent.spacing : 0)
            spacing: 2
            Row {
                width: parent.width
                spacing: Theme.space.sm
                Txt { id: tagText; text: row.item.tag || ""; variant: "bodyStrong" }
                Txt {
                    width: parent.width - tagText.width - (noteText.visible ? noteText.width + parent.spacing : 0) - parent.spacing
                    text: row.item.model || row.item.kind || ""
                    muted: true
                    elide: Text.ElideRight
                }
                Txt { id: noteText; visible: !row.noteBelow; text: row.item.note || ""; color: row.toneColor; variant: "caption"
                      anchors.verticalCenter: parent.verticalCenter }
            }
            Txt {
                visible: row.noteBelow
                width: parent.width
                text: row.item.note || ""
                color: row.toneColor
                variant: "caption"
                wrapMode: Text.WordWrap
            }
            Txt {
                visible: row.fitted.length > 0
                width: parent.width
                text: qsTr("Fitted: %1").arg(row.fitted.join(", "))
                variant: "caption"
                muted: true
                elide: Text.ElideRight
            }
        }
        AppButton {
            id: actionButton
            visible: row.showAction
            anchors.verticalCenter: parent.verticalCenter
            compact: true
            variant: row.prominent ? "secondary" : "ghost"
            text: row.actionText
            opacity: row.prominent || hover.hovered ? 1 : 0.55
            Behavior on opacity { NumberAnimation { duration: Theme.motion.micro } }
            onClicked: row.action()
        }
    }
}
