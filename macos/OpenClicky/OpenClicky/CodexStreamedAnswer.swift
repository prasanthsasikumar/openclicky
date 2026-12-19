//
//  CodexStreamedAnswer.swift
//  OpenClicky
//
//  A Codex answer that arrives while it is being written (issue #86). `codex exec` hands over the
//  whole answer at the end, so a drawing on a ChatGPT plan showed nothing until the last line of
//  its program was written. `codex app-server` speaks JSON-RPC over stdio, one JSON object a line,
//  and sends each piece of the answer as an `item/agentMessage/delta` notification:
//
//    → initialize, ← its result, → initialized
//    → thread/start {ephemeral, sandbox: read-only, approvalPolicy: never, baseInstructions, …}
//    ← its result (the thread's id)
//    → turn/start {threadId, input: [text, localImage…]}
//    ← item/agentMessage/delta … ← turn/completed
//
//  Measured on codex-cli 0.152.1 (2026-12-13) with the drawing prompt and "draw a jet engine":
//  the first piece at 4.3 s, the last at 23.6 s; `codex exec` gave nothing until about 24 s.
//
//  What `codex exec --ignore-user-config` did for free has to be done by hand here, because the
//  app-server has no such flag and reads the person's ~/.codex/config.toml:
//    - every MCP server named there is switched off for this run (`mcp_servers.<name>.enabled=false`),
//      so an answer can never call the person's own tools;
//    - `notify=[]`, so their notify command does not run after each answer;
//    - the same features are disabled as for `exec`, the sandbox is read-only, and any request
//      the server makes of us (an approval) is declined.
//  Only drawings take this path (CodexAnswerProvider): everything else stays on `exec`, which is
//  the better-fenced of the two.
//

import Foundation

/// A running `codex app-server`: lines written to its stdin, lines read from its stdout.
nonisolated struct CodexAppServerLink: Sendable {
    let send: @Sendable (String) throws -> Void
    let lines: AsyncThrowingStream<String, Error>
    let close: @Sendable () -> Void
}

/// Starts the app-server. Injected so tests script the conversation without Codex.
nonisolated protocol CodexAppServerLaunching: Sendable {
    func launch(executablePath: String, arguments: [String], workingDirectory: URL, environment: [String: String]) throws -> CodexAppServerLink
}

/// The real thing: a child process with pipes, its stdout cut into lines as it arrives.
nonisolated struct CodexAppServerProcessLauncher: CodexAppServerLaunching {
    func launch(executablePath: String, arguments: [String], workingDirectory: URL, environment: [String: String]) throws -> CodexAppServerLink {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let lineBuffer = LineBuffer()
        let (lines, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                for line in lineBuffer.finish() { continuation.yield(line) }
                continuation.finish()
                return
            }
            for line in lineBuffer.append(data) { continuation.yield(line) }
        }
        try process.run()
        let writer = input.fileHandleForWriting
        return CodexAppServerLink(
            send: { line in try writer.write(contentsOf: Data((line + "\n").utf8)) },
            lines: lines,
            close: {
                output.fileHandleForReading.readabilityHandler = nil
                try? writer.close()
                if process.isRunning { process.terminate() }
                continuation.finish()
            })
    }

    /// Bytes in, whole lines out. Used from the pipe's one reading queue; locked for the last flush.
    private final class LineBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var pending = Data()

        func append(_ data: Data) -> [String] {
            lock.withLock {
                pending.append(data)
                var lines: [String] = []
                while let newline = pending.firstIndex(of: 0x0A) {
                    lines.append(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                    pending.removeSubrange(pending.startIndex...newline)
                }
                return lines
            }
        }

        func finish() -> [String] {
            lock.withLock {
                defer { pending.removeAll() }
                return pending.isEmpty ? [] : [String(decoding: pending, as: UTF8.self)]
            }
        }
    }
}

nonisolated enum CodexStreamedAnswer {
    /// Why the streamed way did not work. `beforeAnyText` says nothing was handed on yet, so the
    /// provider can still ask the old way.
    struct Failure: Error, Equatable {
        let message: String
        let beforeAnyText: Bool
    }

    // MARK: the command line

    /// `codex app-server …`: the features an answer has no use for off, and from the person's own
    /// config their notify command and every MCP server.
    static func commandLineArguments(mcpServerNames: [String]) -> [String] {
        var arguments = ["app-server"]
        for featureName in CodexAnswerProvider.disabledFeatures {
            arguments += ["--disable", featureName]
        }
        arguments += [
            "-c", "web_search=\"disabled\"",
            "-c", "model_reasoning_effort=\"low\"",
            "-c", "notify=[]",
        ]
        for serverName in mcpServerNames {
            arguments += ["-c", "mcp_servers.\(serverName).enabled=false"]
        }
        return arguments
    }

    /// The MCP servers a Codex config names: the first part of each `[mcp_servers.<name>…]` table
    /// header, as it is written (a quoted name keeps its quotes, which is how `-c` wants it), and
    /// the keys of an inline `[mcp_servers]` table. Each once, in the file's order.
    static func mcpServerNames(inConfigTOML configText: String) -> [String] {
        var names: [String] = []
        func note(_ name: String) { if !name.isEmpty && !names.contains(name) { names.append(name) } }
        var insideServersTable = false
        for rawLine in configText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                insideServersTable = line == "[mcp_servers]"
                let header = line.drop(while: { $0 == "[" })
                guard header.hasPrefix("mcp_servers.") else { continue }
                note(firstKey(of: header.dropFirst("mcp_servers.".count)))
            } else if insideServersTable, !line.hasPrefix("#"), line.contains("=") {
                note(firstKey(of: Substring(line)))
            }
        }
        return names
    }

    /// The first key of a dotted TOML path: bare (`name`) or quoted (`"a.b"`, `'a.b'`).
    private static func firstKey(of path: Substring) -> String {
        guard let first = path.first else { return "" }
        if first == "\"" || first == "'" {
            guard let closing = path.dropFirst().firstIndex(of: first) else { return "" }
            return String(path[path.startIndex...closing])
        }
        return String(path.prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }))
    }

    /// The names in the person's own config (`~/.codex/config.toml`); none when there is no file.
    static func mcpServerNamesInUserConfig(homeDirectory: String = NSHomeDirectory()) -> [String] {
        let configPath = (homeDirectory as NSString).appendingPathComponent(".codex/config.toml")
        guard let configText = try? String(contentsOfFile: configPath, encoding: .utf8) else { return [] }
        return mcpServerNames(inConfigTOML: configText)
    }

    // MARK: the messages

    static func line(id: Int?, method: String, params: [String: Any]?) -> String {
        var message: [String: Any] = ["method": method]
        if let id { message["id"] = id }
        if let params { message["params"] = params }
        let data = (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func threadStartParams(systemPrompt: String, model: String?, workingDirectoryPath: String) -> [String: Any] {
        var params: [String: Any] = [
            "ephemeral": true,
            "sandbox": "read-only",
            "approvalPolicy": "never",
            "cwd": workingDirectoryPath,
            // The ChatGPT sign-in, whatever provider the person's config makes the default.
            "modelProvider": "openai",
        ]
        // Replaces Codex's own coding-agent prompt, as `model_instructions_file` does for `exec`.
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { params["baseInstructions"] = systemPrompt }
        if let model = model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty { params["model"] = model }
        return params
    }

    static func turnStartParams(threadId: String, promptText: String, imageFilePaths: [String]) -> [String: Any] {
        var input: [[String: Any]] = [["type": "text", "text": promptText]]
        for imageFilePath in imageFilePaths { input.append(["type": "localImage", "path": imageFilePath]) }
        return ["threadId": threadId, "input": input]
    }

    // MARK: the conversation

    /// Runs one turn over `link` and hands back the whole answer; `onTextChunk` gets each piece as
    /// it arrives. Throws `Failure` (or CancellationError). The caller closes the link.
    static func run(link: CodexAppServerLink, systemPrompt: String, promptText: String, imageFilePaths: [String],
                    model: String?, workingDirectoryPath: String,
                    onTextChunk: @escaping @Sendable (String) -> Void) async throws -> String {
        var answerSoFar = ""
        var completedMessage: String?
        var threadId: String?
        func failure(_ message: String) -> Failure { Failure(message: message, beforeAnyText: answerSoFar.isEmpty) }

        do {
            try link.send(line(id: 1, method: "initialize", params: [
                "clientInfo": ["name": "openclicky", "title": "OpenClicky", "version": "1"],
                "capabilities": ["experimentalApi": true],
            ]))
            for try await rawLine in link.lines {
                try Task.checkCancellation()
                guard let message = (try? JSONSerialization.jsonObject(with: Data(rawLine.utf8))) as? [String: Any] else { continue }
                let method = message["method"] as? String
                let params = message["params"] as? [String: Any] ?? [:]

                // An answer to one of our three requests.
                if method == nil, let id = (message["id"] as? NSNumber)?.intValue {
                    if let error = message["error"] as? [String: Any] {
                        throw failure(CodexAnswerProvider.humanSentence(forFailureText: error["message"] as? String ?? ""))
                    }
                    let result = message["result"] as? [String: Any] ?? [:]
                    switch id {
                    case 1:
                        try link.send(line(id: nil, method: "initialized", params: nil))
                        try link.send(line(id: 2, method: "thread/start", params: threadStartParams(
                            systemPrompt: systemPrompt, model: model, workingDirectoryPath: workingDirectoryPath)))
                    case 2:
                        guard let started = (result["thread"] as? [String: Any])?["id"] as? String else {
                            throw failure("Codex didn't start a conversation.")
                        }
                        threadId = started
                        try link.send(line(id: 3, method: "turn/start", params: turnStartParams(
                            threadId: started, promptText: promptText, imageFilePaths: imageFilePaths)))
                    default:
                        break
                    }
                    continue
                }

                // The server asking us for something (an approval): never, in an answer.
                if let method, let requestId = message["id"] {
                    let refusal: [String: Any] = ["id": requestId, "error": ["code": -32601, "message": "OpenClicky answers only: \(method) is refused"]]
                    if let data = try? JSONSerialization.data(withJSONObject: refusal) { try link.send(String(decoding: data, as: UTF8.self)) }
                    continue
                }

                switch method {
                case "item/agentMessage/delta":
                    guard let delta = params["delta"] as? String, !delta.isEmpty else { break }
                    answerSoFar += delta
                    onTextChunk(delta)
                case "item/completed":
                    if let item = params["item"] as? [String: Any], item["type"] as? String == "agentMessage",
                       let text = item["text"] as? String, !text.isEmpty {
                        completedMessage = text
                    }
                case "error":
                    let error = params["error"] as? [String: Any] ?? params
                    // A failure Codex will retry by itself is not the end.
                    if params["willRetry"] as? Bool == true { break }
                    throw failure(CodexAnswerProvider.humanSentence(forFailureText: error["message"] as? String ?? ""))
                case "turn/completed":
                    let turn = params["turn"] as? [String: Any] ?? [:]
                    if turn["status"] as? String == "failed" {
                        let error = turn["error"] as? [String: Any] ?? [:]
                        throw failure(CodexAnswerProvider.humanSentence(forFailureText: error["message"] as? String ?? ""))
                    }
                    // The pieces are the answer. A reply that came with no pieces at all (an older
                    // Codex) is handed over whole.
                    if answerSoFar.isEmpty, let completedMessage {
                        answerSoFar = completedMessage
                        onTextChunk(completedMessage)
                    }
                    guard !answerSoFar.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw failure("Codex finished without an answer.")
                    }
                    return answerSoFar
                default:
                    break
                }
            }
        } catch let known as Failure {
            throw known
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw failure("Codex stopped before it finished.")
        }
        try Task.checkCancellation()
        _ = threadId
        throw failure("Codex stopped before it finished.")
    }
}
