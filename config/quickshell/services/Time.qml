pragma Singleton

import QtQuick
import Quickshell
import qs

// Shared clocks so every bar and lock surface reuses one timer.
// Use `minuteDate` / `formatMinute()` for minute-granularity UI (calendar, dates,
// clocks without seconds) to avoid a 1 Hz binding cascade across the shell.
Singleton {
    id: root

    property date date: new Date()
    property date minuteDate: new Date()
    readonly property var locale: Config.locale === "" ? Qt.locale() : Qt.locale(Config.locale)

    function format(fmt: string): string {
        const useSeconds = /[sz]/i.test(fmt);
        return root.locale.toString(useSeconds ? root.date : root.minuteDate, fmt);
    }

    function formatMinute(fmt: string): string {
        return root.locale.toString(root.minuteDate, fmt);
    }

    function _validDate(d): bool {
        return d !== undefined && d !== null && !isNaN(d.getTime());
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
        onDateChanged: if (root._validDate(date)) root.date = date
    }

    SystemClock {
        id: minuteClock
        precision: SystemClock.Minutes
        onDateChanged: if (root._validDate(date)) root.minuteDate = date
    }

    Component.onCompleted: {
        if (_validDate(clock.date)) root.date = clock.date;
        if (_validDate(minuteClock.date)) root.minuteDate = minuteClock.date;
    }
}
