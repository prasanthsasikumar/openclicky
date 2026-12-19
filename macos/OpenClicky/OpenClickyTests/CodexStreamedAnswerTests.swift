//
//  CodexStreamedAnswerTests.swift
//  OpenClickyTests
//
//  A drawing on a ChatGPT plan arrives in pieces (issue #86): the conversation with
//  `codex app-server`, what is switched off from the person's own config, and falling back to
//  `codex exec` when the streamed way gives nothing. A scripted app-server, no Codex; one test
//  runs the real one when TEST_RUNNER_OPENCLICKY_LIVE_CODEX=1 is set.
//

import Foundation
import Testing
@testable import OpenClicky

/// An app-server that answers each request with the lines scripted for its method.
private final class ScriptedAppServer: CodexAppServerLaunching, @unchecked Sendable {
    private let lock = NSLock()
    private var received: [[String: Any]] = []
    private var launchArguments: [[String]] = []
    private var closedCount = 0
    private let replies: [String: [String]]
    private let failsToLaunch: Bool

    /// `replies`: for a method we send, the lines the server says next. `{id}` is the request's id.
    init(replies: [String: [String]] = [:], failsToLaunch: Bool = false) {
        self.replies = replies
        self.failsToLaunch = failsToLaunch
    }

    var messages: [[String: Any]] { lock.withLock { received } }
    var arguments: [[String]] { lock.withLock { launchArguments } }
    var timesClosed: Int { lock.withLock { closedCount } }
    func sent(_ method: String) -> [String: Any]? { messages.first { $0["method"] as? String == method } }

    func launch(executablePath: String, arguments: [String], workingDirectory: URL, environment: [String: String]) throws -> CodexAppServerLink {
        lock.withLock { launchArguments.append(arguments) }
        if failsToLaunch { throw CocoaError(.fileNoSuchFile) }
        let (lines, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        return CodexAppServerLink(
            send: { [self] line in
                guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
                lock.withLock { received.append(message) }
                guard let method = message["method"] as? String else { return }
                let id = (message["id"] as? NSNumber).map { "\($0)" } ?? "0"
                for reply in replies[method] ?? [] {
                    if reply == "<end>" { continuation.finish() } else { continuation.yield(reply.replacingOccurrences(of: "{id}", with: id)) }
                }
            },
            lines: lines,
            close: { [self] in lock.withLock { closedCount += 1 }; continuation.finish() })
    }

    static let handshake: [String: [String]] = [
        "initialize": [#"{"id":{id},"result":{"userAgent":"codex"}}"#],
        "thread/start": [#"{"method":"thread/started","params":{}}"#, #"{"id":{id},"result":{"thread":{"id":"th_1"}}}"#],
    ]

    static func answering(_ turnLines: [String]) -> ScriptedAppServer {
        var replies = handshake
        replies["turn/start"] = [#"{"id":{id},"result":{"turn":{"id":"tu_1"}}}"#] + turnLines
        return ScriptedAppServer(replies: replies)
    }
}

/// `codex exec`, answering through its last-message file.
private final class ExecRunner: PlanCLIProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var runCount = 0
    let answer: String
    init(answer: String) { self.answer = answer }
    var runs: Int { lock.withLock { runCount } }

    func run(executablePath: String, arguments: [String], standardInput: Data?, workingDirectory: URL, environment: [String: String],
             timeoutSeconds: TimeInterval, onStandardOutputChunk: (@Sendable (Data) -> Void)?) async throws -> PlanCLIProcessOutput {
        lock.withLock { runCount += 1 }
        try answer.write(to: workingDirectory.appendingPathComponent(CodexAnswerProvider.outputFileName), atomically: true, encoding: .utf8)
        return PlanCLIProcessOutput(exitStatus: 0, standardOutput: Data(), standardError: Data(), timedOut: false)
    }
}

private final class Pieces: @unchecked Sendable {
    private let lock = NSLock()
    private var collected: [(text: String, at: Date)] = []
    var texts: [String] { lock.withLock { collected.map(\.text) } }
    var times: [Date] { lock.withLock { collected.map(\.at) } }
    func add(_ piece: String) { lock.withLock { collected.append((piece, Date())) } }
}

private func drawing(tools: [AnswerRequest.Tool] = [], purpose: AnswerPurpose = .drawing) -> AnswerRequest {
    AnswerRequest(images: [AnswerRequest.Image(data: Data([1, 2, 3]), label: "display 1", mediaType: "image/png")],
                  systemPrompt: "you draw.", history: [], userPrompt: "draw a jet engine", tools: tools, purpose: purpose)
}

private func delta(_ text: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: ["method": "item/agentMessage/delta", "params": ["delta": text, "itemId": "i", "threadId": "th_1", "turnId": "tu_1"]])
    return String(decoding: data, as: UTF8.self)
}
private let turnCompleted = #"{"method":"turn/completed","params":{"turn":{"id":"tu_1","status":"completed"}}}"#

struct CodexStreamedAnswerTests {
    @Test func aDrawingArrivesInPiecesAndNeverRunsExec() async throws {
        let server = ScriptedAppServer.answering([delta("step(1); "), delta("say(\"hi\")\n"), delta("card(1, 2, 3, 4)"), turnCompleted])
        let exec = ExecRunner(answer: "from exec")
        let provider = CodexAnswerProvider(executablePath: "/fake/codex", model: "gpt-5.5", processRunner: exec,
                                           appServerLauncher: server, mcpServerNames: { ["github", "\"my.server\""] })
        let pieces = Pieces()
        let result = try await provider.answer(drawing()) { pieces.add($0) }

        #expect(pieces.texts == ["step(1); ", "say(\"hi\")\n", "card(1, 2, 3, 4)"])
        #expect(result.text == "step(1); say(\"hi\")\ncard(1, 2, 3, 4)")
        #expect(exec.runs == 0)
        #expect(server.timesClosed >= 1)

        // The person's own tool servers and notify command are off, and so are the agent's features.
        let arguments = try #require(server.arguments.first)
        #expect(arguments.first == "app-server")
        #expect(arguments.contains("mcp_servers.github.enabled=false"))
        #expect(arguments.contains("mcp_servers.\"my.server\".enabled=false"))
        #expect(arguments.contains("notify=[]"))
        for feature in CodexAnswerProvider.disabledFeatures {
            #expect(zip(arguments, arguments.dropFirst()).contains { $0 == "--disable" && $1 == feature })
        }

        // The conversation: read-only, on the ChatGPT sign-in, the system prompt in place of Codex's own.
        let threadStart = try #require(server.sent("thread/start")?["params"] as? [String: Any])
        #expect(threadStart["sandbox"] as? String == "read-only")
        #expect(threadStart["approvalPolicy"] as? String == "never")
        #expect(threadStart["ephemeral"] as? Bool == true)
        #expect(threadStart["modelProvider"] as? String == "openai")
        #expect(threadStart["baseInstructions"] as? String == "you draw.")
        #expect(threadStart["model"] as? String == "gpt-5.5")
        let turnStart = try #require(server.sent("turn/start")?["params"] as? [String: Any])
        #expect(turnStart["threadId"] as? String == "th_1")
        let input = try #require(turnStart["input"] as? [[String: Any]])
        #expect(input.first?["type"] as? String == "text")
        #expect((input.first?["text"] as? String)?.contains("draw a jet engine") == true)
        #expect(input.last?["type"] as? String == "localImage")
        #expect((input.last?["path"] as? String)?.hasSuffix("image-1.png") == true)
        #expect(server.sent("initialized") != nil)
    }

    @Test func onlyADrawingWithoutToolsIsStreamed() async throws {
        let tool = AnswerRequest.Tool(name: "open_app", description: "opens", inputSchemaJSON: Data("{}".utf8))
        #expect(CodexAnswerProvider.streams(drawing()))
        #expect(!CodexAnswerProvider.streams(drawing(purpose: .answer)))
        #expect(!CodexAnswerProvider.streams(drawing(tools: [tool])))

        let server = ScriptedAppServer.answering([delta("x"), turnCompleted])
        let exec = ExecRunner(answer: "a spoken answer")
        let provider = CodexAnswerProvider(executablePath: "/fake/codex", processRunner: exec, appServerLauncher: server, mcpServerNames: { [] })
        let result = try await provider.answer(drawing(purpose: .answer)) { _ in }
        #expect(result.text == "a spoken answer")
        #expect(server.arguments.isEmpty)
    }

    @Test func whenTheStreamedWayGivesNothingTheOldWayIsAsked() async throws {
        let failures: [ScriptedAppServer] = [
            ScriptedAppServer(failsToLaunch: true),
            // An older Codex without the app-server: it ends without a word.
            ScriptedAppServer(replies: ["initialize": ["<end>"]]),
            ScriptedAppServer(replies: ["initialize": [#"{"id":{id},"error":{"code":-32600,"message":"unknown method"}}"#]]),
            ScriptedAppServer.answering([#"{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"boom"}}}}"#]),
        ]
        for server in failures {
            let exec = ExecRunner(answer: "step(1)")
            let provider = CodexAnswerProvider(executablePath: "/fake/codex", processRunner: exec, appServerLauncher: server, mcpServerNames: { [] })
            let pieces = Pieces()
            let result = try await provider.answer(drawing()) { pieces.add($0) }
            #expect(result.text == "step(1)")
            #expect(exec.runs == 1)
            #expect(pieces.texts == ["step(1)"])
        }
    }

    @Test func aFailureAfterTextHasArrivedIsNotAskedAgain() async {
        let server = ScriptedAppServer.answering([delta("step(1); "), #"{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"You've hit your usage limit"}}}}"#])
        let exec = ExecRunner(answer: "second copy")
        let provider = CodexAnswerProvider(executablePath: "/fake/codex", processRunner: exec, appServerLauncher: server, mcpServerNames: { [] })
        await #expect(throws: AnswerProviderError(source: .codexPlan, status: 0, message: "Your ChatGPT plan has hit its Codex usage limit for now.")) {
            try await provider.answer(drawing()) { _ in }
        }
        #expect(exec.runs == 0)
    }

    @Test func aServerThatGoesQuietIsStoppedAtTheTimeLimitAndNotAskedAgain() async {
        // The handshake completes and then nothing more is ever said.
        var replies = ScriptedAppServer.handshake
        replies["turn/start"] = [#"{"id":{id},"result":{"turn":{"id":"tu_1"}}}"#]
        let server = ScriptedAppServer(replies: replies)
        let exec = ExecRunner(answer: "late")
        let provider = CodexAnswerProvider(executablePath: "/fake/codex", processRunner: exec, timeoutSeconds: 0.3,
                                           appServerLauncher: server, mcpServerNames: { [] })
        await #expect(throws: AnswerProviderError(source: .codexPlan, status: 0, message: "Codex took longer than 0 seconds to answer.")) {
            try await provider.answer(drawing()) { _ in }
        }
        #expect(exec.runs == 0)
        #expect(server.timesClosed >= 1)
    }

    @Test func aRequestFromTheServerIsRefusedAndAnAnswerWithoutPiecesIsHandedOverWhole() async throws {
        let server = ScriptedAppServer.answering([
            #"{"id":77,"method":"item/commandExecution/requestApproval","params":{"command":"ls"}}"#,
            #"{"method":"item/completed","params":{"item":{"type":"agentMessage","text":"card(1, 2, 3, 4)"}}}"#,
            turnCompleted,
        ])
        let provider = CodexAnswerProvider(executablePath: "/fake/codex", processRunner: ExecRunner(answer: "x"), appServerLauncher: server, mcpServerNames: { [] })
        let pieces = Pieces()
        let result = try await provider.answer(drawing()) { pieces.add($0) }
        #expect(result.text == "card(1, 2, 3, 4)")
        #expect(pieces.texts == ["card(1, 2, 3, 4)"])
        let refusal = try #require(server.messages.first { ($0["id"] as? NSNumber)?.intValue == 77 })
        #expect(refusal["error"] != nil)
        #expect(refusal["result"] == nil)
    }

    @Test func theServersNamedInACodexConfigAreFound() {
        let config = """
        notify = ["say", "done"]
        [features]
        hooks = true
        [mcp_servers.github]
        command = "npx"
        [mcp_servers.github.env]
        TOKEN = "x"
        [mcp_servers."my.server"]
        url = "https://example.com"
          [mcp_servers.spaced_one]
        [plugins.something]
        mcp_servers.fake = 1
        """
        #expect(CodexStreamedAnswer.mcpServerNames(inConfigTOML: config) == ["github", "\"my.server\"", "spaced_one"])
        #expect(CodexStreamedAnswer.mcpServerNames(inConfigTOML: "[mcp_servers]\nalpha = { command = \"a\" }\n# beta = 1\ngamma = { url = \"g\" }\n[other]\nx = 1") == ["alpha", "gamma"])
        #expect(CodexStreamedAnswer.mcpServerNames(inConfigTOML: "").isEmpty)
        #expect(CodexStreamedAnswer.mcpServerNamesInUserConfig(homeDirectory: "/nowhere/at/all").isEmpty)
    }

    /// The real Codex on this Mac, on the person's ChatGPT plan: `TEST_RUNNER_OPENCLICKY_LIVE_CODEX=1 xcodebuild test …`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCLICKY_LIVE_CODEX"] == "1"))
    func liveADrawingStartsArrivingLongBeforeItEnds() async throws {
        let path = try #require(await PlanCLIs.codexPath())
        let provider = CodexAnswerProvider(executablePath: path)
        let request = AnswerRequest(images: [], systemPrompt: "Reply with one ```js block of about forty short lines, each a comment naming a part of a jet engine.",
                                    history: [], userPrompt: "go", tools: [], purpose: .drawing)
        let pieces = Pieces(), started = Date()
        let result = try await provider.answer(request) { pieces.add($0) }
        let first = try #require(pieces.times.first).timeIntervalSince(started), total = Date().timeIntervalSince(started)
        print("live codex: \(pieces.texts.count) pieces, first at \(String(format: "%.1f", first)) s, done at \(String(format: "%.1f", total)) s, \(result.text.count) chars")
        #expect(pieces.texts.count > 5)
        #expect(pieces.texts.joined() == result.text)
        #expect(first < total * 0.7)
    }
}
