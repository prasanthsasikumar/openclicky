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
    /// A few words: "editing Hero.swift", "may need you", "done".
    let line: String
    let since: Date
}

enum PhoneDeckSnapshot {
    /// The most rows sent; the phone shows as many as fit whole.
    static let mostRows = 8

    /// One row per session worth a glance: working ones, ones that may be waiting, and ones that
    /// finished within the watcher's recent window. A session that simply went quiet mid-step
    /// without being a tool request is left out: nothing true can be said about it in a few words.
    static func rows(from sessions: [AgentSession], now: Date) -> [PhoneDeckAgentRow] {
        var rows: [PhoneDeckAgentRow] = []
        for session in sessions {
            let secondsSinceLastEvent = now.timeIntervalSince(session.lastEventAt)
            let rowID = String(URL(fileURLWithPath: session.id).deletingPathExtension().lastPathComponent.suffix(12))
            if session.activity == .idle {
                rows.append(PhoneDeckAgentRow(id: rowID, project: session.project, state: .done, line: "done", since: session.lastEventAt))
            } else if case .tool = session.activity, secondsSinceLastEvent >= AgentSessionNotifier.stalledAfterSeconds {
                rows.append(PhoneDeckAgentRow(id: rowID, project: session.project, state: .waiting, line: "may need you", since: session.lastEventAt))
            } else if session.isLive(now: now) {
                rows.append(PhoneDeckAgentRow(id: rowID, project: session.project, state: .working, line: session.activity.line, since: session.lastEventAt))
            }
        }
        // Ones that may need the person first, then working, then finished; newest first within each.
        let orderByState: [PhoneDeckAgentRow.State: Int] = [.waiting: 0, .working: 1, .done: 2]
        rows.sort { firstRow, secondRow in
            let firstOrder = orderByState[firstRow.state] ?? 3, secondOrder = orderByState[secondRow.state] ?? 3
            if firstOrder != secondOrder { return firstOrder < secondOrder }
            return firstRow.since > secondRow.since
        }
        return Array(rows.prefix(mostRows))
    }

    static func json(rows: [PhoneDeckAgentRow], dictationState: PhoneDeckDictationState, dictationStateSince: Date,
                     dictationNote: String, macIsLocked: Bool, now: Date) -> Data {
        func milliseconds(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }
        let snapshot: [String: Any] = [
            "now": milliseconds(now),
            "locked": macIsLocked,
            // A locked Mac says nothing about what is on it.
            "sessions": macIsLocked ? [] : rows.map { row in
                ["id": row.id, "project": row.project, "state": row.state.rawValue, "doing": row.line, "since": milliseconds(row.since)] as [String: Any]
            },
            "dictation": ["state": dictationState.rawValue, "since": milliseconds(dictationStateSince), "note": dictationNote] as [String: Any],
        ]
        return (try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    /// One server-sent event carrying `snapshotJSON`.
    static func serverSentEvent(_ snapshotJSON: Data) -> Data {
        Data("data: ".utf8) + snapshotJSON + Data("\n\n".utf8)
    }
}
