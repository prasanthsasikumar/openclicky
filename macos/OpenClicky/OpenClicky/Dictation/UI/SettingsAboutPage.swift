//
//  SettingsAboutPage.swift
//  OpenClicky
//
//  The rows that were Settings → About, now on General: the version with Check Now (one row), the
//  daily update check, the source and reporting a bug.
//

import AppKit
import SwiftUI

extension SettingsCatalog {
    func aboutItems() -> [SettingsItem] {
        [
            SettingsItem(
                id: "about.app",
                title: "OpenClicky", detail: L.f("Version {0} ({1}) · Open source, MIT", AppVersion.shortVersion, AppVersion.buildNumber),
                keywords: ["version", "about", "build", "mit", "license", "update", "updates", "sparkle", "check now",
                           "版本", "关于", "构建", "许可证", "更新", "立即检查"],
                view: AnyView(AboutAppRow())),
            SettingsItem(
                id: "about.source",
                title: L.t("Source code"), detail: L.t("Issues and pull requests welcome."),
                keywords: ["github", "source", "license", "mit", "code", "源码", "源代码", "许可证"],
                view: AnyView(SettingsRow(title: L.t("Source code"), detail: L.t("Issues and pull requests welcome.")) {
                    Button(L.t("GitHub ↗")) { openExternalLink("https://github.com/prasanthsasikumar/openclicky") }
                        .pointerCursor()
                })),
            SettingsItem(
                id: "about.reportBug",
                title: L.t("Report a bug"), detail: L.t("Attach the log. It lists what each take did, not what you said."),
                keywords: ["bug", "log", "issue", "problem", "feedback", "app.log", "问题", "日志", "反馈"],
                view: AnyView(SettingsRow(title: L.t("Report a bug"), detail: L.t("Attach the log. It lists what each take did, not what you said.")) {
                    HStack(spacing: 8) {
                        Button(L.t("Show Log")) { NSWorkspace.shared.activateFileViewerSelecting([AppLog.fileURL]) }
                            .pointerCursor()
                        Button(L.t("Open Issues ↗")) { openExternalLink("https://github.com/prasanthsasikumar/openclicky/issues") }
                            .pointerCursor()
                    }
                })),
        ]
    }
}

/// The app's icon, name and version, and Check Now beside them.
private struct AboutAppRow: View {
    @ObservedObject private var updater = AppUpdater.shared
    /// The icon follows the colour picked above it.
    @ObservedObject private var settings = DictationSettings.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSImage(named: settings.appIconColor.imageName) ?? NSApp.applicationIconImage)
                .resizable()
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("OpenClicky").font(.system(size: 15, weight: .semibold))
                Text(L.f("Version {0} ({1}) · Open source, MIT", AppVersion.shortVersion, AppVersion.buildNumber))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            Button(L.t("Check Now")) { updater.checkNow() }
                .disabled(!updater.isConfigured)
                .pointerCursor(isEnabled: updater.isConfigured)
        }
        .padding(.vertical, 6)
    }
}

struct AutomaticUpdatesRow: View {
    @ObservedObject private var updater = AppUpdater.shared
    @State private var checksDaily = AppUpdater.shared.automaticallyChecks

    var body: some View {
        SettingsRow(title: L.t("Check for updates daily"),
                    detail: updater.isConfigured ? updater.lastCheckSentence : L.t("This build has no update feed (a development build).")) {
            SettingsSwitch(isOn: Binding(get: { checksDaily }, set: { isOn in
                updater.automaticallyChecks = isOn
                checksDaily = updater.automaticallyChecks
            }))
            .disabled(!updater.isConfigured)
        }
        .onAppear { checksDaily = updater.automaticallyChecks }
    }
}
