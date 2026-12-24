//
//  InputOnlyMicrophoneTests.swift
//  OpenClickyTests
//
//  A chosen microphone that is not the default input records on its own (2026-12-20: Bluetooth
//  headphones as the default made an AVAudioEngine on a chosen Yeti fail with '!dev'). Needs real
//  hardware, so it runs only when asked: TEST_RUNNER_OPENCLICKY_LIVE_MICROPHONE=<part of a
//  microphone's name> xcodebuild test … — most telling with another device as the default input
//  and output.
//

import AVFoundation
import Foundation
import Testing
@testable import OpenClicky

struct InputOnlyMicrophoneTests {
    private final class BufferCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var buffers = 0
        private var sampleRates = Set<Double>()
        func add(_ buffer: AVAudioPCMBuffer) {
            lock.lock(); defer { lock.unlock() }
            buffers += 1
            sampleRates.insert(buffer.format.sampleRate)
        }
        var snapshot: (buffers: Int, sampleRates: Set<Double>) {
            lock.lock(); defer { lock.unlock() }
            return (buffers, sampleRates)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCLICKY_LIVE_MICROPHONE"] != nil))
    func liveChosenMicrophoneDeliversBuffersWhateverTheDefaultIs() async throws {
        let namePart = try #require(ProcessInfo.processInfo.environment["OPENCLICKY_LIVE_MICROPHONE"])
        let device = try #require(MicrophoneDevices.available().first { $0.name.localizedCaseInsensitiveContains(namePart) })
        let deviceID = try #require(MicrophoneDevices.deviceIDToSelect(preferredUID: device.uid))
        let counter = BufferCounter()
        let microphone = try InputOnlyMicrophone(deviceID: deviceID) { buffer in counter.add(buffer) }
        try microphone.start()
        try await Task.sleep(for: .seconds(2))
        microphone.stop()

        let result = counter.snapshot
        // A 48 kHz device in ~512-frame slices gives ~190 callbacks in 2 s; the broken engine gave 0–2.
        #expect(result.buffers > 20)
        #expect(result.sampleRates == [microphone.format.sampleRate])
        #expect(microphone.format.channelCount == 1)
        #expect(InputOnlyMicrophone.expectedFormat(deviceID: deviceID)?.sampleRate == microphone.format.sampleRate)
    }
}
