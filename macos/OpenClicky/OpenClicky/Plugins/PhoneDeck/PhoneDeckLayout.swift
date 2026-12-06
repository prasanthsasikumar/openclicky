//
//  PhoneDeckLayout.swift
//  OpenClicky
//
//  What is on the phone and where: screens the person swipes between, each a handful of tiles
//  (the agents, the dictation button, a clock, buttons that do one thing on the Mac). The layout
//  is arranged on the phone itself and kept here on the Mac, so every paired phone shows the same
//  one and it outlives the phone's browser. Whatever a phone sends is read strictly: only known
//  tiles and known actions, within fixed sizes and counts.
//

import CoreGraphics
import Foundation

/// One thing a button tile can do. Each is an action a handheld's button can already be given,
/// so a tap on the phone takes the same path as that button.
struct PhoneDeckButtonAction: Equatable {
    /// Stable; stored in the layout and sent by the phone when the button is tapped.
    let id: String
    /// A word or two for the button's face.
    let label: String
    /// What it does, for the list a tile is picked from.
    let title: String
    let handheldAction: HandheldAction

    private static func key(_ id: String, _ label: String, _ title: String, keyCode: UInt16, modifierFlags: UInt64 = 0) -> PhoneDeckButtonAction {
        PhoneDeckButtonAction(id: id, label: label, title: title,
                              handheldAction: .keyCombination(HandheldKeyCombination(keyCode: keyCode, modifierFlags: modifierFlags, displayText: label)))
    }

    /// ⌃ with an arrow key, as the keyboard sends it: an arrow key always carries the two
    /// flags that mark it as one, and the system's shortcuts are matched against all three.
    private static let controlWithArrowFlags: UInt64 = CGEventFlags.maskControl.rawValue | CGEventFlags.maskSecondaryFn.rawValue | CGEventFlags.maskNumericPad.rawValue

    /// Every action a phone may ask for. The keys are a short fixed list on purpose: a paired
    /// phone can answer a prompt in the app in front, but cannot type.
    static let all: [PhoneDeckButtonAction] = [
        PhoneDeckButtonAction(id: "ask", label: "Ask", title: "Ask Clicky (tap to start, tap to send)", handheldAction: .askToggle),
        PhoneDeckButtonAction(id: "handsFree", label: "Hands-free", title: "Hands-free on / off", handheldAction: .handsFreeToggle),
        PhoneDeckButtonAction(id: "type", label: "Type", title: "Type a question", handheldAction: .typeQuestion),
        PhoneDeckButtonAction(id: "stop", label: "Stop", title: "Stop a take, a question or an answer", handheldAction: .stop),
        PhoneDeckButtonAction(id: "terminal", label: "Waiting terminal", title: "Go to the waiting terminal", handheldAction: .goToWaitingTerminal),
        PhoneDeckButtonAction(id: "windows", label: "Windows", title: "Switch windows", handheldAction: .switchWindows),
        PhoneDeckButtonAction(id: "island", label: "Island", title: "Open the island", handheldAction: .openIsland),
        key("key.enter", "Enter ⏎", "Press Enter", keyCode: 36),
        key("key.escape", "Esc", "Press Escape", keyCode: 53),
        key("key.up", "↑", "Press the up arrow", keyCode: 126),
        key("key.down", "↓", "Press the down arrow", keyCode: 125),
        key("key.tab", "Tab ⇥", "Press Tab", keyCode: 48),
        key("key.1", "1", "Press 1", keyCode: 18),
        key("key.2", "2", "Press 2", keyCode: 19),
        key("key.3", "3", "Press 3", keyCode: 20),
        key("key.undo", "Undo ⌘Z", "Press ⌘Z", keyCode: 6, modifierFlags: HandheldKeyCombination.commandFlag),
        // macOS's own shortcuts for these (System Settings → Keyboard → Keyboard Shortcuts →
        // Mission Control); they do nothing for someone who has changed or switched those off.
        key("desktop.previous", "← Desktop", "Go to the desktop on the left", keyCode: 123, modifierFlags: controlWithArrowFlags),
        key("desktop.next", "Desktop →", "Go to the desktop on the right", keyCode: 124, modifierFlags: controlWithArrowFlags),
        key("missionControl", "Mission Control", "Open Mission Control", keyCode: 126, modifierFlags: controlWithArrowFlags),
        key("appWindows", "App windows", "Show the front app's windows", keyCode: 125, modifierFlags: controlWithArrowFlags),
    ]

    /// One of macOS's own shortcuts, which has to be pressed where the keyboard's keys arrive
    /// (`PhoneDeckSystemShortcut`).
    var isSystemShortcut: Bool {
        ["desktop.previous", "desktop.next", "missionControl", "appWindows"].contains(id)
    }

    static func action(withID actionID: String) -> PhoneDeckButtonAction? {
        all.first { $0.id == actionID }
    }
}

struct PhoneDeckTile: Equatable {
    enum Kind: String {
        case agents
        case dictate
        case clock
        case button
    }

    var kind: Kind
    /// The button's action id; nil for every other kind.
    var actionID: String?
    /// How many of the screen's four columns and two rows the tile takes.
    var width: Int
    var height: Int

    static let widestTile = 4
    static let tallestTile = 2
}

struct PhoneDeckLayout: Equatable {
    var screens: [[PhoneDeckTile]]

    static let mostScreens = 6
    static let mostTilesOnAScreen = 8

    private static func button(_ actionID: String) -> PhoneDeckTile {
        PhoneDeckTile(kind: .button, actionID: actionID, width: 1, height: 1)
    }

    /// What a phone shows until the person arranges it: the agents beside the dictation button,
    /// and a second screen of buttons.
    static let standard = PhoneDeckLayout(screens: [
        [PhoneDeckTile(kind: .agents, actionID: nil, width: 3, height: 2), PhoneDeckTile(kind: .dictate, actionID: nil, width: 1, height: 2)],
        [button("ask"), button("handsFree"), button("stop"), button("terminal"), button("key.enter"), button("key.escape"), button("windows"), button("island")],
    ])

    /// The layout as the phone is sent it and as it is stored.
    var jsonObject: [String: Any] {
        ["screens": screens.map { tiles in
            tiles.map { tile -> [String: Any] in
                var tileObject: [String: Any] = ["kind": tile.kind.rawValue, "w": tile.width, "h": tile.height]
                if let actionID = tile.actionID { tileObject["action"] = actionID }
                return tileObject
            }
        }]
    }

    /// Reads a layout a phone sent or one stored earlier. Unknown tiles and actions are dropped,
    /// sizes are brought within the grid, empty screens are left out; nil when nothing is left
    /// or the bytes are not a layout at all.
    static func read(fromJSON layoutBytes: Data) -> PhoneDeckLayout? {
        guard let layoutObject = (try? JSONSerialization.jsonObject(with: layoutBytes)) as? [String: Any],
              let screenObjects = layoutObject["screens"] as? [[[String: Any]]] else { return nil }
        var screens: [[PhoneDeckTile]] = []
        for tileObjects in screenObjects.prefix(mostScreens) {
            var tiles: [PhoneDeckTile] = []
            for tileObject in tileObjects.prefix(mostTilesOnAScreen) {
                guard let kind = (tileObject["kind"] as? String).flatMap(PhoneDeckTile.Kind.init(rawValue:)) else { continue }
                var actionID: String?
                if kind == .button {
                    guard let knownAction = (tileObject["action"] as? String).flatMap(PhoneDeckButtonAction.action(withID:)) else { continue }
                    actionID = knownAction.id
                }
                let width = min(max(tileObject["w"] as? Int ?? 1, 1), PhoneDeckTile.widestTile)
                let height = min(max(tileObject["h"] as? Int ?? 1, 1), PhoneDeckTile.tallestTile)
                tiles.append(PhoneDeckTile(kind: kind, actionID: actionID, width: width, height: height))
            }
            if !tiles.isEmpty { screens.append(tiles) }
        }
        return screens.isEmpty ? nil : PhoneDeckLayout(screens: screens)
    }
}

/// The person's layout in UserDefaults; with nothing stored, or something that no longer reads,
/// the standard one.
final class PhoneDeckLayoutStore {
    static let storageKey = "openclicky.phoneDeck.layout"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var layout: PhoneDeckLayout {
        guard let storedBytes = defaults.data(forKey: Self.storageKey), let storedLayout = PhoneDeckLayout.read(fromJSON: storedBytes) else { return .standard }
        return storedLayout
    }

    func save(_ layout: PhoneDeckLayout) {
        guard let layoutBytes = try? JSONSerialization.data(withJSONObject: layout.jsonObject, options: [.sortedKeys]) else { return }
        defaults.set(layoutBytes, forKey: Self.storageKey)
    }

    func reset() {
        defaults.removeObject(forKey: Self.storageKey)
    }
}
