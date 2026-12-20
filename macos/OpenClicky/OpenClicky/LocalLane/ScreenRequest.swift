//
//  ScreenRequest.swift
//  OpenClicky
//
//  What a screen request asks for (local fast lane, part 3): click something, or show where it is,
//  and which thing: a name on screen ("accept all") or a position ("the first link").
//

import Foundation

nonisolated struct ScreenRequest: Equatable, Sendable {
    enum Intent: String, Sendable { case click, show }
    enum Target: Equatable, Sendable {
        /// The caption to find, lowercased, without "the" or a trailing "button".
        case named(String)
        /// 1-based position in reading order; -1 is the last.
        case ordinal(index: Int, kind: String)
    }
    let intent: Intent
    let target: Target
}
