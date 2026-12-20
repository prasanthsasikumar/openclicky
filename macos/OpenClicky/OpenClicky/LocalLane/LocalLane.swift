//
//  LocalLane.swift
//  OpenClicky
//
//  The local fast lane's ladder (design: docs/superpowers/specs/2026-12-20-local-fast-lane-design.md):
//  the plain-code matcher on every Mac, then Apple's model through the existing local ask rung only
//  on a miss whose words look like a command and only on a Mac that has the model, then the cloud.
//  A screen request ("click accept all", "the first link") is found on screen here when a pointer is
//  given (part 3, the ⌃⌥ lane); without one, or when unsure, it goes to the cloud.
//

import Foundation

struct LocalLane {
    let matcher: LocalCommandMatcher
    /// nil on Macs without Apple's model: the matcher alone.
    let rung: LocalAskRung?
    var log: @Sendable (String) -> Void = { AppLog.append($0) }
    /// Local pointing (part 3); nil on fast voice, where screen requests go to the cloud.
    var pointer: LocalPointer?

    static let chitChatReplies: [String: String] = ["thanks": "You're welcome.", "goodbye": "Bye for now."]

    /// Tier 1 always; tier 2 only on a matcher miss whose text passes `LocalAskRung.gate` and when
    /// `rung` exists.
    func decide(transcript: String, replyLanguageCode: String, writingTarget: WritingTarget?, budgetSeconds: TimeInterval) async -> LocalAskDecision {
        // The vocabulary and the model's instructions are English.
        guard replyLanguageCode == "en" else {
            log("local lane: cloud (not english)")
            return .cloud(reason: "not english")
        }
        let startedAt = Date()
        let match = matcher.match(transcript)
        let milliseconds = Int(Date().timeIntervalSince(startedAt) * 1000)
        switch match {
        case .hit(let toolName, let arguments):
            log("local lane: matcher \(toolName) in \(milliseconds) ms")
            return .quickAction(toolName: toolName, arguments: arguments)
        case .chitChat(let kind):
            log("local lane: matcher chit-chat in \(milliseconds) ms")
            return .chitChat(reply: Self.chitChatReplies[kind] ?? Self.chitChatReplies["thanks"] ?? "")
        case .screen(let request):
            log("local lane: matcher screen in \(milliseconds) ms")
            guard let pointer else {
                log("local lane: cloud (needs the screen)")
                return .cloud(reason: "needs the screen")
            }
            let pointStartedAt = Date()
            let result = await pointer.locate(request)
            let pointMilliseconds = Int(Date().timeIntervalSince(pointStartedAt) * 1000)
            switch result {
            case .found(let caption, let via):
                // The caption is on-screen text, product of the person's own screen: kept short.
                log("local lane: pointer \(via) found \"\(caption.text.prefix(40))\" in \(pointMilliseconds) ms")
                return .point(caption, intent: request.intent, via: via)
            case .unsure(let reason):
                log("local lane: pointer unsure (\(reason)) in \(pointMilliseconds) ms, cloud")
                return .cloud(reason: "needs the screen: \(reason)")
            }
        case .miss(let reason):
            log("local lane: matcher miss (\(reason)) in \(milliseconds) ms")
        }

        guard let rung else {
            log("local lane: cloud (no on-device model)")
            return .cloud(reason: "no on-device model")
        }
        guard case .tryModel = LocalAskRung.gate(transcript: transcript, replyLanguageCode: replyLanguageCode) else {
            log("local lane: cloud (not a command)")
            return .cloud(reason: "not a command")
        }
        log("local lane: model asked")
        return await rung.decide(transcript: transcript, writingTarget: writingTarget, budgetSeconds: budgetSeconds)
    }

    /// True when the matcher alone settles it (a hit or chit-chat), so the caller skips the pause.
    func matchesInstantly(_ transcript: String) -> Bool {
        switch matcher.match(transcript) {
        case .hit, .chitChat: return true
        // The pointer answers within its budget, so a screen request skips the pause too.
        case .screen: return pointer != nil
        case .miss: return false
        }
    }
}
