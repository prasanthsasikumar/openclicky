//
//  AppUpdater.swift
//  OpenClicky
//
//  Sparkle, started: daily checks against the feed in Info.plist (`SUFeedURL`, an appcast on the
//  GitHub release), updates verified with the EdDSA key beside it (`SUPublicEDKey`), and a
//  "check now" for the About page. Nothing starts when the feed is not configured, which is what
//  a development build looks like.
//
//  Sparkle's windows are raised above the island (`raiseSparkleWindows`): settings live in the
//  island's drop-down at `.popUpMenu`, and Sparkle opens its windows at the normal and modal-panel
//  levels, so "check now" put the "You're up to date!" alert under the drop-down. The alert is
//  modal, so the app looked stuck until its hidden OK was pressed (2026-11-30).
//

import AppKit
import Combine
import Foundation
import Sparkle

@MainActor
final class AppUpdater: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    static let shared = AppUpdater()

    @Published private(set) var isConfigured = false
    /// What the last check did, as a key the Settings page puts in its own sentence: "never
    /// checked", or "last checked <date>". Kept English here and translated where it is shown, so a
    /// changing date never becomes a dictionary key.
    @Published private(set) var lastCheckDescription = "never checked"

    private var controller: SPUStandardUpdaterController?
    private var windowObservers: [NSObjectProtocol] = []

    /// Above the island's drop-down (`.popUpMenu`), below the click-through pointer overlay.
    static let sparkleWindowLevel = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)

    var feedURL: String? { Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String }

    func start() {
        guard controller == nil else { return }
        guard let feedURL, !feedURL.isEmpty,
              let publicKey = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !publicKey.isEmpty else {
            isConfigured = false
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
        do {
            try controller.updater.start()
            self.controller = controller
            observeSparkleWindows()
            isConfigured = true
            refreshLastCheck()
        } catch {
            AppLog.append("sparkle could not start: \(error.localizedDescription)")
            isConfigured = false
        }
    }

    func checkNow() {
        guard let controller else { return }
        controller.checkForUpdates(nil)
        raiseSparkleWindowsSoon()
        refreshLastCheck()
    }

    // MARK: - Keeping Sparkle's windows above the island

    /// Whether a window is one of Sparkle's: its status ("checking…") window, the update and
    /// permission windows (controllers named SU…/SPU…), or the modal alert it runs ("You're up to
    /// date!", errors), which has no controller but is the app's modal window while it shows.
    nonisolated static func isSparkleWindow(controllerClassName: String?, isModalWindow: Bool) -> Bool {
        if isModalWindow { return true }
        guard let name = controllerClassName else { return false }
        return name.hasPrefix("SU") || name.hasPrefix("SPU")
    }

    private func raiseSparkleWindows() {
        for window in NSApp.windows where window.isVisible {
            let controllerName = window.windowController.map { NSStringFromClass(type(of: $0)) }
            guard Self.isSparkleWindow(controllerClassName: controllerName, isModalWindow: window === NSApp.modalWindow),
                  window.level < Self.sparkleWindowLevel else { continue }
            window.level = Self.sparkleWindowLevel
            window.orderFrontRegardless()
        }
    }

    /// Sparkle opens its windows a moment after it is asked; the main queue still runs inside a
    /// modal alert's run loop, so this also reaches the alert.
    private func raiseSparkleWindowsSoon() {
        DispatchQueue.main.async { [weak self] in self?.raiseSparkleWindows() }
    }

    private func observeSparkleWindows() {
        guard windowObservers.isEmpty else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.raiseSparkleWindows() }
            })
        }
    }

    nonisolated func standardUserDriverWillShowModalAlert() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.raiseSparkleWindows() }
        }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.raiseSparkleWindows() }
        }
    }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    /// The last check as the Settings row says it, in the screen language: "Never checked.", or
    /// "Last checked <date>.". The date itself is the system's own words for it.
    var lastCheckSentence: String {
        let lastCheckedPrefix = "last checked "
        guard lastCheckDescription.hasPrefix(lastCheckedPrefix) else { return L.t("Never checked.") }
        return L.f("Last checked {0}.", String(lastCheckDescription.dropFirst(lastCheckedPrefix.count)))
    }

    private func refreshLastCheck() {
        if let date = controller?.updater.lastUpdateCheckDate {
            lastCheckDescription = "last checked " + date.formatted(date: .abbreviated, time: .shortened).lowercased()
        } else {
            lastCheckDescription = "never checked"
        }
    }
}
