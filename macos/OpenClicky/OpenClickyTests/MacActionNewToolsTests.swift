import Foundation
import Testing
@testable import OpenClicky

@MainActor
struct MacActionNewToolsTests {
    @Test func arrangeWindowsParsesAppsInOrder() {
        #expect(MacAction.parse(toolName: "arrange_windows", arguments: ["apps": ["Premiere Pro", "Terminal"]]) == .action(.arrangeWindows(apps: ["Premiere Pro", "Terminal"], allWindowsOf: nil, side: nil)))
        #expect(MacAction.parse(toolName: "arrange_windows", arguments: ["all_windows_of": "Chrome"]) == .action(.arrangeWindows(apps: [], allWindowsOf: "Chrome", side: nil)))
    }

    @Test func arrangeWindowsNeedsSomething() {
        guard case .badArguments = MacAction.parse(toolName: "arrange_windows", arguments: [:]) else { Issue.record("expected bad arguments"); return }
    }

    @Test func windowParsesItsAction() {
        #expect(MacAction.parse(toolName: "window", arguments: ["action": "exit_full_screen", "app": "iTerm"]) == .action(.window(.exitFullScreen, app: "iTerm")))
        #expect(MacAction.parse(toolName: "window", arguments: ["action": "maximize"]) == .action(.window(.maximize, app: nil)))
        guard case .badArguments = MacAction.parse(toolName: "window", arguments: ["action": "explode"]) else { Issue.record("expected bad arguments"); return }
    }

    @Test func sideBySideKeepsTheCountBetweenTwoAndNine() {
        #expect(MacAction.parse(toolName: "show_side_by_side", arguments: ["query": "iphone case", "kind": "videos", "count": 6]) == .action(.showSideBySide(query: "iphone case", kind: .videos, count: 6)))
        #expect(MacAction.parse(toolName: "show_side_by_side", arguments: ["query": "restaurants", "kind": "places", "count": 40]) == .action(.showSideBySide(query: "restaurants", kind: .places, count: 9)))
        #expect(MacAction.parse(toolName: "show_side_by_side", arguments: ["query": "ramen"]) == .action(.showSideBySide(query: "ramen", kind: .web, count: 4)))
    }

    @Test func createFolderInAnotherFolder() {
        #expect(MacAction.parse(toolName: "create_folder", arguments: ["name": "Exports", "in_folder": "ChatGPT Dots video"]) == .action(.createFolderIn(name: "Exports", folder: "ChatGPT Dots video")))
    }

    private func runner(home: URL, extras: MacActionRunner.Extras) -> MacActionRunner {
        MacActionRunner(homeDirectory: home, workspaceDirectory: home.appendingPathComponent("ws"), findApplication: { _ in nil }, launchApplication: { _ in },
                        openURL: { _ in }, revealInFinder: { _ in }, setVolume: { _ in }, sendMediaKey: { _ in }, extras: extras)
    }

    private func scratchHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("oc-newtools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    @Test func aFolderNotInTheLocationIsFoundAnywhere() async throws {
        let home = try scratchHome()
        let elsewhere = home.appendingPathComponent("Movies/ChatGPT Dots video")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        var opened: URL?
        let outcome = await runner(home: home, extras: .init(openFolder: { opened = $0 }, findFolders: { _ in [elsewhere] }))
            .perform(.openFolder(name: "ChatGPT Dots video", location: .workspace))
        #expect(opened == elsewhere)
        #expect(outcome == .openedFolderNamed("ChatGPT Dots video"))
    }

    @Test func aFolderIsMadeInsideTheNamedFolder() async throws {
        let home = try scratchHome()
        let parent = home.appendingPathComponent("Movies/ChatGPT Dots video")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let outcome = await runner(home: home, extras: .init(findFolders: { _ in [parent] }))
            .perform(.createFolderIn(name: "Exports", folder: "ChatGPT Dots video"))
        #expect(outcome == .createdFolderIn(name: "Exports", folder: "ChatGPT Dots video"))
        #expect(FileManager.default.fileExists(atPath: parent.appendingPathComponent("Exports").path))
    }

    @Test func aFolderIsMadeInTheFolderOpenInFinder() async throws {
        let home = try scratchHome()
        let outcome = await runner(home: home, extras: .init(frontFinderFolder: { home }))
            .perform(.createFolderIn(name: "Premiere Pro Files", folder: "front"))
        #expect(outcome == .createdFolderIn(name: "Premiere Pro Files", folder: home.lastPathComponent))
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Premiere Pro Files").path))
    }

    @Test func sideBySideOpensWhatWasFound() async throws {
        let found = (1...6).map { URL(string: "https://www.youtube.com/watch?v=\($0)")! }
        var opened: [URL] = []
        let outcome = await runner(home: try scratchHome(), extras: .init(findResults: { _, _, _ in found }, openSideBySide: { opened = $0; return .arranged(count: $0.count) }))
            .perform(.showSideBySide(query: "iphone case", kind: .videos, count: 6))
        #expect(opened == found)
        #expect(outcome == .openedSideBySide(count: 6, kind: .videos, query: "iphone case"))
    }

    @Test func nothingFoundIsSaid() async throws {
        let outcome = await runner(home: try scratchHome(), extras: .init(findResults: { _, _, _ in [] }))
            .perform(.showSideBySide(query: "zzz", kind: .places, count: 6))
        #expect(outcome == .noResults(query: "zzz"))
    }

    @Test func playVideoOpensTheFirstVideo() async throws {
        let video = URL(string: "https://www.youtube.com/watch?v=abc")!
        var opened: URL?
        let outcome = await MacActionRunner(homeDirectory: try scratchHome(), workspaceDirectory: try scratchHome(), findApplication: { _ in nil }, launchApplication: { _ in },
                                            openURL: { opened = $0 }, revealInFinder: { _ in }, setVolume: { _ in }, sendMediaKey: { _ in },
                                            extras: .init(findResults: { _, _, _ in [video] }))
            .perform(.playVideo(query: "avengers doomsday trailer"))
        #expect(opened == video)
        #expect(outcome == .playingVideo(query: "avengers doomsday trailer"))
    }

    @Test func theNewToolsAreOffered() {
        let names = MacAction.realtimeToolDefinitions().compactMap { $0["name"] as? String }
        for name in ["arrange_windows", "window", "show_side_by_side", "play_video"] { #expect(names.contains(name)) }
    }

    @Test func arrangedWindowsAreSaidShortly() {
        #expect(MacActionOutcome.arrangedWindows(count: 2).spokenSentence == "Done, side by side.")
        #expect(MacActionOutcome.windowDone(.exitFullScreen).spokenSentence == "Out of full screen.")
        #expect(MacActionOutcome.openedSideBySide(count: 6, kind: .videos, query: "iphone case").spokenSentence == "Here are 6 videos about iphone case, side by side.")
    }

    @Test func theVoiceHandsUnknownCommandsToTheAgentInsteadOfSayingItCant() {
        #expect(RealtimeVoiceClient.defaultInstructions.contains(CompanionManager.agentInsteadOfCannotInstruction))
        #expect(RealtimeVoiceClient.defaultInstructions.contains("arrange_windows"))
    }

    /// "Move the terminal to the right" (2026-12-20): one app and a side, not one window full screen.
    @Test func oneAppWithASideParses() {
        #expect(MacAction.parse(toolName: "arrange_windows", arguments: ["apps": ["Terminal"], "side": "right"]) == .action(.arrangeWindows(apps: ["Terminal"], allWindowsOf: nil, side: .right)))
    }
}
