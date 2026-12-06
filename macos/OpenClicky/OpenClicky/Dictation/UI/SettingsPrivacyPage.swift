//
//  SettingsPrivacyPage.swift
//  OpenClicky
//
//  Settings → Privacy & Security: what OpenClicky can use, and what it keeps. The three
//  permissions with their live state, reading nearby text, what is kept on this Mac and for how
//  long, where each file lives, and (under them) what leaves the Mac.
//

import AppKit
import AVFoundation
import Combine
import Speech
import SwiftUI

extension SettingsCatalog {
    func privacyItems() -> [SettingsItem] {
        func path(_ url: URL) -> String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
        return [
            SettingsItem(
                id: "privacy.microphone",
                title: L.t("Microphone"), detail: PrivacyPermission.microphone.detail,
                keywords: ["permission", "mic", "audio", "grant", "权限", "麦克风", "音频", "授权"],
                view: AnyView(PermissionRow(permission: .microphone))),
            SettingsItem(
                id: "privacy.accessibility",
                title: L.t("Accessibility"), detail: PrivacyPermission.accessibility.detail,
                keywords: ["permission", "paste", "grant", "keys", "event tap", "terminal", "live typing",
                           "权限", "辅助功能", "粘贴", "授权", "终端"],
                view: AnyView(PermissionRow(permission: .accessibility))),
            SettingsItem(
                id: "privacy.speechRecognition",
                title: L.t("Speech recognition"), detail: PrivacyPermission.speechRecognition.detail,
                keywords: ["permission", "offline", "apple", "grant", "siri", "权限", "语音识别", "离线", "授权"],
                view: AnyView(PermissionRow(permission: .speechRecognition))),
            SettingsItem(
                id: "privacy.readNearbyText",
                title: L.t("Read nearby text"), detail: L.t("Helps spell names and terms on screen right."),
                keywords: ["context", "screen", "spelling", "names", "accessibility", "屏幕", "上下文", "拼写", "名字"],
                view: AnyView(SettingsRow(title: L.t("Read nearby text"), detail: L.t("Helps spell names and terms on screen right.")) {
                    SettingsToggle(settings: settings, keyPath: \.readNearbyText)
                })),
            SettingsItem(
                id: "privacy.pauseBeforeSendingScreen",
                title: L.t("Pause before sending my screen"), detail: L.t("A moment to press esc before Clicky sends your screen."),
                keywords: ["screenshot", "screen", "cancel", "esc", "send", "wait", "consent", "截图", "屏幕", "取消", "发送", "等待"],
                view: AnyView(SettingsRow(title: L.t("Pause before sending my screen"), detail: L.t("A moment to press esc before Clicky sends your screen.")) {
                    SettingsToggle(settings: settings, keyPath: \.pauseBeforeSendingScreen)
                })),
            SettingsItem(
                id: "privacy.memoryOnThisMac",
                title: L.t("Keep my memory on this Mac only"), detail: L.t("History, dictionary and styles stay here. Questions to Clicky still go online."),
                keywords: ["local", "memory", "cloud", "sync", "data", "本地", "记忆", "云", "同步", "数据"],
                view: AnyView(SettingsRow(title: L.t("Keep my memory on this Mac only"), detail: L.t("History, dictionary and styles stay here. Questions to Clicky still go online.")) {
                    SettingsToggle(settings: settings, keyPath: \.keepMemoryOnThisMac)
                })),
            SettingsItem(
                id: "privacy.incognito",
                title: L.t("Incognito"), detail: L.t("Takes still paste, but nothing is saved to history."),
                keywords: ["private", "history", "don't save", "无痕", "隐私", "历史", "不保存"],
                view: AnyView(SettingsRow(title: L.t("Incognito"), detail: L.t("Takes still paste, but nothing is saved to history.")) {
                    SettingsToggle(settings: settings, keyPath: \.incognito)
                })),
            SettingsItem(
                id: "privacy.clipboardHistory",
                title: L.t("Clipboard history"), detail: L.t("Capture what you copy, so it shows in history too."),
                keywords: ["clipboard", "copy", "pasteboard", "剪贴板", "复制", "历史"],
                view: AnyView(SettingsRow(title: L.t("Clipboard history"), detail: L.t("Capture what you copy, so it shows in history too.")) {
                    SettingsToggle(settings: settings, keyPath: \.clipboardHistoryEnabled)
                })),
            SettingsItem(
                id: "privacy.retryFailedTakes",
                title: L.t("Keep failed takes to retry"), detail: L.t("Up to 100 takes or 1 GB. Off removes them now."),
                keywords: ["retry", "audio", "recording", "failed", "network", "重试", "录音", "失败", "网络"],
                view: AnyView(RetryFailedTakesRow(settings: settings, companionManager: companionManager))),
            SettingsItem(
                id: "privacy.deleteTakes",
                title: L.t("Delete all takes"), detail: L.t("Your dictionary and snippets stay."),
                keywords: ["delete", "wipe", "history", "erase", "data", "删除", "清空", "历史", "数据"],
                view: AnyView(DeleteTakesRow(companionManager: companionManager))),
            SettingsItem(
                id: "privacy.whereHistory",
                title: L.t("History"), detail: path(TakeStore.defaultFileURL),
                keywords: ["sqlite", "database", "file", "folder", "takes", "数据库", "文件", "文件夹", "历史"],
                view: AnyView(SettingsRow(title: L.t("History"), detail: path(TakeStore.defaultFileURL)) {
                    Button(L.t("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([TakeStore.defaultFileURL]) }
                        .pointerCursor()
                })),
            SettingsItem(
                id: "privacy.whereSpace",
                title: L.t("Styles, dictionary, snippets"), detail: path(DictationSpaceStore.defaultDirectoryURL),
                keywords: ["json", "file", "folder", "shortcuts", "文件", "文件夹", "风格", "词典"],
                view: AnyView(SettingsRow(title: L.t("Styles, dictionary, snippets"), detail: path(DictationSpaceStore.defaultDirectoryURL)) {
                    Button(L.t("Show in Finder")) { NSWorkspace.shared.open(DictationSpaceStore.defaultDirectoryURL) }
                        .pointerCursor()
                })),
            SettingsItem(
                id: "privacy.whereKeys",
                title: L.t("Keys and account"), detail: "~/.openclicky/shell.json",
                keywords: ["shell.json", "token", "file", "key", "密钥", "账户", "令牌"],
                view: AnyView(SettingsRow(title: L.t("Keys and account"), detail: "~/.openclicky/shell.json") {
                    Button(L.t("Show in Finder")) { OpenClickyConfiguration.revealSettingsFile() }
                        .pointerCursor()
                })),
            SettingsItem(
                id: "privacy.summary",
                title: L.t("Privacy summary"), detail: PrivacySummaryNote.text,
                keywords: ["policy", "privacy", "what leaves", "readme", "政策", "隐私", "数据", "说明"],
                chrome: .footer,
                view: AnyView(PrivacySummaryNote())),
        ]
    }
}

// MARK: - permissions

private enum PrivacyPermission {
    case microphone, accessibility, speechRecognition

    var title: String {
        switch self {
        case .microphone: return L.t("Microphone")
        case .accessibility: return L.t("Accessibility")
        case .speechRecognition: return L.t("Speech recognition")
        }
    }

    var detail: String {
        switch self {
        case .microphone: return L.t("Listens only during a take. With This Mac as the engine, audio never leaves it.")
        case .accessibility: return L.t("Pastes into other apps and reads nearby text. Terminals get the words when you let go.")
        case .speechRecognition: return L.t("Apple’s on-device recogniser, for This Mac.")
        }
    }

    var isGranted: Bool {
        switch self {
        case .microphone: return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .accessibility: return AXIsProcessTrusted()
        case .speechRecognition: return SFSpeechRecognizer.authorizationStatus() == .authorized
        }
    }

    func request() {
        switch self {
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in }
            } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
        case .accessibility:
            WindowPositionManager.requestAccessibilityPermission()
        case .speechRecognition:
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                SFSpeechRecognizer.requestAuthorization { _ in }
            } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}

/// A permission's live state, polled like the island's permission cards. Accessibility takes
/// effect without a relaunch here (the event tap restarts on the next poll), so "Allowed" is
/// the true state as soon as macOS says so.
private struct PermissionRow: View {
    let permission: PrivacyPermission
    @State private var isGranted: Bool
    private let pollTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    init(permission: PrivacyPermission) {
        self.permission = permission
        _isGranted = State(initialValue: permission.isGranted)
    }

    private var detail: String {
        if permission == .accessibility && !isGranted {
            return permission.detail + L.t(" Can’t see OpenClicky in the list? The island’s permission card can drag it in for you, and reset a stale row.")
        }
        return permission.detail
    }

    var body: some View {
        SettingsRow(title: permission.title, detail: detail) {
            if isGranted {
                HStack(spacing: 6) {
                    Circle().fill(SettingsLook.success).frame(width: 8, height: 8)
                    Text(L.t("Allowed")).font(SettingsLook.rowTitle).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                Button(L.t("Allow…")) { permission.request() }
                    .buttonStyle(.borderedProminent)
                    .tint(SettingsLook.accent)
                    .pointerCursor()
            }
        }
        .onReceive(pollTimer) { _ in isGranted = permission.isGranted }
    }
}

// MARK: - what it keeps

private struct RetryFailedTakesRow: View {
    @ObservedObject var settings: DictationSettings
    let companionManager: CompanionManager

    var body: some View {
        SettingsRow(title: L.t("Keep failed takes to retry"), detail: L.t("Up to 100 takes or 1 GB. Off removes them now.")) {
            SettingsSwitch(isOn: Binding(get: { settings.retainFailedTakeAudio }, set: { isOn in
                settings.retainFailedTakeAudio = isOn
                if !isOn { companionManager.dictationTakeController.audioStore.discardAll() }
            }))
        }
    }
}

private struct DeleteTakesRow: View {
    let companionManager: CompanionManager
    @State private var isConfirmingDelete = false

    var body: some View {
        SettingsRow(title: L.t("Delete all takes"), detail: L.t("Your dictionary and snippets stay.")) {
            Button(L.t("Delete History…"), role: .destructive) { isConfirmingDelete = true }
                .foregroundStyle(SettingsLook.danger)
                .pointerCursor()
        }
        .confirmationDialog(L.t("Delete every take on this Mac?"), isPresented: $isConfirmingDelete) {
            Button(L.t("Delete All History"), role: .destructive) {
                try? companionManager.dictationTakeStore?.deleteAll()
                companionManager.dictationTakeController.audioStore.discardAll()
                companionManager.dictationTakeController.historyDidChange()
            }
        } message: { Text(L.t("This can’t be undone.")) }
    }
}

private struct PrivacySummaryNote: View {
    static var text: String {
        L.t("With This Mac as the engine, what you dictate stays on this Mac unless AI clean-up is on (edits need it too). The other engines send audio to the provider you chose. Questions to Clicky always go online with a picture of your screen, and fast voice and hands-free send your voice to OpenAI.")
    }

    @Environment(\.settingsSearchQuery) private var searchQuery

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(settingsHighlighted(Self.text, query: searchQuery))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 3) {
                Text(L.t("The full privacy policy is in the project’s"))
                Button("README") { openExternalLink("https://github.com/prasanthsasikumar/openclicky#readme") }
                    .buttonStyle(.link)
                    .pointerCursor()
                Text(".")
            }
        }
        .font(SettingsLook.caption).foregroundStyle(.secondary)
    }
}
