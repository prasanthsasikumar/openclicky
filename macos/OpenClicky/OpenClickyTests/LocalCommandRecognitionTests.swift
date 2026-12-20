//
//  LocalCommandRecognitionTests.swift
//  OpenClickyTests
//
//  Apple's recogniser when its words become a command on fast voice: on this Mac only, and only
//  the recogniser's own final words, never dictation's best guess after a failure.
//

import Testing
@testable import OpenClicky

struct LocalCommandRecognitionTests {
    @Test func commandsNeedOnDeviceRecognition() {
        #expect(LocalCommandRecognition.mayUseRecognizer(strict: true, supportsOnDevice: true))
        #expect(!LocalCommandRecognition.mayUseRecognizer(strict: true, supportsOnDevice: false))
        // Dictation keeps today's behaviour.
        #expect(LocalCommandRecognition.mayUseRecognizer(strict: false, supportsOnDevice: false))
    }

    @Test func noGuessAfterAnErrorForCommands() {
        #expect(!LocalCommandRecognition.deliversGuessOnError(strict: true))
        #expect(LocalCommandRecognition.deliversGuessOnError(strict: false))
    }

    @Test func analyzerFinalForCommandsIsOnlyFinishedWords() {
        #expect(LocalCommandRecognition.analyzerFinal(strict: true, finalized: "Open Safari", volatile: "", failed: false) == "Open Safari")
        // A failure, or words still a guess, is not a command.
        #expect(LocalCommandRecognition.analyzerFinal(strict: true, finalized: "Open Spotify", volatile: "", failed: true) == nil)
        #expect(LocalCommandRecognition.analyzerFinal(strict: true, finalized: "Open Spotify", volatile: " and play", failed: false) == nil)
        #expect(LocalCommandRecognition.analyzerFinal(strict: true, finalized: "  ", volatile: "", failed: false) == nil)
        // Dictation keeps its best guess.
        #expect(LocalCommandRecognition.analyzerFinal(strict: false, finalized: "Open Spotify", volatile: " and play", failed: true) == "Open Spotify and play")
    }
}
