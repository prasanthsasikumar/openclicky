//
//  AccessibilityDragPanel.swift
//  OpenClicky
//
//  HeyClicky's "I'm HeyClicky — drag me into the list above" panel. macOS does not always add an
//  app to System Settings → Privacy & Security → Accessibility by itself (an unsigned or
//  freshly-rebuilt bundle often never appears), and the officially supported fix is to drag the
//  app bundle into the list from Finder. This panel is that drag, without the trip to Finder: it
//  floats under the Settings window and its icon row is a drag source for OpenClicky.app.
//
//  Unlike HeyClicky's, the panel does not close when the drag ends — a drop that the list quietly
//  refuses would otherwise leave nothing on screen to try again with. It closes when
//  `AXIsProcessTrusted()` actually flips, or when the card behind it is dismissed.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AccessibilityDragPanelController: AccessibilityDragPresenting {

    private var panel: NSPanel?
    /// The Settings window moves while the panel is up, so its position is re-checked on a timer.
    private var followTimer: Timer?

    private static let panelSize = NSSize(width: 520, height: 108)

    /// True while the helper is wanted; it can still be out of sight while a dialog is open.
    private var isWanted = false

    func showAccessibilityDragHelper() {
        if panel == nil { createPanel() }
        isWanted = true
        positionPanel()
        if followTimer == nil {
            followTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.positionPanel() }
            }
        }
    }

    func hideAccessibilityDragHelper() {
        isWanted = false
        followTimer?.invalidate()
        followTimer = nil
        panel?.orderOut(nil)
    }

    // MARK: - Private

    private func createPanel() {
        let hudPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        // Above System Settings, and on every Space so it follows the user there.
        hudPanel.level = .popUpMenu
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hudPanel.isMovableByWindowBackground = false
        hudPanel.ignoresMouseEvents = false

        let hostingView = NSHostingView(rootView: AccessibilityDragCardView())
        hostingView.frame = NSRect(origin: .zero, size: Self.panelSize)
        hudPanel.contentView = hostingView
        panel = hudPanel
    }

    /// Centers the panel on the System Settings window, over the lower part of the Accessibility
    /// list so the drag is a short one — high enough that it doesn't hang off the bottom of the
    /// window. With no Settings window on screen it sits in the lower middle of the display the
    /// pointer is on (never `NSScreen.main`, which follows keyboard focus and can be a display the
    /// user isn't even looking at).
    private func positionPanel() {
        guard let panel, isWanted else { return }
        let panelSize = Self.panelSize
        let origin: CGPoint
        let settingsWindows = Self.systemSettingsWindows()

        // A dialog over Settings ("Quit & Reopen", an account password) has its buttons in the
        // lower half, right where the helper sits: step aside until it is answered.
        if settingsWindows.dialogIsOpen {
            panel.orderOut(nil)
            return
        }

        if let settingsFrame = settingsWindows.mainFrame {
            let heightAboveTheWindowsBottomEdge: CGFloat = 120
            origin = CGPoint(
                x: settingsFrame.midX - panelSize.width / 2,
                y: settingsFrame.minY + heightAboveTheWindowsBottomEdge
            )
        } else if let screen = Self.screenUnderPointer() {
            origin = CGPoint(
                x: screen.frame.midX - panelSize.width / 2,
                y: screen.frame.minY + screen.frame.height * 0.28
            )
        } else {
            return
        }

        let targetFrame = NSRect(origin: origin, size: panelSize)
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: true)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private static func screenUnderPointer() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.screens.first
    }

    /// The System Settings window in AppKit coordinates (bottom-left origin), if it is on screen,
    /// and whether a dialog sits over it. `CGWindowListCopyWindowInfo` gives bounds and owners
    /// without Screen Recording permission (only window titles are withheld), which matters here,
    /// because this panel exists precisely when permissions are still missing.
    ///
    /// The main window is the largest one System Settings owns. The first match used to win, and a
    /// sheet or alert is in front of the window, so the helper centred itself on the dialog and
    /// covered its buttons. A dialog is any other window, in front of the main one and inside its
    /// frame, from any process but this one: some (an account's password) come from a Settings
    /// extension or a system agent, not from System Settings itself.
    static func systemSettingsWindows() -> (mainFrame: CGRect?, dialogIsOpen: Bool) {
        guard let primaryScreen = NSScreen.screens.first else { return (nil, false) }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return (nil, false)
        }
        let ownProcessID = Int(ProcessInfo.processInfo.processIdentifier)
        let settingsPIDs = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
                .map { Int($0.processIdentifier) }
        )

        // Front to back: every window's bounds, owner, and whether System Settings owns it.
        let windows: [(bounds: CGRect, isSettings: Bool)] = windowInfoList.compactMap { windowInfo in
            guard let ownerPID = windowInfo[kCGWindowOwnerPID as String] as? Int,
                  ownerPID != ownProcessID,
                  let boundsDictionary = windowInfo[kCGWindowBounds as String] as? [String: Any],
                  let windowBounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                  // Skip tooltips, shadows and other slivers.
                  windowBounds.width > 150, windowBounds.height > 100
            else { return nil }
            let ownerName = windowInfo[kCGWindowOwnerName as String] as? String ?? ""
            let isSettings = settingsPIDs.contains(ownerPID)
                || ownerName == "System Settings"
                || ownerName == "System Preferences"
            return (windowBounds, isSettings)
        }
        guard let (mainBounds, dialogIsOpen) = mainSettingsWindow(inFrontToBackOrder: windows) else { return (nil, false) }

        // CGWindowList is top-left origin over the whole display arrangement; AppKit is
        // bottom-left origin from the primary screen.
        let flippedY = primaryScreen.frame.maxY - mainBounds.maxY
        return (CGRect(x: mainBounds.minX, y: flippedY, width: mainBounds.width, height: mainBounds.height), dialogIsOpen)
    }

    /// The largest System Settings window, and whether a smaller window in front of it lies inside it.
    nonisolated static func mainSettingsWindow(inFrontToBackOrder windows: [(bounds: CGRect, isSettings: Bool)]) -> (bounds: CGRect, dialogIsOpen: Bool)? {
        let settingsWindows = windows.enumerated().filter { $0.element.isSettings && $0.element.bounds.width > 400 && $0.element.bounds.height > 300 }
        guard let main = settingsWindows.max(by: { $0.element.bounds.width * $0.element.bounds.height < $1.element.bounds.width * $1.element.bounds.height }) else {
            return nil
        }
        let mainBounds = main.element.bounds
        let dialogIsOpen = windows.prefix(main.offset).contains { window in
            mainBounds.contains(window.bounds) && window.bounds.width < mainBounds.width && window.bounds.height < mainBounds.height
        }
        return (mainBounds, dialogIsOpen)
    }
}

// MARK: - View

/// The panel's content: an arrow, one line of instruction, and the app row you drag out of.
struct AccessibilityDragCardView: View {
    @State private var isHoveringDragRow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.14)))

                Text(L.t("I'm OpenClicky. Drag me into the list above."))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
            }

            dragRow
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.92))
        )
    }

    private var dragRow: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 26, height: 26)

            Text("OpenClicky")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white)

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(isHoveringDragRow ? 0.16 : 0.10))
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        // The bundle URL as a plain file promise: the same `public.file-url` drag Finder makes,
        // which is what the Accessibility list accepts.
        .onDrag {
            NSItemProvider(object: Bundle.main.bundleURL as NSURL)
        }
        .onHover { isHovering in
            isHoveringDragRow = isHovering
            if isHovering {
                NSCursor.openHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}
