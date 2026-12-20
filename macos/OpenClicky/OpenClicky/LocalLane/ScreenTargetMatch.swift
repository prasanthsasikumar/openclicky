//
//  ScreenTargetMatch.swift
//  OpenClicky
//
//  Finding a named thing among what is on screen (local fast lane, part 3), from Accessibility
//  captions or text read off the screen on this Mac. Wrong is worse than slow: an exact caption
//  beats one that only starts with the name, and two equally good matches are ambiguous.
//

import CoreGraphics
import Foundation

/// A caption on screen: a control's title (with its AX role) or a line of screen text (role nil).
nonisolated struct ScreenCaption: Equatable, Sendable {
    let text: String
    let role: String?
    /// AppKit screen points.
    let center: CGPoint
}

nonisolated enum ScreenTargetMatch: Equatable, Sendable {
    case unique(ScreenCaption)
    case ambiguous(count: Int)
    case none

    /// Captions this close together are one thing (a button and its own label).
    static let samePlaceDistance: CGFloat = 4

    static func find(_ name: String, in captions: [ScreenCaption], actionableOnly: Bool) -> ScreenTargetMatch {
        let wanted = words(name)
        guard !wanted.isEmpty else { return .none }
        let pool = captions.filter { !actionableOnly || isActionable($0) }
        let exact = pool.filter { words($0.text) == wanted }
        // A control's caption may run on ("Accept all cookies"); screen text has no edges, so only
        // the exact words count there.
        let level = exact.isEmpty ? pool.filter { $0.role != nil && words($0.text).starts(with: wanted) } : exact
        // A button and its label at the same spot are one thing; the button (with a role) stands for both.
        var distinct: [ScreenCaption] = []
        for caption in level.sorted(by: { isActionable($0) && !isActionable($1) }) {
            let isNear = distinct.contains { hypot($0.center.x - caption.center.x, $0.center.y - caption.center.y) <= samePlaceDistance }
            if !isNear { distinct.append(caption) }
        }
        switch distinct.count {
        case 0: return .none
        case 1: return .unique(distinct[0])
        default: return .ambiguous(count: distinct.count)
        }
    }

    private static func isActionable(_ caption: ScreenCaption) -> Bool {
        caption.role.map(AccessibleElementLocator.actionableRoles.contains) ?? false
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "…", with: " ")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}
