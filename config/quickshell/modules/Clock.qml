import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.components
import qs.services

// Date/time like "Sat, Oct 24, 15:52". Click opens a month calendar with calendar events
// (services/CalendarEvents.qml): dots on days with events, the selected day's agenda, "Next up".
BarButton {
    id: root

    horizontalPadding: 10
    active: pop.open
    tooltip: Time.format("dddd, MMMM d, yyyy")
    tooltipSubtext: CalendarEvents.nextUp ? ("Next: " + CalendarEvents.nextUp.title) : "Click for calendar & agenda"
    onClicked: pop.toggle()

    StyledText {
        text: Time.format(SystemManager.clockFormat || Config.clockFormat)
        font.pixelSize: Theme.barFontSize
    }

    Popup {
        id: pop
        name: "calendar"
        anchorItem: root
        contentWidth: 292

        contentComponent: Component {
            ColumnLayout {
                id: calContent
                spacing: 6

                property int month: Time.minuteDate.getMonth()
                property int year: Time.minuteDate.getFullYear()
                property date selected: Time.minuteDate
                readonly property var dayEvents: CalendarEvents.eventsOn(selected)
                readonly property int maxRows: 6

                Component.onCompleted: {
                    CalendarEvents.viewYear = year;
                    CalendarEvents.viewMonth = month;
                    CalendarEvents.refresh();
                }
                onMonthChanged: CalendarEvents.viewMonth = month
                onYearChanged: CalendarEvents.viewYear = year

                function shift(d: int) {
                    let m = month + d, y = year;
                    if (m < 0) { m = 11; y--; } else if (m > 11) { m = 0; y++; }
                    month = m; year = y;
                }

                function sameDay(a: date, b: date): bool {
                    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
                }

                function hm(d: date): string { return Time.locale.toString(d, "HH:mm"); }

                // "Today" / "Tomorrow" / "Monday, October 26"
                function dayTitle(d: date): string {
                    const t = new Date(Time.minuteDate.getFullYear(), Time.minuteDate.getMonth(), Time.minuteDate.getDate());
                    const diff = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - t) / 86400000);
                    if (diff === 0) return "Today";
                    if (diff === 1) return "Tomorrow";
                    if (diff === -1) return "Yesterday";
                    return Time.locale.toString(d, "dddd, MMMM d");
                }

                // Time column of an agenda row, relative to the selected day.
                function timeText(e: var): string {
                    if (e.kind === "task") return e.allday ? "Due" : "Due " + hm(e.start);
                    if (e.allday) return "All day";
                    const s = sameDay(e.start, selected) ? hm(e.start) : "…";
                    const en = sameDay(e.end, selected) ? hm(e.end) : "…";
                    return s + "–" + en;
                }

                // "Now: Lab 1 · until 12:00" / "Next: Lab 1 · 08:15 tomorrow" / "in 25 min"
                function nextText(e: var): string {
                    const now = Time.minuteDate;
                    if (e.allday && e.start <= now) return "All day";
                    if (e.start <= now && e.kind !== "task") return "Now · until " + hm(e.end);
                    const mins = Math.round((e.start - now) / 60000);
                    if (mins < 60) return "in " + Math.max(mins, 1) + " min";
                    if (sameDay(e.start, now)) return hm(e.start);
                    const t = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
                    if (sameDay(e.start, t)) return "tomorrow " + hm(e.start);
                    return Time.locale.toString(e.start, "ddd, MMM d") + " " + hm(e.start);
                }

                function openCalendar() {
                    Popups.close();
                    Quickshell.execDetached(["gnome-calendar"]);
                }

                // ---- month header ----
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumHeight: 36
                    spacing: 2
                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        text: Time.locale.standaloneMonthName(calContent.month) + " " + calContent.year
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            // Click the title to jump back to the current month.
                            onClicked: {
                                calContent.month = Time.minuteDate.getMonth();
                                calContent.year = Time.minuteDate.getFullYear();
                                calContent.selected = Time.minuteDate;
                            }
                        }
                    }
                    AppButton { icon: "calendar_month"; command: ["gnome-calendar"] }
                    IconButton { icon: "chevron_left"; tooltip: "Previous month"; onClicked: calContent.shift(-1) }
                    IconButton { icon: "chevron_right"; tooltip: "Next month"; onClicked: calContent.shift(1) }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    spacing: 0

                    DayOfWeekRow {
                        Layout.fillWidth: true
                        implicitHeight: 24
                        locale: grid.locale
                        delegate: StyledText {
                            required property string shortName
                            text: shortName.slice(0, 2)
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Theme.textFaint
                        }
                    }

                    MonthGrid {
                        id: grid
                        Layout.fillWidth: true
                        month: calContent.month
                        year: calContent.year
                        locale: Time.locale
                        spacing: 2

                        delegate: Item {
                            id: day
                            required property var model
                            readonly property bool today: model.today
                            readonly property bool inMonth: model.month === grid.month
                            readonly property bool isSelected: calContent.sameDay(model.date, calContent.selected)
                            // Up to 3 distinct calendar colors for the dots.
                            readonly property var colors: {
                                const out = [];
                                for (const e of CalendarEvents.byDay[CalendarEvents.key(model.date)] ?? [])
                                    if (out.indexOf(String(e.color)) < 0 && out.length < 3) out.push(String(e.color));
                                return out;
                            }
                            implicitWidth: 34
                            implicitHeight: 34

                            Rectangle {
                                anchors.centerIn: parent
                                width: 34
                                height: 34
                                radius: 17
                                color: day.today ? Theme.accent
                                     : dayMouse.containsMouse ? Theme.componentHover : "transparent"
                                border.width: day.isSelected && !day.today ? 1 : 0
                                border.color: Theme.accentLine
                            }
                            StyledText {
                                anchors.centerIn: parent
                                text: day.model.day
                                font.pixelSize: 13
                                font.features: { "tnum": 1 }
                                color: day.today ? Theme.fgOnAccent : day.inMonth ? Theme.text : Theme.textFaint
                                font.weight: day.today ? Font.DemiBold : Font.Normal
                                opacity: day.inMonth ? 1 : 0.6
                            }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                spacing: 2
                                opacity: day.inMonth ? 1 : 0.5
                                Repeater {
                                    model: day.colors
                                    Rectangle {
                                        required property string modelData
                                        width: 4; height: 4; radius: 2
                                        color: day.today ? Theme.fgOnAccent : modelData
                                    }
                                }
                            }
                            MouseArea {
                                id: dayMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: calContent.selected = day.model.date
                                onDoubleClicked: calContent.openCalendar()
                            }
                        }
                    }
                }

                // ---- agenda for the selected day ----
                RowLayout {
                    Layout.fillWidth: true
                    SectionLabel { text: calContent.dayTitle(calContent.selected) }
                    StyledText {
                        visible: CalendarEvents.stale
                        Layout.rightMargin: 8
                        text: "offline"
                        color: Theme.textFaint
                        font.pixelSize: 12
                    }
                }

                StyledText {
                    visible: calContent.dayEvents.length === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    text: CalendarEvents.ready ? "No events" : "Loading…"
                    font.pixelSize: 13
                    color: Theme.textDim
                }

                Repeater {
                    model: calContent.dayEvents.slice(0, calContent.maxRows)
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: col.implicitHeight + 12
                        radius: Theme.radiusS
                        color: rowMouse.containsMouse ? Theme.componentHover : "transparent"

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calContent.openCalendar()
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 10

                            Rectangle {
                                Layout.fillHeight: true
                                Layout.topMargin: 6
                                Layout.bottomMargin: 6
                                implicitWidth: 3
                                radius: 1.5
                                color: row.modelData.color
                            }
                            ColumnLayout {
                                id: col
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 0
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Icon {
                                        visible: row.modelData.kind === "task"
                                        icon: "task_alt"
                                        size: 15
                                        color: Theme.textDim
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: row.modelData.title
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: calContent.timeText(row.modelData) + (row.modelData.location ? ", " + row.modelData.location : "")
                                    color: Theme.textFaint
                                    font.pixelSize: 12
                                    font.features: { "tnum": 1 }
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                StyledText {
                    visible: calContent.dayEvents.length > calContent.maxRows
                    Layout.leftMargin: 8
                    text: "+" + (calContent.dayEvents.length - calContent.maxRows) + " more"
                    color: Theme.textFaint
                    font.pixelSize: 12
                }

                // ---- next event, when it is not on the selected day ----
                SectionLabel {
                    visible: nextItem.visible
                    text: "Next up"
                }
                ListItem {
                    id: nextItem
                    readonly property var ev: CalendarEvents.nextUp
                    visible: ev !== null && !calContent.sameDay(ev.start, calContent.selected)
                    icon: ev?.kind === "task" ? "task_alt" : "event_upcoming"
                    text: ev?.title ?? ""
                    subtext: ev ? calContent.nextText(ev) + (ev.location ? " · " + ev.location : "") : ""
                    onClicked: calContent.openCalendar()
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: 4
                        color: nextItem.ev?.color ?? "transparent"
                    }
                }
            }
        }
    }
}
