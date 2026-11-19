import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import "../components"

// Reports: pilots, surveyors, projects, the GCP forecast and predictive maintenance,
// each exportable to Excel or PDF.
Item {
    id: page

    property var section: ({})
    readonly property var t: Reports.table
    readonly property bool yearly: ["pilots", "surveyors", "projects"].indexOf(Reports.kind) >= 0

    Component.onCompleted: Reports.refresh()

    Row {
        id: toolbar
        x: Theme.space.xl
        y: Theme.space.lg
        width: parent.width - Theme.space.xl * 2
        spacing: Theme.space.sm
        SegmentedControl {
            segmentWidth: 150
            value: Reports.kind
            options: Reports.kinds
            onActivated: function (v) { Reports.setKind(v) }
        }
        AppSelect {
            id: yearSelect
            visible: page.yearly
            width: 140
            model: Reports.years
            textRole: "label"
            valueRole: "value"
            onActivated: Reports.setYear(currentValue)
            Connections { target: Reports; function onChanged() { yearSelect.selectValue(Reports.year) } }
        }
        Item { width: Math.max(0, toolbar.width - x - excel.width - pdf.width - Theme.space.sm * 2); height: 1 }
        AppButton { id: excel; iconName: "layers"; text: qsTr("Excel"); enabled: !!page.t.title
                    onClicked: { saveDialog.format = "xlsx"; saveDialog.open() } }
        AppButton { id: pdf; variant: "primary"; iconName: "send"; text: qsTr("PDF"); enabled: !!page.t.title
                    onClicked: { saveDialog.format = "pdf"; saveDialog.open() } }
    }

    Column {
        id: heading
        x: Theme.space.xl
        anchors.top: toolbar.bottom
        anchors.topMargin: Theme.space.md
        width: parent.width - Theme.space.xl * 2
        spacing: 2
        Txt { text: page.t.title || ""; variant: "title3" }
        Txt { visible: !!page.t.note; width: parent.width; text: page.t.note || ""; muted: true; wrapMode: Text.WordWrap }
    }

    Card {
        x: Theme.space.xl
        anchors.top: heading.bottom
        anchors.topMargin: Theme.space.md
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.space.xl
        width: parent.width - Theme.space.xl * 2
        elevation: "low"
        radius: Theme.radius.md
        ReportTable {
            anchors.fill: parent
            headers: page.t.headers || []
            rows: page.t.rows || []
            numeric: page.t.numeric || []
            spark: page.t.spark || []
            sparkLabels: page.t.sparkLabels || []
        }
    }
    ErrorBanner { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.space.xl + 8; x: Theme.space.xl * 2; text: Reports.error }

    FileDialog {
        id: saveDialog
        property string format: "xlsx"
        fileMode: FileDialog.SaveFile
        title: format === "pdf" ? qsTr("Save the report as PDF") : qsTr("Save the report as Excel")
        nameFilters: format === "pdf" ? [qsTr("PDF document (*.pdf)")] : [qsTr("Excel workbook (*.xlsx)")]
        defaultSuffix: format
        onAccepted: Reports.export(format, selectedFile)
    }
}
