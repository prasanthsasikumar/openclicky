//
//  WindowArranger.swift
//  OpenClicky
//
//  "Premiere on the left, the terminal on the right", "put my six Chrome windows side by side",
//  "make this full screen": windows are moved and sized through Accessibility on the display the
//  pointer is on. OpenClicky's own windows are never moved.
//

import AppKit
import ApplicationServices
import Foundation

/// What to do with one window.
nonisolated enum WindowCommand: String, CaseIterable, Sendable {
    case maximize
    case fullScreen = "full_screen"
    case exitFullScreen = "exit_full_screen"
    case minimize
    case center
}

/// Which half the named app takes when only one was named.
nonisolated enum WindowSide: String, CaseIterable, Sendable {
    case left
    case right
}

nonisolated enum ArrangeResult: Equatable, Sendable {
    case arranged(count: Int)
    case appNotFound(String)
    case noWindows
    case notAllowed
}

// MARK: - Pure part (unit-tested)

nonisolated enum WindowLayout {
    /// Columns × rows for `count` windows: side by side up to three, then a grid that stays wider
    /// than tall, the way a screen is.
    static func grid(for count: Int) -> (columns: Int, rows: Int) {
        switch count {
        case ...0: return (0, 0)
        case 1...3: return (count, 1)
        case 4: return (2, 2)
        case 5...6: return (3, 2)
        case 7...8: return (4, 2)
        case 9: return (3, 3)
        default:
            let columns = Int(Double(count).squareRoot().rounded(.up)) + 1
            return (columns, Int((Double(count) / Double(columns)).rounded(.up)))
        }
    }

    /// Frames for `count` windows in reading order inside `area` (Quartz, top-left origin). A last
    /// row with fewer windows shares the full width between them, so no gap is left.
    static func frames(count: Int, in area: CGRect) -> [CGRect] {
        let (columns, rows) = grid(for: count)
        guard columns > 0, rows > 0 else { return [] }
        let rowHeight = (area.height / CGFloat(rows)).rounded(.down)
        var frames: [CGRect] = []
        for row in 0..<rows {
            let inRow = min(columns, count - row * columns)
            guard inRow > 0 else { break }
            let width = (area.width / CGFloat(inRow)).rounded(.down)
            for column in 0..<inRow {
                frames.append(CGRect(x: area.minX + CGFloat(column) * width, y: area.minY + CGFloat(row) * rowHeight,
                                     width: width, height: rowHeight))
            }
        }
        return frames
    }

    /// "The terminal on the right": the named window's half, and the other half for the window
    /// that was behind it.
    static func frames(namedOn side: WindowSide, in area: CGRect) -> (named: CGRect, other: CGRect) {
        let halves = frames(count: 2, in: area)
        return side == .left ? (halves[0], halves[1]) : (halves[1], halves[0])
    }

    /// Apps people call by another name: "the terminal" is iTerm when that is the one running.
    private static let otherNames: [String: [String]] = [
        "terminal": ["iterm2", "iterm", "warp", "ghostty", "alacritty", "kitty"],
        "iterm": ["iterm2"],
        "browser": ["google chrome", "safari", "arc", "brave browser", "microsoft edge", "firefox"],
        "vs code": ["code", "visual studio code"],
        "vscode": ["code", "visual studio code"],
    ]

    /// The running apps a spoken name means: the minimizer's matching (exact name, then whole
    /// words), then the other names above, then any app whose name starts with what was said.
    static func processIDs(ofAppNamed spokenName: String, among apps: [RunningAppName]) -> Set<pid_t> {
        let direct = WindowMinimizer.processIDs(ofAppsNamed: spokenName, among: apps)
        if !direct.isEmpty { return direct }
        var wanted = spokenName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["the ", "my "] where wanted.hasPrefix(prefix) { wanted = String(wanted.dropFirst(prefix.count)) }
        for other in otherNames[wanted] ?? [] {
            let matches = WindowMinimizer.processIDs(ofAppsNamed: other, among: apps)
            if !matches.isEmpty { return matches }
        }
        return Set(apps.filter { $0.localizedName.lowercased().hasPrefix(wanted) }.map(\.processIdentifier))
    }
}

// MARK: - Accessibility

@MainActor
enum WindowArranger {
    /// Words that mean "the window in front" rather than an app.
    static let frontWindowWords: Set<String> = ["front", "this", "this window", "this one", "current", "the window in front", "it"]

    /// Arranges one window per entry of `apps`, left to right then row by row; an app named twice
    /// gives its first two windows. With `allWindowsOf`, every window of that app instead. Apps
    /// that are not running are opened first.
    static func arrange(apps: [String], allWindowsOf: String?, side: WindowSide? = nil) async -> ArrangeResult {
        guard AXIsProcessTrusted() else { return .notAllowed }
        // One app on one side: it takes that half and the window behind it the other half. Laid
        // out as "one window" it filled the whole screen instead (2026-12-20).
        if let side, apps.count == 1, let name = apps.first {
            guard let pid = await runningOrLaunchedPID(for: name) else { return .appNotFound(name) }
            guard let named = frontWindow(of: pid) else { return .noWindows }
            await leaveFullScreen([named])
            let halves = WindowLayout.frames(namedOn: side, in: usableArea())
            var placed = [named]
            var frames = [halves.named]
            if let otherPID = topmostOtherAppPID(excluding: pid), let other = frontWindow(of: otherPID) {
                await leaveFullScreen([other])
                placed.append(other)
                frames.append(halves.other)
            }
            await place(placed, in: frames)
            for window in placed.reversed() {
                if let owner = owner(of: window) { NSRunningApplication(processIdentifier: owner)?.activate() }
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                try? await Task.sleep(for: .milliseconds(120))
            }
            return .arranged(count: placed.count)
        }
        var windows: [AXUIElement] = []
        if let allWindowsOf {
            guard let pid = await runningOrLaunchedPID(for: allWindowsOf) else { return .appNotFound(allWindowsOf) }
            windows = standardWindows(of: pid)
        } else {
            var usedPerApp: [pid_t: Int] = [:]
            for name in apps {
                guard var pid = await runningOrLaunchedPID(for: name) else { return .appNotFound(name) }
                // "This next to Terminal" while Terminal is in front: "this" is the window behind.
                if frontWindowWords.contains(name.lowercased()), usedPerApp[pid] != nil || apps.contains(where: { other in
                    !frontWindowWords.contains(other.lowercased()) && WindowLayout.processIDs(ofAppNamed: other, among: runningAppNames()).contains(pid)
                }), let other = topmostOtherAppPID(excluding: pid) {
                    pid = other
                }
                let index = usedPerApp[pid, default: 0]
                usedPerApp[pid] = index + 1
                let ofApp = standardWindows(of: pid)
                if index < ofApp.count { windows.append(ofApp[index]) }
            }
        }
        guard !windows.isEmpty else { return .noWindows }
        await leaveFullScreen(windows)
        await place(windows, in: WindowLayout.frames(count: windows.count, in: usableArea()))
        // Each app brought forward in reverse, so the first one named ends up in front and no
        // other app's window is left over any of them.
        for window in windows.reversed() {
            if let pid = owner(of: window) { NSRunningApplication(processIdentifier: pid)?.activate() }
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            try? await Task.sleep(for: .milliseconds(120))
        }
        return .arranged(count: windows.count)
    }

    /// Arranges the newest `count` windows of one app (just opened, front to back), oldest left.
    static func arrangeNewestWindows(ofProcess pid: pid_t, count: Int) async -> ArrangeResult {
        guard AXIsProcessTrusted() else { return .notAllowed }
        let windows = Array(standardWindows(of: pid).prefix(count).reversed())
        guard !windows.isEmpty else { return .noWindows }
        await place(windows, in: WindowLayout.frames(count: windows.count, in: usableArea()))
        return .arranged(count: windows.count)
    }

    /// Full screen, maximize and the rest, on the named app's front window or the window in front.
    static func perform(_ command: WindowCommand, app: String?) async -> ArrangeResult {
        guard AXIsProcessTrusted() else { return .notAllowed }
        let pid: pid_t
        if let app, !frontWindowWords.contains(app.lowercased()) {
            guard let found = await runningOrLaunchedPID(for: app) else { return .appNotFound(app) }
            pid = found
        } else {
            guard let front = frontAppPID() else { return .noWindows }
            pid = front
        }
        var found = frontWindow(of: pid)
        if found == nil {
            // A full-screen window sits on its own Space, out of reach until its app comes forward.
            NSRunningApplication(processIdentifier: pid)?.activate()
            try? await Task.sleep(for: .milliseconds(900))
            found = frontWindow(of: pid)
        }
        guard let window = found else {
            // Chrome lists no windows at all while one is full screen on its own Space, but its
            // menu bar still answers: View or Window > Exit / Enter Full Screen.
            if command == .exitFullScreen || command == .fullScreen,
               pressMenuItem(of: pid, titled: command == .exitFullScreen ? "Exit Full Screen" : "Enter Full Screen") {
                return .arranged(count: 1)
            }
            return .noWindows
        }
        switch command {
        case .fullScreen:
            AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanTrue)
        case .exitFullScreen:
            AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanFalse)
        case .minimize:
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        case .maximize:
            await leaveFullScreen([window])
            setFrame(usableArea(), of: window)
        case .center:
            await leaveFullScreen([window])
            let area = usableArea()
            setFrame(area.insetBy(dx: area.width * 0.15, dy: area.height * 0.1), of: window)
        }
        if command != .minimize { NSRunningApplication(processIdentifier: pid)?.activate() }
        return .arranged(count: 1)
    }

    // MARK: Helpers

    /// The app with the topmost ordinary window other than `excluded` and OpenClicky.
    static func topmostOtherAppPID(excluding excluded: pid_t) -> pid_t? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let regular = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(\.processIdentifier))
        return OnScreenWindows.current().first { window in
            window.layer == 0 && window.ownerPID != excluded && window.ownerPID != ownPID && regular.contains(window.ownerPID)
                && window.bounds.width > 200 && window.bounds.height > 200
        }?.ownerPID
    }

    /// The app in front, never OpenClicky itself.
    static func frontAppPID() -> pid_t? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ownPID { return front.processIdentifier }
        return OnScreenWindows.current().first { $0.layer == 0 && $0.ownerPID != ownPID }?.ownerPID
    }

    private static func runningAppNames() -> [RunningAppName] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .compactMap { app in
                guard let name = app.localizedName else { return nil }
                return RunningAppName(processIdentifier: app.processIdentifier, localizedName: name, bundleIdentifier: app.bundleIdentifier)
            }
    }

    /// The app's pid, opening it (and waiting up to 6 s for a window) when it is not running.
    static func runningOrLaunchedPID(for name: String) async -> pid_t? {
        if frontWindowWords.contains(name.lowercased()) { return frontAppPID() }
        let running = WindowLayout.processIDs(ofAppNamed: name, among: runningAppNames())
        // Of several matches, the one with a window on screen, front-most first.
        if !running.isEmpty {
            let onScreen = OnScreenWindows.current().filter { $0.layer == 0 }.map(\.ownerPID)
            return onScreen.first(where: running.contains) ?? running.first
        }
        guard let url = MacActionRunner.applicationURL(named: name) else { return nil }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        guard let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration) else { return nil }
        for _ in 0..<30 {
            if !standardWindows(of: app.processIdentifier).isEmpty { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return app.processIdentifier
    }

    /// The app's ordinary windows, front to back, without minimized ones and palettes.
    static func standardWindows(of pid: pid_t) -> [AXUIElement] {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.5)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return [] }
        return windows.filter { window in
            var subrole: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subrole)
            var minimized: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
            return (subrole as? String) == (kAXStandardWindowSubrole as String) && (minimized as? Bool) != true
        }
    }

    private static func frontWindow(of pid: pid_t) -> AXUIElement? {
        let application = AXUIElementCreateApplication(pid)
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(application, attribute as CFString, &value) == .success,
               let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (value as! AXUIElement)
            }
        }
        return standardWindows(of: pid).first
    }

    /// Presses the first menu item with this title in the app's menu bar (two levels deep).
    private static func pressMenuItem(of pid: pid_t, titled title: String) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.5)
        func children(_ element: AXUIElement) -> [AXUIElement] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
            return value as? [AXUIElement] ?? []
        }
        var menuBar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXMenuBarAttribute as CFString, &menuBar) == .success,
              let menuBar, CFGetTypeID(menuBar) == AXUIElementGetTypeID() else { return false }
        for barItem in children(menuBar as! AXUIElement) {
            for menu in children(barItem) {
                for item in children(menu) {
                    var itemTitle: CFTypeRef?
                    AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &itemTitle)
                    if (itemTitle as? String)?.caseInsensitiveCompare(title) == .orderedSame {
                        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                    }
                }
            }
        }
        return false
    }

    private static func owner(of window: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(window, &pid) == .success ? pid : nil
    }

    /// A full-screen window has its own Space and ignores frames: it leaves full screen first.
    private static func leaveFullScreen(_ windows: [AXUIElement]) async {
        var left = false
        for window in windows {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value) == .success, (value as? Bool) == true {
                AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanFalse)
                left = true
            }
        }
        // The animation out of full screen takes about a second; a frame set during it is lost.
        if left { try? await Task.sleep(for: .milliseconds(1200)) }
    }

    /// The pointer's display without the menu bar and the Dock, in Quartz (top-left) points.
    static func usableArea() -> CGRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen, let primaryHeight = NSScreen.screens.first?.frame.height else { return .zero }
        let visible = screen.visibleFrame
        return CGRect(x: visible.minX, y: primaryHeight - visible.maxY, width: visible.width, height: visible.height)
    }

    /// Sets every frame, then reads them back and sets again the ones that did not take: a
    /// window that has just opened keeps its old size (six Chrome windows stayed 1720×1310 and
    /// piled up in one row, 2026-12-20).
    private static func place(_ windows: [AXUIElement], in frames: [CGRect]) async {
        var pending = Array(zip(windows, frames))
        for _ in 0..<4 {
            for (window, frame) in pending { setFrame(frame, of: window) }
            try? await Task.sleep(for: .milliseconds(250))
            pending = pending.filter { window, frame in
                guard let actual = currentFrame(of: window) else { return false }
                return abs(actual.minX - frame.minX) > 4 || abs(actual.minY - frame.minY) > 4
                    || abs(actual.width - frame.width) > 4 || abs(actual.height - frame.height) > 4
            }
            if pending.isEmpty { return }
        }
    }

    private static func currentFrame(of window: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    /// Position, size, then position again: an app may refuse a size that would run off screen
    /// from where the window was.
    private static func setFrame(_ frame: CGRect, of window: AXUIElement) {
        var origin = frame.origin
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let sizeValue = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    }
}
