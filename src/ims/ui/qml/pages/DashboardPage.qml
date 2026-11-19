import QtQuick
import QtQuick.Controls.Basic
import "../components"

// Dashboard: the fleet at a glance. Headline figures count up, the charts draw themselves
// in, and the cards settle into place one after another.
Item {
    id: page

    property var section: ({})
    readonly property var d: Reports.dashboard

    Component.onCompleted: { Reports.refreshDashboard(); Alerts.refresh() }

    // Keep the numbers current while the dashboard stays open.
    Timer {
        interval: 60000
        repeat: true
        running: page.visible
        onTriggered: { Reports.refreshDashboard(); Alerts.refresh() }
    }

    // ------------------------------------------------------------------ chart data
    // At most six slices: the largest five, then everything else as "Other".
    function fold(items) {
        var sorted = items.filter(function (s) { return s.value > 0 })
                          .sort(function (a, b) { return b.value - a.value })
        if (sorted.length <= 6) return sorted
        var rest = sorted.slice(5).reduce(function (a, s) { return a + s.value }, 0)
        return sorted.slice(0, 5).concat([{ label: qsTr("Other"), value: rest }])
    }
    readonly property var statusSlices: {
        var d = page.d, total = d.total || 0
        var known = (d.available || 0) + (d.out || 0) + (d.inMaintenance || 0) + (d.grounded || 0)
        var s = [
            { label: qsTr("Available"), value: d.available || 0, color: Theme.colors.successSolid },
            { label: qsTr("Out on projects"), value: d.out || 0, color: Theme.colors.chart1 },
            { label: qsTr("In maintenance"), value: d.inMaintenance || 0, color: Theme.colors.warningSolid },
            { label: qsTr("Grounded"), value: d.grounded || 0, color: Theme.colors.dangerSolid },
            { label: qsTr("Other (limited, retired)"), value: Math.max(0, total - known), color: Theme.colors.textMuted }
        ]
        return s.filter(function (x) { return x.value > 0 })
    }
    readonly property var categorySlices: page.fold((page.d.categories || []).map(function (c) {
        return { label: c.label, value: c.count }
    }))
    readonly property var alertSlices: page.fold(Alerts.groups.map(function (g) {
        return { label: g.label, value: g.alerts.length }
    }))

    // ------------------------------------------------------------------ building blocks
    // A card that fades and rises into place after `order` × 55 ms.
    component Reveal: Card {
        id: revealCard
        property int order: 0
        opacity: 0
        transform: Translate { id: rise; y: Theme.reducedMotion ? 0 : 14 }
        SequentialAnimation {
            running: true
            PauseAnimation { duration: Theme.reducedMotion ? 0 : revealCard.order * 55 }
            ParallelAnimation {
                NumberAnimation { target: revealCard; property: "opacity"; to: 1; duration: Theme.motion.page
                                  easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                NumberAnimation { target: rise; property: "y"; to: 0; duration: Theme.motion.page + 120
                                  easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
            }
        }
    }

    // Headline figure that counts up to its value.
    component Kpi: Reveal {
        id: kpi
        property string label: ""
        property real number: 0
        property int decimals: 0
        property string suffix: ""
        property string text: ""        // shown instead of the number when set
        property string detail: ""
        property string tone: ""        // "" | danger | warning | success
        property string goTo: ""
        property real counted: number
        Behavior on counted { NumberAnimation { duration: Theme.reducedMotion ? 0 : Theme.motion.chart
                                                easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }
        width: (grid.width - grid.spacing * 3) / 4
        height: 100
        padding: Theme.space.md
        scale: tap.pressed ? Theme.motion.pressScale : (hover.hovered ? 1.01 : 1)
        Behavior on scale { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }
        Column {
            width: parent.width
            spacing: 2
            Txt { text: kpi.label; variant: "caption"; muted: true }
            Txt {
                text: kpi.text !== "" ? kpi.text : kpi.counted.toFixed(kpi.decimals) + kpi.suffix
                variant: "title1"
                font.features: { "tnum": 1 }
                color: kpi.tone === "danger" ? Theme.colors.dangerText
                     : kpi.tone === "warning" ? Theme.colors.warningText
                     : kpi.tone === "success" ? Theme.colors.successText : Theme.colors.text
            }
            Txt { width: parent.width; text: kpi.detail; variant: "caption"; muted: true; elide: Text.ElideRight }
        }
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: Shell.navigate(kpi.goTo) }
    }

    // A donut in a titled card.
    component DonutCard: Reveal {
        id: donutCard
        property string title: ""
        property string goTo: ""
        property alias chart: pie
        width: (charts.width - charts.spacing * 2) / 3
        height: charts.cardHeight
        padding: Theme.space.md
        Item {
            id: head
            width: parent.width
            height: 24
            Txt { text: donutCard.title; variant: "headline" }
            Txt {
                anchors.right: parent.right
                text: qsTr("Open")
                variant: "caption"
                color: openHover.hovered ? Theme.colors.accentText : Theme.colors.textMuted
                Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                HoverHandler { id: openHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Shell.navigate(donutCard.goTo) }
            }
        }
        PieChart {
            id: pie
            anchors.top: head.bottom
            anchors.topMargin: Theme.space.sm
            width: parent.width
            diameter: 150
            thickness: 22
        }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: body.height + Theme.space.xl * 2
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: body
            x: Theme.space.xl
            y: Theme.space.lg
            width: page.width - Theme.space.xl * 2
            spacing: Theme.space.md

            // ------------------------------------------------------------ headline figures
            Row {
                id: grid
                width: parent.width
                spacing: Theme.space.md
                Kpi {
                    order: 0
                    label: qsTr("Available now"); number: page.d.availability || 0; suffix: "%"
                    detail: qsTr("%1 of %2 items ready to go out").arg(page.d.available || 0).arg(page.d.total || 0)
                    tone: (page.d.availability || 0) >= 75 ? "success" : "warning"
                    goTo: "equipment"
                }
                Kpi {
                    order: 1
                    label: qsTr("Flight time, last 30 days"); text: page.d.hours30 || "0 min"
                    detail: (page.d.projectsActive || 0) === 1 ? qsTr("1 project active")
                                                              : qsTr("%1 projects active").arg(page.d.projectsActive || 0)
                    goTo: "projects"
                }
                Kpi {
                    order: 2
                    label: qsTr("Drones and receivers used"); number: page.d.utilisation || 0; suffix: "%"
                    detail: qsTr("in the last 30 days")
                    goTo: "reports"
                }
                Kpi {
                    order: 3
                    label: qsTr("GCP banners free"); number: page.d.gcpFree || 0
                    tone: page.d.gcpDays >= 0 && page.d.gcpDays <= 30 ? "danger" : ""
                    detail: page.d.gcpDays >= 0 ? qsTr("about %1 days left at the current rate").arg(page.d.gcpDays)
                                                : qsTr("%1 on hand; no recent use").arg(page.d.gcpOnHand || 0)
                    goTo: "stock"
                }
            }

            // ------------------------------------------------------------ donuts
            Row {
                id: charts
                width: parent.width
                spacing: Theme.space.md
                // every donut card as tall as the tallest chart, legend included
                readonly property real cardHeight: Math.max(statusCard.chart.implicitHeight, kindCard.chart.implicitHeight,
                                                            alertCard.chart.implicitHeight) + 24 + Theme.space.sm + Theme.space.md * 2
                DonutCard {
                    id: statusCard
                    order: 4
                    title: qsTr("Fleet status")
                    goTo: "equipment"
                    chart.slices: page.statusSlices
                    chart.centerValue: (page.d.availability || 0) + "%"
                    chart.centerLabel: qsTr("available")
                }
                DonutCard {
                    id: kindCard
                    order: 5
                    title: qsTr("Fleet by kind")
                    goTo: "equipment"
                    chart.slices: page.categorySlices
                    chart.centerValue: String(page.d.total || 0)
                    chart.centerLabel: qsTr("items")
                }
                DonutCard {
                    id: alertCard
                    order: 6
                    title: qsTr("Alerts by area")
                    goTo: "maintenance"
                    chart.slices: page.alertSlices
                    chart.centerValue: String(Alerts.count)
                    chart.centerLabel: Alerts.count ? qsTr("%1 urgent").arg(Alerts.urgentCount) : qsTr("all clear")
                }
            }

            // ------------------------------------------------------------ hours by month + risk
            Row {
                width: parent.width
                spacing: Theme.space.md
                Reveal {
                    id: hoursCard
                    order: 7
                    width: (parent.width - parent.spacing) * 0.58
                    height: 280
                    padding: Theme.space.md
                    Txt { id: chartTitle; text: qsTr("Flight hours by month"); variant: "headline" }
                    Row {
                        id: bars
                        anchors.top: chartTitle.bottom
                        anchors.topMargin: Theme.space.md
                        anchors.bottom: parent.bottom
                        width: parent.width
                        spacing: Theme.space.xs
                        Repeater {
                            model: page.d.months || []
                            delegate: Item {
                                id: month
                                required property var modelData
                                required property int index
                                property real grow: 0
                                width: (bars.width - bars.spacing * 11) / 12
                                height: bars.height
                                // bars rise one after another, left to right
                                SequentialAnimation {
                                    running: true
                                    PauseAnimation { duration: Theme.reducedMotion ? 0 : 300 + month.index * 40 }
                                    NumberAnimation { target: month; property: "grow"; to: 1; duration: Theme.motion.chart
                                                      easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing }
                                }
                                Txt { anchors.bottom: bar.top; anchors.bottomMargin: 2; anchors.horizontalCenter: parent.horizontalCenter
                                      text: month.modelData.text; variant: "caption"; muted: !barHover.hovered
                                      opacity: month.grow; font.features: { "tnum": 1 } }
                                Rectangle {
                                    id: bar
                                    anchors.bottom: monthLabel.top
                                    anchors.bottomMargin: 4
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width - 2
                                    height: Math.max(3, (parent.height - 40) * month.modelData.share * month.grow)
                                    topLeftRadius: 4
                                    topRightRadius: 4
                                    color: month.modelData.hours > 0
                                           ? (barHover.hovered ? Theme.colors.accentHover : Theme.colors.accent)
                                           : Theme.colors.element
                                    Behavior on height { NumberAnimation { duration: Theme.motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                                }
                                Txt { id: monthLabel; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                      text: month.modelData.label; variant: "caption"; muted: true }
                                HoverHandler { id: barHover }
                                ToolTip.visible: barHover.hovered
                                ToolTip.text: month.modelData.label + ": " + (month.modelData.text || qsTr("no flights"))
                            }
                        }
                    }
                }
                Reveal {
                    order: 8
                    width: (parent.width - parent.spacing) * 0.42
                    height: 280
                    padding: Theme.space.md
                    Column {
                        id: riskCol
                        width: parent.width
                        spacing: Theme.space.xs
                        Txt { text: qsTr("Highest risk"); variant: "headline"; bottomPadding: Theme.space.xs }
                        Txt { visible: (page.d.risks || []).length === 0; width: parent.width; wrapMode: Text.WordWrap
                              text: qsTr("Nothing at risk. Every item is within its limits."); muted: true }
                        Repeater {
                            model: (page.d.risks || []).slice(0, 5)
                            delegate: Rectangle {
                                required property var modelData
                                width: riskCol.width
                                height: 38
                                radius: Theme.radius.sm
                                color: Theme.colors.element
                                Row {
                                    x: Theme.space.sm
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.space.sm
                                    Rectangle {
                                        width: 36; height: 22; radius: 11
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: modelData.kind === "danger" ? Theme.colors.dangerBg : Theme.colors.warningBg
                                        border.width: 1
                                        border.color: modelData.kind === "danger" ? Theme.colors.dangerBorder : Theme.colors.warningBorder
                                        Txt { anchors.centerIn: parent; text: modelData.score; variant: "caption"; font.weight: Theme.type.semibold
                                              color: modelData.kind === "danger" ? Theme.colors.dangerText : Theme.colors.warningText }
                                    }
                                    Txt { width: 82; anchors.verticalCenter: parent.verticalCenter; text: modelData.tag; variant: "bodyStrong" }
                                    Txt { width: riskCol.width - 36 - 82 - Theme.space.sm * 4; anchors.verticalCenter: parent.verticalCenter
                                          text: modelData.reason; elide: Text.ElideRight }
                                }
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------------------ bookings
            Reveal {
                order: 9
                width: parent.width
                height: Math.max(120, bookCol.implicitHeight + Theme.space.md * 2)
                padding: Theme.space.md
                Column {
                    id: bookCol
                    width: parent.width
                    spacing: Theme.space.xs
                    Txt { text: qsTr("Bookings, next two weeks"); variant: "headline" }
                    Txt { visible: (page.d.upcoming || []).length === 0; text: qsTr("No bookings coming up."); muted: true }
                    Repeater {
                        model: page.d.upcoming || []
                        delegate: Row {
                            required property var modelData
                            spacing: Theme.space.md
                            Txt { width: 64; height: 28; text: modelData.when; variant: "bodyStrong"; font.features: { "tnum": 1 } }
                            Txt { width: bookCol.width - 64 - Theme.space.md; height: 28; text: modelData.what; elide: Text.ElideRight }
                        }
                    }
                }
            }
        }
    }
}
