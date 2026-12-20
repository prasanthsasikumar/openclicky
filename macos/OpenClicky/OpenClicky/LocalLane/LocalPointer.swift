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

/// Where captions come from; faked in tests.
protocol ScreenCaptionSource: Sendable {
    /// The front window's controls, or nil without the Accessibility permission.
    func accessibilityCaptions() async -> [ScreenCaption]?
    /// Text read off the cursor's screen on this Mac (the picture never leaves it).
    func screenTextCaptions() async -> [ScreenCaption]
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

    func locate(_ request: ScreenRequest) async -> LocalPointResult {
        let budget = budgetSeconds ?? Self.budget(for: request.target)
        return await withTaskGroup(of: LocalPointResult?.self) { group in
            group.addTask { await self.find(request) }
            group.addTask {
                try? await Task.sleep(for: .seconds(budget))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? .unsure("too slow")
        }
    }

    private func find(_ request: ScreenRequest) async -> LocalPointResult {
        switch request.target {
        case .ordinal(let index, let kind):
            guard let ordinals else { return .unsure("no on-device model") }
            guard let caption = await ordinals.find(index: index, kind: kind) else { return .unsure("model not sure") }
            return .found(caption, via: "apple model")
        case .named(let name):
            if let captions = await source.accessibilityCaptions() {
                switch ScreenTargetMatch.find(name, in: captions, actionableOnly: true) {
                case .unique(let caption): return .found(caption, via: "accessibility")
                // Screen text sees even less than Accessibility does: no guessing between them.
                case .ambiguous(let count): return .unsure("\(count) matches")
                case .none: break
                }
            }
            guard !Task.isCancelled else { return .unsure("too slow") }
            switch ScreenTargetMatch.find(name, in: await source.screenTextCaptions(), actionableOnly: false) {
            case .unique(let caption): return .found(caption, via: "screen text")
            case .ambiguous(let count): return .unsure("\(count) matches")
            case .none: return .unsure("not on screen")
            }
        }
    }
}

/// The real Mac: the front window's Accessibility tree, and Vision text recognition on a
/// screenshot taken here and never sent.
struct LiveScreenCaptionSource: ScreenCaptionSource {
    func accessibilityCaptions() async -> [ScreenCaption]? {
        await MainActor.run { AXIsProcessTrusted() ? AccessibleElementLocator.frontWindowCaptions() : nil }
    }

    func screenTextCaptions() async -> [ScreenCaption] {
        guard let capture = await CompanionScreenCaptureUtility.captureCursorScreenContext()?.capture,
              let lines = try? await ScreenTextRecognizer.recognize(jpeg: capture.imageData) else { return [] }
        return lines.map { line in
            let center = CompanionManager.screenLocation(forScreenshotPoint: CGPoint(x: line.box.midX, y: line.box.midY), in: capture)
            return ScreenCaption(text: line.text, role: nil, center: center)
        }
    }
}
