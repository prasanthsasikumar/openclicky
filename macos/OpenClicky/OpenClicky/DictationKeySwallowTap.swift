//
//  DictationKeySwallowTap.swift
//  OpenClicky
//
//  Swallows a recorded dictation key (F13, Home…) so it does only dictation: no typing, no volume,
//  no Mission Control. The main key watcher (`GlobalPushToTalkShortcutMonitor`) is a listen-only
//  tap on the main run loop and stays one; this is a second, active tap that only exists while a
//  recorded non-modifier key is the dictation key.
//
//  An active tap holds every keystroke on the Mac until its callback returns, so this one lives on
//  its own thread with its own run loop and decides with one integer compare: typing never waits
//  for the main thread (busy with audio or SwiftUI). The key's events are handed to the main
//  thread afterwards, in order.
//

import CoreGraphics
import Foundation

enum DictationKeySwallow {
    /// Whether the active tap drops this event: key down/up (autorepeat too) of the recorded key,
    /// never OpenClicky's own typed keystrokes, never modifiers.
    static func shouldSwallow(eventType: CGEventType, keyCode: UInt16, swallowKeyCode: UInt16?, isLiveTyping: Bool) -> Bool {
        guard let swallowKeyCode, !isLiveTyping else { return false }
        guard eventType == .keyDown || eventType == .keyUp else { return false }
        return keyCode == swallowKeyCode
    }
}

final class DictationKeySwallowTap {
    /// One swallowed event, handed to the main thread.
    struct KeyEvent {
        let isDown: Bool
        let keyCode: UInt16
        let flags: UInt
    }

    let keyCode: UInt16
    private let onKeyEvent: (KeyEvent) -> Void
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private let ready = DispatchSemaphore(value: 0)
    private var started = false

    /// Starts the tap for `keyCode`; nil when macOS refuses an active tap (no Accessibility).
    /// `onKeyEvent` runs on the main thread.
    init?(keyCode: UInt16, onKeyEvent: @escaping (KeyEvent) -> Void) {
        self.keyCode = keyCode
        self.onKeyEvent = onKeyEvent
        let thread = Thread { [weak self] in self?.run() }
        thread.name = "OpenClicky dictation key"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
        ready.wait()
        guard started else { return nil }
    }

    deinit { stop() }

    func stop() {
        guard let runLoop else { return }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        CFRunLoopStop(runLoop)
        self.runLoop = nil
        self.tap = nil
    }

    private func run() {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<DictationKeySwallowTap>.fromOpaque(userInfo).takeUnretainedValue()
            return owner.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            ready.signal()
            return
        }
        self.tap = tap
        runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        started = true
        ready.signal()
        CFRunLoopRun()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let isLiveTyping = event.getIntegerValueField(.eventSourceUserData) == FrontAppTextInserter.liveTypingEventMarker
        guard DictationKeySwallow.shouldSwallow(eventType: type, keyCode: code, swallowKeyCode: keyCode, isLiveTyping: isLiveTyping) else {
            return Unmanaged.passUnretained(event)
        }
        let keyEvent = KeyEvent(isDown: type == .keyDown, keyCode: code, flags: UInt(event.flags.rawValue))
        let onKeyEvent = onKeyEvent
        DispatchQueue.main.async { onKeyEvent(keyEvent) }
        return nil
    }
}
