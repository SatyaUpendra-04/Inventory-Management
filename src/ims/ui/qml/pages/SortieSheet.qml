import QtQuick
import "../components"

// Log one flight. It gets the project's next flight number (F-01, F-02 ...). Give the
// take-off and landing times (the flight time is worked out) or the minutes flown.
// Hours, landings and cycles go onto the drone and every part fitted to it; each battery
// used gets a cycle; the PPK base gets the flight time. "Next flight" starts from the
// last flight's drone, pilot, batteries and cards.
Sheet {
    id: sheet

    property var deployments: []
    property var preset: null
    readonly property int timedMinutes: {
        var a = sheet.parseTime(takeOff.text), b = sheet.parseTime(landing.text)
        return a >= 0 && b > a ? b - a : -1
    }
    readonly property var dep: deployments.length ? deployments[Math.max(0, deployment.currentIndex)] : ({})

    width: Math.min(680, parent ? parent.width - 64 : 680)
    title: preset ? qsTr("Next flight") : qsTr("Log flight")
    subtitle: preset ? qsTr("Same drone, pilot, batteries and cards as %1. Change anything that differs.").arg(preset.after)
                     : qsTr("Only equipment and crew from the chosen deployment can be logged.")

    // "10:05", "10.05" or "1005" -> minutes since midnight; -1 if not a time
    function parseTime(t) {
        var v = (t || "").trim().replace(".", ":")
        if (/^\d{3,4}$/.test(v)) v = v.slice(0, v.length - 2) + ":" + v.slice(v.length - 2)
        var m = /^(\d{1,2}):(\d{1,2})$/.exec(v)
        if (!m || +m[1] > 23 || +m[2] > 59) return -1
        return (+m[1]) * 60 + (+m[2])
    }
    function start(list) {
        preset = null
        deployments = list || []
        Projects.clearError()
        deployment.currentIndex = 0
        minutes.text = ""; landings.text = "1"; cycles.text = "1"; notes.text = ""; images.text = ""
        mission.text = ""; takeOff.text = ""; landing.text = ""
        batteries.selected = []; media.selected = []
        day.hasDate = true; day.selectedDate = new Date()
        open()
    }
    // The next flight with the same site and setup as the last one: the mission stays; only
    // the times change, and the batteries or PPK base can be swapped.
    function startNext(list, last) {
        start(list)
        preset = last
        for (var i = 0; i < deployments.length; i++)
            if (deployments[i].deploymentId === last.deploymentId) deployment.currentIndex = i
        Qt.callLater(function () {
            mission.text = last.mission || ""
            drone.selectValue(last.droneId); pilot.selectValue(last.pilotId)
            base.selectValue(last.ppkBaseId || "")
            batteries.selected = last.batteryIds || []; media.selected = last.mediaIds || []
        })
    }

    Connections {
        target: Projects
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
                Label { text: qsTr("Deployment") }
                AppSelect {
                    id: deployment
                    width: parent.width
                    model: sheet.deployments
                    textRole: "label"
                    valueRole: "deploymentId"
                    onActivated: { batteries.selected = []; media.selected = [] }
                }
            }
            AppDatePicker { id: day; width: 200; label: qsTr("Flown on") }
        }
        Row {
            width: parent.width
            spacing: Theme.space.md
            Column {
                width: (parent.width - parent.spacing) / 2
                spacing: 6
                Label { text: qsTr("Drone") }
                AppSelect { id: drone; width: parent.width; model: sheet.dep.drones || []; textRole: "label"; valueRole: "value"
                            displayText: count === 0 ? qsTr("No drone in this deployment") : currentText }
            }
            Column {
                width: (parent.width - parent.spacing) / 2
                spacing: 6
                Label { text: qsTr("Pilot") }
                AppSelect { id: pilot; width: parent.width; model: sheet.dep.pilots || []; textRole: "label"; valueRole: "value"
                            displayText: count === 0 ? qsTr("No licensed pilot in the crew") : currentText }
            }
        }
        AppTextField { id: mission; width: parent.width; label: qsTr("Mission (optional)"); placeholder: qsTr("e.g. North pit, block A") }
        Row {
            spacing: Theme.space.md
            AppTextField { id: takeOff; width: 110; label: qsTr("Take-off"); placeholder: "10:05" }
            AppTextField { id: landing; width: 110; label: qsTr("Landing"); placeholder: "10:38" }
            Txt {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                text: sheet.timedMinutes > 0 ? qsTr("= %1 min").arg(sheet.timedMinutes) : qsTr("or")
                muted: sheet.timedMinutes <= 0
            }
            AppTextField { id: minutes; width: 150; enabled: sheet.timedMinutes <= 0; label: qsTr("Flight time (minutes)") }
        }
        Row {
            spacing: Theme.space.md
            AppTextField { id: landings; width: 110; label: qsTr("Landings") }
            AppTextField { id: cycles; width: 110; label: qsTr("Cycles") }
            AppTextField { id: images; width: 110; label: qsTr("Images") }
        }
        Row {
            width: parent.width
            spacing: Theme.space.md
            Column {
                width: (parent.width - parent.spacing) / 2
                spacing: 6
                Label { text: qsTr("Batteries used") }
                CheckList { id: batteries; width: parent.width; maxHeight: 140; model: sheet.dep.batteries || []
                            emptyText: qsTr("No flight batteries went out.") }
            }
            Column {
                width: (parent.width - parent.spacing) / 2
                spacing: 6
                Label { text: qsTr("SD cards / disks that carried the data") }
                CheckList { id: media; width: parent.width; maxHeight: 140; model: sheet.dep.media || []
                            emptyText: qsTr("No data cards went out.") }
            }
        }
        Column {
            width: parent.width
            spacing: 6
            Label { text: qsTr("PPK base (if used)") }
            AppSelect {
                id: base
                width: 320
                model: [{ value: "", label: qsTr("Not used") }].concat(sheet.dep.receivers || [])
                textRole: "label"
                valueRole: "value"
            }
        }
        AppTextField { id: notes; width: parent.width; label: qsTr("Notes (optional)") }
        ErrorBanner { text: Projects.error }
    }

    actions: [
        AppButton { text: qsTr("Cancel"); onClicked: sheet.close() },
        AppButton {
            variant: "primary"
            text: sheet.preset ? qsTr("Log next flight") : qsTr("Log flight")
            busy: Tasks.busy
            enabled: !Tasks.busy && drone.count > 0 && pilot.count > 0
            onClicked: Projects.logSortie({
                deploymentId: deployment.currentValue || "", droneId: drone.currentValue || "",
                pilotId: pilot.currentValue || "", flownOn: Qt.formatDate(day.selectedDate, "yyyy-MM-dd"),
                minutes: minutes.text, landings: landings.text, cycles: cycles.text,
                mission: mission.text, tookOffAt: takeOff.text, landedAt: landing.text,
                batteryIds: batteries.selected, mediaIds: media.selected,
                ppkBaseId: base.currentValue || "", notes: notes.text, images: images.text
            })
        }
    ]
}
