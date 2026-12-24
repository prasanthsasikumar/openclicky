import Testing
@testable import OpenClicky

/// 2026-12-20: macOS refused the keyboard listener and the app only printed to the console, so the
/// talk keys did nothing and OpenClicky was not even in the Input Monitoring list.
struct KeyboardListenerAccessTests {
    @Test func aRefusedListenerAsksForInputMonitoringOnce() {
        var access = KeyboardListenerAccess()
        #expect(access.listenerStarted(false) == .askForInputMonitoring)
        #expect(access.listenerStarted(false) == .keepWaiting)
        #expect(access.listenerStarted(false) == .keepWaiting)
    }

    @Test func aWorkingListenerNeedsNothing() {
        var access = KeyboardListenerAccess()
        #expect(access.listenerStarted(true) == .nothing)
    }

    @Test func aListenerThatStartsAfterTheAskIsLogged() {
        var access = KeyboardListenerAccess()
        _ = access.listenerStarted(false)
        #expect(access.listenerStarted(true) == .startedAfterAsking)
        #expect(access.listenerStarted(true) == .nothing)
    }
}
