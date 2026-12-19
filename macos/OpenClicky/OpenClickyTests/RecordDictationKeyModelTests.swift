//
//  RecordDictationKeyModelTests.swift
//  OpenClickyTests
//

import Testing
@testable import OpenClicky

@MainActor
struct RecordDictationKeyModelTests {
    @Test func aRefusedKeyExplainsAndKeepsListening() {
        let model = RecordDictationKeyModel()
        model.begin()
        #expect(model.received(keyCode: 0) == nil)
        #expect(model.isRecording)
        #expect(model.message == CustomDictationKey.typingKeyReason)
    }

    @Test func anFKeyIsChosen() {
        let model = RecordDictationKeyModel()
        var chosen: DictationHotkey?
        model.onChosen = { chosen = $0 }
        model.begin()
        #expect(model.received(keyCode: 105) == .custom(CustomDictationKey(keyCode: 105)))
        #expect(chosen == .custom(CustomDictationKey(keyCode: 105)))
        #expect(!model.isRecording)
    }

    @Test func fnPicksThePreset() {
        let model = RecordDictationKeyModel()
        model.begin()
        #expect(model.received(keyCode: 63) == .fn)
    }

    @Test func escCancels() {
        let model = RecordDictationKeyModel()
        var chosen: DictationHotkey?
        model.onChosen = { chosen = $0 }
        model.begin()
        #expect(model.received(keyCode: 53) == nil)
        #expect(!model.isRecording)
        #expect(chosen == nil)
    }

    @Test func nothingArrivingSaysSo() {
        let model = RecordDictationKeyModel()
        model.begin()
        model.timedOut()
        #expect(model.isRecording)
        #expect(model.message == RecordDictationKeyModel.nothingCameThrough)
    }

    @Test func keysAfterRecordingAreIgnored() {
        let model = RecordDictationKeyModel()
        #expect(model.received(keyCode: 105) == nil)
    }
}
