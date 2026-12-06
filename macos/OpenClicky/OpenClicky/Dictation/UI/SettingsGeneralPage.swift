//
//  SettingsGeneralPage.swift
//  OpenClicky
//
//  Settings → General: how OpenClicky starts. The menu bar icon (always on while the island is
//  hidden), open at login, the tours and reduce motion; appearance is the toolbar's button
//  (AppearanceToolbarMenu, its row only for search); the version, updates and help rows come from
//  SettingsAboutPage.swift. Where the island lives is built here and shown on Island.
//

import AppKit
import Combine
import SwiftUI

extension SettingsCatalog {
    func generalItems() -> [SettingsItem] {
        let dictationKeyName = settings.dictationKey.keycapLabel
        return [
            SettingsItem(
                id: "general.appearance",
                title: L.t("Appearance"), detail: L.t("The orb and its transcript box follow this. The island stays dark."),
                keywords: ["light", "dark", "auto", "match the mac", "theme", "mode", "colour", "color",
                           "浅色", "深色", "自动", "外观", "主题", "颜色", "跟随系统"],
                view: AnyView(AppearancePicker(settings: settings))),
            SettingsItem(
                id: "general.hudPlacement",
                title: L.t("Where it lives"), detail: L.t("The notch, a drawer on the left or right edge, or hidden until you use a shortcut."),
                keywords: ["notch", "island", "hud", "side", "edge", "drawer", "hide", "hidden", "position", "placement", "shortcuts only",
                           "刘海", "灵动岛", "边缘", "抽屉", "隐藏", "位置", "快捷键"],
                view: AnyView(HUDPlacementRow(companionManager: companionManager))),
            SettingsItem(
                id: "general.menuBarIcon",
                title: L.t("Show in menu bar"), detail: L.t("Off is fine: the island is OpenClicky’s home."),
                keywords: ["menu bar", "status item", "icon", "tray", "菜单栏", "状态栏", "图标"],
                view: AnyView(MenuBarIconRow(companionManager: companionManager))),
            SettingsItem(
                id: "general.appIcon",
                title: L.t("App icon"), detail: L.t("Its colour in the Dock and in this window. Finder keeps the red one."),
                keywords: ["icon", "colour", "color", "dock", "app icon", "signal", "ultraviolet", "sunset", "paper", "aqua", "purple", "blue", "pink", "red",
                           "图标", "颜色", "程序坞", "紫色", "蓝色", "粉色", "红色"],
                view: AnyView(AppIconColorPicker(settings: settings))),
            SettingsItem(
                id: "general.openAtLogin",
                title: L.t("Open at login"), detail: L.f("So {0} always works.", dictationKeyName),
                keywords: ["startup", "launch", "restart", "login item", "boot", "启动", "开机", "登录项", "重启"],
                view: AnyView(SettingsRow(title: L.t("Open at login"), detail: L.f("So {0} always works.", dictationKeyName)) { LoginItemToggle() })),
            SettingsItem(
                id: "general.walkthrough",
                title: L.t("Welcome tour"), detail: L.t("Clicky shows you dictating, asking and handing over a task, from the island."),
                keywords: ["onboarding", "setup", "replay", "tour", "first run", "导览", "新手", "重播", "第一次"],
                view: AnyView(SettingsRow(title: L.t("Welcome tour"), detail: L.t("Clicky shows you dictating, asking and handing over a task, from the island.")) {
                    Button(L.t("Replay…")) { companionManager.firstRunTour.replay() }
                        .pointerCursor()
                })),
            SettingsItem(
                id: "general.settingsTour",
                title: L.t("Settings tour"), detail: L.t("A one-minute look around this window: Clicky points at what matters most."),
                keywords: ["tour", "crash course", "show me around", "help", "guide", "replay", "walkthrough",
                           "导览", "带我看看", "帮助", "指南", "重播"],
                view: AnyView(SettingsRow(title: L.t("Settings tour"), detail: L.t("A one-minute look around this window: Clicky points at what matters most.")) {
                    Button(L.t("Play")) { companionManager.startSettingsTour() }
                        .pointerCursor()
                })),
            SettingsItem(
                id: "general.reduceMotion",
                title: L.t("Reduce motion"), detail: Self.reduceMotionDetail,
                keywords: ["animation", "motion", "accessibility", "calm", "pointer", "flight",
                           "动画", "动效", "辅助功能", "指针", "飞行"],
                view: AnyView(SettingsRow(title: L.t("Reduce motion"), detail: Self.reduceMotionDetail) {
                    SettingsToggle(settings: settings, keyPath: \.reduceAnimation)
                })),
            SettingsItem(
                id: "general.voiceOverReadsAnswers",
                title: L.t("VoiceOver reads answers"), detail: Self.voiceOverReadsAnswersDetail,
                keywords: ["voiceover", "screen reader", "accessibility", "announce", "blind", "speech",
                           "读屏", "旁白", "辅助功能", "朗读", "语音"],
                view: AnyView(SettingsRow(title: L.t("VoiceOver reads answers"), detail: Self.voiceOverReadsAnswersDetail) {
                    SettingsToggle(settings: settings, keyPath: \.voiceOverReadsAnswers)
                })),
            SettingsItem(
                id: "about.autoUpdate",
                title: L.t("Check for updates daily"), detail: L.t("Updates come through Sparkle."),
                keywords: ["update", "updates", "sparkle", "automatic", "更新", "自动"],
                view: AnyView(AutomaticUpdatesRow())),
        ]
    }
}

// MARK: - appearance

/// Light, dark or auto, from a button at the window's top right: the window, the orb and its
/// transcript box follow it (the island stays dark). The icon shows the current choice.
struct AppearanceToolbarMenu: View {
    @ObservedObject var settings: DictationSettings

    private func symbol(for appearance: DictationAppearance) -> String {
        switch appearance {
        case .light: return "sun.max"
        case .dark: return "moon"
        case .system: return "circle.lefthalf.filled"
        }
    }

    private func title(for appearance: DictationAppearance) -> String {
        switch appearance {
        case .light: return L.t("Light")
        case .dark: return L.t("Dark")
        case .system: return L.t("Auto")
        }
    }

    var body: some View {
        Menu {
            Picker(L.t("Appearance"), selection: $settings.appearance) {
                ForEach(DictationAppearance.allCases) { appearance in
                    Label(title(for: appearance), systemImage: symbol(for: appearance)).tag(appearance)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: symbol(for: settings.appearance))
        }
        .menuIndicator(.hidden)
        .help(L.f("Appearance: {0}. The orb follows it; the island stays dark.", title(for: settings.appearance)))
        .accessibilityLabel(L.t("Appearance"))
        .pointerCursor()
    }
}

/// The app icon's colour: one tile per colour, the pick shown in the Dock at once.
private struct AppIconColorPicker: View {
    @ObservedObject var settings: DictationSettings
    @Environment(\.settingsSearchQuery) private var searchQuery

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(settingsHighlighted(L.t("App icon"), query: searchQuery)).font(SettingsLook.rowTitle)
                Text(settingsHighlighted(L.t("Its colour in the Dock and in this window. Finder keeps the red one."), query: searchQuery))
                    .font(SettingsLook.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                ForEach(AppIconColor.allCases) { color in
                    AppIconColorTile(color: color, isSelected: settings.appIconColor == color) { settings.appIconColor = color }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AppIconColorTile: View {
    let color: AppIconColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(color.imageName)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? SettingsLook.accent : Color.clear, lineWidth: 2)
                    )
                Text(color.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.f("{0} app icon", color.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .pointerCursor()
    }
}

private struct AppearancePicker: View {
    @ObservedObject var settings: DictationSettings
    @Environment(\.settingsSearchQuery) private var searchQuery

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(settingsHighlighted(L.t("Appearance"), query: searchQuery)).font(SettingsLook.rowTitle)
                Text(settingsHighlighted(L.t("The orb and its transcript box follow this. The island stays dark."), query: searchQuery))
                    .font(SettingsLook.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            HStack(spacing: 12) {
                ForEach(DictationAppearance.allCases) { appearance in
                    AppearanceTile(appearance: appearance, isSelected: settings.appearance == appearance) { settings.appearance = appearance }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AppearanceTile: View {
    let appearance: DictationAppearance
    let isSelected: Bool
    let action: () -> Void

    private var label: String {
        switch appearance {
        case .light: return L.t("Light")
        case .dark: return L.t("Dark")
        case .system: return L.t("Auto")
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(appearance == .dark ? Color(white: 0.17) : Color(white: 0.95))
                    if appearance == .system {
                        Path { path in path.move(to: CGPoint(x: 68, y: 0)); path.addLine(to: CGPoint(x: 68, y: 46)); path.addLine(to: CGPoint(x: 0, y: 46)); path.closeSubpath() }
                            .fill(Color(white: 0.17))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    Capsule().fill(SettingsLook.accent).frame(width: 28, height: 18)
                }
                .frame(width: 68, height: 46)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isSelected ? SettingsLook.accent : Color(nsColor: .separatorColor), lineWidth: isSelected ? 2 : 0.5)
                )
                Text(label)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .pointerCursor()
    }
}

// MARK: - the island and the menu bar

extension HUDPlacement {
    /// The pop-up's label in the Settings window ("Left edge").
    var settingsTitle: String {
        switch self {
        case .notch: return L.t("Notch")
        case .left: return L.t("Left edge")
        case .right: return L.t("Right edge")
        case .hidden: return L.t("Hidden")
        }
    }

    var settingsDetail: String {
        switch self {
        case .notch: return L.t("Hangs from the notch. Hover to peek, click to open.")
        case .left: return L.t("A drawer on the left edge of every screen. Hover the handle to open.")
        case .right: return L.t("A drawer on the right edge of every screen. Hover the handle to open.")
        case .hidden: return L.t("Nothing on screen until you use a shortcut. The menu bar icon opens the panel.")
        }
    }
}

/// Follows `hudPlacement` on its own instead of observing the whole companion manager, which
/// republishes on every audio level.
private struct HUDPlacementRow: View {
    let companionManager: CompanionManager
    @State private var placement: HUDPlacement

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
        _placement = State(initialValue: companionManager.hudPlacement)
    }

    var body: some View {
        SettingsRow(title: L.t("Where it lives"), detail: placement.settingsDetail) {
            Picker("", selection: Binding(get: { placement }, set: { companionManager.setHUDPlacement($0) })) {
                ForEach(HUDPlacement.allCases) { placement in Text(placement.settingsTitle).tag(placement) }
            }
            .labelsHidden()
            .fixedSize()
            .pointerCursor()
        }
        .onReceive(companionManager.$hudPlacement) { placement = $0 }
    }
}


/// The component the open island shows when nothing else is going on.

/// Forced on while the island is hidden: the menu bar icon is then the only way into the panel.
private struct MenuBarIconRow: View {
    let companionManager: CompanionManager
    @State private var isVisible: Bool
    @State private var placement: HUDPlacement

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
        _isVisible = State(initialValue: companionManager.isMenuBarIconVisible)
        _placement = State(initialValue: companionManager.hudPlacement)
    }

    var body: some View {
        let isForcedOn = placement == .hidden
        SettingsRow(title: L.t("Show in menu bar"),
                    detail: isForcedOn ? L.t("Always on while OpenClicky is hidden, so you can still reach it.") : L.t("Off is fine: the island is OpenClicky’s home.")) {
            SettingsSwitch(isOn: Binding(get: { isVisible || isForcedOn }, set: { companionManager.setMenuBarIconVisible($0) }))
                .disabled(isForcedOn)
        }
        .onReceive(companionManager.$isMenuBarIconVisible) { isVisible = $0 }
        .onReceive(companionManager.$hudPlacement) { placement = $0 }
    }
}

// MARK: - startup

/// The login item, through SMAppService.
enum LoginItem {
    static var isEnabled: Bool { SMAppServiceBridge.isEnabled }
    @discardableResult
    static func set(enabled: Bool) -> Bool { SMAppServiceBridge.set(enabled: enabled) }
}

private struct LoginItemToggle: View {
    @State private var launchesAtLogin = LoginItem.isEnabled

    var body: some View {
        SettingsSwitch(isOn: Binding(get: { launchesAtLogin }, set: { isOn in launchesAtLogin = LoginItem.set(enabled: isOn) }))
            .onAppear { launchesAtLogin = LoginItem.isEnabled }
    }
}

extension SettingsCatalog {
    static var reduceMotionDetail: String {
        L.t("The pointer jumps instead of flying, and the orb and the island appear without animating. Always on while macOS’s Reduce Motion is on.")
    }

    static var voiceOverReadsAnswersDetail: String {
        L.t("While VoiceOver is on, VoiceOver says the answers in your own voice and speed instead of a second voice talking over it. The pointer always tells VoiceOver what it lands on.")
    }
}
