//
//  AppUpdaterWindowTests.swift
//  OpenClickyTests
//
//  Sparkle's windows are raised above the island's drop-down, and only Sparkle's.
//

import AppKit
import Testing
@testable import OpenClicky

struct AppUpdaterWindowTests {
    @Test func sparklesWindowsAreRecognised() {
        #expect(AppUpdater.isSparkleWindow(controllerClassName: "SUStatusController", isModalWindow: false))
        #expect(AppUpdater.isSparkleWindow(controllerClassName: "SUUpdateAlert", isModalWindow: false))
        #expect(AppUpdater.isSparkleWindow(controllerClassName: "SPUUpdatePermissionPrompt", isModalWindow: false))
        // The "You're up to date!" alert has no controller; it is the modal window while it shows.
        #expect(AppUpdater.isSparkleWindow(controllerClassName: nil, isModalWindow: true))
    }

    @Test func ourOwnWindowsAreLeftAlone() {
        #expect(!AppUpdater.isSparkleWindow(controllerClassName: nil, isModalWindow: false))
        #expect(!AppUpdater.isSparkleWindow(controllerClassName: "NSWindowController", isModalWindow: false))
        #expect(!AppUpdater.isSparkleWindow(controllerClassName: "OpenClicky.SettingsWindowController", isModalWindow: false))
    }

    @MainActor @Test func theLevelSitsAboveTheIslandAndBelowThePointerOverlay() {
        #expect(AppUpdater.sparkleWindowLevel > .popUpMenu)
        #expect(AppUpdater.sparkleWindowLevel < .screenSaver)
    }
}
