//
//  TaskActionsTests.swift
//  OpenClickyTests
//
//  The rules that keep doing a task by voice harmless: which keys can be pressed at all, when
//  Return waits for a yes, where text is never typed, what counts as a yes and to which action,
//  and how many actions one request may take.
//

import Foundation
import Testing
@testable import OpenClicky

struct TaskActionsTests {

    // MARK: keys

    @Test func keysAreReadHoweverTheModelWritesThem() {
        #expect(TaskKeyPress.parse("return")?.name == "return")
        #expect(TaskKeyPress.parse("Enter")?.name == "return")
        #expect(TaskKeyPress.parse("Esc")?.name == "escape")
        #expect(TaskKeyPress.parse("page down")?.name == "pagedown")
        #expect(TaskKeyPress.parse("cmd+L")?.name == "cmd+l")
        #expect(TaskKeyPress.parse("Command + T")?.name == "cmd+t")
        #expect(TaskKeyPress.parse("Shift+Tab")?.name == "shift+tab")
    }

    /// Close, quit, delete and send shortcuts are not in the set, and a bare letter is not a key.
    @Test func shortcutsThatCommitOrCloseAreNotKeys() {
        for refused in ["cmd+w", "cmd+q", "cmd+return", "cmd+shift+return", "cmd+delete", "cmd+shift+delete", "ctrl+c", "option+tab", "a", "cmd", "", "cmd+shift+cmd+l"] {
            #expect(TaskKeyPress.parse(refused) == nil, "\(refused) should not parse")
        }
    }

    @Test func everyKeyTheToolOffersParses() {
        #expect(TaskKeyPress.offeredKeyNames.count == 10 + TaskKeyPress.allowedShortcuts.count)
        for name in TaskKeyPress.offeredKeyNames {
            #expect(TaskKeyPress.parse(name)?.name == name)
        }
    }

    /// Return submits a search box, but in a chat, an email or on a button it could send.
    @Test func returnWaitsForAYesOutsideAOneLineField() throws {
        let enter = try #require(TaskKeyPress.parse("return"))
        #expect(!enter.needsConfirmation(focus: .singleLineText))
        #expect(enter.needsConfirmation(focus: .multiLineText))
        #expect(enter.needsConfirmation(focus: .other))
        #expect(enter.needsConfirmation(focus: .secureText))
        #expect(enter.needsConfirmation(focus: .unknown))
        let tab = try #require(TaskKeyPress.parse("tab"))
        #expect(!tab.needsConfirmation(focus: .multiLineText))
        let addressBar = try #require(TaskKeyPress.parse("cmd+l"))
        #expect(!addressBar.needsConfirmation(focus: .other))
    }

    // MARK: typing

    @Test func focusIsReadFromTheAccessibilityRole() {
        #expect(TaskFocus.from(role: "AXTextField", subrole: nil) == .singleLineText)
        #expect(TaskFocus.from(role: "AXSearchField", subrole: nil) == .singleLineText)
        #expect(TaskFocus.from(role: "AXTextArea", subrole: nil) == .multiLineText)
        #expect(TaskFocus.from(role: "AXTextField", subrole: "AXSecureTextField") == .secureText)
        #expect(TaskFocus.from(role: "AXButton", subrole: nil) == .other)
        #expect(TaskFocus.from(role: nil, subrole: nil) == .unknown)
    }

    @Test func nothingIsTypedIntoAPasswordFieldATerminalOrAButton() {
        #expect(TaskActions.typingRefusal(focus: .secureText, frontBundleIdentifier: "com.google.Chrome") == .passwordField)
        #expect(TaskActions.typingRefusal(focus: .multiLineText, frontBundleIdentifier: "com.apple.Terminal") == .terminal)
        #expect(TaskActions.typingRefusal(focus: .unknown, frontBundleIdentifier: "com.googlecode.iterm2") == .terminal)
        #expect(TaskActions.typingRefusal(focus: .other, frontBundleIdentifier: "com.apple.Safari") == .notATextField)
        #expect(TaskActions.typingRefusal(focus: .singleLineText, frontBundleIdentifier: "com.apple.Safari") == nil)
        #expect(TaskActions.typingRefusal(focus: .multiLineText, frontBundleIdentifier: "com.apple.Notes") == nil)
        // An app that reports no focus at all is still typed into.
        #expect(TaskActions.typingRefusal(focus: .unknown, frontBundleIdentifier: nil) == nil)
    }

    @Test func typedTextIsBounded() {
        #expect(TaskActions.typedText("flights to Boston") == "flights to Boston")
        #expect(TaskActions.typedText("\nhello\n") == "hello")
        #expect(TaskActions.typedText(" leading space stays") == " leading space stays")
        #expect(TaskActions.typedText("") == nil)
        #expect(TaskActions.typedText("   \n ") == nil)
        #expect(TaskActions.typedText(String(repeating: "a", count: TaskActions.maximumTypedCharacters)) != nil)
        #expect(TaskActions.typedText(String(repeating: "a", count: TaskActions.maximumTypedCharacters + 1)) == nil)
    }

    // MARK: the tools

    @Test func typeTextAndPressKeyParseAsActions() {
        #expect(MacAction.parse(toolName: "type_text", arguments: ["text": "flights to Boston"]) == .action(.typeText("flights to Boston")))
        #expect(MacAction.parse(toolName: "type_text", arguments: ["text": ""]) == .badArguments(.invalidText))
        let enter = TaskKeyPress(key: .return, modifiers: [])
        // Never confirmed as parsed: the model cannot say yes for the person.
        #expect(MacAction.parse(toolName: "press_key", arguments: ["key": "Enter", "confirmed": true]) == .action(.pressKey(enter, confirmed: false)))
        #expect(MacAction.parse(toolName: "press_key", arguments: ["key": "cmd+q"]) == .badArguments(.invalidKey))
    }

    /// The voice lane gets both; the lanes that share the quick-action list do not, since they
    /// neither look again after an action nor hear a yes.
    @Test func bothToolsAreOfferedToTheVoiceLaneOnly() throws {
        let definitions = MacAction.taskToolDefinitions()
        #expect(definitions.compactMap { $0["name"] as? String } == ["type_text", "press_key"])
        let shared = MacAction.realtimeToolDefinitions().compactMap { $0["name"] as? String }
        #expect(!shared.contains("type_text"))
        #expect(!shared.contains("press_key"))
        // Every key the schema offers is one the parser presses.
        let pressKey = try #require(definitions.last?["parameters"] as? [String: Any])
        let properties = try #require(pressKey["properties"] as? [String: Any])
        let key = try #require(properties["key"] as? [String: Any])
        #expect(key["enum"] as? [String] == TaskKeyPress.offeredKeyNames)
    }

    @Test func theVoiceModelIsToldToDoOnScreenTasksItself() {
        let instructions = RealtimeVoiceClient.defaultInstructions
        #expect(instructions.contains("type_text"))
        #expect(instructions.contains("press_key"))
        #expect(instructions.contains("needs their yes"))
    }

    @MainActor
    @Test func theRunnerReportsWhatHappenedAndNeverKeepsTheText() async {
        var typed: [String] = []
        var pressed: [(String, Bool)] = []
        let runner = MacActionRunner(
            homeDirectory: FileManager.default.temporaryDirectory,
            workspaceDirectory: FileManager.default.temporaryDirectory,
            findApplication: { _ in nil },
            launchApplication: { _ in },
            openURL: { _ in },
            revealInFinder: { _ in },
            setVolume: { _ in },
            sendMediaKey: { _ in },
            extras: MacActionRunner.Extras(
                typeText: { text in typed.append(text); return .typed },
                pressKey: { keyPress, confirmed in
                    pressed.append((keyPress.name, confirmed))
                    return keyPress.key == .return && !confirmed ? .needsConfirmation : .pressed
                }
            )
        )
        let secret = "my private note"
        let typedOutcome = await runner.perform(.typeText(secret))
        #expect(typedOutcome == .typedText(characters: secret.count))
        #expect(typed == [secret])
        #expect(!typedOutcome.logDescription.contains(secret))
        #expect(typedOutcome.thenLooksAtScreen)

        let enter = TaskKeyPress(key: .return, modifiers: [])
        let asked = await runner.perform(.pressKey(enter, confirmed: false))
        #expect(asked == .keyNeedsConfirmation("return"))
        #expect(!asked.thenLooksAtScreen)
        #expect(!asked.didSomething)
        let done = await runner.perform(.pressKey(enter, confirmed: true))
        #expect(done == .pressedKey("return"))
        #expect(done.thenLooksAtScreen)
        #expect(pressed.map(\.1) == [false, true])
    }

    // MARK: a spoken yes

    @Test func aYesIsAWholeWordAndANoTakesItBack() {
        for yes in ["yes", "Yes, go ahead.", "yeah send it", "okay", "Sure!", "do it", "sí", "oui", "हाँ"] {
            #expect(TaskConfirmation.saysYes(yes), "\(yes) should be a yes")
        }
        for notYes in ["", "what does it say?", "yesterday's email", "no", "no, don't send it yet, okay?", "wait", "okra", "not yet"] {
            #expect(!TaskConfirmation.saysYes(notYes), "\(notYes) should not be a yes")
        }
    }

    @Test func theSameControlHasTheSameSignature() {
        #expect(TaskConfirmation.signature(kind: "click", name: "Send") == TaskConfirmation.signature(kind: "click", name: " send "))
        #expect(TaskConfirmation.signature(kind: "click", name: "Send") != TaskConfirmation.signature(kind: "click", name: "Delete"))
        #expect(TaskConfirmation.signature(kind: "click", name: "return") != TaskConfirmation.signature(kind: "key", name: "return"))
    }

    /// Asked on one turn, confirmed by a yes on the next, for that action only.
    @Test func onlyAYesOnTheNextTurnConfirmsAndOnlyThatAction() {
        let send = TaskConfirmation.signature(kind: "click", name: "Send")
        let pending = PendingTaskConfirmation(signature: send, userTurn: 4)
        #expect(TaskConfirmation.isConfirmed(signature: send, pending: pending, userTurn: 5, wordsOfThisTurn: "yes"))
        // The model calling it again within the turn it was asked on confirms nothing.
        #expect(!TaskConfirmation.isConfirmed(signature: send, pending: pending, userTurn: 4, wordsOfThisTurn: "yes send it"))
        // Nor does a yes several turns later, a turn without words, or anything but a yes.
        #expect(!TaskConfirmation.isConfirmed(signature: send, pending: pending, userTurn: 7, wordsOfThisTurn: "yes"))
        #expect(!TaskConfirmation.isConfirmed(signature: send, pending: pending, userTurn: 5, wordsOfThisTurn: nil))
        #expect(!TaskConfirmation.isConfirmed(signature: send, pending: pending, userTurn: 5, wordsOfThisTurn: "what would it say?"))
        // A yes to Send does not confirm Delete, and nothing is confirmed that was never asked about.
        #expect(!TaskConfirmation.isConfirmed(signature: TaskConfirmation.signature(kind: "click", name: "Delete"), pending: pending, userTurn: 5, wordsOfThisTurn: "yes"))
        #expect(!TaskConfirmation.isConfirmed(signature: send, pending: nil, userTurn: 5, wordsOfThisTurn: "yes"))
    }

    // MARK: the limit

    @Test func aRequestTakesABoundedNumberOfActions() {
        #expect(TaskActions.isWithinActionLimit(actionsSoFar: 0))
        #expect(TaskActions.isWithinActionLimit(actionsSoFar: TaskActions.maximumActionsPerRequest - 1))
        #expect(!TaskActions.isWithinActionLimit(actionsSoFar: TaskActions.maximumActionsPerRequest))
    }

    /// Controls are asked for around the model's guess, nearest first, so a button the tree walk
    /// never reached (a dialog over a long page) is still found.
    @Test func controlsAreAskedForAroundTheGuessNearestFirst() {
        let center = CGPoint(x: 500, y: 300)
        let points = AccessibleElementLocator.hitTestPoints(around: center, reach: 40, step: 20)
        #expect(points.count == 25)
        #expect(points.first == center)
        #expect(points.allSatisfy { abs($0.x - center.x) <= 40 && abs($0.y - center.y) <= 40 })
        #expect(AccessibleElementLocator.hitTestPoints(around: center, reach: 40, step: 0) == [center])
    }

    @Test func aCaptionThatBeginsWithTheWordBeatsOneThatOnlyContainsIt() {
        let send = AccessibleElementCandidate(role: "AXButton", title: "Send \u{202A}(⌘Enter)\u{202C}", containerTitles: [], center: CGPoint(x: 100, y: 500))
        let more = AccessibleElementCandidate(role: "AXPopUpButton", title: "More send options", containerTitles: [], center: CGPoint(x: 130, y: 500))
        let match = AccessibleElementLocator.bestMatch(hint: "Send", userRequest: "Send this email.", near: CGPoint(x: 128, y: 500),
                                                       in: [more, send], maxDistance: 400, ambiguityMargin: 128)
        #expect(match == send)
    }

    /// After "Shall I press Send?" the microphone opens by itself: it waits for speech to begin,
    /// sends once they have gone quiet, and gives up without sending when nothing was said.
    @Test func theAnswerMicrophoneSendsAfterSpeechAndGivesUpOnSilence() {
        #expect(RealtimeVoiceClient.answerListeningVerdict(secondsOpen: 2, secondsSinceSpeech: nil) == nil)
        #expect(RealtimeVoiceClient.answerListeningVerdict(secondsOpen: 5, secondsSinceSpeech: nil) == .heardNothing)
        #expect(RealtimeVoiceClient.answerListeningVerdict(secondsOpen: 1.5, secondsSinceSpeech: 0.3) == nil)
        #expect(RealtimeVoiceClient.answerListeningVerdict(secondsOpen: 2, secondsSinceSpeech: 0.9) == .sent)
        #expect(RealtimeVoiceClient.answerListeningVerdict(secondsOpen: 8, secondsSinceSpeech: 0.1) == .sent)
    }
}
