//
//  PhoneDeckTerminalTabs.swift
//  OpenClicky
//
//  Which Terminal tab a coding agent runs in, so a tap on the phone can bring that very tab to
//  the front, and so a finished agent counts as looked at once its tab has been in front.
//
//  Claude Code keeps a small record per running session (`~/.claude/sessions/<process>.json`)
//  naming the session and its process; the process's controlling terminal is the tab's device,
//  and Terminal's own scripting finds a tab by its device. Asking Terminal needs the person's
//  one-time consent to "control Terminal". Where any link of that chain is missing (Codex,
//  another terminal app, consent refused) the session's window is found by its title instead,
//  as the island's notices do.
//

import AppKit
import Foundation

/// What the phone deck asks of the terminals; closures, so the tests hand in their own.
struct PhoneDeckTerminalAccess {
    /// "/dev/ttys004" for the terminal the session's agent runs in, if it can be told.
    var terminalDevice: @MainActor (AgentSession) -> String?
    /// Brings the session's tab, or failing that its window, to the front.
    var bringForward: @MainActor (AgentSession) -> Void
    /// Answers on the main queue with the device of the tab the person has in front, or nil when
    /// the app in front is not Terminal.
    var deviceOfFrontTab: @MainActor (@escaping @MainActor (String?) -> Void) -> Void

    static let live = PhoneDeckTerminalAccess(
        terminalDevice: { session in PhoneDeckTerminalTabs.terminalDevice(for: session, claudeSessionRecords: PhoneDeckTerminalTabs.standardClaudeSessionRecords) },
        bringForward: { session in PhoneDeckTerminalTabs.bringForward(session) },
        deviceOfFrontTab: { completion in PhoneDeckTerminalTabs.deviceOfFrontTab(completion: completion) }
    )

    static let none = PhoneDeckTerminalAccess(terminalDevice: { _ in nil }, bringForward: { _ in }, deviceOfFrontTab: { completion in completion(nil) })
}

enum PhoneDeckTerminalTabs {
    static let terminalBundleIdentifier = "com.apple.Terminal"

    static var standardClaudeSessionRecords: URL {
        let claudeConfig = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
        return claudeConfig.appendingPathComponent("sessions", isDirectory: true)
    }

    /// The process running the session whose log is at `sessionLogPath`, from Claude Code's
    /// records in `claudeSessionRecords`. The log's file name is the session's id.
    static func processIdentifier(forSessionLogAt sessionLogPath: String, claudeSessionRecords: URL) -> pid_t? {
        let sessionID = URL(fileURLWithPath: sessionLogPath).deletingPathExtension().lastPathComponent
        let recordFiles = (try? FileManager.default.contentsOfDirectory(at: claudeSessionRecords, includingPropertiesForKeys: nil)) ?? []
        for recordFile in recordFiles where recordFile.pathExtension == "json" {
            guard let recordBytes = try? Data(contentsOf: recordFile),
                  let record = (try? JSONSerialization.jsonObject(with: recordBytes)) as? [String: Any],
                  record["sessionId"] as? String == sessionID, let processNumber = record["pid"] as? Int else { continue }
            return pid_t(processNumber)
        }
        return nil
    }

    /// The controlling terminal of a running process, as "/dev/ttys004".
    static func terminalDevice(ofProcess processIdentifier: pid_t) -> String? {
        var processInfo = kinfo_proc()
        var processInfoSize = MemoryLayout<kinfo_proc>.stride
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processIdentifier]
        guard sysctl(&query, UInt32(query.count), &processInfo, &processInfoSize, nil, 0) == 0, processInfoSize > 0 else { return nil }
        let deviceNumber = processInfo.kp_eproc.e_tdev
        // -1 is "no controlling terminal": a session run by another program, not in a tab.
        guard deviceNumber != -1, let deviceName = devname(deviceNumber, S_IFCHR) else { return nil }
        return "/dev/" + String(cString: deviceName)
    }

    static func terminalDevice(for session: AgentSession, claudeSessionRecords: URL) -> String? {
        guard session.agent == .claudeCode,
              let processIdentifier = processIdentifier(forSessionLogAt: session.id, claudeSessionRecords: claudeSessionRecords) else { return nil }
        return terminalDevice(ofProcess: processIdentifier)
    }

    /// Selects the tab on `terminalDevice`, brings its window to the front and answers true;
    /// false when no tab is on that device.
    static func scriptSelectingTab(onDevice terminalDevice: String) -> String {
        // Only "/dev/ttys004"-shaped names reach the script.
        let safeDevice = terminalDevice.filter { $0.isLetter || $0.isNumber || $0 == "/" }
        return """
        tell application "Terminal"
            repeat with terminalWindow in windows
                -- A window with no tabs (Settings) raises an error when asked for them.
                try
                    repeat with terminalTab in tabs of terminalWindow
                        if tty of terminalTab is "\(safeDevice)" then
                            set selected of terminalTab to true
                            set index of terminalWindow to 1
                            activate
                            return true
                        end if
                    end repeat
                end try
            end repeat
            return false
        end tell
        """
    }

    static let scriptReadingFrontTab = """
    tell application "Terminal"
        try
            return tty of selected tab of front window
        end try
        return ""
    end tell
    """

    @MainActor
    static func bringForward(_ session: AgentSession) {
        let terminalIsRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: terminalBundleIdentifier).isEmpty
        guard terminalIsRunning, let terminalDevice = terminalDevice(for: session, claudeSessionRecords: standardClaudeSessionRecords) else {
            TerminalWindowFinder.bringForward(session)
            return
        }
        let script = scriptSelectingTab(onDevice: terminalDevice)
        AppleScriptQueue.shared.async {
            var scriptError: NSDictionary?
            let tabWasSelected = NSAppleScript(source: script)?.executeAndReturnError(&scriptError).booleanValue ?? false
            DispatchQueue.main.async {
                if tabWasSelected {
                    AppLog.append("phone deck: brought the agent's Terminal tab forward")
                } else {
                    // No such tab, or the person has not let OpenClicky ask Terminal.
                    TerminalWindowFinder.bringForward(session)
                }
            }
        }
    }

    @MainActor
    static func deviceOfFrontTab(completion: @escaping @MainActor (String?) -> Void) {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == terminalBundleIdentifier else {
            completion(nil)
            return
        }
        AppleScriptQueue.shared.async {
            var scriptError: NSDictionary?
            let frontDevice = NSAppleScript(source: scriptReadingFrontTab)?.executeAndReturnError(&scriptError).stringValue
            DispatchQueue.main.async { completion(frontDevice?.isEmpty == false ? frontDevice : nil) }
        }
    }
}
