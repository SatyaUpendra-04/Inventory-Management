import QtQuick
import QtQuick.Controls.Basic

// Animated donut chart with labels.
//
// slices: [{ label, value, color? }]. Colours come from the categorical chart palette in
// fixed order unless a slice brings its own (status charts use the status colours).
// The ring sweeps in when shown and glides to new values when the data changes. Each slice
// with a meaningful share carries its percentage outside the ring; the legend lists every
// slice with its value. Hovering a slice (or its legend row) lifts it out and shows its
// numbers in the centre.
Item {
    id: root

    property var slices: []
    property string centerValue: ""
    property string centerLabel: ""
    property string unit: ""                 // e.g. "items", shown with values in the centre
    property real diameter: 168
    property real thickness: 26
    property bool showLegend: true
    readonly property alias hovered: hit.hoverIndex

    readonly property var palette: [Theme.colors.chart1, Theme.colors.chart2, Theme.colors.chart3,
                                    Theme.colors.chart4, Theme.colors.chart5, Theme.colors.chart6,
                                    Theme.colors.chart7, Theme.colors.chart8]
    function colorOf(i) { return (slices[i] && slices[i].color) ? slices[i].color : palette[i % palette.length] }

    // ---------------------------------------------------------------- animation state
    // The values drawn glide from `previous` towards the slices' values as `blend` runs 0 → 1.
    property var previous: []
    property real blend: 1           // 0 → from, 1 → target values
    property real sweep: 0           // 0 → nothing drawn, 1 → full ring
    property real lift: 0            // hover lift of the hovered slice (0..1)
    property int liftIndex: -1

    readonly property var target: slices.map(function (s) { return Math.max(0, Number(s.value) || 0) })
    readonly property var current: {
        var out = []
        for (var i = 0; i < target.length; ++i) {
            var a = i < previous.length ? previous[i] : 0
            out.push(a + (target[i] - a) * blend)
        }
        return out
    }
    readonly property real total: current.reduce(function (a, b) { return a + b }, 0)
    readonly property real targetTotal: target.reduce(function (a, b) { return a + b }, 0)

    onTargetChanged: {
        previous = current.slice()
        blend = 0
        glide.restart()
    }
    onCurrentChanged: ring.requestPaint()
    onSweepChanged: ring.requestPaint()
    onLiftChanged: ring.requestPaint()
    onPaletteChanged: ring.requestPaint()

    NumberAnimation on sweep {
        id: intro
        from: 0; to: 1
        duration: Theme.reducedMotion ? 0 : Theme.motion.chart
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing
    }
    NumberAnimation {
        id: glide
        target: root; property: "blend"; from: 0; to: 1
        duration: Theme.reducedMotion ? 0 : Theme.motion.page + 200
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing
    }
    SpringAnimation {
        id: liftAnim
        target: root; property: "lift"
        spring: 5; damping: 0.38; epsilon: 0.005
    }
    function hover(i) {
        if (i === liftIndex && i >= 0) return
        if (i < 0) { liftAnim.to = 0; liftAnim.restart(); return }
        liftIndex = i
        lift = 0
        liftAnim.to = 1
        liftAnim.restart()
    }

    // Angles of each slice, starting at twelve o'clock and going clockwise.
    function angles() {
        var out = [], start = -Math.PI / 2
        for (var i = 0; i < current.length; ++i) {
            var share = total > 0 ? current[i] / total : 0
            var span = share * Math.PI * 2 * sweep
            out.push({ a0: start, a1: start + span, mid: start + span / 2, share: share })
            start += span
        }
        return out
    }

    // The legend sits beside the ring, or below it when there is not enough width.
    readonly property bool legendBelow: showLegend && width < diameter + 40 + Theme.space.md + 230
    implicitWidth: showLegend ? diameter + 40 + Theme.space.md + 220 : diameter + 40
    implicitHeight: legendBelow ? diameter + 40 + Theme.space.sm + legend.implicitHeight
                                : Math.max(diameter + 40, legend.implicitHeight)

    // ---------------------------------------------------------------- the ring
    Item {
        id: plot
        width: root.diameter + 40     // room for the outside labels
        height: root.diameter + 40
        x: root.legendBelow ? (root.width - width) / 2 : 0
        y: root.legendBelow ? 0 : (root.height - height) / 2

        Canvas {
            id: ring
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onPaint: {
                var g = getContext("2d")
                g.reset()
                var cx = width / 2, cy = height / 2
                var outer = root.diameter / 2, inner = outer - root.thickness
                // track
                // A ring segment, drawn in two halves: a single arc of a full turn collapses.
                function segment(x, y, ro, ri, a0, a1) {
                    var m = (a0 + a1) / 2
                    g.beginPath()
                    g.arc(x, y, ro, a0, m, false)
                    g.arc(x, y, ro, m, a1, false)
                    g.arc(x, y, ri, a1, m, true)
                    g.arc(x, y, ri, m, a0, true)
                    g.closePath()
                }
                segment(cx, cy, outer, inner, 0, Math.PI * 2)
                g.fillStyle = Theme.colors.element
                g.fill()
                if (root.total <= 0) return
                var list = root.angles()
                for (var i = 0; i < list.length; ++i) {
                    var s = list[i]
                    if (s.a1 - s.a0 <= 0.0001) continue
                    var pop = i === root.liftIndex ? root.lift * 5 : 0
                    var dx = Math.cos(s.mid) * pop * 0.6, dy = Math.sin(s.mid) * pop * 0.6
                    segment(cx + dx, cy + dy, outer + pop, inner, s.a0, s.a1)
                    g.fillStyle = root.colorOf(i)
                    g.fill()
                    // 2px surface gap between neighbouring slices
                    if (list.length > 1 && s.share < 0.9999) {
                        g.lineWidth = 2
                        g.strokeStyle = Theme.colors.surface
                        g.stroke()
                    }
                }
            }
        }

        // Percentages outside the ring, for slices big enough to label cleanly.
        Repeater {
            model: root.slices.length
            delegate: Txt {
                required property int index
                readonly property var geo: { root.current; root.sweep; return root.angles()[index] }
                readonly property real r: root.diameter / 2 + 14
                visible: !!geo && geo.share >= 0.06 && geo.share < 0.999
                opacity: root.sweep > 0.85 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }
                x: plot.width / 2 + Math.cos(geo ? geo.mid : 0) * r - width / 2
                y: plot.height / 2 + Math.sin(geo ? geo.mid : 0) * r - height / 2
                text: geo ? Math.round(geo.share * 100) + "%" : ""
                variant: "caption"
                font.weight: Theme.type.semibold
                font.features: { "tnum": 1 }
            }
        }

        // Centre: the headline, or the hovered slice's numbers.
        Column {
            anchors.centerIn: parent
            width: root.diameter - root.thickness * 2 - 12
            readonly property bool focusSlice: hit.hoverIndex >= 0 && hit.hoverIndex < root.slices.length
            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: parent.focusSlice ? String(root.slices[hit.hoverIndex].value) : root.centerValue
                variant: "title2"
                font.features: { "tnum": 1 }
                elide: Text.ElideRight
            }
            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: parent.focusSlice ? root.slices[hit.hoverIndex].label : root.centerLabel
                variant: "caption"
                muted: true
                elide: Text.ElideRight
                wrapMode: Text.WordWrap
                maximumLineCount: 2
            }
        }

        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            property int hoverIndex: -1
            function pick(px, py) {
                var dx = px - width / 2, dy = py - height / 2
                var d = Math.sqrt(dx * dx + dy * dy)
                var outer = root.diameter / 2 + 6, inner = outer - root.thickness - 10
                if (d < inner || d > outer) return -1
                var a = Math.atan2(dy, dx)
                var list = root.angles()
                for (var i = 0; i < list.length; ++i) {
                    var t = a
                    while (t < list[i].a0) t += Math.PI * 2
                    if (t <= list[i].a1) return i
                }
                return -1
            }
            onPositionChanged: function (m) { hoverIndex = pick(m.x, m.y); root.hover(hoverIndex) }
            onExited: { hoverIndex = -1; root.hover(-1) }
        }
    }

    // ---------------------------------------------------------------- legend
    Column {
        id: legend
        visible: root.showLegend
        x: root.legendBelow ? 0 : plot.width + Theme.space.md
        y: root.legendBelow ? plot.height + Theme.space.sm : (root.height - implicitHeight) / 2
        width: root.width - x
        spacing: 2
        Repeater {
            model: root.slices
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool active: hit.hoverIndex === index
                width: legend.width
                height: 28
                radius: Theme.radius.sm
                color: active ? Theme.colors.element : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.motion.micro } }
                // legend rows slide in one after another with the ring
                opacity: root.sweep >= Math.min(0.95, 0.25 + index * 0.1) ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.easing } }
                Rectangle {
                    id: swatch
                    x: Theme.space.xs
                    anchors.verticalCenter: parent.verticalCenter
                    width: 10; height: 10; radius: 3
                    color: root.colorOf(row.index)
                }
                Txt {
                    anchors.left: swatch.right
                    anchors.leftMargin: Theme.space.sm
                    anchors.right: figure.left
                    anchors.rightMargin: Theme.space.sm
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.label
                    elide: Text.ElideRight
                }
                Txt {
                    id: figure
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.space.xs
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.value + "  ·  "
                          + (root.targetTotal > 0 ? Math.round(100 * row.modelData.value / root.targetTotal) : 0) + "%"
                    variant: "bodyStrong"
                    font.features: { "tnum": 1 }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                    onEntered: { hit.hoverIndex = row.index; root.hover(row.index) }
                    onExited: { hit.hoverIndex = -1; root.hover(-1) }
                }
            }
        }
    }
}
