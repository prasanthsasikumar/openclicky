//
//  RecordDictationKeyModel.swift
//  OpenClicky
//
//  "Record a key…" in Settings → Dictation: listens for the next key from the key watcher (so keys
//  that never reach a window, like F-keys mapped to system actions, still record), refuses keys
//  that type, picks a preset when the key is one, and gives up after 10 s with a hint.
//

import Combine
import Foundation

@MainActor
final class RecordDictationKeyModel: ObservableObject {
    static let prompt = "Press the key you want to hold to dictate. Esc cancels."
    static let nothingCameThrough = "Nothing came through from your keyboard. Some keyboards keep fn and media keys to themselves; try an F-key or a key on the right of the space bar."
    static let timeoutSeconds: TimeInterval = 10

    @Published private(set) var isRecording = false
    @Published private(set) var message = RecordDictationKeyModel.prompt

    /// Called with the chosen key when recording ends with one.
    var onChosen: ((DictationHotkey) -> Void)?
    private var timeout: Task<Void, Never>?

    func begin() {
        isRecording = true
        message = Self.prompt
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.timeoutSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.timedOut()
        }
    }

    func cancel() {
        isRecording = false
        message = Self.prompt
        timeout?.cancel()
    }

    /// One key down from the watcher. Returns the choice it ended on, or nil while still listening
    /// (a refused key) or when esc cancelled.
    @discardableResult
    func received(keyCode: UInt16) -> DictationHotkey? {
        guard isRecording else { return nil }
        if keyCode == 53 {
            cancel()
            return nil
        }
        let chosen: DictationHotkey
        switch CustomDictationKey.choice(forKeyCode: keyCode) {
        case .refused(let reason):
            message = reason
            return nil
        case .preset(let preset): chosen = preset
        case .key(let key): chosen = .custom(key)
        }
        isRecording = false
        message = Self.prompt
        timeout?.cancel()
        onChosen?(chosen)
        return chosen
    }

    func timedOut() {
        guard isRecording else { return }
        message = Self.nothingCameThrough
    }
}
