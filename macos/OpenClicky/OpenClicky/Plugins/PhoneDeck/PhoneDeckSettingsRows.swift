//
//  PhoneDeckSettingsRows.swift
//  OpenClicky
//
//  The phone deck in Settings. Everyone gets one switch, folded under Island › More. Someone who
//  switches it on gets a Phone deck page in the sidebar (and a row that opens it): the address to
//  open on the phone, as a code to scan and as text, a button that shows a pairing code, and a
//  way to make every phone pair again.
//  `SettingsLayout` places the rows; this file builds them.
//

import AppKit
import Combine
import CoreImage.CIFilterBuiltins
import SwiftUI

extension SettingsCatalog {
    func phoneDeckSettingsItems() -> [SettingsItem] {
        // The rows shown depend on the plugin's switch; an open Settings page is drawn again when
        // it changes.
        PhoneDeckPlugin.shared.onSettingsShapeChanged = { [weak settings] in settings?.objectWillChange.send() }
        return PhoneDeckSettings.items(plugin: .shared)
    }
}

@MainActor
enum PhoneDeckSettings {
    static let switchTitle = "Phone deck"
    static let switchDetail = "Stand a phone on your desk: a button that starts and stops dictation, and a line for each coding agent."
    static let openTitle = "Open it on your phone"
    static let pairingTitle = "Pairing code"
    static let pairingDetail = "The phone asks for this once. It works for ten minutes."
    static let forgetTitle = "Forget all phones"
    static let forgetDetail = "Every phone has to pair again."
    static let layoutTitle = "Screens and buttons"
    static let layoutDetail = "Arrange them on the phone: hold a finger on the deck, then drag, resize, add or remove. Every paired phone shows the same screens."
    static let handGesturesTitle = "Hand gestures"
    static let handGesturesDetail = "Stand the phone facing you, between the keyboard and the screen, and swipe an open hand in front of it. The phone's own browser watches its front camera; only the name of a gesture reaches this Mac, never a picture. Press and hold the ✋ on the phone to teach it how near your hand has to be and what your swipes look like. The Mac downloads the hand tracker once (MediaPipe, about 23 MB). The phone then opens an https address, and warns once that the connection is not private because this Mac vouches for itself: choose to continue, and allow the camera."
    static let handGestureActionsTitle = "What each swipe does"
    static let handGestureActionsDetail = "The desktop and Mission Control actions press macOS's own shortcuts (⌃ with an arrow key)."
    static let networkNote = "The phone and this Mac must be on the same Wi-Fi. Anyone on that network could reach the page, but only a paired phone can use it."

    static func items(plugin: PhoneDeckPlugin) -> [SettingsItem] {
        [
            SettingsItem(
                id: "phoneDeck.enabled",
                title: switchTitle, detail: switchDetail,
                keywords: ["phone", "deck", "remote", "stream deck", "dictation button", "agents", "plugin", "wi-fi"],
                view: AnyView(PhoneDeckSwitchRow(plugin: plugin))),
            SettingsItem(
                id: "island.openPhoneDeck",
                title: "Phone deck", detail: DictationSettingsPage.phoneDeck.subtitle,
                keywords: ["phone", "deck", "connect", "pair", "qr"],
                isRelevant: { plugin.isEnabled },
                view: AnyView(SettingsNavigationRow(title: "Phone deck", detail: DictationSettingsPage.phoneDeck.subtitle, destination: .settings(.phoneDeck)))),
            SettingsItem(
                id: "phoneDeck.open",
                title: openTitle, detail: "The address of the deck on your network.",
                keywords: ["phone", "deck", "address", "qr", "scan", "link"],
                isRelevant: { plugin.isEnabled },
                view: AnyView(PhoneDeckOpenRow(plugin: plugin))),
            SettingsItem(
                id: "phoneDeck.pairing",
                title: pairingTitle, detail: pairingDetail,
                keywords: ["phone", "deck", "pair", "code", "connect"],
                isRelevant: { plugin.isEnabled },
                view: AnyView(PhoneDeckPairingRow(plugin: plugin))),
            SettingsItem(
                id: "phoneDeck.forget",
                title: forgetTitle, detail: forgetDetail,
                keywords: ["phone", "deck", "forget", "unpair", "reset"],
                isRelevant: { plugin.isEnabled },
                view: AnyView(PhoneDeckForgetRow(plugin: plugin))),
            SettingsItem(
                id: "phoneDeck.layout",
                title: layoutTitle, detail: layoutDetail,
                keywords: ["phone", "deck", "layout", "screens", "buttons", "arrange", "reset"],
                isRelevant: { plugin.isEnabled },
                view: AnyView(PhoneDeckLayoutRow(plugin: plugin))),
            SettingsItem(
                id: "phoneDeck.handGestures",
                title: handGesturesTitle, detail: handGesturesDetail,
                keywords: ["phone", "deck", "hand", "gesture", "camera", "swipe", "mediapipe", "tracking"],
                isRelevant: { plugin.isEnabled },
                view: AnyView(PhoneDeckHandGesturesSwitchRow(plugin: plugin))),
            SettingsItem(
                id: "phoneDeck.handGestureActions",
                title: handGestureActionsTitle, detail: handGestureActionsDetail,
                keywords: ["phone", "deck", "hand", "gesture", "swipe", "desktop", "mission control", "spaces"],
                isRelevant: { plugin.isEnabled && plugin.handGesturesAreOn },
                view: AnyView(PhoneDeckHandGestureActionsRow(plugin: plugin))),
        ]
    }
}

// MARK: - The switch

struct PhoneDeckSwitchRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.switchTitle, detail: PhoneDeckSettings.switchDetail) {
            SettingsSwitch(isOn: Binding(get: { plugin.isEnabled }, set: { plugin.setEnabled($0) }))
                .accessibilityLabel(PhoneDeckSettings.switchTitle)
        }
    }
}

// MARK: - The address

struct PhoneDeckOpenRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin

    private var detail: String {
        let addresses = plugin.addresses
        guard let firstAddress = addresses.first else {
            return plugin.listeningPort == nil ? "The deck could not start listening on this Mac's network." : "This Mac has no network address right now."
        }
        var lines = "Scan the code with the phone's camera, or type \(firstAddress)"
        if addresses.count > 1 { lines += " (or \(addresses[1]) on an older Android phone)" }
        return lines + ". " + PhoneDeckSettings.networkNote
    }

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.openTitle, detail: detail) {
            if let firstAddress = plugin.addresses.first, let codeImage = PhoneDeckQRCode.image(for: firstAddress) {
                Image(nsImage: codeImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 148, height: 148)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white))
                    .accessibilityLabel("A code to scan that opens \(firstAddress)")
            }
        }
    }
}

enum PhoneDeckQRCode {
    static func image(for text: String) -> NSImage? {
        let codeGenerator = CIFilter.qrCodeGenerator()
        codeGenerator.message = Data(text.utf8)
        codeGenerator.correctionLevel = "M"
        guard let codeImage = codeGenerator.outputImage else { return nil }
        let imageRepresentation = NSCIImageRep(ciImage: codeImage)
        let image = NSImage(size: imageRepresentation.size)
        image.addRepresentation(imageRepresentation)
        return image
    }
}

// MARK: - Pairing

struct PhoneDeckPairingRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin

    private var detail: String {
        let phonesConnected = plugin.connectedPhoneCount == 1 ? "1 phone has the deck open." : "\(plugin.connectedPhoneCount) phones have the deck open."
        return PhoneDeckSettings.pairingDetail + " " + (plugin.connectedPhoneCount == 0 ? "No phone has the deck open." : phonesConnected)
    }

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.pairingTitle, detail: detail) {
            if let pairingCodeShowing = plugin.pairingCodeShowing {
                Text(pairingCodeShowing)
                    .font(.system(size: 22, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                    .accessibilityLabel("Pairing code \(pairingCodeShowing.map(String.init).joined(separator: " "))")
            }
            Button(plugin.pairingCodeShowing == nil ? "Show a pairing code" : "New code") { plugin.showNewPairingCode() }
                .controlSize(.small)
                .pointerCursor()
        }
    }
}

// MARK: - The layout

struct PhoneDeckLayoutRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.layoutTitle, detail: PhoneDeckSettings.layoutDetail) {
            Button("Reset") { plugin.resetLayout() }
                .controlSize(.small)
                .pointerCursor()
        }
    }
}

// MARK: - Forgetting

struct PhoneDeckForgetRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.forgetTitle, detail: PhoneDeckSettings.forgetDetail) {
            Button("Forget") { plugin.forgetAllPhones() }
                .controlSize(.small)
                .pointerCursor()
        }
    }
}

// MARK: - Hand gestures

struct PhoneDeckHandGesturesSwitchRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin

    private var detail: String {
        guard plugin.handGesturesAreOn else { return PhoneDeckSettings.handGesturesDetail }
        switch plugin.handTrackerState {
        case .downloading, .missing: return PhoneDeckSettings.handGesturesDetail + " Downloading the hand tracker…"
        case .failed(let reason): return PhoneDeckSettings.handGesturesDetail + " " + reason
        case .ready:
            let listenerLine = plugin.secureListeningPort == nil ? " The encrypted port could not be opened." : " Ready: scan the code above again, it now opens the https address."
            return PhoneDeckSettings.handGesturesDetail + listenerLine
        }
    }

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.handGesturesTitle, detail: detail) {
            SettingsSwitch(isOn: Binding(get: { plugin.handGesturesAreOn }, set: { plugin.setHandGesturesOn($0) }))
                .accessibilityLabel(PhoneDeckSettings.handGesturesTitle)
        }
    }
}

struct PhoneDeckHandGestureActionsRow: View {
    @ObservedObject var plugin: PhoneDeckPlugin
    /// Bumped when a picker changes: the choices live in UserDefaults, which this view does not observe.
    @State private var choicesChangedCount = 0
    private static let nothingActionID = ""

    private func chosenActionID(for gesture: PhoneDeckHandGesture) -> Binding<String> {
        Binding(
            get: { plugin.handGestureBindings.action(for: gesture)?.id ?? Self.nothingActionID },
            set: { newActionID in
                plugin.handGestureBindings.setAction(withID: newActionID == Self.nothingActionID ? nil : newActionID, for: gesture)
                choicesChangedCount += 1
            })
    }

    var body: some View {
        SettingsRow(title: PhoneDeckSettings.handGestureActionsTitle, detail: PhoneDeckSettings.handGestureActionsDetail) {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(PhoneDeckHandGesture.allCases, id: \.rawValue) { gesture in
                    Picker(gesture.title, selection: chosenActionID(for: gesture)) {
                        Text("Nothing").tag(Self.nothingActionID)
                        ForEach(PhoneDeckButtonAction.all, id: \.id) { buttonAction in
                            Text(buttonAction.title).tag(buttonAction.id)
                        }
                    }
                    .controlSize(.small)
                    .frame(maxWidth: 340)
                    .pointerCursor()
                }
            }
            .id(choicesChangedCount)
        }
    }
}
