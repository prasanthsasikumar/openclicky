//
//  TalkKeyTaps.swift
//  OpenClicky
//
//  Taps of the talk keys (⌃⌥), told apart from a hold. Two quick taps turn hands-free on, as two
//  quick taps of the dictation key lock a take; one tap while hands-free is on turns it off. A
//  hold is a question, as it always was. Pure: the caller gives the times.
//

import Foundation

nonisolated struct TalkKeyTaps {

    /// A press held longer than this is a hold (a question), not a tap. The dictation key's windows.
    static let longestTap: TimeInterval = 0.35
    /// The most time from the end of one tap to the start of the next for the two to pair.
    static let longestGap: TimeInterval = 0.45

    enum Gesture: Equatable {
        case tap
        case doubleTap
        case hold
    }

    enum HandsFreeChange: Equatable {
        case none
        case turnOn
        case turnOff
    }

    private var pressedAt: Date?
    /// When the last unpaired tap ended; nil once it paired, or after a hold or a shortcut.
    private var lastTapEndedAt: Date?

    /// A press now could be the second of two taps: the caller holds it back from the microphone
    /// until it is either let go (a double tap) or held past `longestTap` (a question after all).
    func mightBeSecondTap(at time: Date) -> Bool {
        guard let lastTapEndedAt else { return false }
        return time.timeIntervalSince(lastTapEndedAt) <= Self.longestGap
    }

    mutating func pressed(at time: Date) {
        pressedAt = time
    }

    /// What the press that just ended was.
    mutating func released(at time: Date) -> Gesture {
        defer { pressedAt = nil }
        guard let pressedAt, time.timeIntervalSince(pressedAt) <= Self.longestTap else {
            lastTapEndedAt = nil
            return .hold
        }
        if let lastTapEndedAt, pressedAt.timeIntervalSince(lastTapEndedAt) <= Self.longestGap {
            self.lastTapEndedAt = nil
            return .doubleTap
        }
        lastTapEndedAt = time
        return .tap
    }

    /// The talk keys were part of a shortcut (⌃⌥ + a key): no tap, and no pair across it.
    mutating func cancelled() {
        pressedAt = nil
        lastTapEndedAt = nil
    }

    /// The release, and what it does to hands-free. A tap that changed it is not half of a double
    /// tap: the second of two quick taps while hands-free is on must not switch it straight back on.
    mutating func handsFreeChange(releasedAt time: Date, handsFreeIsOn: Bool) -> HandsFreeChange {
        let change = Self.handsFreeChange(for: released(at: time), handsFreeIsOn: handsFreeIsOn)
        if change != .none { lastTapEndedAt = nil }
        return change
    }

    /// What a release means for the lane: hands-free switched, a question to answer, or a tap
    /// that held no words and is dropped without a word (never "didn't catch that").
    enum Release: Equatable {
        case toggleHandsFree
        case question
        case dropQuietly
    }

    mutating func release(at time: Date, handsFreeIsOn: Bool) -> Release {
        let gesture = released(at: time)
        let change = Self.handsFreeChange(for: gesture, handsFreeIsOn: handsFreeIsOn)
        if change != .none {
            lastTapEndedAt = nil
            return .toggleHandsFree
        }
        return gesture == .hold ? .question : .dropQuietly
    }

    /// A double tap switches hands-free on or off; while it is on, a single tap switches it off.
    static func handsFreeChange(for gesture: Gesture, handsFreeIsOn: Bool) -> HandsFreeChange {
        switch gesture {
        case .doubleTap: return handsFreeIsOn ? .turnOff : .turnOn
        case .tap: return handsFreeIsOn ? .turnOff : .none
        case .hold: return .none
        }
    }
}
