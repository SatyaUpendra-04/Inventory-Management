import QtQuick
import QtQuick.Controls.Basic
import "../components"

// Check equipment out to a project, like a shop and a cart: pick a category tile (kits,
// drones, batteries, DGPS, field kit) and add things; the cart on the right shows each
// item with its problem on the item itself, a ready one of the same kind to swap in,
// the crew and the GCP banners. Everything is checked again, under lock, on Check out.
Sheet {
    id: sheet

    readonly property var c: Deployments.choices
    readonly property var r: Deployments.readiness
    property string presetProject: ""
    property string reservationId: ""     // set when checking out an approved reservation
    property var presetGcp: ({})
    property var kitIds: []
    property var assetIds: []
    property string tile: "kits"
    readonly property var cart: (kitIds.length + assetIds.length) > 0 ? (r.cart || []) : []

    width: Math.min(1180, parent ? parent.width - 64 : 1180)
    title: qsTr("Check out equipment")
    subtitle: reservationId ? qsTr("From the approved reservation. Add the crew; you can still change the equipment.")
                            : qsTr("Pick kits and items on the left; everything is checked in the cart on the right.")

    function iso(picker) { return picker.hasDate ? Qt.formatDate(picker.selectedDate, "yyyy-MM-dd") : "" }
    function values() {
        return {
            projectId: project.currentValue || "", deployedOn: iso(day),
            kitIds: kitIds, assetIds: assetIds, crewIds: crew.selected,
            gcpQuantity: gcpStore.currentValue ? gcp.text : "0", gcpSiteId: gcpStore.currentValue || "",
            notes: notes.text, reservationId: reservationId
        }
    }
    function recheck() { if (sheet.opened) checkTimer.restart() }
    function has(list, v) { return list.indexOf(v) >= 0 }
    function toggleKit(v) { kitIds = has(kitIds, v) ? kitIds.filter(function (x) { return x !== v }) : kitIds.concat([v]); recheck() }
    function toggleItem(v) { assetIds = has(assetIds, v) ? assetIds.filter(function (x) { return x !== v }) : assetIds.concat([v]); recheck() }
    function swap(row) {
        if (row.kitId) Deployments.swapInKit(row.kitId, row.assetId, row.swap.assetId)
        else { assetIds = assetIds.map(function (x) { return x === row.assetId ? row.swap.assetId : x }); recheck() }
    }
    // the cart grouped: one group per chosen kit, then the single items
    function groups() {
        var out = [], byKit = {}
        for (var i = 0; i < cart.length; i++) {
            var row = cart[i], key = row.kitId || ""
            if (!(key in byKit)) { byKit[key] = { kitId: key, title: row.kit || qsTr("Single items"), items: [] }; out.push(byKit[key]) }
            byKit[key].items.push(row)
        }
        out.sort(function (a, b) { return (a.kitId ? 0 : 1) - (b.kitId ? 0 : 1) })
        return out
    }
    function shopModel() {
        var q = search.text.trim().toLowerCase()
        var list = tile === "kits" ? (c.kitCards || []) : (c.shop || []).filter(function (o) { return o.tile === tile })
        if (!q) return list
        return list.filter(function (o) {
            return ((o.tag || o.code || "") + " " + (o.kind || o.name || "") + " " + (o.model || o.summary || "")).toLowerCase().indexOf(q) >= 0
        })
    }

    function openFor(projectId) {
        reservationId = ""
        presetGcp = ({})
        presetProject = projectId || ""
        Deployments.clearError()
        Deployments.loadChoices()
        kitIds = []; assetIds = []; crew.selected = []
        gcp.text = ""; notes.text = ""; search.text = ""; tile = "kits"
        day.hasDate = true; day.selectedDate = new Date()
        open()
    }
    // Starts from an approved reservation: its project, kits, equipment and GCP banners.
    function openFromReservation(r) {
        openFor(r.projectId)
        reservationId = r.reservationId
        kitIds = r.kitIds || []
        assetIds = r.extraAssetIds || []
        presetGcp = { site: r.gcpSiteId || "", quantity: r.gcp ? String(r.gcp) : "" }
        gcp.text = presetGcp.quantity
    }
    onCChanged: {
        if (presetProject) project.selectValue(presetProject)
        if (presetGcp.site) gcpStore.selectValue(presetGcp.site)
        recheck()
    }

    Timer { id: checkTimer; interval: 250; onTriggered: Deployments.check(sheet.values()) }
    Connections {
        target: Deployments
        function onSaved() { if (sheet.opened) sheet.close() }
    }

    component Label: Txt { variant: "caption"; font.weight: Theme.type.medium }

    Column {
        width: parent.width
        spacing: Theme.space.md

        Row {
            width: parent.width
            spacing: Theme.space.md
            Column {
                width: parent.width - day.width - parent.spacing
                spacing: 6
                Label { text: qsTr("Project") }
                AppSelect {
                    id: project
                    width: parent.width
                    model: sheet.c.projects || []
                    textRole: "label"
                    valueRole: "value"
                    displayText: count === 0 ? qsTr("No open projects") : currentText
                    onActivated: sheet.recheck()
                }
            }
            AppDatePicker { id: day; width: 200; label: qsTr("Going out on"); onPicked: sheet.recheck() }
        }

        Row {
            width: parent.width
            spacing: Theme.space.lg

            // ------------------------------------------------------------ the shop
            Column {
                id: shopPane
                width: (parent.width - parent.spacing) * 0.55
                spacing: Theme.space.sm

                Flow {
                    width: parent.width
                    spacing: Theme.space.xs
                    Repeater {
                        model: sheet.c.tiles || []
                        delegate: Rectangle {
                            id: tileButton
                            required property var modelData
                            readonly property bool on: sheet.tile === modelData.key
                            width: tileRow.implicitWidth + Theme.space.md * 2
                            height: 36
                            radius: 18
                            color: on ? Theme.colors.accent : (tileHover.hovered ? Theme.colors.elementHover : Theme.colors.element)
                            Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                            Row {
                                id: tileRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon { name: tileButton.modelData.icon; size: 16; color: tileButton.on ? Theme.colors.onAccent : Theme.colors.text; anchors.verticalCenter: parent.verticalCenter }
                                Txt { text: tileButton.modelData.label; color: tileButton.on ? Theme.colors.onAccent : Theme.colors.text; anchors.verticalCenter: parent.verticalCenter }
                                Txt { text: tileButton.modelData.count; variant: "caption"; color: tileButton.on ? Theme.colors.onAccent : Theme.colors.textMuted; anchors.verticalCenter: parent.verticalCenter }
                            }
                            HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: sheet.tile = tileButton.modelData.key }
                        }
                    }
                }
                AppTextField { id: search; width: parent.width; placeholder: qsTr("Search tag, kind or make"); iconName: "search" }

                ListView {
                    id: shopList
                    width: parent.width
                    height: 440
                    clip: true
                    spacing: Theme.space.xs
                    boundsBehavior: Flickable.StopAtBounds
                    model: sheet.shopModel()
                    delegate: Loader {
                        required property var modelData
                        width: shopList.width
                        sourceComponent: sheet.tile === "kits" ? kitCard : itemCard
                        property var entry: modelData
                    }
                    Txt {
                        visible: shopList.count === 0
                        anchors.centerIn: parent
                        muted: true
                        text: sheet.tile === "kits" ? qsTr("No kits set up yet.") : qsTr("Nothing of this kind is free in store.")
                    }
                }
            }

            // ------------------------------------------------------------ the cart
            Rectangle {
                width: parent.width - shopPane.width - parent.spacing
                height: Math.max(cartBody.implicitHeight + Theme.space.md * 2, shopPane.height)
                radius: Theme.radius.lg
                color: Theme.colors.surfaceRaised
                border.width: 1
                border.color: Theme.colors.divider

                Column {
                    id: cartBody
                    x: Theme.space.md
                    y: Theme.space.md
                    width: parent.width - Theme.space.md * 2
                    spacing: Theme.space.sm

                    Row {
                        width: parent.width
                        Txt { width: parent.width - cartCount.width; text: qsTr("Cart"); variant: "headline" }
                        Txt { id: cartCount; muted: true; anchors.verticalCenter: parent.verticalCenter
                              text: sheet.cart.length === 1 ? qsTr("1 item") : qsTr("%1 items").arg(sheet.cart.length) }
                    }
                    Txt {
                        visible: sheet.cart.length === 0
                        width: parent.width
                        wrapMode: Text.WordWrap
                        muted: true
                        text: qsTr("Nothing yet. Add a kit, or pick items by category.")
                    }
                    Repeater {
                        model: sheet.groups()
                        delegate: Column {
                            id: group
                            required property var modelData
                            width: cartBody.width
                            spacing: 4
                            Row {
                                width: parent.width
                                Txt { width: parent.width - groupAction.width; text: group.modelData.title; variant: "caption"; font.weight: Theme.type.medium
                                      anchors.verticalCenter: parent.verticalCenter }
                                AppButton { id: groupAction; visible: !!group.modelData.kitId; compact: true; variant: "ghost"; text: qsTr("Remove kit")
                                            onClicked: sheet.toggleKit(group.modelData.kitId) }
                            }
                            Repeater {
                                model: group.modelData.items
                                delegate: ItemRow {
                                    required property var modelData
                                    width: group.width
                                    item: modelData
                                    prominent: !!modelData.swap && (!modelData.kitId || Kits.canManage)
                                    actionText: modelData.swap && (!modelData.kitId || Kits.canManage)
                                                ? qsTr("Swap for %1").arg(modelData.swap.tag)
                                                : (modelData.kitId ? "" : qsTr("Remove"))
                                    onAction: modelData.swap ? sheet.swap(modelData) : sheet.toggleItem(modelData.assetId)
                                }
                            }
                        }
                    }

                    Rectangle { width: parent.width; height: 1; color: Theme.colors.divider }
                    Label { text: qsTr("Crew") }
                    CheckList {
                        id: crew
                        width: parent.width
                        maxHeight: 132
                        model: sheet.c.crew || []
                        onToggled: sheet.recheck()
                    }
                    Row {
                        width: parent.width
                        spacing: Theme.space.sm
                        Column {
                            width: parent.width - (gcp.visible ? gcp.width + parent.spacing : 0)
                            spacing: 6
                            Label { text: qsTr("GCP banners from") }
                            AppSelect {
                                id: gcpStore
                                width: parent.width
                                model: sheet.c.stores || []
                                textRole: "label"
                                valueRole: "value"
                                onActivated: sheet.recheck()
                            }
                        }
                        AppTextField { id: gcp; visible: !!gcpStore.currentValue; width: 110; label: qsTr("How many"); onTextChanged: sheet.recheck() }
                    }

                    // what is left to sort out, in one place
                    Rectangle {
                        width: parent.width
                        height: verdict.implicitHeight + Theme.space.sm * 2
                        radius: Theme.radius.md
                        readonly property bool blocked: (sheet.r.problems || 0) > 0
                        visible: sheet.cart.length > 0 || (sheet.r.otherBlockers || []).length > 0
                        color: blocked ? Theme.colors.dangerBg : (sheet.r.ready ? Theme.colors.successBg : Theme.colors.element)
                        border.width: 1
                        border.color: blocked ? Theme.colors.dangerBorder : (sheet.r.ready ? Theme.colors.successBorder : Theme.colors.divider)
                        Behavior on color { ColorAnimation { duration: Theme.motion.standard } }
                        Column {
                            id: verdict
                            x: Theme.space.sm
                            y: Theme.space.sm
                            width: parent.width - Theme.space.sm * 2
                            spacing: 2
                            Txt {
                                width: parent.width
                                variant: "bodyStrong"
                                wrapMode: Text.WordWrap
                                color: (sheet.r.problems || 0) ? Theme.colors.dangerText : (sheet.r.ready ? Theme.colors.successText : Theme.colors.text)
                                text: (sheet.r.problems || 0) === 1 ? qsTr("1 problem to fix before it can go")
                                      : (sheet.r.problems || 0) > 1 ? qsTr("%1 problems to fix before it can go").arg(sheet.r.problems)
                                      : sheet.r.ready ? qsTr("Ready to go") : qsTr("Choose equipment and crew")
                            }
                            Repeater {
                                model: sheet.r.otherBlockers || []
                                delegate: Txt { required property string modelData; width: verdict.width; text: "•  " + modelData; color: Theme.colors.dangerText; wrapMode: Text.WordWrap }
                            }
                            Repeater {
                                model: sheet.r.otherWarnings || []
                                delegate: Txt { required property string modelData; width: verdict.width; text: "•  " + modelData; color: Theme.colors.warningText; wrapMode: Text.WordWrap }
                            }
                        }
                    }
                }
            }
        }
        AppTextField { id: notes; width: parent.width; label: qsTr("Notes (optional)") }
        ErrorBanner { text: Deployments.error }
    }

    // ---------------------------------------------------------------- shop cards
    Component {
        id: kitCard
        Rectangle {
            readonly property var k: parent ? parent.entry : ({})
            readonly property bool added: sheet.has(sheet.kitIds, k.value)
            readonly property color toneColor: k.tone === "danger" ? Theme.colors.dangerText
                                             : k.tone === "warning" ? Theme.colors.warningText : Theme.colors.successText
            height: 72
            radius: Theme.radius.md
            color: added ? Theme.colors.accentSubtle : Theme.colors.element
            border.width: added ? 1 : 0
            border.color: Theme.colors.accentBorder
            Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
            Row {
                x: Theme.space.md
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Theme.space.md * 2
                spacing: Theme.space.md
                Icon { name: k.icon || "layers"; size: 26; color: Theme.colors.accentText; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    width: parent.width - 26 - addKit.width - parent.spacing * 2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Row {
                        spacing: Theme.space.sm
                        Txt { text: k.code || ""; variant: "bodyStrong" }
                        Txt { text: k.name || ""; muted: true }
                    }
                    Row {
                        spacing: Theme.space.sm
                        Txt { text: k.note || ""; color: toneColor; variant: "caption" }
                        Txt { text: k.summary || ""; variant: "caption"; muted: true }
                    }
                }
                AppButton {
                    id: addKit
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    variant: added ? "ghost" : "primary"
                    iconName: added ? "check" : "plus"
                    text: added ? qsTr("Added") : qsTr("Add kit")
                    onClicked: sheet.toggleKit(k.value)
                }
            }
        }
    }
    Component {
        id: itemCard
        ItemRow {
            readonly property bool added: sheet.has(sheet.assetIds, item.assetId)
            item: parent ? parent.entry : ({})
            actionText: added ? qsTr("Added") : qsTr("Add")
            showAction: true
            color: added ? Theme.colors.accentSubtle : Theme.colors.element
            onAction: sheet.toggleItem(item.assetId)
        }
    }

    actions: [
        AppButton { text: qsTr("Cancel"); onClicked: sheet.close() },
        AppButton {
            variant: "primary"
            iconName: "send"
            text: sheet.cart.length ? qsTr("Check out %1").arg(sheet.cart.length) : qsTr("Check out")
            busy: Tasks.busy
            enabled: !Tasks.busy && !!sheet.r.ready && !!project.currentValue && sheet.cart.length > 0
            onClicked: Deployments.deploy(sheet.values())
        }
    ]
}
