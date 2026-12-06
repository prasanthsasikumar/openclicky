//
//  TimerSettings.swift
//  OpenClicky
//
//  The Timer plugin's rows in Settings: its switch, then how long focus and each break last.
//

import SwiftUI

extension SettingsCatalog {
    func timerSettingsItems() -> [SettingsItem] {
        let minuteRows: [SettingsItem] = [
            minutesItem(id: "timer.focusMinutes", title: L.t("Focus"), detail: L.t("How long each focus round lasts."),
                        key: TimerSettings.focusMinutesKey, fallback: TimerSettings.defaultFocusMinutes),
            minutesItem(id: "timer.breakMinutes", title: L.t("Break"), detail: L.t("The short break after each focus round."),
                        key: TimerSettings.breakMinutesKey, fallback: TimerSettings.defaultBreakMinutes),
            minutesItem(id: "timer.longBreakMinutes", title: L.t("Long break"), detail: L.t("The longer break after every fourth round."),
                        key: TimerSettings.longBreakMinutesKey, fallback: TimerSettings.defaultLongBreakMinutes),
        ]
        return [pluginItem(IslandPluginRegistry.timerID, keywords: ["focus", "break", "stopwatch", "countdown", "rounds", "专注", "休息", "计时", "倒计时"])].compactMap { $0 }
            + minuteRows
    }

    private func minutesItem(id: String, title: String, detail: String, key: String, fallback: Int) -> SettingsItem {
        SettingsItem(
            id: id, title: title, detail: detail,
            keywords: ["timer", "minutes", "focus", "break", "计时器", "分钟", "专注", "休息"],
            view: AnyView(TimerMinutesRow(title: title, detail: detail, key: key, fallback: fallback)))
    }
}

/// One phase's length: a menu of whole minutes, stored as an integer under `key`.
private struct TimerMinutesRow: View {
    let title: String
    let detail: String
    let key: String
    let fallback: Int
    @AppStorage private var minutes: Int

    init(title: String, detail: String, key: String, fallback: Int) {
        self.title = title
        self.detail = detail
        self.key = key
        self.fallback = fallback
        self._minutes = AppStorage(wrappedValue: fallback, key)
    }

    var body: some View {
        SettingsRow(title: title, detail: detail) {
            Picker("", selection: $minutes) {
                // A value stored outside the menu's steps still shows, rather than a blank menu.
                ForEach(choices, id: \.self) { value in Text(L.f("{0} min", value)).tag(value) }
            }
            .labelsHidden()
            .fixedSize()
            .pointerCursor()
            .accessibilityLabel(title)
        }
    }

    private var choices: [Int] {
        TimerSettings.minuteChoices.contains(minutes) ? TimerSettings.minuteChoices : (TimerSettings.minuteChoices + [minutes]).sorted()
    }
}
