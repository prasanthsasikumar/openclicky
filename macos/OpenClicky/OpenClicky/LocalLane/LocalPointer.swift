//
//  LocalPointer.swift
//  OpenClicky
//
//  Local fast lane, part 3: finds what a screen request names, on this Mac, within a budget.
//  Accessibility first (exact and fast for named controls), then text read off the screen here,
//  then, for "the first link", Apple's model looking at a local screenshot. Anything less than one
//  clear match is unsure, and unsure goes to the cloud as today: a wrong click is worse than a slow
//  one. Design: docs/superpowers/specs/2026-12-20-local-fast-lane-design.md (the ladder, step 3).
//

import AppKit
import Foundation

/// The front window's controls, and whether the walk saw all of it (a cap or the deadline can cut
/// it short, and then one match found is not "the only one").
struct AccessibilityCaptions: Equatable, Sendable {
    let captions: [ScreenCaption]
    let isComplete: Bool
}

/// Where captions come from; faked in tests. Both keep only what lies, uncovered, in the front
/// app's own window.
protocol ScreenCaptionSource: Sendable {
    /// The front window's controls, or nil without the Accessibility permission.
    func accessibilityCaptions() async -> AccessibilityCaptions?
    /// Where `name` appears as whole words in a short line of text read off the screen on this Mac
    /// (the picture never leaves it), each with the box of those words alone.
    func screenTextCaptions(matching name: String) async -> [ScreenCaption]
}

/// "The first link": needs the picture (macOS 27, Apple's model).
protocol OrdinalFinder: Sendable {
    func find(index: Int, kind: String) async -> ScreenCaption?
}

enum LocalPointResult: Equatable, Sendable {
    /// via: "accessibility", "screen text" or "apple model", for the log.
    case found(ScreenCaption, via: String)
    /// The reason is for the log; the request goes to the cloud.
    case unsure(String)
}

struct LocalPointer: Sendable {
    let source: ScreenCaptionSource
    /// nil before macOS 27 or without Apple's model: positions go to the cloud.
    let ordinals: OrdinalFinder?
    /// Overrides `budget(for:)` (tests).
    var budgetSeconds: TimeInterval?

    /// The most a screen request may wait here before going to the cloud: 0.9 s for a name (the
    /// design's limit for something that looks like a command), 1.6 s for a position, which needs
    /// the screen read and Apple's model (the design's target there is 1.4 s).
    static func budget(for target: ScreenRequest.Target) -> TimeInterval {
        if case .ordinal = target { return 1.6 }
        return 0.9
    }

    /// Answers by the budget whatever the finders are doing: they race a timer and the loser is
    /// cancelled, not waited for (an Accessibility walk in Chrome cannot be interrupted).
    func locate(_ request: ScreenRequest) async -> LocalPointResult {
        let budget = budgetSeconds ?? Self.budget(for: request.target)
        let answer = FirstAnswer()
        return await withCheckedContinuation { continuation in
            answer.continuation = continuation
            let work = Task.detached { answer.give(await self.find(request)) }
            Task.detached {
                try? await Task.sleep(for: .seconds(budget))
                answer.give(.unsure("too slow"))
                work.cancel()
            }
        }
    }

    /// Resumes once, with whichever answer comes first.
    private final class FirstAnswer: @unchecked Sendable {
        private let lock = NSLock()
        var continuation: CheckedContinuation<LocalPointResult, Never>?
        func give(_ result: LocalPointResult) {
            let waiting: CheckedContinuation<LocalPointResult, Never>? = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(returning: result)
        }
    }

    private func find(_ request: ScreenRequest) async -> LocalPointResult {
        switch request.target {
        case .ordinal(let index, let kind):
            guard let ordinals else { return .unsure("no on-device model") }
            guard let caption = await ordinals.find(index: index, kind: kind) else { return .unsure("model not sure") }
            return .found(caption, via: "apple model")
        case .named(let name):
            if let accessibility = await source.accessibilityCaptions() {
                switch ScreenTargetMatch.find(name, in: accessibility.captions, actionableOnly: true) {
                case .unique(let caption):
                    // A walk cut short may have missed a second one.
                    guard accessibility.isComplete else { return .unsure("walk cut short") }
                    return .found(caption, via: "accessibility")
                // Screen text sees even less than Accessibility does: no guessing between them.
                case .ambiguous(let count): return .unsure("\(count) matches")
                case .none: break
                }
            }
            guard !Task.isCancelled else { return .unsure("too slow") }
            switch ScreenTargetMatch.find(name, in: await source.screenTextCaptions(matching: name), actionableOnly: false) {
            case .unique(let caption): return .found(caption, via: "screen text")
            case .ambiguous(let count): return .unsure("\(count) matches")
            case .none: return .unsure("not on screen")
            }
        }
    }
}

/// Only what the front app's own window shows, uncovered: the topmost ordinary window under each
/// caption must be the front app's. That drops windows behind, other displays, notification
/// banners, and controls scrolled out of view (their frames lie outside the window).
nonisolated enum FrontWindowFilter {
    /// `captions` in AppKit points; `windows` front to back in Quartz (top-left) points.
    static func keep(_ captions: [ScreenCaption], frontPID: pid_t, windows: [OnScreenWindow], primaryHeight: CGFloat) -> [ScreenCaption] {
        captions.filter { caption in
            let quartz = CGPoint(x: caption.center.x, y: primaryHeight - caption.center.y)
            return ScreenNavigation.ownerOfWindow(at: quartz, in: windows) == frontPID
        }
    }
}

/// Whole-word appearances of a name in screen text, each with its own box. Only short lines count:
/// a control's label reads as a few words ("Accept all Reject" when two buttons sit side by side),
/// a paragraph does not.
nonisolated enum ScreenTextOccurrences {
    static let longestControlLineWords = 6

    static func find(_ name: String, in lines: [ScreenTextLine]) -> [(text: String, box: CGRect)] {
        let wanted = name.lowercased().split(separator: " ").map(String.init)
        guard !wanted.isEmpty else { return [] }
        var found: [(text: String, box: CGRect)] = []
        for line in lines {
            let tokens = wordRanges(in: line.text)
            guard tokens.count <= longestControlLineWords, tokens.count >= wanted.count else { continue }
            for start in 0...(tokens.count - wanted.count) {
                let slice = tokens[start..<(start + wanted.count)]
                guard slice.map({ line.text[$0].lowercased() }) == wanted,
                      let first = slice.first, let last = slice.last else { continue }
                let range = first.lowerBound..<last.upperBound
                found.append((String(line.text[range]), line.box(for: range)))
            }
        }
        return found
    }

    private static func wordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let isWordCharacter = text[index].isLetter || text[index].isNumber
            if isWordCharacter, start == nil { start = index }
            if !isWordCharacter, let wordStart = start {
                ranges.append(wordStart..<index)
                start = nil
            }
            index = text.index(after: index)
        }
        if let wordStart = start { ranges.append(wordStart..<text.endIndex) }
        return ranges
    }
}

/// The real Mac: the front window's Accessibility tree (walked off the main thread, with a
/// deadline), and Vision text recognition on a screenshot taken here and never sent.
struct LiveScreenCaptionSource: ScreenCaptionSource {
    /// The longest the Accessibility walk may take before it stops, cut short.
    static let walkSeconds: TimeInterval = 0.4

    func accessibilityCaptions() async -> AccessibilityCaptions? {
        guard AXIsProcessTrusted(), let front = await frontApp() else { return nil }
        let walked = AccessibleElementLocator.frontWindowCaptions(pid: front.pid, primaryHeight: front.primaryHeight,
                                                                  deadline: Date().addingTimeInterval(Self.walkSeconds))
        let kept = FrontWindowFilter.keep(walked.captions, frontPID: front.pid, windows: OnScreenWindows.current(), primaryHeight: front.primaryHeight)
        return AccessibilityCaptions(captions: kept, isComplete: walked.isComplete)
    }

    func screenTextCaptions(matching name: String) async -> [ScreenCaption] {
        guard let front = await frontApp(),
              let capture = await CompanionScreenCaptureUtility.captureCursorScreenContext()?.capture,
              let lines = try? await ScreenTextRecognizer.recognize(jpeg: capture.imageData) else { return [] }
        let captions = ScreenTextOccurrences.find(name, in: lines).map { occurrence in
            ScreenCaption(text: occurrence.text, role: nil, center: CompanionManager.screenLocation(
                forScreenshotPoint: CGPoint(x: occurrence.box.midX, y: occurrence.box.midY), in: capture))
        }
        return FrontWindowFilter.keep(captions, frontPID: front.pid, windows: OnScreenWindows.current(), primaryHeight: front.primaryHeight)
    }

    private func frontApp() async -> (pid: pid_t, primaryHeight: CGFloat)? {
        await MainActor.run {
            guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
            return (app.processIdentifier, NSScreen.screens.first?.frame.height ?? 0)
        }
    }
}
