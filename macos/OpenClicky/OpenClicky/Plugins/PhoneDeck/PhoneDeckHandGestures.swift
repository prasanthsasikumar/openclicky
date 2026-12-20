//
//  PhoneDeckHandGestures.swift
//  OpenClicky
//
//  Hand gestures in front of the phone. The phone stands facing the person, between the keyboard
//  and the screen, and its own
//  browser watches its front camera (`phone-deck.html`, with MediaPipe's hand tracker); what
//  reaches the Mac is only the name of a gesture, never a picture. This file is what the Mac
//  knows of it: the gestures there are, and which action each one runs. An action is one of the
//  button tiles' (`PhoneDeckButtonAction`), so a gesture takes the same path as a tap.
//
//  Off unless switched on in Settings → Phone deck, because it needs the phone's camera, a
//  second, encrypted listener (`PhoneDeckSecureIdentity`) and a download (`PhoneDeckHandTrackingFiles`).
//

import Foundation

/// A movement of an open hand above the phone, named by the way the hand goes as the person
/// sees it.
enum PhoneDeckHandGesture: String, CaseIterable {
    case swipeLeft
    case swipeRight
    /// Upwards. (Named when the phone was thought to lie flat; the name is what is stored.)
    case swipeAway
    /// Downwards.
    case swipeTowards

    var title: String {
        switch self {
        case .swipeLeft: return "Swipe left"
        case .swipeRight: return "Swipe right"
        case .swipeAway: return "Swipe up"
        case .swipeTowards: return "Swipe down"
        }
    }

    /// What it does until the person chooses otherwise. Left and right go the way three fingers
    /// on a trackpad do: the hand pushes the desktop aside.
    var standardActionID: String {
        switch self {
        case .swipeLeft: return "desktop.next"
        case .swipeRight: return "desktop.previous"
        case .swipeAway: return "missionControl"
        case .swipeTowards: return "appWindows"
        }
    }
}

/// Which action each gesture runs, in UserDefaults. A gesture set to nothing is stored as an
/// empty id, so it is told apart from one never chosen.
final class PhoneDeckHandGestureBindings {
    static let enabledKey = "openclicky.phoneDeck.handGestures.enabled"
    static let storageKey = "openclicky.phoneDeck.handGestures.actions"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The action a gesture runs; nil when the person set it to do nothing.
    func action(for gesture: PhoneDeckHandGesture) -> PhoneDeckButtonAction? {
        let chosenActionIDs = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
        return PhoneDeckButtonAction.action(withID: chosenActionIDs[gesture.rawValue] ?? gesture.standardActionID)
    }

    func setAction(withID actionID: String?, for gesture: PhoneDeckHandGesture) {
        var chosenActionIDs = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
        chosenActionIDs[gesture.rawValue] = actionID ?? ""
        defaults.set(chosenActionIDs, forKey: Self.storageKey)
    }
}
