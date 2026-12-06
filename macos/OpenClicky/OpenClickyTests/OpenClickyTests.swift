//
//  OpenClickyTests.swift
//  OpenClickyTests
//
//  Created by thorfinn on 3/2/26.
//

import Foundation
import Testing
@testable import OpenClicky

@MainActor
struct OpenClickyTests {

    @Test func firstPermissionRequestUsesSystemPromptOnly() async throws {
        let presentationDestination = WindowPositionManager.permissionRequestPresentationDestination(
            hasPermissionNow: false,
            hasAttemptedSystemPrompt: false
        )

        #expect(presentationDestination == .systemPrompt)
    }

    @Test func repeatedPermissionRequestOpensSystemSettings() async throws {
        let presentationDestination = WindowPositionManager.permissionRequestPresentationDestination(
            hasPermissionNow: false,
            hasAttemptedSystemPrompt: true
        )

        #expect(presentationDestination == .systemSettings)
    }

    @Test func knownGrantedScreenRecordingPermissionSkipsTheGate() async throws {
        let shouldTreatPermissionAsGranted = WindowPositionManager.shouldTreatScreenRecordingPermissionAsGrantedForSessionLaunch(
            hasScreenRecordingPermissionNow: false,
            hasPreviouslyConfirmedScreenRecordingPermission: true
        )

        #expect(shouldTreatPermissionAsGranted)
    }

    @Test func repeatedConfirmedScreenRecordingChecksDoNotSpamDefaultsNotifications() async throws {
        let suiteName = "OpenClickyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var notificationCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: nil
        ) { _ in
            notificationCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        WindowPositionManager.recordConfirmedScreenRecordingPermissionIfNeeded(hasPermissionNow: true, defaults: defaults)
        WindowPositionManager.recordConfirmedScreenRecordingPermissionIfNeeded(hasPermissionNow: true, defaults: defaults)
        WindowPositionManager.recordConfirmedScreenRecordingPermissionIfNeeded(hasPermissionNow: true, defaults: defaults)

        #expect(notificationCount == 1)
    }

}
