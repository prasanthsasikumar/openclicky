//
//  FastRepliesTests.swift
//  OpenClickyTests
//
//  No "fast voice" mode: an OpenAI or Gemini key simply makes replies faster, and the Clicky page
//  and the tour say so in plain words (Prasanth, 2026-12-20).
//

import Foundation
import Testing
@testable import OpenClicky

struct FastRepliesTests {

    @Test func fastRepliesAreOnUnlessSwitchedOffUnderTheNewName() {
        let defaults = ScratchDefaults.make()
        #expect(CompanionManager.fastRepliesAreOn(in: defaults))
        // The old fast voice switch, often left off by accident, no longer decides it.
        defaults.set(false, forKey: "isOpenClickyRealtimeVoiceEnabled")
        #expect(CompanionManager.fastRepliesAreOn(in: defaults))
        defaults.set(false, forKey: CompanionManager.fastRepliesDefaultsKey)
        #expect(!CompanionManager.fastRepliesAreOn(in: defaults))
    }

    @Test func theClickyPageSaysWhatAKeyGives() {
        #expect(FastReplies.fastRepliesNeedAKey.contains("OpenAI or Gemini key"))
        #expect(FastReplies.fastRepliesNeedAKey.contains("about 2 seconds instead of 7"))
        #expect(FastReplies.fastRepliesOn(keyName: "OpenAI").contains("your OpenAI key"))
        #expect(FastReplies.fastRepliesOn(keyName: "OpenAI").contains("about 2 seconds"))
        #expect(!FastReplies.fastRepliesOn(keyName: nil).contains("your  key"))
        #expect(!FastReplies.fastRepliesNeedAKey.lowercased().contains("fast voice"))
    }

    @Test func theTourSaysAKeyIsFaster() {
        #expect(FirstRunTourController.ownKeyNote.contains("faster"))
        #expect(FirstRunTourController.ownKeyNote.contains("openai or gemini"))
    }
}
