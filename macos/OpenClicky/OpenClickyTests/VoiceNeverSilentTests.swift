import Foundation
import Testing
@testable import OpenClicky

/// 2026-12-20: turning hands-free off and on quickly said "Realtime voice is unavailable" while it
/// was reconnecting, and three hands-free turns got no answer because the screen capture never
/// returned.
struct VoiceNeverSilentTests {
    @Test func aConnectionClosedMidHandshakeIsTriedOnceMore() {
        #expect(CompanionManager.shouldRetryRealtimeConnect(after: RealtimeVoiceError.notConnected, attempt: 0))
        #expect(!CompanionManager.shouldRetryRealtimeConnect(after: RealtimeVoiceError.notConnected, attempt: 1))
        #expect(!CompanionManager.shouldRetryRealtimeConnect(after: RealtimeVoiceError.backend("bad key"), attempt: 0))
    }

    @Test func aScreenCaptureThatNeverReturnsIsGivenUpOn() async {
        // No wall-clock bound: CI runners stall ~9 s. The provider would answer after 30 s, so
        // nil means the limit was used.
        let value: Int? = await RealtimeVoiceClient.value(within: 0.2) {
            try? await Task.sleep(for: .seconds(30))
            return 1
        }
        #expect(value == nil)
    }

    @Test func aQuickScreenCaptureIsKept() async {
        let value: Int? = await RealtimeVoiceClient.value(within: 10) { 7 }
        #expect(value == 7)
    }
}
