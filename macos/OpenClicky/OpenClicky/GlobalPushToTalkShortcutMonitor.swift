//
//  GlobalPushToTalkShortcutMonitor.swift
//  OpenClicky
//
//  Captures push-to-talk keyboard shortcuts while OpenClicky is running in the
//  background. Uses a listen-only CGEvent tap so modifier-only shortcuts like
//  ctrl + option behave more like a real system-wide voice tool.
//

import AppKit
import Combine
import CoreGraphics
import Foundation

final class GlobalPushToTalkShortcutMonitor: ObservableObject {
    /// The app's one watcher, for Settings' "Record a key…" (main thread).
    private(set) static weak var current: GlobalPushToTalkShortcutMonitor?

    init() { Self.current = self }

    /// Talk (control + option) press / release, as before.
    let shortcutTransitionPublisher = PassthroughSubject<BuddyPushToTalkShortcut.ShortcutTransition, Never>()
    /// The other HeyClicky shortcuts: text composer (control ×2), dictation (fn + control held),
    /// hands-free toggle (fn + control ×2).
    let companionShortcutPublisher = PassthroughSubject<CompanionShortcutEvent, Never>()

    /// Recognises all four shortcuts from the tap's modifier and key events (main thread only).
    private var shortcutRecognizer = CompanionShortcutRecognizer()

    /// The key that dictates (Settings → shortcuts). Takes effect on the next press.
    var dictationKey: DictationHotkey {
        get { shortcutRecognizer.dictationKey }
        set {
            shortcutRecognizer.dictationKey = newValue
            updateSwallowTap()
        }
    }

    /// Swallows a recorded non-modifier dictation key (F13) on its own thread; nil otherwise.
    private var swallowTap: DictationKeySwallowTap?
    /// A recorded key that should be swallowed but can't be (no active tap without Accessibility):
    /// the key works for dictation and also does its usual job. Settings says so.
    @Published private(set) var swallowUnavailable = false
    /// While recording a new key in Settings: every key down goes here first, and nothing else.
    var onKeyDownWhileRecording: ((UInt16) -> Void)?

    private func updateSwallowTap() {
        let wanted: UInt16? = dictationKey.isNonModifierKey && globalEventTap != nil ? dictationKey.keyCode : nil
        if swallowTap?.keyCode == wanted, wanted != nil { return }
        swallowTap?.stop()
        swallowTap = nil
        guard let wanted else {
            swallowUnavailable = false
            return
        }
        swallowTap = DictationKeySwallowTap(keyCode: wanted) { [weak self] keyEvent in
            let kind: CompanionShortcutRecognizer.EventKind
            switch keyEvent.kind {
            case .down: kind = .keyDown
            case .up: kind = .keyUp
            case .flagsChanged: kind = .flagsChanged
            }
            self?.process(kind, keyCode: keyEvent.keyCode, modifierFlags: NSEvent.ModifierFlags(rawValue: keyEvent.flags))
        }
        swallowUnavailable = swallowTap == nil
        if swallowTap == nil { AppLog.append("dictation key: couldn't swallow \(dictationKey.keycapLabel) (no active tap)") }
    }

    /// The keys held to talk, already resolved for VoiceOver (never `.automatic`).
    var talkShortcut: TalkShortcut {
        get { shortcutRecognizer.talkShortcut }
        set { shortcutRecognizer.talkShortcut = newValue }
    }

    /// Whether ⌃ twice opens the text composer (off while VoiceOver runs).
    var controlDoubleTapOpensComposer: Bool {
        get { shortcutRecognizer.controlDoubleTapOpensComposer }
        set { shortcutRecognizer.controlDoubleTapOpensComposer = newValue }
    }

    private var globalEventTap: CFMachPort?
    private var globalEventTapRunLoopSource: CFRunLoopSource?

    deinit {
        stop()
    }

    private var keyboardListenerAccess = KeyboardListenerAccess()

    func start() {
        // If the event tap is already running, don't restart it: restarting resets the shortcut
        // recogniser, which would drop a press in progress when the permission poller calls
        // refreshAllPermissions → start() every few seconds.
        guard globalEventTap == nil else { return }

        let monitoredEventTypes: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let eventMask = monitoredEventTypes.reduce(CGEventMask(0)) { currentMask, eventType in
            currentMask | (CGEventMask(1) << eventType.rawValue)
        }

        let eventTapCallback: CGEventTapCallBack = { _, eventType, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }

            let globalPushToTalkShortcutMonitor = Unmanaged<GlobalPushToTalkShortcutMonitor>
                .fromOpaque(userInfo)
                .takeUnretainedValue()

            return globalPushToTalkShortcutMonitor.handleGlobalEventTap(
                eventType: eventType,
                event: event
            )
        }

        guard let globalEventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            if keyboardListenerAccess.listenerStarted(false) == .askForInputMonitoring {
                // macOS adds OpenClicky to Privacy & Security → Input Monitoring and asks; without
                // this the app was not even in that list (2026-12-20).
                AppLog.append("talk keys: macOS refused the keyboard listener; asking for Input Monitoring")
                CGRequestListenEventAccess()
            }
            return
        }
        if keyboardListenerAccess.listenerStarted(true) == .startedAfterAsking {
            AppLog.append("talk keys: keyboard listener started after Input Monitoring was allowed")
        }

        guard let globalEventTapRunLoopSource = CFMachPortCreateRunLoopSource(
            kCFAllocatorDefault,
            globalEventTap,
            0
        ) else {
            CFMachPortInvalidate(globalEventTap)
            print("⚠️ Global push-to-talk: couldn't create event tap run loop source")
            return
        }

        self.globalEventTap = globalEventTap
        self.globalEventTapRunLoopSource = globalEventTapRunLoopSource

        CFRunLoopAddSource(CFRunLoopGetMain(), globalEventTapRunLoopSource, .commonModes)
        CGEvent.tapEnable(tap: globalEventTap, enable: true)
        updateSwallowTap()
    }

    func stop() {
        shortcutRecognizer.reset()
        swallowTap?.stop()
        swallowTap = nil

        if let globalEventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), globalEventTapRunLoopSource, .commonModes)
            self.globalEventTapRunLoopSource = nil
        }

        if let globalEventTap {
            CFMachPortInvalidate(globalEventTap)
            self.globalEventTap = nil
        }
    }

    private func handleGlobalEventTap(
        eventType: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if eventType == .tapDisabledByTimeout || eventType == .tapDisabledByUserInput {
            if let globalEventTap {
                CGEvent.tapEnable(tap: globalEventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let recognizerEventKind: CompanionShortcutRecognizer.EventKind?
        switch eventType {
        case .flagsChanged: recognizerEventKind = .flagsChanged
        case .keyDown: recognizerEventKind = .keyDown
        case .keyUp: recognizerEventKind = .keyUp
        default: recognizerEventKind = nil
        }
        guard let recognizerEventKind else { return Unmanaged.passUnretained(event) }
        // Keystrokes OpenClicky typed itself (live dictation) are not the person pressing keys.
        if event.getIntegerValueField(.eventSourceUserData) == FrontAppTextInserter.liveTypingEventMarker {
            return Unmanaged.passUnretained(event)
        }

        let eventKeyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        // While the swallow tap runs it hands every key event to `process`, in order; seeing them
        // here too would count each twice.
        if swallowTap != nil { return Unmanaged.passUnretained(event) }
        // The per-key device bits stay in: they tell the right control (or option, or command) from
        // the left one when one of them is the dictation key. The recogniser picks the flags it reads.
        let modifierFlags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        process(recognizerEventKind, keyCode: eventKeyCode, modifierFlags: modifierFlags)
        return Unmanaged.passUnretained(event)
    }

    /// Runs one key event through the recogniser and publishes what it completes (main thread).
    private func process(_ recognizerEventKind: CompanionShortcutRecognizer.EventKind, keyCode eventKeyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) {
        if let onKeyDownWhileRecording {
            if recognizerEventKind == .keyDown || (recognizerEventKind == .flagsChanged && !modifierFlags.intersection([.control, .option, .shift, .command, .function]).isEmpty) {
                onKeyDownWhileRecording(eventKeyCode)
            }
            return
        }
        let shortcutEvents = shortcutRecognizer.handle(
            recognizerEventKind,
            keyCode: eventKeyCode,
            modifierFlags: modifierFlags,
            at: ProcessInfo.processInfo.systemUptime
        )

        for shortcutEvent in shortcutEvents {
            switch shortcutEvent {
            case .talkPressed:
                shortcutTransitionPublisher.send(.pressed)
            case .talkReleased:
                shortcutTransitionPublisher.send(.released)
            case .talkCancelled:
                shortcutTransitionPublisher.send(.cancelled)
            case .dictationPressed, .dictationEditPressed, .dictationEditModifierJoined, .dictationReleased, .dictationDoubleTapped,
                 .escapePressed, .textComposerRequested, .handsFreeToggleRequested:
                companionShortcutPublisher.send(shortcutEvent)
            }
        }
    }
}

/// Whether to ask macOS for Input Monitoring: once, the first time the keyboard listener is
/// refused (start() runs again every few seconds from the permission poller).
nonisolated struct KeyboardListenerAccess: Equatable {
    enum Step: Equatable {
        case nothing
        case askForInputMonitoring
        case keepWaiting
        case startedAfterAsking
    }

    private var asked = false
    private var reportedStart = false

    mutating func listenerStarted(_ started: Bool) -> Step {
        if started {
            guard asked, !reportedStart else { return .nothing }
            reportedStart = true
            return .startedAfterAsking
        }
        if asked { return .keepWaiting }
        asked = true
        return .askForInputMonitoring
    }
}
