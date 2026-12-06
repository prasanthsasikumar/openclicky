//
//  PhoneDeckTests.swift
//  OpenClickyTests
//
//  The phone deck plugin: reading a browser's request, who is allowed in (the pairing code, then
//  the key), what each address answers, what the phone is told about the coding agents, the
//  dictation button taking the key's own path, and its rows in Settings.
//

import Combine
import Foundation
import Testing
@testable import OpenClicky

@MainActor
final class RecordingPhoneDeckHost: PhoneDeckHost {
    var shortcutEventsPerformed: [CompanionShortcutEvent] = []
    let dictationStateSubject = CurrentValueSubject<PhoneDeckDictationState, Never>(.idle)

    func performExternalShortcut(_ shortcutEvent: CompanionShortcutEvent) {
        shortcutEventsPerformed.append(shortcutEvent)
    }

    var phoneDeckDictationState: PhoneDeckDictationState { dictationStateSubject.value }
    var phoneDeckDictationStateChanges: AnyPublisher<PhoneDeckDictationState, Never> { dictationStateSubject.eraseToAnyPublisher() }
}

/// A host that can also run button tiles, as the app can.
@MainActor
final class RecordingPhoneDeckButtonHost: PhoneDeckHost, HandheldActionHost {
    var shortcutEventsPerformed: [CompanionShortcutEvent] = []
    var keyCombinationsPosted: [HandheldKeyCombination] = []
    var timesTheIslandWasOpened = 0
    var askIsListening = false
    var dictationTakeIsInProgress = false

    func performExternalShortcut(_ shortcutEvent: CompanionShortcutEvent) { shortcutEventsPerformed.append(shortcutEvent) }
    func postKeyCombination(_ combination: HandheldKeyCombination) { keyCombinationsPosted.append(combination) }
    func openIsland() { timesTheIslandWasOpened += 1 }
    func goToWaitingTerminal() {}
    func toggleWindowSwitcher() {}
    func closeWindowSwitcher() {}
    func toggleTabCycling() {}
    func stopTabCycling() {}

    var phoneDeckDictationState: PhoneDeckDictationState { .idle }
    var phoneDeckDictationStateChanges: AnyPublisher<PhoneDeckDictationState, Never> { Just(.idle).eraseToAnyPublisher() }
}

struct PhoneDeckHTTPTests {
    private func parse(_ text: String) -> PhoneDeckHTTPParseResult {
        PhoneDeckHTTPRequestParser.parse(Data(text.utf8))
    }

    @Test func aGetWithAQueryIsRead() {
        guard case .request(let request) = parse("GET /events?k=abc%20def&x HTTP/1.1\r\nHost: mac.local:4519\r\nAccept: text/event-stream\r\n\r\n") else {
            Issue.record("not read as a request"); return
        }
        #expect(request.method == "GET")
        #expect(request.path == "/events")
        #expect(request.queryItems == ["k": "abc def", "x": ""])
        #expect(request.headers["host"] == "mac.local:4519")
        #expect(request.body.isEmpty)
    }

    @Test func aPostWaitsForItsWholeBody() {
        let head = "POST /api/pair HTTP/1.1\r\nContent-Type: application/json\r\nContent-Length: 17\r\n\r\n"
        #expect(parse(head + "{\"code\":\"12") == .incomplete)
        guard case .request(let request) = parse(head + "{\"code\":\"123456\"}") else { Issue.record("not read as a request"); return }
        #expect(String(data: request.body, encoding: .utf8) == "{\"code\":\"123456\"}")
    }

    @Test func halfARequestIsIncompleteAndNonsenseIsMalformed() {
        #expect(parse("GET / HTTP/1.1\r\nHost: x") == .incomplete)
        #expect(parse("DELETE / HTTP/1.1\r\n\r\n") == .malformed)
        #expect(parse("hello\r\n\r\n") == .malformed)
        #expect(parse("GET / HTTP/1.1\r\nno colon here\r\n\r\n") == .malformed)
        #expect(parse("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n") == .malformed)
        #expect(PhoneDeckHTTPRequestParser.parse(Data(repeating: 65, count: PhoneDeckHTTPRequestParser.largestRequestBytes + 1)) == .malformed)
    }

    @Test func aResponseSaysHowLongItIsAndCloses() {
        let text = String(data: PhoneDeckHTTPResponse.problem(403, "Wrong code").serialized(), encoding: .utf8) ?? ""
        #expect(text.hasPrefix("HTTP/1.1 403 Forbidden\r\n"))
        #expect(text.contains("Content-Length: 22\r\n"))
        #expect(text.contains("Connection: close\r\n"))
        #expect(text.hasSuffix("\r\n\r\n{\"error\":\"Wrong code\"}"))
    }

    @Test func aHeadResponseHasNoBody() {
        let text = String(data: PhoneDeckHTTPResponse.problem(401, "bad key").serialized(includesBody: false), encoding: .utf8) ?? ""
        #expect(text.hasSuffix("\r\n\r\n"))
    }

    @Test func aVideoIsSentInTheRangeAskedFor() {
        let fileBytes = Data((0..<100).map { UInt8($0) })
        let whole = PhoneDeckHTTPResponse.file(fileBytes, contentType: "video/mp4", rangeHeader: nil)
        #expect(whole.statusCode == 200)
        #expect(whole.body == fileBytes)
        let firstTen = PhoneDeckHTTPResponse.file(fileBytes, contentType: "video/mp4", rangeHeader: "bytes=0-9")
        #expect(firstTen.statusCode == 206)
        #expect(firstTen.body == fileBytes.prefix(10))
        #expect(firstTen.extraHeaders["Content-Range"] == "bytes 0-9/100")
        #expect(PhoneDeckHTTPResponse.byteRange(fromHeader: "bytes=90-", fileLength: 100) == 90..<100)
        #expect(PhoneDeckHTTPResponse.byteRange(fromHeader: "bytes=-5", fileLength: 100) == 95..<100)
        #expect(PhoneDeckHTTPResponse.byteRange(fromHeader: "bytes=50-500", fileLength: 100) == 50..<100)
        #expect(PhoneDeckHTTPResponse.byteRange(fromHeader: "bytes=200-", fileLength: 100) == nil)
        #expect(PhoneDeckHTTPResponse.byteRange(fromHeader: "pages=1-2", fileLength: 100) == nil)
    }
}

struct PhoneDeckPairingTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theCodeWorksOnce() {
        var pairing = PhoneDeckPairing()
        let code = pairing.startNewCode(now: start, randomSixDigits: { 4217 })
        #expect(code == "004217")
        #expect(pairing.redeem(code: "004217", now: start.addingTimeInterval(30)) == .accepted)
        #expect(pairing.redeem(code: "004217", now: start.addingTimeInterval(31)) == .noCodeIsActive)
    }

    @Test func theCodeRunsOutAfterTenMinutes() {
        var pairing = PhoneDeckPairing()
        let code = pairing.startNewCode(now: start)
        #expect(pairing.codeStillShowing(now: start.addingTimeInterval(599)) == code)
        #expect(pairing.redeem(code: code, now: start.addingTimeInterval(600)) == .noCodeIsActive)
    }

    @Test func fiveWrongGuessesEndTheCode() {
        var pairing = PhoneDeckPairing()
        let code = pairing.startNewCode(now: start, randomSixDigits: { 123_456 })
        for _ in 0..<5 { #expect(pairing.redeem(code: "000000", now: start) == .wrongCode) }
        #expect(pairing.redeem(code: code, now: start) == .noCodeIsActive)
    }

    @Test func nothingIsAcceptedBeforeACodeIsShown() {
        var pairing = PhoneDeckPairing()
        #expect(pairing.redeem(code: "", now: start) == .noCodeIsActive)
        #expect(pairing.redeem(code: "000000", now: start) == .noCodeIsActive)
    }

    @Test func theKeyIsKeptInAFileOnlyThisUserCanRead() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckPairingTests-\(UUID().uuidString)/key")
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let firstKey = PhoneDeckKey.loadOrCreate(at: fileURL)
        #expect(firstKey.count == 48)
        #expect(PhoneDeckKey.loadOrCreate(at: fileURL) == firstKey)
        let permissions = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        let secondKey = PhoneDeckKey.replace(at: fileURL)
        #expect(secondKey != firstKey)
        #expect(PhoneDeckKey.loadOrCreate(at: fileURL) == secondKey)
    }

    @Test func keysAreComparedWhole() {
        #expect(PhoneDeckKey.matches("abcdef", "abcdef"))
        #expect(!PhoneDeckKey.matches("abcdeg", "abcdef"))
        #expect(!PhoneDeckKey.matches("abcde", "abcdef"))
        #expect(!PhoneDeckKey.matches("", "abcdef"))
    }
}

struct PhoneDeckSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ project: String, _ activity: AgentActivity, secondsAgo: TimeInterval, file: String? = nil) -> AgentSession {
        AgentSession(id: "/logs/0123456789ab-\(file ?? project).jsonl", agent: .claudeCode, project: project, title: nil, activity: activity, lastEventAt: now.addingTimeInterval(-secondsAgo))
    }

    @Test func aWorkingSessionSaysWhatItIsDoing() {
        let rows = PhoneDeckSnapshot.rows(from: [session("openclicky", .tool(name: "Edit", detail: "Hero.swift"), secondsAgo: 5)], now: now)
        #expect(rows.map(\.state) == [.working])
        #expect(rows.first?.line == "editing Hero.swift")
        #expect(rows.first?.project == "openclicky")
    }

    @Test func aSessionSatOnOneStepMayNeedThePerson() {
        let rows = PhoneDeckSnapshot.rows(from: [session("openclicky", .tool(name: "Bash", detail: "git push"), secondsAgo: AgentSessionNotifier.stalledAfterSeconds + 1)], now: now)
        #expect(rows.map(\.state) == [.waiting])
        #expect(rows.first?.line == "may need you")
    }

    @Test func aFinishedSessionIsDoneAndAQuietOneIsLeftOut() {
        let rows = PhoneDeckSnapshot.rows(from: [
            session("finished", .idle, secondsAgo: 300),
            session("went-quiet", .thinking, secondsAgo: AgentSession.liveWindow + 10),
        ], now: now)
        #expect(rows.map(\.project) == ["finished"])
        #expect(rows.first?.state == .done)
    }

    @Test func whatWantsThePersonComesFirst() {
        let seenSession = session("done-seen", .idle, secondsAgo: 10)
        let rows = PhoneDeckSnapshot.rows(from: [
            seenSession,
            session("working-old", .thinking, secondsAgo: 60),
            session("done-unseen", .idle, secondsAgo: 20),
            session("waiting-one", .tool(name: "Bash", detail: nil), secondsAgo: 90),
            session("working-new", .thinking, secondsAgo: 2),
        ], now: now, seenAt: [PhoneDeckSnapshot.rowID(for: seenSession): now.addingTimeInterval(-5)])
        #expect(rows.map(\.project) == ["waiting-one", "done-unseen", "working-new", "working-old", "done-seen"])
        #expect(rows.map(\.isUnseen) == [false, true, false, false, false])
    }

    @Test func aFinishedSessionIsUnseenAgainOnceItFinishesAnotherTurn() {
        let finishedSession = session("openclicky", .idle, secondsAgo: 10)
        let lookedAtBeforeItFinished = [PhoneDeckSnapshot.rowID(for: finishedSession): now.addingTimeInterval(-60)]
        #expect(PhoneDeckSnapshot.rows(from: [finishedSession], now: now, seenAt: lookedAtBeforeItFinished).first?.isUnseen == true)
    }

    @Test func anUnseenFinishedSessionOutstaysASeenOne() {
        let longFinished = session("long-finished", .idle, secondsAgo: PhoneDeckSnapshot.staysListedSeconds + 60)
        #expect(PhoneDeckSnapshot.rows(from: [longFinished], now: now).map(\.project) == ["long-finished"])
        #expect(PhoneDeckSnapshot.rows(from: [longFinished], now: now, seenAt: [PhoneDeckSnapshot.rowID(for: longFinished): now]).isEmpty)
    }

    @Test func aFinishedSessionShowsTheQuestionItClosedWith() {
        var finishedSession = session("openclicky", .idle, secondsAgo: 10)
        finishedSession.closingText = "The build passes. Shall I install it over the app? I can also push the branch."
        #expect(PhoneDeckSnapshot.rows(from: [finishedSession], now: now).first?.line == "Shall I install it over the app?")
    }

    @Test func theClosingLineIsTheLastQuestionOrElseTheFirstSentence() {
        #expect(PhoneDeckSnapshot.closingLine(from: "Fixed the crash. All 12 tests pass.") == "Fixed the crash.")
        #expect(PhoneDeckSnapshot.closingLine(from: "Which one? Done both.\n\nWant me to **commit** it?") == "Want me to commit it?")
        #expect(PhoneDeckSnapshot.closingLine(from: "## Result\n\n```\nwhat? no\n```\n- The `deck` is [installed](http://x).\n| a | b |") == "The deck is installed.")
        #expect(PhoneDeckSnapshot.closingLine(from: nil) == nil)
        #expect(PhoneDeckSnapshot.closingLine(from: "```\ncode only\n```") == nil)
        let longSentence = String(repeating: "word ", count: 60) + "end?"
        #expect(PhoneDeckSnapshot.closingLine(from: longSentence)?.count == PhoneDeckSnapshot.closingLineLength)
    }

    @Test func betweenStepsAWorkingSessionIsThinking() {
        #expect(PhoneDeckSnapshot.rows(from: [session("openclicky", .waiting, secondsAgo: 2)], now: now).first?.line == "thinking")
    }

    @Test func noMoreRowsThanThePhoneCouldShow() {
        let manySessions = (0..<20).map { session("project-\($0)", .thinking, secondsAgo: TimeInterval($0), file: "f\($0)") }
        #expect(PhoneDeckSnapshot.rows(from: manySessions, now: now).count == PhoneDeckSnapshot.mostRows)
    }

    @Test func theSnapshotCarriesTheRowsAndTheTake() throws {
        let rows = PhoneDeckSnapshot.rows(from: [session("openclicky", .thinking, secondsAgo: 5)], now: now)
        let snapshotJSON = PhoneDeckSnapshot.json(rows: rows, dictationState: .listening, dictationStateSince: now.addingTimeInterval(-3), dictationNote: "", macIsLocked: false, now: now)
        let snapshot = try #require(try JSONSerialization.jsonObject(with: snapshotJSON) as? [String: Any])
        #expect(snapshot["locked"] as? Bool == false)
        #expect(snapshot["now"] as? Int == 1_800_000_000_000)
        let sessions = try #require(snapshot["sessions"] as? [[String: Any]])
        #expect(sessions.count == 1)
        #expect(sessions[0]["project"] as? String == "openclicky")
        #expect(sessions[0]["state"] as? String == "working")
        #expect(sessions[0]["doing"] as? String == "thinking")
        #expect(sessions[0]["since"] as? Int == 1_799_999_995_000)
        #expect(sessions[0]["unseen"] as? Bool == false)
        let dictation = try #require(snapshot["dictation"] as? [String: Any])
        #expect(dictation["state"] as? String == "listening")
        #expect(dictation["since"] as? Int == 1_799_999_997_000)
    }

    @Test func aLockedMacSaysNothingAboutItsAgents() throws {
        let rows = PhoneDeckSnapshot.rows(from: [session("secret-project", .thinking, secondsAgo: 5)], now: now)
        let snapshotJSON = PhoneDeckSnapshot.json(rows: rows, dictationState: .idle, dictationStateSince: now, dictationNote: "", macIsLocked: true, now: now)
        #expect(String(data: snapshotJSON, encoding: .utf8)?.contains("secret-project") == false)
        let snapshot = try #require(try JSONSerialization.jsonObject(with: snapshotJSON) as? [String: Any])
        #expect(snapshot["locked"] as? Bool == true)
    }

    @Test func theTakeStatesBecomeTheButtonsThreeWords() {
        #expect(PhoneDeckDictationState(takeState: .idle) == .idle)
        #expect(PhoneDeckDictationState(takeState: .starting) == .listening)
        #expect(PhoneDeckDictationState(takeState: .listening) == .listening)
        #expect(PhoneDeckDictationState(takeState: .finishing) == .finishing)
    }
}

@MainActor
struct PhoneDeckRouterTests {
    private final class Surroundings {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var macIsLocked = false
        var dictationButtonResult = PhoneDeckRouter.DictationButtonResult.toggled
        var agentRowsGoneTo: [String] = []
        var buttonsPressed: [String] = []
        var layoutsSaved: [Data] = []
        var dictationButtonPresses = 0
    }

    private let surroundings = Surroundings()
    private let key = "0123456789abcdef0123456789abcdef0123456789abcdef"

    private func makeRouter() -> PhoneDeckRouter {
        let surroundings = surroundings
        return PhoneDeckRouter(
            key: key, pageBytes: Data("<html>deck</html>".utf8), keepAwakeVideoBytes: Data((0..<50).map { UInt8($0) }),
            now: { surroundings.now }, macIsLocked: { surroundings.macIsLocked },
            currentSnapshotJSON: { Data("{\"sessions\":[]}".utf8) },
            pressDictationButton: { surroundings.dictationButtonPresses += 1; return surroundings.dictationButtonResult },
            goToAgent: { rowID in
                surroundings.agentRowsGoneTo.append(rowID)
                return rowID == "listed-row"
            },
            pressButton: { actionID in
                surroundings.buttonsPressed.append(actionID)
                return actionID == "stop"
            },
            saveLayout: { layoutBytes in
                surroundings.layoutsSaved.append(layoutBytes)
                return PhoneDeckLayout.read(fromJSON: layoutBytes) != nil
            })
    }

    private func request(_ method: String, _ path: String, query: [String: String] = [:], headers: [String: String] = [:], body: String = "") -> PhoneDeckHTTPRequest {
        PhoneDeckHTTPRequest(method: method, path: path, queryItems: query, headers: headers, body: Data(body.utf8))
    }

    private func errorMessage(_ response: PhoneDeckHTTPResponse) -> String? {
        ((try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any])?["error"] as? String
    }

    @Test func thePageNeedsNoKey() {
        let response = makeRouter().respond(to: request("GET", "/"))
        #expect(response.statusCode == 200)
        #expect(response.contentType.hasPrefix("text/html"))
        #expect(String(data: response.body, encoding: .utf8) == "<html>deck</html>")
    }

    @Test func theVideoIsSentInRanges() {
        let response = makeRouter().respond(to: request("GET", "/awake.mp4", headers: ["range": "bytes=10-19"]))
        #expect(response.statusCode == 206)
        #expect(response.body.count == 10)
    }

    @Test func pairingWithTheShownCodeHandsOverTheKey() throws {
        let router = makeRouter()
        let code = router.startNewPairingCode()
        let response = router.respond(to: request("POST", "/api/pair", body: "{\"code\":\"\(code)\"}"))
        #expect(response.statusCode == 200)
        let answer = try #require(try JSONSerialization.jsonObject(with: response.body) as? [String: Any])
        #expect(answer["key"] as? String == key)
        // Used up: the same code a second time gets nothing.
        #expect(router.respond(to: request("POST", "/api/pair", body: "{\"code\":\"\(code)\"}")).statusCode == 403)
        #expect(router.pairingCodeStillShowing() == nil)
    }

    @Test func pairingIsRefusedWithoutACodeShowingOrWithTheWrongOne() {
        let router = makeRouter()
        #expect(router.respond(to: request("POST", "/api/pair", body: "{\"code\":\"123456\"}")).statusCode == 403)
        let code = router.startNewPairingCode()
        let wrongCode = code == "111111" ? "222222" : "111111"
        let refusal = router.respond(to: request("POST", "/api/pair", body: "{\"code\":\"\(wrongCode)\"}"))
        #expect(refusal.statusCode == 403)
        #expect(errorMessage(refusal) == "Wrong code")
        #expect(router.respond(to: request("POST", "/api/pair", body: "not json")).statusCode == 403)
    }

    @Test func theEventStreamNeedsTheKeyAndStartsWithASnapshot() {
        let router = makeRouter()
        #expect(router.respond(to: request("GET", "/events")).statusCode == 401)
        #expect(router.respond(to: request("GET", "/events", query: ["k": "wrong"])).statusCode == 401)
        let stream = router.respond(to: request("GET", "/events", query: ["k": key]))
        #expect(stream.statusCode == 200)
        #expect(stream.keepsConnectionOpen)
        #expect(stream.contentType == "text/event-stream")
        #expect(String(data: stream.body, encoding: .utf8) == "retry: 1500\ndata: {\"sessions\":[]}\n\n")
    }

    @Test func aPhoneCanAskWhetherItsKeyIsStillGood() {
        let router = makeRouter()
        #expect(router.respond(to: request("HEAD", "/events", query: ["k": key])).statusCode == 200)
        #expect(!router.respond(to: request("HEAD", "/events", query: ["k": key])).keepsConnectionOpen)
        router.replaceKey(with: "ffffffffffffffffffffffffffffffffffffffffffffffff")
        #expect(router.respond(to: request("HEAD", "/events", query: ["k": key])).statusCode == 401)
        #expect(router.respond(to: request("GET", "/events", query: ["k": key])).statusCode == 401)
    }

    @Test func theDictationButtonNeedsTheKey() {
        let router = makeRouter()
        #expect(router.respond(to: request("POST", "/api/dictate")).statusCode == 401)
        #expect(surroundings.dictationButtonPresses == 0)
        #expect(router.respond(to: request("POST", "/api/dictate", query: ["k": key])).statusCode == 200)
        #expect(surroundings.dictationButtonPresses == 1)
    }

    @Test func theDictationButtonIsRefusedWhileTheMacIsLocked() {
        let router = makeRouter()
        surroundings.macIsLocked = true
        #expect(router.respond(to: request("POST", "/api/dictate", query: ["k": key])).statusCode == 423)
        #expect(surroundings.dictationButtonPresses == 0)
    }

    @Test func theDictationButtonSaysWhenTheLastTakeIsStillBeingWritten() {
        let router = makeRouter()
        surroundings.dictationButtonResult = .stillWriting
        #expect(router.respond(to: request("POST", "/api/dictate", query: ["k": key])).statusCode == 409)
    }

    @Test func aTapOnAnAgentsRowNeedsTheKeyAnUnlockedMacAndARowStillListed() {
        let router = makeRouter()
        #expect(router.respond(to: request("POST", "/api/agent", query: ["id": "listed-row"])).statusCode == 401)
        #expect(surroundings.agentRowsGoneTo.isEmpty)
        #expect(router.respond(to: request("POST", "/api/agent", query: ["k": key, "id": "listed-row"])).statusCode == 200)
        #expect(router.respond(to: request("POST", "/api/agent", query: ["k": key, "id": "gone-row"])).statusCode == 404)
        #expect(router.respond(to: request("POST", "/api/agent", query: ["k": key])).statusCode == 404)
        #expect(surroundings.agentRowsGoneTo == ["listed-row", "gone-row"])
        surroundings.macIsLocked = true
        #expect(router.respond(to: request("POST", "/api/agent", query: ["k": key, "id": "listed-row"])).statusCode == 423)
        #expect(surroundings.agentRowsGoneTo.count == 2)
    }

    @Test func aButtonTileNeedsTheKeyAnUnlockedMacAndAKnownAction() {
        let router = makeRouter()
        #expect(router.respond(to: request("POST", "/api/press", query: ["action": "stop"])).statusCode == 401)
        #expect(surroundings.buttonsPressed.isEmpty)
        #expect(router.respond(to: request("POST", "/api/press", query: ["k": key, "action": "stop"])).statusCode == 200)
        #expect(router.respond(to: request("POST", "/api/press", query: ["k": key, "action": "format-the-disk"])).statusCode == 404)
        surroundings.macIsLocked = true
        #expect(router.respond(to: request("POST", "/api/press", query: ["k": key, "action": "stop"])).statusCode == 423)
        #expect(surroundings.buttonsPressed == ["stop", "format-the-disk"])
    }

    @Test func aLayoutIsKeptOnlyFromAPairedPhoneAndOnlyIfItReads() {
        let router = makeRouter()
        let layoutBody = #"{"screens":[[{"kind":"dictate","w":4,"h":2}]]}"#
        #expect(router.respond(to: request("POST", "/api/layout", body: layoutBody)).statusCode == 401)
        #expect(surroundings.layoutsSaved.isEmpty)
        #expect(router.respond(to: request("POST", "/api/layout", query: ["k": key], body: layoutBody)).statusCode == 200)
        #expect(router.respond(to: request("POST", "/api/layout", query: ["k": key], body: "nonsense")).statusCode == 400)
    }

    @Test func anythingElseIsNotFound() {
        let router = makeRouter()
        #expect(router.respond(to: request("GET", "/api/dictate", query: ["k": key])).statusCode == 404)
        #expect(router.respond(to: request("GET", "/../../etc/passwd")).statusCode == 404)
        #expect(router.respond(to: request("POST", "/")).statusCode == 404)
    }
}

@MainActor
struct PhoneDeckPluginTests {
    private let scratchSuiteName = "PhoneDeckPluginTests-\(UUID().uuidString)"
    private let keyFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckPluginTests-\(UUID().uuidString)/key")
    private let emptyLogRoots = AgentLogRoots(
        claudeProjects: FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckPluginTests-no-claude-\(UUID().uuidString)"),
        codexSessions: FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckPluginTests-no-codex-\(UUID().uuidString)"))

    private func makePlugin(switchedOn: Bool, logRoots: AgentLogRoots? = nil, terminalAccess: PhoneDeckTerminalAccess = .none) -> PhoneDeckPlugin {
        let defaults = UserDefaults(suiteName: scratchSuiteName)!
        defaults.removePersistentDomain(forName: scratchSuiteName)
        if switchedOn { defaults.set(true, forKey: PhoneDeckPlugin.enabledKey) }
        let logRoots = logRoots ?? emptyLogRoots
        return PhoneDeckPlugin(
            defaults: defaults, keyFileURL: keyFileURL,
            makeAgentSessionWatcher: { AgentSessionWatcher(roots: logRoots, watchedInterval: 0.1) },
            // Port 0: the system picks a free one, so a test never meets the installed app's.
            makeServer: { PhoneDeckServer(preferredPort: 0) },
            macIsLocked: { false },
            terminalAccess: terminalAccess)
    }

    /// The next snapshot on the stream that `isWanted`, looking at no more than ten.
    private func nextSnapshot(from eventLines: inout AsyncLineSequence<URLSession.AsyncBytes>.AsyncIterator,
                              where isWanted: ([String: Any]) -> Bool) async throws -> [String: Any]? {
        var snapshotsRead = 0
        while snapshotsRead < 10, let line = try await eventLines.next() {
            guard line.hasPrefix("data: "), let snapshot = try JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any] else { continue }
            snapshotsRead += 1
            if isWanted(snapshot) { return snapshot }
        }
        return nil
    }

    @Test func aFinishedAgentIsShownWithItsQuestionUntilItsRowIsTapped() async throws {
        // One Claude Code session that has just finished by asking something.
        let logFolder = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckPluginTests-logs-\(UUID().uuidString)")
        let projectFolder = logFolder.appendingPathComponent("claude/projects/site")
        try FileManager.default.createDirectory(at: projectFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: logFolder) }
        let finishedRecord: [String: Any] = ["type": "assistant", "cwd": "/Users/me/site", "message": [
            "stop_reason": "end_turn", "content": [["type": "text", "text": "The hero is blue now. Shall I deploy it?"]]] as [String: Any]]
        try JSONSerialization.data(withJSONObject: finishedRecord).write(to: projectFolder.appendingPathComponent("0000-aaaabbbbcccc.jsonl"))

        final class TerminalRecord { var sessionsBroughtForward: [AgentSession] = [] }
        let terminalRecord = TerminalRecord()
        let terminalAccess = PhoneDeckTerminalAccess(
            terminalDevice: { _ in nil }, bringForward: { session in terminalRecord.sessionsBroughtForward.append(session) },
            deviceOfFrontTab: { completion in completion(nil) })
        let plugin = makePlugin(switchedOn: true, logRoots: AgentLogRoots(claudeProjects: logFolder.appendingPathComponent("claude/projects"), codexSessions: logFolder.appendingPathComponent("codex")),
                                terminalAccess: terminalAccess)
        plugin.attach(to: RecordingPhoneDeckHost())
        defer { plugin.setEnabled(false); try? FileManager.default.removeItem(at: keyFileURL.deletingLastPathComponent()) }
        await waitUntil { plugin.listeningPort != nil }
        let phoneKey = PhoneDeckKey.loadOrCreate(at: keyFileURL)

        let (eventStreamBytes, _) = try await URLSession.shared.bytes(from: address(plugin, "/events?k=\(phoneKey)"))
        var eventLines = eventStreamBytes.lines.makeAsyncIterator()
        func rows(_ snapshot: [String: Any]) -> [[String: Any]] { snapshot["sessions"] as? [[String: Any]] ?? [] }
        let unseenSnapshot = try #require(try await nextSnapshot(from: &eventLines) { !rows($0).isEmpty })
        #expect(rows(unseenSnapshot).first?["doing"] as? String == "Shall I deploy it?")
        #expect(rows(unseenSnapshot).first?["unseen"] as? Bool == true)
        #expect(rows(unseenSnapshot).first?["id"] as? String == "aaaabbbbcccc")

        var tapRequest = URLRequest(url: address(plugin, "/api/agent?k=\(phoneKey)&id=aaaabbbbcccc"))
        tapRequest.httpMethod = "POST"
        #expect(((try await URLSession.shared.data(for: tapRequest)).1 as? HTTPURLResponse)?.statusCode == 200)
        #expect(terminalRecord.sessionsBroughtForward.map(\.project) == ["site"])
        let seenSnapshot = try #require(try await nextSnapshot(from: &eventLines) { rows($0).first?["unseen"] as? Bool == false })
        #expect(rows(seenSnapshot).first?["state"] as? String == "done")
    }

    @Test func aButtonTileDoesWhatAHandheldsButtonWouldAndTheLayoutIsKept() async throws {
        let host = RecordingPhoneDeckButtonHost()
        let plugin = makePlugin(switchedOn: true)
        plugin.attach(to: host)
        defer { plugin.setEnabled(false); try? FileManager.default.removeItem(at: keyFileURL.deletingLastPathComponent()) }
        await waitUntil { plugin.listeningPort != nil }
        let phoneKey = PhoneDeckKey.loadOrCreate(at: keyFileURL)
        func post(_ pathAndQuery: String, body: String = "") async throws -> Int? {
            var request = URLRequest(url: address(plugin, pathAndQuery))
            request.httpMethod = "POST"
            request.httpBody = Data(body.utf8)
            return ((try await URLSession.shared.data(for: request)).1 as? HTTPURLResponse)?.statusCode
        }

        #expect(try await post("/api/press?k=\(phoneKey)&action=stop") == 200)
        #expect(host.shortcutEventsPerformed == [.escapePressed])
        #expect(try await post("/api/press?k=\(phoneKey)&action=key.enter") == 200)
        #expect(host.keyCombinationsPosted.map(\.keyCode) == [36])
        #expect(try await post("/api/press?k=\(phoneKey)&action=island") == 200)
        #expect(host.timesTheIslandWasOpened == 1)
        #expect(try await post("/api/press?k=\(phoneKey)&action=type-anything") == 404)

        // A phone starts with the standard screens, and one it arranges is what the next stream is sent.
        let (firstStreamBytes, _) = try await URLSession.shared.bytes(from: address(plugin, "/events?k=\(phoneKey)"))
        var firstStreamLines = firstStreamBytes.lines.makeAsyncIterator()
        func screens(_ snapshot: [String: Any]) -> [[[String: Any]]] { (snapshot["layout"] as? [String: Any])?["screens"] as? [[[String: Any]]] ?? [] }
        let standardSnapshot = try #require(try await nextSnapshot(from: &firstStreamLines) { _ in true })
        #expect(screens(standardSnapshot).count == PhoneDeckLayout.standard.screens.count)
        #expect((standardSnapshot["actions"] as? [[String: Any]])?.count == PhoneDeckButtonAction.all.count)
        #expect(try await post("/api/layout?k=\(phoneKey)", body: #"{"screens":[[{"kind":"button","action":"ask","w":2,"h":1}]]}"#) == 200)
        let arrangedSnapshot = try #require(try await nextSnapshot(from: &firstStreamLines) { screens($0).count == 1 })
        #expect(screens(arrangedSnapshot).first?.first?["action"] as? String == "ask")
        #expect(screens(arrangedSnapshot).first?.first?["w"] as? Int == 2)
        plugin.resetLayout()
        #expect(try await nextSnapshot(from: &firstStreamLines) { screens($0).count == PhoneDeckLayout.standard.screens.count } != nil)
    }

    @Test func aFinishedAgentWhoseTabIsInFrontHasBeenSeen() async throws {
        let logFolder = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckPluginTests-logs-\(UUID().uuidString)")
        let projectFolder = logFolder.appendingPathComponent("claude/projects/site")
        try FileManager.default.createDirectory(at: projectFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: logFolder) }
        let finishedRecord: [String: Any] = ["type": "assistant", "cwd": "/Users/me/site", "message": [
            "stop_reason": "end_turn", "content": [["type": "text", "text": "Done."]]] as [String: Any]]
        try JSONSerialization.data(withJSONObject: finishedRecord).write(to: projectFolder.appendingPathComponent("0000-aaaabbbbcccc.jsonl"))

        final class FrontTab { var device: String? }
        let frontTab = FrontTab()
        let terminalAccess = PhoneDeckTerminalAccess(
            terminalDevice: { _ in "/dev/ttys042" }, bringForward: { _ in },
            deviceOfFrontTab: { completion in completion(frontTab.device) })
        let plugin = makePlugin(switchedOn: true, logRoots: AgentLogRoots(claudeProjects: logFolder.appendingPathComponent("claude/projects"), codexSessions: logFolder.appendingPathComponent("codex")),
                                terminalAccess: terminalAccess)
        plugin.attach(to: RecordingPhoneDeckHost())
        defer { plugin.setEnabled(false); try? FileManager.default.removeItem(at: keyFileURL.deletingLastPathComponent()) }
        await waitUntil { plugin.listeningPort != nil }
        let phoneKey = PhoneDeckKey.loadOrCreate(at: keyFileURL)

        let (eventStreamBytes, _) = try await URLSession.shared.bytes(from: address(plugin, "/events?k=\(phoneKey)"))
        var eventLines = eventStreamBytes.lines.makeAsyncIterator()
        func rows(_ snapshot: [String: Any]) -> [[String: Any]] { snapshot["sessions"] as? [[String: Any]] ?? [] }
        #expect(try await nextSnapshot(from: &eventLines) { rows($0).first?["unseen"] as? Bool == true } != nil)
        // The person brings that tab to the front: the watcher's next look finds it there.
        frontTab.device = "/dev/ttys042"
        #expect(try await nextSnapshot(from: &eventLines) { rows($0).first?["unseen"] as? Bool == false } != nil)
    }

    /// Waits until `condition` holds, for at most three seconds.
    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<150 where !condition() {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func address(_ plugin: PhoneDeckPlugin, _ pathAndQuery: String) -> URL {
        URL(string: "http://127.0.0.1:\(plugin.listeningPort ?? 0)\(pathAndQuery)")!
    }

    @Test func offMeansNothingListens() {
        let plugin = makePlugin(switchedOn: false)
        plugin.attach(to: RecordingPhoneDeckHost())
        #expect(!plugin.isEnabled)
        #expect(plugin.listeningPort == nil)
        #expect(plugin.addresses.isEmpty)
        plugin.showNewPairingCode()
        #expect(plugin.pairingCodeShowing == nil)
    }

    @Test func switchedOnAPhonePairsAndTheButtonTapsTheDictationKey() async throws {
        let host = RecordingPhoneDeckHost()
        let plugin = makePlugin(switchedOn: false)
        plugin.attach(to: host)
        plugin.setEnabled(true)
        defer { plugin.setEnabled(false); try? FileManager.default.removeItem(at: keyFileURL.deletingLastPathComponent()) }
        await waitUntil { plugin.listeningPort != nil }
        let listeningPort = try #require(plugin.listeningPort)
        #expect(listeningPort != 0)

        // The page is served to anyone on the network; nothing else is without the key.
        let (_, pageResponse) = try await URLSession.shared.data(from: address(plugin, "/"))
        #expect((pageResponse as? HTTPURLResponse)?.statusCode == 200)
        var dictateWithoutKey = URLRequest(url: address(plugin, "/api/dictate"))
        dictateWithoutKey.httpMethod = "POST"
        #expect(((try await URLSession.shared.data(for: dictateWithoutKey)).1 as? HTTPURLResponse)?.statusCode == 401)
        #expect(host.shortcutEventsPerformed.isEmpty)

        plugin.showNewPairingCode()
        let pairingCode = try #require(plugin.pairingCodeShowing)
        var pairRequest = URLRequest(url: address(plugin, "/api/pair"))
        pairRequest.httpMethod = "POST"
        pairRequest.httpBody = Data("{\"code\":\"\(pairingCode)\"}".utf8)
        let (pairBody, pairResponse) = try await URLSession.shared.data(for: pairRequest)
        #expect((pairResponse as? HTTPURLResponse)?.statusCode == 200)
        let phoneKey = try #require((try JSONSerialization.jsonObject(with: pairBody) as? [String: Any])?["key"] as? String)

        var dictateRequest = URLRequest(url: address(plugin, "/api/dictate?k=\(phoneKey)"))
        dictateRequest.httpMethod = "POST"
        #expect(((try await URLSession.shared.data(for: dictateRequest)).1 as? HTTPURLResponse)?.statusCode == 200)
        #expect(host.shortcutEventsPerformed == [.dictationPressed, .dictationReleased(wasTap: true)])

        // While the last take is being written a tap would start nothing, so it is refused.
        host.dictationStateSubject.send(.finishing)
        #expect(((try await URLSession.shared.data(for: dictateRequest)).1 as? HTTPURLResponse)?.statusCode == 409)
        #expect(host.shortcutEventsPerformed.count == 2)

        // Forgetting all phones makes the old key worthless.
        host.dictationStateSubject.send(.idle)
        plugin.forgetAllPhones()
        #expect(((try await URLSession.shared.data(for: dictateRequest)).1 as? HTTPURLResponse)?.statusCode == 401)
    }

    @Test func aPairedPhoneIsSentTheTakeAsItMovesOn() async throws {
        let host = RecordingPhoneDeckHost()
        let plugin = makePlugin(switchedOn: true)
        plugin.attach(to: host)
        defer { plugin.setEnabled(false); try? FileManager.default.removeItem(at: keyFileURL.deletingLastPathComponent()) }
        await waitUntil { plugin.listeningPort != nil }
        let phoneKey = PhoneDeckKey.loadOrCreate(at: keyFileURL)

        let (eventStreamBytes, eventStreamResponse) = try await URLSession.shared.bytes(from: address(plugin, "/events?k=\(phoneKey)"))
        #expect((eventStreamResponse as? HTTPURLResponse)?.statusCode == 200)
        var eventLines = eventStreamBytes.lines.makeAsyncIterator()
        var firstSnapshotLine: String?
        while let line = try await eventLines.next() {
            if line.hasPrefix("data: ") { firstSnapshotLine = line; break }
        }
        #expect(firstSnapshotLine?.contains("\"state\":\"idle\"") == true)
        await waitUntil { plugin.connectedPhoneCount == 1 }
        #expect(plugin.connectedPhoneCount == 1)

        host.dictationStateSubject.send(.listening)
        // The first look at the agents' logs may send a snapshot of its own before this one.
        var listeningSnapshotLine: String?
        var snapshotLinesRead = 0
        while snapshotLinesRead < 5, let line = try await eventLines.next() {
            guard line.hasPrefix("data: ") else { continue }
            snapshotLinesRead += 1
            if line.contains("\"state\":\"listening\"") { listeningSnapshotLine = line; break }
        }
        #expect(listeningSnapshotLine?.contains("\"state\":\"listening\"") == true)

        plugin.setEnabled(false)
        #expect(plugin.connectedPhoneCount == 0)
        #expect(plugin.listeningPort == nil)
    }
}

@MainActor
struct PhoneDeckSettingsTests {
    private let scratchSuiteName = "PhoneDeckSettingsTests-\(UUID().uuidString)"

    private func makePlugin(switchedOn: Bool) -> PhoneDeckPlugin {
        let defaults = UserDefaults(suiteName: scratchSuiteName)!
        defaults.removePersistentDomain(forName: scratchSuiteName)
        if switchedOn { defaults.set(true, forKey: PhoneDeckPlugin.enabledKey) }
        // Never attached to a host, so nothing is served: only the switch's value matters here.
        return PhoneDeckPlugin(
            defaults: defaults, keyFileURL: FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckSettingsTests-unused/key"),
            makeAgentSessionWatcher: { AgentSessionWatcher(roots: .standard) },
            makeServer: { PhoneDeckServer(preferredPort: 0) }, macIsLocked: { false })
    }

    @Test func offShowsOnlyTheSwitchAndItIsFolded() {
        let items = SettingsLayout.arrange(PhoneDeckSettings.items(plugin: makePlugin(switchedOn: false)))
        #expect(items.filter { $0.isRelevant() }.map(\.id) == ["phoneDeck.enabled"])
        #expect(items.first { $0.id == "phoneDeck.enabled" }?.isAdvanced == true)
        #expect(items.first { $0.id == "phoneDeck.enabled" }?.page == .island)
    }

    @Test func onShowsHowToConnectAPhone() {
        let items = PhoneDeckSettings.items(plugin: makePlugin(switchedOn: true))
        #expect(items.filter { $0.isRelevant() }.map(\.id) == ["phoneDeck.enabled", "island.openPhoneDeck", "phoneDeck.open", "phoneDeck.pairing", "phoneDeck.forget", "phoneDeck.layout", "phoneDeck.handGestures"])
    }

    @Test func itsPageJoinsTheSidebarOnlyWhileItIsOn() {
        #expect(!DictationSettingsPage.sidebarPages(handheldIsOn: false, phoneDeckIsOn: false).contains(.phoneDeck))
        #expect(DictationSettingsPage.sidebarPages(handheldIsOn: false, phoneDeckIsOn: true) == [.dictation, .clicky, .island, .phoneDeck, .account, .privacy, .general])
        #expect(DictationSettingsPage.sidebarPages(handheldIsOn: true, phoneDeckIsOn: true) == [.dictation, .clicky, .island, .handheld, .phoneDeck, .account, .privacy, .general])
    }

    @Test func theSwitchIsOnTheIslandPageAndTheRestOnItsOwn() {
        let items = PhoneDeckSettings.items(plugin: makePlugin(switchedOn: true))
        let arranged = SettingsLayout.arrange(items)
        #expect(Set(arranged.map(\.id)) == Set(items.map(\.id)))
        for item in arranged {
            let expectedPage: DictationSettingsPage = ["phoneDeck.enabled", "island.openPhoneDeck"].contains(item.id) ? .island : .phoneDeck
            #expect(item.page == expectedPage, "\(item.id) is on \(item.page)")
        }
    }

    @Test func theAddressBecomesACodeToScan() {
        #expect(PhoneDeckQRCode.image(for: "http://Someones-MacBook.local:4519") != nil)
    }
}

struct PhoneDeckTerminalTabsTests {
    @Test func aSessionsProcessIsFoundInClaudeCodesRecords() throws {
        let recordsFolder = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckTerminalTabsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: recordsFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: recordsFolder) }
        try Data(#"{"pid": 4242, "sessionId": "11111111-2222-3333-4444-555555555555", "cwd": "/Users/me/site"}"#.utf8).write(to: recordsFolder.appendingPathComponent("4242.json"))
        try Data(#"{"pid": 7, "sessionId": "another"}"#.utf8).write(to: recordsFolder.appendingPathComponent("7.json"))
        try Data("not json".utf8).write(to: recordsFolder.appendingPathComponent("broken.json"))
        let logPath = "/Users/me/.claude/projects/-Users-me-site/11111111-2222-3333-4444-555555555555.jsonl"
        #expect(PhoneDeckTerminalTabs.processIdentifier(forSessionLogAt: logPath, claudeSessionRecords: recordsFolder) == 4242)
        #expect(PhoneDeckTerminalTabs.processIdentifier(forSessionLogAt: "/logs/unknown.jsonl", claudeSessionRecords: recordsFolder) == nil)
    }

    @Test func aProcessThatIsNotRunningHasNoTerminal() {
        #expect(PhoneDeckTerminalTabs.terminalDevice(ofProcess: 0x7FFF_FFF0) == nil)
    }

    @Test func onlyADeviceNameReachesTheScript() {
        let script = PhoneDeckTerminalTabs.scriptSelectingTab(onDevice: "/dev/ttys004\" then\ndo shell script \"x")
        #expect(script.contains("is \"/dev/ttys004thendoshellscriptx\" then"))
        #expect(!script.contains("do shell script"))
    }
}

struct PhoneDeckLayoutTests {
    private func read(_ layoutJSON: String) -> PhoneDeckLayout? {
        PhoneDeckLayout.read(fromJSON: Data(layoutJSON.utf8))
    }

    @Test func theStandardLayoutSurvivesBeingSentAndRead() throws {
        let sentBytes = try JSONSerialization.data(withJSONObject: PhoneDeckLayout.standard.jsonObject)
        #expect(PhoneDeckLayout.read(fromJSON: sentBytes) == .standard)
    }

    @Test func everyStandardButtonIsAKnownAction() {
        let standardActionIDs = PhoneDeckLayout.standard.screens.flatMap { $0 }.compactMap(\.actionID)
        #expect(!standardActionIDs.isEmpty)
        #expect(standardActionIDs.allSatisfy { PhoneDeckButtonAction.action(withID: $0) != nil })
        #expect(Set(PhoneDeckButtonAction.all.map(\.id)).count == PhoneDeckButtonAction.all.count)
    }

    @Test func unknownTilesAndActionsAreDroppedAndSizesKeptWithinTheGrid() {
        let layout = read(#"{"screens":[[{"kind":"button","action":"run-a-script"},{"kind":"camera"},{"kind":"clock","w":99,"h":-3},{"kind":"button","action":"stop"}],[],[{"kind":"nonsense"}]]}"#)
        #expect(layout?.screens == [[
            PhoneDeckTile(kind: .clock, actionID: nil, width: PhoneDeckTile.widestTile, height: 1),
            PhoneDeckTile(kind: .button, actionID: "stop", width: 1, height: 1),
        ]])
    }

    @Test func whatIsNotALayoutIsNotRead() {
        #expect(read("nonsense") == nil)
        #expect(read(#"{"screens":"all of them"}"#) == nil)
        #expect(read(#"{"screens":[[]]}"#) == nil)
    }

    @Test func noMoreScreensOrTilesThanAllowed() {
        let manyTiles = Array(repeating: #"{"kind":"clock"}"#, count: 30).joined(separator: ",")
        let manyScreens = Array(repeating: "[\(manyTiles)]", count: 20).joined(separator: ",")
        let layout = read("{\"screens\":[\(manyScreens)]}")
        #expect(layout?.screens.count == PhoneDeckLayout.mostScreens)
        #expect(layout?.screens.first?.count == PhoneDeckLayout.mostTilesOnAScreen)
    }

    @Test func thePersonsLayoutIsKeptAndCanBePutBack() {
        let scratchSuiteName = "PhoneDeckLayoutTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: scratchSuiteName)!
        defer { defaults.removePersistentDomain(forName: scratchSuiteName) }
        let store = PhoneDeckLayoutStore(defaults: defaults)
        #expect(store.layout == .standard)
        let arranged = PhoneDeckLayout(screens: [[PhoneDeckTile(kind: .dictate, actionID: nil, width: 4, height: 2)]])
        store.save(arranged)
        #expect(PhoneDeckLayoutStore(defaults: defaults).layout == arranged)
        store.reset()
        #expect(store.layout == .standard)
    }
}

// MARK: - Hand gestures

/// Accepts the deck's own certificate, as the person does once on the phone.
private final class AcceptingTheDecksOwnCertificate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    private func answer(_ challenge: URLAuthenticationChallenge, _ completionHandler: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        answer(challenge, completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        answer(challenge, completionHandler)
    }
}

@MainActor
struct PhoneDeckHandGestureTests {
    private let scratchSuiteName = "PhoneDeckHandGestureTests-\(UUID().uuidString)"
    private let scratchFolderURL = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneDeckHandGestureTests-\(UUID().uuidString)")

    private func makeDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: scratchSuiteName)!
        defaults.removePersistentDomain(forName: scratchSuiteName)
        return defaults
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<250 where !condition() {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @Test func eachSwipeHasAnActionUntilThePersonChoosesAnotherOrNone() {
        let bindings = PhoneDeckHandGestureBindings(defaults: makeDefaults())
        #expect(bindings.action(for: .swipeLeft)?.id == "desktop.next")
        #expect(bindings.action(for: .swipeRight)?.id == "desktop.previous")
        #expect(bindings.action(for: .swipeAway)?.id == "missionControl")
        #expect(bindings.action(for: .swipeTowards)?.id == "appWindows")
        for gesture in PhoneDeckHandGesture.allCases { #expect(PhoneDeckButtonAction.action(withID: gesture.standardActionID) != nil) }

        bindings.setAction(withID: "ask", for: .swipeAway)
        bindings.setAction(withID: nil, for: .swipeLeft)
        #expect(bindings.action(for: .swipeAway)?.id == "ask")
        #expect(bindings.action(for: .swipeLeft) == nil)
        #expect(bindings.action(for: .swipeRight)?.id == "desktop.previous")
    }

    @Test func theHandTrackerIsKeptOnlyIfItIsTheExpectedFile() async {
        defer { try? FileManager.default.removeItem(at: scratchFolderURL) }
        let scriptBytes = Data("export const tracker = 1".utf8)
        let expectedFile = PhoneDeckHandTrackingFile(name: "tracker.mjs", sourceURL: URL(string: "https://example.invalid/tracker.mjs")!,
                                                     sha256: PhoneDeckHandTrackingFiles.sha256(of: scriptBytes), contentType: "text/javascript")
        final class Fetches { var count = 0 }
        let fetches = Fetches()

        // Something else comes back under the file's name: it is neither kept nor served.
        let tamperedFiles = PhoneDeckHandTrackingFiles(folderURL: scratchFolderURL, files: [expectedFile]) { _ in Data("something else".utf8) }
        tamperedFiles.makeReady()
        await waitUntil { tamperedFiles.state != .downloading }
        #expect(tamperedFiles.state == .failed("tracker.mjs was not the file expected."))
        #expect(tamperedFiles.file(named: "tracker.mjs") == nil)
        #expect(!FileManager.default.fileExists(atPath: scratchFolderURL.appendingPathComponent("tracker.mjs").path))

        let files = PhoneDeckHandTrackingFiles(folderURL: scratchFolderURL, files: [expectedFile]) { _ in fetches.count += 1; return scriptBytes }
        #expect(files.file(named: "tracker.mjs") == nil)
        files.makeReady()
        await waitUntil { files.state == .ready }
        #expect(files.file(named: "tracker.mjs")?.bytes == scriptBytes)
        #expect(files.file(named: "../key") == nil)
        #expect(fetches.count == 1)

        // The next time it is read from the folder, not fetched.
        let filesLater = PhoneDeckHandTrackingFiles(folderURL: scratchFolderURL, files: [expectedFile]) { _ in fetches.count += 1; return scriptBytes }
        filesLater.makeReady()
        await waitUntil { filesLater.state == .ready }
        #expect(fetches.count == 1)
        filesLater.release()
        #expect(filesLater.file(named: "tracker.mjs") == nil)
    }

    @Test func aSwipeSeenByThePhoneRunsItsActionOverTheEncryptedListener() async throws {
        defer { try? FileManager.default.removeItem(at: scratchFolderURL) }
        let defaults = makeDefaults()
        defaults.set(true, forKey: PhoneDeckPlugin.enabledKey)
        let keyFileURL = scratchFolderURL.appendingPathComponent("key")
        let identityFileURL = scratchFolderURL.appendingPathComponent("secure-identity.p12")
        let trackerBytes = Data("export const tracker = 1".utf8)
        let trackerFile = PhoneDeckHandTrackingFile(name: "tracker.mjs", sourceURL: URL(string: "https://example.invalid/tracker.mjs")!,
                                                    sha256: PhoneDeckHandTrackingFiles.sha256(of: trackerBytes), contentType: "text/javascript")
        let emptyLogRoots = AgentLogRoots(claudeProjects: scratchFolderURL.appendingPathComponent("no-claude"), codexSessions: scratchFolderURL.appendingPathComponent("no-codex"))
        let plugin = PhoneDeckPlugin(
            defaults: defaults, keyFileURL: keyFileURL,
            makeAgentSessionWatcher: { AgentSessionWatcher(roots: emptyLogRoots, watchedInterval: 0.1) },
            makeServer: { PhoneDeckServer(preferredPort: 0) },
            macIsLocked: { false },
            makeSecureServer: {
                guard let secureIdentity = PhoneDeckSecureIdentity.loadOrCreate(at: identityFileURL) else { return nil }
                return PhoneDeckServer(preferredPort: 0, secureIdentity: secureIdentity)
            },
            handTrackingFiles: PhoneDeckHandTrackingFiles(folderURL: scratchFolderURL.appendingPathComponent("tracker"), files: [trackerFile]) { _ in trackerBytes })
        let host = RecordingPhoneDeckButtonHost()
        plugin.attach(to: host)
        defer { plugin.setEnabled(false) }
        await waitUntil { plugin.listeningPort != nil }
        let phoneKey = PhoneDeckKey.loadOrCreate(at: keyFileURL)
        let phone = URLSession(configuration: .ephemeral, delegate: AcceptingTheDecksOwnCertificate(), delegateQueue: nil)
        func post(_ address: String) async throws -> Int? {
            var request = URLRequest(url: URL(string: address)!)
            request.httpMethod = "POST"
            return ((try await phone.data(for: request)).1 as? HTTPURLResponse)?.statusCode
        }

        // Off: no encrypted listener, no certificate, and a gesture is not known.
        #expect(plugin.secureListeningPort == nil)
        #expect(!FileManager.default.fileExists(atPath: identityFileURL.path))
        #expect(try await post("http://127.0.0.1:\(plugin.listeningPort ?? 0)/api/gesture?k=\(phoneKey)&gesture=swipeLeft") == 404)

        plugin.setHandGesturesOn(true)
        await waitUntil { plugin.secureListeningPort != nil && plugin.handTrackerState == .ready }
        let securePort = try #require(plugin.secureListeningPort)
        #expect((try FileManager.default.attributesOfItem(atPath: identityFileURL.path)[.posixPermissions] as? Int) == 0o600)
        #expect(plugin.addresses.allSatisfy { $0.hasPrefix("https://") && $0.hasSuffix(":\(securePort)") })

        // The phone is told where the camera is allowed and that the tracker is there, and is served it.
        let (streamBytes, _) = try await phone.bytes(from: URL(string: "https://127.0.0.1:\(securePort)/events?k=\(phoneKey)")!)
        var streamLines = streamBytes.lines.makeAsyncIterator()
        var handsObject: [String: Any]?
        while handsObject == nil, let line = try await streamLines.next() {
            guard line.hasPrefix("data: "), let snapshot = try JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any] else { continue }
            handsObject = snapshot["hands"] as? [String: Any]
        }
        #expect(handsObject?["securePort"] as? Int == Int(securePort))
        #expect(handsObject?["ready"] as? Bool == true)
        let (servedTrackerBytes, trackerResponse) = try await phone.data(from: URL(string: "https://127.0.0.1:\(securePort)/hands/tracker.mjs")!)
        #expect(servedTrackerBytes == trackerBytes)
        #expect((trackerResponse as? HTTPURLResponse)?.value(forHTTPHeaderField: "Cache-Control")?.contains("immutable") == true)

        #expect(try await post("https://127.0.0.1:\(securePort)/api/gesture?k=\(phoneKey)&gesture=swipeLeft") == 200)
        #expect(host.keyCombinationsPosted.map(\.keyCode) == [124])
        #expect(try await post("https://127.0.0.1:\(securePort)/api/gesture?k=wrong&gesture=swipeLeft") == 401)
        #expect(try await post("https://127.0.0.1:\(securePort)/api/gesture?k=\(phoneKey)&gesture=wave") == 404)
        plugin.handGestureBindings.setAction(withID: nil, for: .swipeAway)
        #expect(try await post("https://127.0.0.1:\(securePort)/api/gesture?k=\(phoneKey)&gesture=swipeAway") == 200)
        #expect(host.keyCombinationsPosted.count == 1)

        plugin.setHandGesturesOn(false)
        #expect(plugin.secureListeningPort == nil)
        #expect(plugin.addresses.allSatisfy { $0.hasPrefix("http://") })
    }
}
