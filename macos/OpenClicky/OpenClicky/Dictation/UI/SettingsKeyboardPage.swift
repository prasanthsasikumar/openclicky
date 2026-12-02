//
//  SettingsKeyboardPage.swift
//  OpenClicky
//
//  Settings → Shortcuts (the `keyboard` page): which keys do what, at a glance. Dictating,
//  editing and cancelling a take, and Clicky's keys. The dictation key itself (with the "fn also
//  opens…" warning while macOS still gives fn a job of its own) is changed on Dictation; its
//  items are built here because they share the fn state.
//

import Combine
import SwiftUI

extension SettingsCatalog {
    /// The dictation key and what macOS does with fn: on the Dictation page, where someone
    /// changing how they dictate looks for it. Shortcuts shows the key and links here.
    func dictationKeyItems() -> [SettingsItem] {
        let fnKeyState = FnKeyState.shared
        let dictationKeyIsFn = settings.dictationKey == .fn
        // A right-hand key shares its flag with the left one: the left one keeps the companion's
        // jobs, and a key typed while the right one is held makes the hold a shortcut, not a take.
        let rightHandKeyNote: String = {
            switch settings.dictationKey {
            case .fn: return ""
            case .rightOption: return " Talk uses the left ⌥ with ⌃. A key typed with right ⌥ held (é, €) cancels the take."
            case .rightCommand: return " A shortcut typed with right ⌘ held (⌘C) cancels the take."
            case .rightControl: return " Edits, hands-free and ⌃ twice use the left ⌃."
            case .custom(let key): return key.isModifier ? "" : " While it is the dictation key, \(key.label) does nothing else."
            }
        }()
        let dictationKeyDetail = "Hold to talk anywhere. Tap to start a take, tap again to finish." + rightHandKeyNote
        return [
            SettingsItem(
                id: "keyboard.dictationKey",
                title: "Dictation key", detail: dictationKeyDetail,
                keywords: ["fn", "hotkey", "push to talk", "right option", "right command", "right control", "dictate", "shortcut"],
                view: AnyView(SettingsRow(title: "Dictation key", detail: dictationKeyDetail) {
                    DictationKeyPicker(settings: settings)
                })),
            SettingsItem(
                id: "keyboard.fnWarning",
                title: "fn also opens \(fnKeyState.usageNoun)", detail: "macOS uses the same key. You can switch it back in the system’s Keyboard settings.",
                keywords: ["fn", "emoji", "globe", "free the fn key", "keyboard settings"],
                isRelevant: { dictationKeyIsFn && !FnKeyState.shared.isFree },
                view: AnyView(FnKeyWarningRow(fnKeyState: fnKeyState))),
            SettingsItem(
                id: "keyboard.fnFree",
                title: "fn is free for dictation", detail: "macOS’s own fn action is off (Keyboard settings → Press 🌐 key to: Do Nothing).",
                keywords: ["fn", "emoji", "globe", "give fn back"],
                isRelevant: { dictationKeyIsFn && FnKeyState.shared.isFree },
                view: AnyView(SettingsRow(title: "fn is free for dictation", detail: "macOS’s own fn action is off (Keyboard settings → Press 🌐 key to: Do Nothing).") {
                    Button("Give fn Back to macOS") { fnKeyState.giveBack() }
                        .pointerCursor()
                })),
        ]
    }

    /// Settings → Shortcuts: every key OpenClicky listens for, at a glance.
    func keyboardItems() -> [SettingsItem] {
        let key = settings.dictationKey.keycapLabel
        let usesRealtime = AccountCapabilities.current().usesRealtime
        return [
            SettingsItem(
                id: "keyboard.edit",
                title: "Edit selected text", detail: "Hold and say the change, like “make it formal”.",
                keywords: ["hey clicky", "edit", "rewrite", "control", "⌃", "selection"],
                view: AnyView(SettingsRow(title: "Edit selected text", detail: "Hold and say the change, like “make it formal”.") {
                    SettingsKeys(keys: [key, "⌃"], gesture: "hold")
                })),
            SettingsItem(
                id: "keyboard.cancel",
                title: "Cancel a take", detail: "Nothing is pasted.",
                keywords: ["esc", "escape", "discard", "stop", "double-tap"],
                view: AnyView(SettingsRow(title: "Cancel a take", detail: "Nothing is pasted.") {
                    SettingsKeys(keys: ["esc"], gesture: "or \(key) twice")
                })),
            SettingsItem(
                id: "keyboard.talk",
                title: "Talk to Clicky", detail: Self.talkDetail,
                keywords: ["⌃", "⌥", "⇧", "control option", "option shift", "control shift", "voice", "ask", "companion", "voiceover", "talk keys"],
                view: AnyView(SettingsRow(title: "Talk to Clicky", detail: Self.talkDetail) {
                    TalkShortcutPicker(settings: settings)
                })),
            SettingsItem(
                id: "keyboard.type",
                title: "Type to Clicky", detail: Self.typeDetail,
                keywords: ["⌃", "composer", "notch", "island", "text", "control twice"],
                view: AnyView(SettingsRow(title: "Type to Clicky", detail: Self.typeDetail) {
                    SettingsKeys(keys: ["⌃"], gesture: "tap twice")
                })),
            // Hands-free runs on fast voice or, without a realtime key, on the standard lane; with
            // nothing that can answer the keys would do nothing, so it isn't listed.
            SettingsItem(
                id: "keyboard.handsFree",
                title: "Hands-free", detail: "Always-on listening. Same keys to stop.",
                keywords: ["always on", "realtime", "listening", "hands free"],
                isRelevant: { usesRealtime || OpenClickyConfiguration.isConfigured },
                view: AnyView(SettingsRow(title: "Hands-free", detail: "Always-on listening. Same keys to stop.") {
                    SettingsKeys(keys: [key, "⌃"], gesture: "tap twice")
                })),
        ]
    }
}

extension SettingsCatalog {
    static let talkDetail = "Ask about anything on screen. It answers out loud and points. Automatic is ⌃⌥, or ⌥⇧ while VoiceOver is on, since ⌃⌥ is VoiceOver’s own key. Another key pressed with them is a shortcut, not a question."
    static let typeDetail = "A one-line composer opens in the island. Off while VoiceOver is on, where a ⌃ tap stops VoiceOver speaking."
}

/// The keys held to talk.
private struct TalkShortcutPicker: View {
    @ObservedObject var settings: DictationSettings

    var body: some View {
        HStack(spacing: 10) {
            Picker("", selection: $settings.talkShortcut) {
                ForEach(TalkShortcut.allCases) { shortcut in Text(shortcut.settingsTitle).tag(shortcut) }
            }
            .labelsHidden().fixedSize()
            .accessibilityLabel("Talk keys")
            .pointerCursor()
            // What the choice means right now ("automatic" follows VoiceOver).
            SettingsKeys(keys: settings.talkShortcut.resolved(voiceOverIsRunning: VoiceOverAnnouncer.isVoiceOverRunning).keycaps, gesture: "hold")
        }
    }
}

/// What macOS does with fn, readable and refreshable from the views that offer to change it.
@MainActor
final class FnKeyState: ObservableObject {
    static let shared = FnKeyState()

    @Published private(set) var usage: FnKeyGuard.Usage? = FnKeyGuard.currentUsage()

    var isFree: Bool { usage == .doNothing }

    /// "the emoji picker", or what else fn does.
    var usageNoun: String {
        switch usage {
        case .emojiAndSymbols, .none: return "the Emoji picker"
        case .changeInputSource: return "the input source switcher"
        case .startDictation: return "Apple Dictation"
        case .doNothing: return "nothing"
        }
    }

    func refresh() { usage = FnKeyGuard.currentUsage() }

    func free() {
        FnKeyGuard.freeFn()
        refresh()
    }

    func giveBack() {
        FnKeyGuard.restoreFn()
        refresh()
    }
}

/// macOS still gives fn a job of its own: a warning row with the fix.
private struct FnKeyWarningRow: View {
    @ObservedObject var fnKeyState: FnKeyState
    @Environment(\.settingsSearchQuery) private var searchQuery

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 17))
                .foregroundStyle(.white, SettingsLook.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(settingsHighlighted("fn also opens \(fnKeyState.usageNoun)", query: searchQuery)).font(SettingsLook.rowTitle)
                Text(settingsHighlighted("macOS uses the same key. You can switch it back in the system’s Keyboard settings.", query: searchQuery))
                    .font(SettingsLook.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button("Set fn to Do Nothing") { fnKeyState.free() }
                .pointerCursor()
        }
        .padding(.vertical, 4)
        .onAppear { fnKeyState.refresh() }
    }
}

private struct DictationKeyPicker: View {
    @ObservedObject var settings: DictationSettings
    @StateObject private var recorder = RecordDictationKeyModel()
    @State private var swallowUnavailable = false

    /// The picker's "Record a key…" item: not a key, a request to record one.
    private static let recordRequest = DictationHotkey.custom(CustomDictationKey(keyCode: UInt16.max))

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if recorder.isRecording {
                HStack(spacing: 8) {
                    Text(recorder.message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 260, alignment: .trailing)
                    Button("Cancel") { stopRecording() }
                        .pointerCursor()
                }
            } else {
                Picker("", selection: Binding(
                    get: { settings.dictationKey },
                    set: { picked in
                        if picked == Self.recordRequest { startRecording() } else { settings.dictationKey = picked }
                    }
                )) {
                    ForEach(DictationHotkey.presets + (settings.dictationKey.customKey == nil ? [] : [settings.dictationKey])) { key in
                        Text(key.settingsTitle).tag(key)
                    }
                    Divider()
                    Text(settings.dictationKey.customKey == nil ? "Record a key…" : "Record a different key…").tag(Self.recordRequest)
                }
                .labelsHidden().fixedSize()
                .pointerCursor()
                if swallowUnavailable && settings.dictationKey.isNonModifierKey {
                    Text("Your key also does its usual job until OpenClicky has Accessibility.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onReceive(GlobalPushToTalkShortcutMonitor.current?.$swallowUnavailable.eraseToAnyPublisher()
                   ?? Just(false).eraseToAnyPublisher()) { swallowUnavailable = $0 }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        recorder.onChosen = { [weak settings] key in
            settings?.dictationKey = key
            GlobalPushToTalkShortcutMonitor.current?.onKeyDownWhileRecording = nil
        }
        recorder.begin()
        GlobalPushToTalkShortcutMonitor.current?.onKeyDownWhileRecording = { [weak recorder] keyCode in
            Task { @MainActor in
                recorder?.received(keyCode: keyCode)
                if recorder?.isRecording == false { GlobalPushToTalkShortcutMonitor.current?.onKeyDownWhileRecording = nil }
            }
        }
    }

    private func stopRecording() {
        GlobalPushToTalkShortcutMonitor.current?.onKeyDownWhileRecording = nil
        recorder.cancel()
    }
}

extension DictationHotkey {
    /// The pop-up's label ("Right Option ⌥").
    var settingsTitle: String {
        switch self {
        case .fn: return "fn"
        case .rightOption: return "Right Option ⌥"
        case .rightCommand: return "Right Command ⌘"
        case .rightControl: return "Right Control ⌃"
        case .custom(let key): return key.label
        }
    }
}
