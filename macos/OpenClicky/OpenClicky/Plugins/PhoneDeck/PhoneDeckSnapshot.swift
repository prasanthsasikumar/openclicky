//
//  PhoneDeckSnapshot.swift
//  OpenClicky
//
//  What the phone draws, as one small JSON object sent whenever it changes: a line per coding
//  agent (from the Coding agents watcher's reading of the session logs) and where a dictation
//  take is. Pure: sessions, the take's state and the clock go in, bytes come out.
//

import Foundation

/// Where a dictation take is, in the three words the phone's button knows.
enum PhoneDeckDictationState: String, Equatable {
    case idle
    case listening
    /// The words are being written; the button waits.
    case finishing
}

struct PhoneDeckAgentRow: Equatable {
    enum State: String {
        case working
        /// Sat on one step long enough that it may be waiting for the person. A guess, as in
        /// `AgentSessionNotifier`: a permission prompt writes nothing to the session's log.
        case waiting
        case done
    }

    let id: String
    let project: String
    let state: State
    /// A few words: "editing Hero.swift", "may need you", or for a finished session the question
    /// it closed with.
    let line: String
    let since: Date
    /// Finished, and the person has not looked at it since: its terminal has not been in front
    /// and its row has not been tapped.
    var isUnseen = false
}

/// What the phone needs to know to watch for hand gestures.
struct PhoneDeckHandGesturesStatus: Equatable {
    /// The hand tracker's files are on the Mac and can be served.
    var trackerIsReady: Bool
    /// The port of the encrypted listener, where the page can be given the camera.
    var securePort: UInt16?
    /// Why it is not ready, in words for the phone; empty when there is nothing to say.
    var note: String
}

enum PhoneDeckSnapshot {
    /// The most rows sent; the phone shows as many as fit whole.
    static let mostRows = 8
    /// How long a session that may be waiting, or a finished one already looked at, stays listed.
    static let staysListedSeconds: TimeInterval = AgentSession.recentWindow
    /// The longest closing line sent; the phone gives it two lines.
    static let closingLineLength = 140

    /// The name the phone knows a session by: the end of its log's file name.
    static func rowID(for session: AgentSession) -> String {
        String(URL(fileURLWithPath: session.id).deletingPathExtension().lastPathComponent.suffix(12))
    }

    /// One row per session worth a glance: ones that may be waiting, finished ones not looked at
    /// yet (`seenAt` says when each row was last looked at), working ones, and ones that finished
    /// a short while ago. A session that simply went quiet mid-step without being a tool request
    /// is left out: nothing true can be said about it in a few words.
    static func rows(from sessions: [AgentSession], now: Date, seenAt: [String: Date] = [:]) -> [PhoneDeckAgentRow] {
        var rows: [PhoneDeckAgentRow] = []
        for session in sessions {
            let secondsSinceLastEvent = now.timeIntervalSince(session.lastEventAt)
            let rowID = rowID(for: session)
            if session.activity == .idle {
                let isUnseen = (seenAt[rowID] ?? .distantPast) < session.lastEventAt
                guard isUnseen || secondsSinceLastEvent < staysListedSeconds else { continue }
                rows.append(PhoneDeckAgentRow(id: rowID, project: session.project, state: .done, line: closingLine(from: session.closingText) ?? "finished",
                                              since: session.lastEventAt, isUnseen: isUnseen))
            } else if case .tool = session.activity, secondsSinceLastEvent >= AgentSessionNotifier.stalledAfterSeconds {
                guard secondsSinceLastEvent < staysListedSeconds else { continue }
                rows.append(PhoneDeckAgentRow(id: rowID, project: session.project, state: .waiting, line: "may need you", since: session.lastEventAt))
            } else if session.isLive(now: now) {
                // Between a prompt or a tool's result and the model's next words, it is thinking.
                let line = session.activity == .waiting ? "thinking" : session.activity.line
                rows.append(PhoneDeckAgentRow(id: rowID, project: session.project, state: .working, line: line, since: session.lastEventAt))
            }
        }
        // What wants the person first: may be waiting, then finished and not looked at, then
        // working, then finished and seen; newest first within each.
        func order(_ row: PhoneDeckAgentRow) -> Int {
            switch row.state {
            case .waiting: return 0
            case .done: return row.isUnseen ? 1 : 3
            case .working: return 2
            }
        }
        rows.sort { firstRow, secondRow in
            let firstOrder = order(firstRow), secondOrder = order(secondRow)
            if firstOrder != secondOrder { return firstOrder < secondOrder }
            return firstRow.since > secondRow.since
        }
        return Array(rows.prefix(mostRows))
    }

    /// One line of a finished answer: the last question it asks, or with no question its first
    /// sentence. Code blocks, tables and headings are passed over and Markdown marks removed.
    static func closingLine(from closingText: String?) -> String? {
        guard let closingText else { return nil }
        var sentences: [String] = []
        var insideCodeBlock = false
        for rawLine in closingText.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { insideCodeBlock.toggle(); continue }
            if insideCodeBlock || line.hasPrefix("|") || line.hasPrefix("#") { continue }
            line = line.replacingOccurrences(of: #"^([-*>•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            line = line.replacingOccurrences(of: #"[*`_]{1,3}"#, with: "", options: .regularExpression)
            // A sentence ends at a full stop, question mark or exclamation mark followed by a space.
            let marked = line.replacingOccurrences(of: #"([.?!])\s+"#, with: "$1\n", options: .regularExpression)
            for sentence in marked.split(separator: "\n") {
                let trimmedSentence = sentence.trimmingCharacters(in: .whitespaces)
                if trimmedSentence.count > 1 { sentences.append(trimmedSentence) }
            }
        }
        guard let chosenSentence = sentences.last(where: { $0.hasSuffix("?") }) ?? sentences.first else { return nil }
        if chosenSentence.count <= closingLineLength { return chosenSentence }
        return String(chosenSentence.prefix(closingLineLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func json(rows: [PhoneDeckAgentRow], dictationState: PhoneDeckDictationState, dictationStateSince: Date,
                     dictationNote: String, macIsLocked: Bool, now: Date, layout: PhoneDeckLayout = .standard,
                     handGestures: PhoneDeckHandGesturesStatus? = nil) -> Data {
        func milliseconds(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }
        var snapshot: [String: Any] = [
            "now": milliseconds(now),
            "locked": macIsLocked,
            // A locked Mac says nothing about what is on it.
            "sessions": macIsLocked ? [] : rows.map { row in
                ["id": row.id, "project": row.project, "state": row.state.rawValue, "doing": row.line, "since": milliseconds(row.since), "unseen": row.isUnseen] as [String: Any]
            },
            "layout": layout.jsonObject,
            // What a button tile can be given, for the phone's own arranging.
            "actions": PhoneDeckButtonAction.all.map { ["id": $0.id, "label": $0.label, "title": $0.title] },
            "dictation": ["state": dictationState.rawValue, "since": milliseconds(dictationStateSince), "note": dictationNote] as [String: Any],
        ]
        // Present only while hand gestures are switched on; the phone shows nothing of them otherwise.
        if let handGestures {
            var handsObject: [String: Any] = ["ready": handGestures.trackerIsReady, "note": handGestures.note]
            if let securePort = handGestures.securePort { handsObject["securePort"] = Int(securePort) }
            snapshot["hands"] = handsObject
        }
        return (try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    /// One server-sent event carrying `snapshotJSON`.
    static func serverSentEvent(_ snapshotJSON: Data) -> Data {
        Data("data: ".utf8) + snapshotJSON + Data("\n\n".utf8)
    }
}
