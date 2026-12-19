//
//  InputOnlyMicrophone.swift
//  OpenClicky
//
//  Records one input device through a HAL unit whose output is switched off.
//

import AudioToolbox
import AVFoundation
import CoreAudio

/// A chosen microphone that is not the Mac's default input, recorded on its own.
///
/// Why not AVAudioEngine: on macOS an engine's input and output are one I/O unit, and the output
/// always follows the Mac's default output. With Bluetooth headphones connected (2026-12-20,
/// WH-CH720N: the default input and output, 16 kHz in call mode) and the Yeti chosen in Settings,
/// an engine pointed at the Yeti reported 16 kHz, `start()` failed with '!dev' (the unit cannot do
/// I/O) and every take heard nothing. A HAL unit with only its input enabled has no output to
/// follow, so the chosen device runs at its own rate whatever the default output is.
///
/// Buffers arrive on the CoreAudio render thread as mono Float32 in `format`, at the device's own
/// rate, as an engine's input node gives them.
nonisolated final class InputOnlyMicrophone: @unchecked Sendable {
    struct StartError: Error, CustomStringConvertible {
        let step: String
        let status: OSStatus
        var description: String { "input-only microphone: \(step) failed (\(status))" }
    }

    /// The format buffers are delivered in.
    let format: AVAudioFormat
    private let audioUnit: AudioUnit
    private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void
    private var isStarted = false

    /// The HAL unit's input element is bus 1; its output element is bus 0.
    private static let inputBus: AudioUnitElement = 1
    private static let outputBus: AudioUnitElement = 0

    init(deviceID: AudioDeviceID, onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        var componentDescription = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let component = AudioComponentFindNext(nil, &componentDescription) else {
            throw StartError(step: "finding the HAL unit", status: -1)
        }
        var createdUnit: AudioUnit?
        let createStatus = AudioComponentInstanceNew(component, &createdUnit)
        guard createStatus == noErr, let createdUnit else {
            throw StartError(step: "creating the HAL unit", status: createStatus)
        }

        func checked(_ status: OSStatus, _ step: String) throws {
            if status != noErr {
                AudioComponentInstanceDispose(createdUnit)
                throw StartError(step: step, status: status)
            }
        }

        var enabled: UInt32 = 1
        var disabled: UInt32 = 0
        try checked(AudioUnitSetProperty(createdUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, Self.inputBus, &enabled, UInt32(MemoryLayout<UInt32>.size)), "enabling input")
        try checked(AudioUnitSetProperty(createdUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, Self.outputBus, &disabled, UInt32(MemoryLayout<UInt32>.size)), "disabling output")
        var device = deviceID
        try checked(AudioUnitSetProperty(createdUnit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioDeviceID>.size)), "selecting the device")

        // The device side of the input element: the microphone's own rate. Delivered as one channel
        // (the HAL unit takes the device's first): a stereo USB microphone's second channel is the
        // same voice, and some consumers' AVAudioConverter turns many channels into silence.
        var deviceStreamFormat = AudioStreamBasicDescription()
        var deviceStreamFormatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try checked(AudioUnitGetProperty(createdUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, Self.inputBus, &deviceStreamFormat, &deviceStreamFormatSize), "reading the device format")
        guard deviceStreamFormat.mSampleRate > 0, deviceStreamFormat.mChannelsPerFrame > 0,
              let deliveredFormat = AVAudioFormat(standardFormatWithSampleRate: deviceStreamFormat.mSampleRate,
                                                  channels: 1) else {
            AudioComponentInstanceDispose(createdUnit)
            throw StartError(step: "the device has no input format", status: -1)
        }
        var deliveredStreamFormat = deliveredFormat.streamDescription.pointee
        try checked(AudioUnitSetProperty(createdUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, Self.inputBus, &deliveredStreamFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)), "setting the delivered format")

        self.audioUnit = createdUnit
        self.format = deliveredFormat
        self.onBuffer = onBuffer

        var inputCallback = AURenderCallbackStruct(
            inputProc: { refCon, actionFlags, timeStamp, busNumber, frameCount, _ in
                let microphone = Unmanaged<InputOnlyMicrophone>.fromOpaque(refCon).takeUnretainedValue()
                return microphone.renderInput(actionFlags: actionFlags, timeStamp: timeStamp, busNumber: busNumber, frameCount: frameCount)
            },
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        try checked(AudioUnitSetProperty(createdUnit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &inputCallback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "installing the input callback")
        try checked(AudioUnitInitialize(createdUnit), "initializing")
    }

    /// The format a microphone on `deviceID` will deliver, for a caller that sets up its converter
    /// before the unit exists: one channel at the device's nominal rate.
    static func expectedFormat(deviceID: AudioDeviceID) -> AVAudioFormat? {
        guard let sampleRate = MicrophoneDevices.nominalSampleRate(of: deviceID), sampleRate > 0 else { return nil }
        return AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
    }

    deinit {
        stop()
        AudioUnitUninitialize(audioUnit)
        AudioComponentInstanceDispose(audioUnit)
    }

    func start() throws {
        guard !isStarted else { return }
        let status = AudioOutputUnitStart(audioUnit)
        guard status == noErr else { throw StartError(step: "starting", status: status) }
        isStarted = true
    }

    /// Stops the unit; no callback runs once this returns.
    func stop() {
        guard isStarted else { return }
        AudioOutputUnitStop(audioUnit)
        isStarted = false
    }

    /// Render thread: a new buffer per callback, because consumers keep buffers (a take's audio is
    /// retained for retry).
    private func renderInput(actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                             timeStamp: UnsafePointer<AudioTimeStamp>,
                             busNumber: UInt32,
                             frameCount: UInt32) -> OSStatus {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return noErr }
        buffer.frameLength = frameCount
        let status = AudioUnitRender(audioUnit, actionFlags, timeStamp, busNumber, frameCount, buffer.mutableAudioBufferList)
        guard status == noErr else { return status }
        onBuffer(buffer)
        return noErr
    }
}
