//
//  AppleScreenModel.swift
//  OpenClicky
//
//  "Open the first link" on this Mac (local fast lane, part 3): Apple's on-device model looks at a
//  screenshot taken here (macOS 27 image input) and says where the thing is. Its point is trusted
//  only when real text read off the same screenshot lies close to it, and then that text's own
//  centre is used: on-device and cloud models alike land 30–100 px off.
//

import CoreGraphics
import Foundation
import ImageIO

/// The check on the model's answer, apart from the model so it can be tested.
nonisolated enum OrdinalAnswerCheck {
    /// Screenshot pixels between the model's point and the text it means.
    static let snapDistance: CGFloat = 40

    /// The caption (screenshot pixels) the answer means, or nil when the model was not sure, the
    /// point is off the picture, or nothing readable is near it.
    static func snap(found: Bool, point: CGPoint, captions: [ScreenCaption], size: CGSize) -> ScreenCaption? {
        guard found, point.x >= 0, point.y >= 0, point.x <= size.width, point.y <= size.height else { return nil }
        let nearest = captions.min { distance($0.center, point) < distance($1.center, point) }
        guard let nearest, distance(nearest.center, point) <= snapDistance else { return nil }
        return nearest
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    static func spokenOrdinal(_ index: Int) -> String {
        switch index {
        case -1: return "last"
        case 1: return "first"
        case 2: return "second"
        case 3: return "third"
        case 4: return "fourth"
        case 5: return "fifth"
        default: return "number \(index)"
        }
    }
}

// Image input (`Attachment`) arrived with FoundationModels 2 (the macOS 27 SDK); older SDKs, such as
// CI's, build without the finder.
#if canImport(FoundationModels, _version: 2.0)
import FoundationModels

@available(macOS 27, *)
struct AppleScreenModel: OrdinalFinder {
    @Generable
    struct OrdinalAnswer {
        @Guide(description: "true only when the thing asked for is clearly visible; false when unsure.")
        var found: Bool
        @Guide(description: "Horizontal centre of it in image pixels from the left edge.")
        var x: Int
        @Guide(description: "Vertical centre of it in image pixels from the top edge.")
        var y: Int
    }

    func find(index: Int, kind: String) async -> ScreenCaption? {
        guard let capture = await CompanionScreenCaptureUtility.captureCursorScreenContext()?.capture,
              let source = CGImageSourceCreateWithData(capture.imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        // Read the text while the model looks: the answer is snapped onto it.
        async let lines = try? ScreenTextRecognizer.recognize(jpeg: capture.imageData)
        let request = "Find the \(OrdinalAnswerCheck.spokenOrdinal(index)) \(kind) on this screen, in reading order (top to bottom, then left to right). Ignore menus, toolbars, tabs and ads. Image size: \(capture.screenshotWidthInPixels)×\(capture.screenshotHeightInPixels) pixels."
        let session = LanguageModelSession(instructions: "You locate things on a screenshot of a Mac screen. You never act and never answer questions; you only say where the thing is, or that you are not sure.")
        let response = try? await session.respond(generating: OrdinalAnswer.self, prompt: {
            request
            Attachment(image)
        })
        guard let answer = response?.content else { return nil }
        let captions = (await lines ?? []).map { ScreenCaption(text: $0.text, role: nil, center: CGPoint(x: $0.box.midX, y: $0.box.midY)) }
        let size = CGSize(width: capture.screenshotWidthInPixels, height: capture.screenshotHeightInPixels)
        guard let snapped = OrdinalAnswerCheck.snap(found: answer.found, point: CGPoint(x: answer.x, y: answer.y), captions: captions, size: size) else { return nil }
        return ScreenCaption(text: snapped.text, role: nil,
                             center: CompanionManager.screenLocation(forScreenshotPoint: snapped.center, in: capture))
    }
}
#endif

enum AppleScreenModelAvailability {
    /// Off by default: measured 2026-12-20 on an M-series Mac with macOS 27.2, the model took
    /// 1.0–3.2 s and answered "not sure" for "the first link" on a plain results page 3 times out of
    /// 3, so ordinals go to the cloud. `defaults write <bundle id> openclicky.localOrdinalPointing
    /// -bool true` turns it on to measure again (`--openclicky-local-point`).
    static let defaultsKey = "openclicky.localOrdinalPointing"

    static func isSwitchedOn(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }

    /// The ordinal finder when switched on and Apple's model can look at a picture, else nil.
    static func makeOrdinalFinder(defaults: UserDefaults = .standard) -> OrdinalFinder? {
        guard isSwitchedOn(in: defaults) else { return nil }
        #if canImport(FoundationModels, _version: 2.0)
        if #available(macOS 27, *), case .available = SystemLanguageModel.default.availability {
            return AppleScreenModel()
        }
        #endif
        return nil
    }
}
