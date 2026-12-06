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
        AgentSession(id: "/logs/\(file ?? project)-0123456789abcdef.jsonl", agent: .claudeCode, project: project, title: nil, activity: activity, lastEventAt: now.addingTimeInterval(-secondsAgo))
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

    @Test func onesThatMayNeedThePersonComeFirstThenWorkingThenDone() {
        let rows = PhoneDeckSnapshot.rows(from: [
            session("done-one", .idle, secondsAgo: 10),
            session("working-old", .thinking, secondsAgo: 60),
            session("waiting-one", .tool(name: "Bash", detail: nil), secondsAgo: 90),
            session("working-new", .thinking, secondsAgo: 2),
        ], now: now)
        #expect(rows.map(\.project) == ["waiting-one", "working-new", "working-old", "done-one"])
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
            pressDictationButton: { surroundings.dictationButtonPresses += 1; return surroundings.dictationButtonResult })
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

    private func makePlugin(switchedOn: Bool) -> PhoneDeckPlugin {
        let defaults = UserDefaults(suiteName: scratchSuiteName)!
        defaults.removePersistentDomain(forName: scratchSuiteName)
        if switchedOn { defaults.set(true, forKey: PhoneDeckPlugin.enabledKey) }
        let emptyLogRoots = emptyLogRoots
        return PhoneDeckPlugin(
            defaults: defaults, keyFileURL: keyFileURL,
            makeAgentSessionWatcher: { AgentSessionWatcher(roots: emptyLogRoots) },
            // Port 0: the system picks a free one, so a test never meets the installed app's.
            makeServer: { PhoneDeckServer(preferredPort: 0) },
            macIsLocked: { false })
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
        #expect(items.filter { $0.isRelevant() }.map(\.id) == ["phoneDeck.enabled", "island.openPhoneDeck", "phoneDeck.open", "phoneDeck.pairing", "phoneDeck.forget"])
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
