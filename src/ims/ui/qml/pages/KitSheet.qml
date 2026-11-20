import QtQuick
import "../components"

// Create a kit, or manage it as a packing checklist: what its template asks for, what is
// packed, what is missing (with only matching items to add), extras; or break it up.
Sheet {
    id: sheet

    property bool isNew: true
    property bool confirmingBreakUp: false
    readonly property var d: Kits.detail

    width: Math.min(720, parent ? parent.width - 64 : 720)
    title: isNew ? qsTr("New kit") : (d.code ? d.code + "  ·  " + d.name : qsTr("Loading…"))
    subtitle: isNew ? qsTr("Give it a code and choose a template to check it against.")
                    : (d.templateName ? qsTr("Template: %1").arg(d.templateName) : qsTr("No template"))

    function openNew() {
        isNew = true
        Kits.clearError()
        code.text = ""; name.text = ""
        template.currentIndex = template.count > 1 ? 1 : 0
        site.currentIndex = 0
        open()
    }
    function show(kitId) {
        isNew = false
        confirmingBreakUp = false
        Kits.clearError()
        Kits.openKit(kitId)
        open()
    }

    Connections {
        target: Kits
        function onSaved(message) { if (sheet.opened && sheet.isNew) sheet.close() }
    }

    Column {
        width: parent.width
        spacing: Theme.space.md

        // ------------------------------------------------------------ new kit
        Column {
            visible: sheet.isNew
            width: parent.width
            spacing: Theme.space.md
            Row {
                width: parent.width
                spacing: Theme.space.md
                AppTextField { id: code; width: 180; label: qsTr("Code"); placeholder: "KIT-DRONE-01" }
                AppTextField { id: name; width: parent.width - 180 - parent.spacing; label: qsTr("Name"); placeholder: qsTr("e.g. Mapping kit 1") }
            }
            Row {
                width: parent.width
                spacing: Theme.space.md
                Column {
                    width: (parent.width - parent.spacing) / 2
                    spacing: 6
                    Txt { text: qsTr("Template"); variant: "caption"; font.weight: Theme.type.medium }
                    AppSelect { id: template; width: parent.width; model: sheet.opened ? Kits.templates() : []; textRole: "label"; valueRole: "value" }
                }
                Column {
                    width: (parent.width - parent.spacing) / 2
                    spacing: 6
                    Txt { text: qsTr("Home site"); variant: "caption"; font.weight: Theme.type.medium }
                    AppSelect { id: site; width: parent.width; model: Equipment.siteOptions; textRole: "label"; valueRole: "value" }
                }
            }
        }

        // ------------------------------------------------------------ existing kit
        // A packing checklist: each kind the template asks for, how many are packed,
        // and a slot to fill offering only matching items that are free.
        Column {
            visible: !sheet.isNew && sheet.d.kitId !== undefined
            width: parent.width
            spacing: Theme.space.md

            Column {
                width: parent.width
                spacing: 6
                Row {
                    width: parent.width
                    Txt {
                        width: parent.width - pill.width
                        text: sheet.d.wanted ? qsTr("Packed %1 of %2").arg(sheet.d.packed).arg(sheet.d.wanted)
                                             : qsTr("Nothing in this kit yet")
                        variant: "headline"
                    }
                    StatusPill {
                        id: pill
                        kind: (sheet.d.problems || 0) > 0 ? "danger" : (sheet.d.statusKind || "neutral")
                        text: (sheet.d.problems || 0) === 1 ? qsTr("1 problem")
                              : (sheet.d.problems || 0) > 1 ? qsTr("%1 problems").arg(sheet.d.problems)
                              : (sheet.d.statusLabel || "")
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 8
                    radius: 4
                    color: Theme.colors.element
                    Rectangle {
                        height: parent.height
                        radius: 4
                        width: sheet.d.wanted ? parent.width * Math.min(1, sheet.d.packed / sheet.d.wanted) : 0
                        color: sheet.d.packed >= sheet.d.wanted ? Theme.colors.successSolid : Theme.colors.warningSolid
                        Behavior on width { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutCubic } }
                    }
                }
            }

            Repeater {
                model: sheet.d.lines || []
                delegate: Rectangle {
                    id: line
                    required property var modelData
                    readonly property bool full: modelData.extra || modelData.missing === 0
                    width: parent.width
                    height: lineBody.implicitHeight + Theme.space.md * 2
                    radius: Theme.radius.md
                    color: Theme.colors.surfaceRaised
                    border.width: 1
                    border.color: line.full ? Theme.colors.divider : Theme.colors.warningBorder

                    Column {
                        id: lineBody
                        x: Theme.space.md
                        y: Theme.space.md
                        width: parent.width - Theme.space.md * 2
                        spacing: Theme.space.xs

                        Row {
                            width: parent.width
                            spacing: Theme.space.sm
                            Icon { name: line.modelData.icon; size: 20; color: Theme.colors.accentText; anchors.verticalCenter: parent.verticalCenter }
                            Txt {
                                width: parent.width - 20 - count.width - parent.spacing * 2
                                text: line.modelData.title
                                variant: "bodyStrong"
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Rectangle {
                                id: count
                                width: countText.implicitWidth + 16
                                height: 22
                                radius: 11
                                color: line.modelData.extra ? Theme.colors.element
                                       : line.full ? Theme.colors.successBg : Theme.colors.warningBg
                                Txt {
                                    id: countText
                                    anchors.centerIn: parent
                                    variant: "caption"
                                    color: line.modelData.extra ? Theme.colors.textMuted
                                           : line.full ? Theme.colors.successText : Theme.colors.warningText
                                    text: line.modelData.extra ? qsTr("Extra")
                                          : line.modelData.spare > 0
                                            ? qsTr("%1 of %2 · %3 spare").arg(line.modelData.count)
                                                  .arg(line.modelData.needed).arg(line.modelData.spare)
                                          : qsTr("%1 of %2").arg(line.modelData.count).arg(line.modelData.needed)
                                }
                            }
                        }
                        Repeater {
                            model: line.modelData.items
                            delegate: ItemRow {
                                required property var modelData
                                width: lineBody.width
                                item: modelData
                                actionText: Kits.canManage ? qsTr("Remove") : ""
                                onAction: Kits.removeMember(sheet.d.kitId, sheet.d.version, modelData.assetId)
                            }
                        }
                        // the empty slot (or, once full, room for spares): only free items of this kind
                        Rectangle {
                            visible: line.modelData.missing > 0
                                     || (Kits.canManage && line.modelData.candidates.length > 0)
                            width: parent.width
                            height: 44
                            radius: Theme.radius.sm
                            color: "transparent"
                            border.width: 1
                            border.color: line.modelData.missing > 0 ? Theme.colors.controlBorder : Theme.colors.divider
                            Row {
                                x: Theme.space.sm
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.space.sm
                                Icon { name: "plus"; size: 18; color: Theme.colors.textMuted; anchors.verticalCenter: parent.verticalCenter }
                                Txt {
                                    visible: !Kits.canManage || line.modelData.candidates.length === 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    muted: true
                                    text: line.modelData.candidates.length === 0
                                          ? qsTr("%1 more needed · none free in store").arg(line.modelData.missing)
                                          : qsTr("%1 more needed").arg(line.modelData.missing)
                                }
                                AppSelect {
                                    id: slotPick
                                    visible: Kits.canManage && line.modelData.candidates.length > 0
                                    width: Math.min(340, lineBody.width - 160)
                                    model: line.modelData.candidates
                                    textRole: "label"
                                    valueRole: "value"
                                }
                                AppButton {
                                    visible: slotPick.visible
                                    compact: true
                                    text: line.modelData.missing > 0 ? qsTr("Add") : qsTr("Add a spare")
                                    onClicked: Kits.addMember(sheet.d.kitId, sheet.d.version, slotPick.currentValue)
                                }
                            }
                        }
                    }
                }
            }

            Row {
                visible: Kits.canManage && (sheet.d.extraCandidates || []).length > 0
                spacing: Theme.space.xs
                AppSelect {
                    id: candidate
                    width: 360
                    model: sheet.d.extraCandidates || []
                    textRole: "label"
                    valueRole: "value"
                }
                AppButton {
                    text: qsTr("Add something else")
                    onClicked: Kits.addMember(sheet.d.kitId, sheet.d.version, candidate.currentValue)
                }
            }
            Row {
                visible: Kits.canManage
                spacing: Theme.space.xs
                AppButton { visible: !sheet.confirmingBreakUp; compact: true; variant: "ghost"; iconName: "x"; text: qsTr("Break up kit…"); onClicked: sheet.confirmingBreakUp = true }
                Txt { visible: sheet.confirmingBreakUp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("The equipment stays registered."); color: Theme.colors.dangerText }
                AppButton { visible: sheet.confirmingBreakUp; compact: true; text: qsTr("Keep"); onClicked: sheet.confirmingBreakUp = false }
                AppButton { visible: sheet.confirmingBreakUp; compact: true; variant: "danger"; text: qsTr("Break up")
                            onClicked: { Kits.breakUp(sheet.d.kitId, sheet.d.version); sheet.close() } }
            }
        }

        ErrorBanner { text: Kits.error }
    }

    actions: [
        AppButton { text: sheet.isNew ? qsTr("Cancel") : qsTr("Close"); onClicked: sheet.close() },
        AppButton {
            visible: sheet.isNew
            variant: "primary"
            text: qsTr("Create kit")
            busy: Tasks.busy
            enabled: !Tasks.busy
            onClicked: Kits.create({ code: code.text, name: name.text, templateId: template.currentValue || "",
                                     homeSiteId: site.currentValue || "" })
        }
    ]
}
