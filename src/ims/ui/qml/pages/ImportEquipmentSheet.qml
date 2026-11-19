import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import "../components"

// Import equipment from an Excel workbook or a CSV file.
// 1. Start: download the template, then choose the filled-in file.
// 2. Preview: every row with what will happen to it; problems are listed first.
// 3. Done: what was imported, with the tags it was given.
Sheet {
    id: sheet

    width: Math.min(980, parent ? parent.width - 64 : 980)
    title: qsTr("Import equipment")
    subtitle: Importer.stage === "start"
              ? qsTr("Register many items at once from an Excel workbook (.xlsx) or a CSV file.")
              : Importer.fileName

    function start() { Importer.reset(); open() }
    readonly property var c: Importer.counts

    Column {
        width: parent.width
        spacing: Theme.space.md

        // ------------------------------------------------------------ 1. start
        Column {
            visible: Importer.stage === "start"
            width: parent.width
            spacing: Theme.space.md

            Repeater {
                model: [
                    { n: 1, title: qsTr("Download the template"),
                      text: qsTr("It has the right columns, drop-down lists of your kinds of equipment and sites, an Instructions sheet and an Example sheet.") },
                    { n: 2, title: qsTr("Fill in one row per item"),
                      text: qsTr("Only the kind of equipment is required everywhere; serial numbers for drones, batteries and receivers. Leave the asset tag empty to get the next free tag. Dates day first: 15-03-2025.") },
                    { n: 3, title: qsTr("Choose the file and check the preview"),
                      text: qsTr("Nothing is saved until you press Import. Rows already in the app are skipped, so the same file can be imported again safely.") }
                ]
                delegate: Row {
                    required property var modelData
                    width: parent.width
                    spacing: Theme.space.md
                    Rectangle {
                        width: 28; height: 28; radius: 14
                        color: Theme.colors.accentSubtle
                        border.width: 1
                        border.color: Theme.colors.accentBorder
                        Txt { anchors.centerIn: parent; text: modelData.n; variant: "bodyStrong"; color: Theme.colors.accentText }
                    }
                    Column {
                        width: parent.width - 44
                        spacing: 2
                        Txt { text: modelData.title; variant: "bodyStrong" }
                        Txt { width: parent.width; text: modelData.text; wrapMode: Text.WordWrap; muted: true }
                    }
                }
            }
            Row {
                spacing: Theme.space.sm
                AppButton { iconName: "arrow-down"; text: qsTr("Download template…"); onClicked: templateDialog.open() }
                AppButton { variant: "primary"; iconName: "inbox"; text: qsTr("Choose file…"); busy: Importer.busy
                            enabled: !Importer.busy; onClicked: openDialog.open() }
            }
        }

        // ------------------------------------------------------------ 2/3. preview and result
        Column {
            visible: Importer.stage !== "start"
            width: parent.width
            spacing: Theme.space.sm

            Row {
                spacing: Theme.space.sm
                StatusPill { visible: Importer.stage === "done"; kind: "success"; text: qsTr("%1 imported").arg(sheet.c.imported || 0) }
                StatusPill { visible: Importer.stage === "preview"; kind: "info"; text: qsTr("%1 ready").arg(sheet.c.ready || 0) }
                StatusPill { visible: (sheet.c.exists || 0) > 0; kind: "neutral"; text: qsTr("%1 already in the app").arg(sheet.c.exists) }
                StatusPill { visible: (sheet.c.problem || 0) > 0; kind: "danger"; text: qsTr("%1 need fixing").arg(sheet.c.problem) }
            }
            Txt { width: parent.width; text: Importer.summary; wrapMode: Text.WordWrap }
            Txt {
                visible: Importer.stage === "preview" && (sheet.c.problem || 0) > 0
                width: parent.width
                wrapMode: Text.WordWrap
                muted: true
                text: qsTr("Rows that need fixing are listed first and will be skipped. You can import the ready rows now, then fix the others in the file and import it again: rows already imported are recognised and skipped.")
            }
            Txt {
                visible: Importer.ignoredColumns !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                variant: "caption"
                muted: true
                text: qsTr("Columns not used: %1").arg(Importer.ignoredColumns)
            }

            // the rows
            Rectangle {
                width: parent.width
                height: Math.min(420, rowsList.contentHeight + 38)
                radius: Theme.radius.md
                color: "transparent"
                border.width: 1
                border.color: Theme.colors.divider
                clip: true

                readonly property var widths: [56, 150, 104, 190, 120, 90]
                Row {
                    id: head
                    x: Theme.space.sm
                    height: 36
                    Repeater {
                        model: [qsTr("Row"), qsTr("Result"), qsTr("Tag"), qsTr("Kind"), qsTr("Serial"), qsTr("Home site"), qsTr("Details")]
                        delegate: Txt {
                            required property string modelData
                            required property int index
                            width: index < 6 ? parent.parent.widths[index] : parent.parent.width - 710 - Theme.space.sm * 2
                            height: 36
                            verticalAlignment: Text.AlignVCenter
                            text: modelData
                            variant: "caption"
                            font.weight: Theme.type.semibold
                            muted: true
                        }
                    }
                }
                Rectangle { y: 36; width: parent.width; height: 1; color: Theme.colors.divider }
                ListView {
                    id: rowsList
                    objectName: "importRows"
                    y: 37
                    width: parent.width
                    height: parent.height - 37
                    clip: true
                    model: Importer.rows
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: line
                        required property var modelData
                        required property int index
                        readonly property var w: parent ? rowsList.parent.widths : [56, 150, 104, 190, 120, 90]
                        width: rowsList.width
                        height: Math.max(40, details.implicitHeight + 16)
                        color: modelData.statusKind === "danger" ? Theme.alpha(Theme.colors.dangerBg, 0.6)
                             : index % 2 ? Theme.alpha(Theme.colors.element, 0.5) : "transparent"
                        Row {
                            x: Theme.space.sm
                            y: 8
                            Txt { width: line.w[0]; text: line.modelData.row; muted: true; font.features: { "tnum": 1 } }
                            Item {
                                width: line.w[1]; height: 22
                                StatusPill { kind: line.modelData.statusKind; text: line.modelData.statusLabel
                                             width: Math.min(implicitWidth, line.w[1] - 8) }
                            }
                            Txt { width: line.w[2]; text: line.modelData.tag; variant: "bodyStrong"
                                  color: line.modelData.newTag && line.modelData.statusKind === "info" ? Theme.colors.accentText : Theme.colors.text
                                  font.features: { "tnum": 1 } }
                            Txt { width: line.w[3]; text: line.modelData.kind || "—"; elide: Text.ElideRight; rightPadding: 8 }
                            Txt { width: line.w[4]; text: line.modelData.serial || "—"; elide: Text.ElideRight; rightPadding: 8 }
                            Txt { width: line.w[5]; text: line.modelData.site || "—"; elide: Text.ElideRight }
                            Column {
                                id: details
                                width: rowsList.width - 710 - Theme.space.sm * 2
                                spacing: 2
                                Repeater {
                                    model: line.modelData.problems
                                    delegate: Txt { required property string modelData; width: details.width; text: "• " + modelData
                                                    wrapMode: Text.WordWrap; color: Theme.colors.dangerText }
                                }
                                Repeater {
                                    model: line.modelData.warnings
                                    delegate: Txt { required property string modelData; width: details.width; text: "• " + modelData
                                                    wrapMode: Text.WordWrap; color: Theme.colors.warningText }
                                }
                                Txt {
                                    visible: line.modelData.problems.length === 0
                                    width: details.width
                                    elide: Text.ElideRight
                                    muted: true
                                    text: [line.modelData.makeModel, line.modelData.usage, line.modelData.documents]
                                          .filter(function (x) { return !!x }).join("  ·  ") || "—"
                                }
                            }
                        }
                    }
                }
            }
            Txt {
                visible: Importer.stage === "preview" && (sheet.c.ready || 0) > 0
                width: parent.width
                wrapMode: Text.WordWrap
                variant: "caption"
                muted: true
                text: qsTr("Tags shown in blue are the next free tags; the final tag is confirmed when you import. Afterwards, Save file with tags writes them into a copy of your file, ready for labelling and safe to import again.")
            }
        }
        ErrorBanner { text: Importer.error }
    }

    actions: [
        AppButton {
            visible: Importer.stage === "done" && Importer.canSaveTags
            iconName: "arrow-down"
            text: qsTr("Save file with tags…")
            onClicked: tagsDialog.open()
        },
        AppButton {
            visible: Importer.stage !== "start"
            text: Importer.stage === "done" ? qsTr("Import another file") : qsTr("Choose another file…")
            onClicked: Importer.stage === "done" ? Importer.reset() : openDialog.open()
        },
        AppButton { text: Importer.stage === "done" ? qsTr("Done") : qsTr("Cancel"); onClicked: sheet.close() },
        AppButton {
            visible: Importer.stage === "preview"
            variant: "primary"
            busy: Importer.busy
            enabled: !Importer.busy && (sheet.c.ready || 0) > 0
            text: (sheet.c.ready || 0) === 1 ? qsTr("Import 1 item") : qsTr("Import %1 items").arg(sheet.c.ready || 0)
            onClicked: Importer.importReady()
        }
    ]

    FileDialog {
        id: openDialog
        title: qsTr("Choose the equipment file to import")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Spreadsheets (*.xlsx *.xlsm *.csv)"), qsTr("Excel workbook (*.xlsx *.xlsm)"), qsTr("CSV file (*.csv)")]
        onAccepted: Importer.check(selectedFile)
    }
    FileDialog {
        id: tagsDialog
        title: qsTr("Save a copy of the file with the new asset tags")
        fileMode: FileDialog.SaveFile
        nameFilters: [qsTr("Same kind as the imported file (*.xlsx *.csv)")]
        onAccepted: Importer.saveWithTags(selectedFile)
    }
    FileDialog {
        id: templateDialog
        title: qsTr("Save the equipment import template")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "xlsx"
        nameFilters: [qsTr("Excel workbook (*.xlsx)")]
        onAccepted: Importer.downloadTemplate(selectedFile)
    }
}
