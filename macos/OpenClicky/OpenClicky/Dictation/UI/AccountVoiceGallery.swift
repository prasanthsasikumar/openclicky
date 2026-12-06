//
//  AccountVoiceGallery.swift
//  OpenClicky
//
//  Settings → Clicky → Voice: the free voice's gallery. A tile per voice (symbol, name, one-word
//  trait); clicking one plays its bundled sample and makes it the free voice. Shown only while the
//  free voice is the one speaking.
//

import AVFoundation
import SwiftUI

/// What choosing a gallery voice changes in the settings.
enum AccountVoiceChoice {
    static func apply(_ voice: AccountVoice, to settings: inout OpenClickyShellSettings) {
        settings.accountVoiceID = voice.id
        settings.speechVoice = SpeechVoiceChoice.account.storedValue
    }

    static func choose(_ voice: AccountVoice) {
        OpenClickyConfiguration.update { apply(voice, to: &$0) }
        ShellSettingsRevision.shared.noteChanged()
    }
}

/// Plays one sample at a time: a new one stops the one before it.
@MainActor
final class AccountVoiceSamplePlayer {
    private(set) var current: AVAudioPlayer?

    /// Plays `voice`'s sample from `sampleURL`; false (and one log line) when there is none to play.
    @discardableResult
    func play(_ voice: AccountVoice, sampleURL: URL?, volume: Float = 1) -> Bool {
        stop()
        guard let sampleURL, let player = try? AVAudioPlayer(contentsOf: sampleURL) else {
            AppLog.append("voice: no sample for \(voice.id)")
            return false
        }
        player.volume = volume
        current = player
        return player.play()
    }

    func stop() {
        current?.stop()
        current = nil
    }
}

struct AccountVoiceGallery: View {
    /// The voice with the check: the stored one, or the default.
    let chosenID: String
    /// Whether the free voice is the one speaking; the check shows only then.
    let freeVoiceSpeaks: Bool
    @State private var player = AccountVoiceSamplePlayer()

    /// Shown only while the free voice is the one speaking (picked, or Automatic landing on it), like
    /// Kokoro's own rows: under another voice the tiles would choose something nobody hears.
    static func isShown(hasAccount: Bool, speaking: SpeechVoiceChoice) -> Bool {
        hasAccount && speaking == .account
    }

    static let title = "Free voice"
    static let detail = "Tap a voice to hear it. Answers use it from the next question."

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow(title: L.t("Free voice"),
                        detail: L.t("Tap a voice to hear it. Answers use it from the next question.")) { EmptyView() }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(AccountVoices.all) { voice in
                    tile(voice, isChosen: freeVoiceSpeaks && voice.id == chosenID)
                }
            }
            .padding(.bottom, 6)
        }
        .onDisappear { player.stop() }
    }

    private func tile(_ voice: AccountVoice, isChosen: Bool) -> some View {
        Button {
            player.play(voice, sampleURL: AccountVoices.sampleURL(for: voice))
            AccountVoiceChoice.choose(voice)
        } label: {
            AccountVoiceTile(voice: voice, isChosen: isChosen)
        }
        .buttonStyle(.plain)
        .pointerCursor()
        .accessibilityLabel(L.f("{0}, {1}", voice.name, voice.trait))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// The SF Symbol for a list icon key; an unknown key gets a plain speaker.
    static func symbol(for icon: String) -> String {
        [
            "leaf": "leaf.fill", "water": "water.waves", "book": "book.fill", "briefcase": "briefcase.fill",
            "sun": "sun.max.fill", "sparkles": "sparkles", "moon": "moon.fill", "flame": "flame.fill",
            "radio": "radio.fill", "heart": "heart.fill", "shield": "shield.fill", "mountain": "mountain.2.fill",
            "cloud": "cloud.fill", "cup": "cup.and.saucer.fill", "tree": "tree.fill", "bolt": "bolt.fill",
        ][icon] ?? "speaker.wave.2.fill"
    }
}

/// One voice's tile: symbol, name, trait, and a check when it is the one speaking.
struct AccountVoiceTile: View {
    let voice: AccountVoice
    let isChosen: Bool

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: AccountVoiceGallery.symbol(for: voice.icon))
                .font(.system(size: 18))
                .foregroundStyle(SettingsLook.accent)
                .frame(height: 22)
            Text(voice.name).font(.system(size: 12, weight: .semibold))
            Text(voice.trait).font(SettingsLook.micro).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(isChosen ? SettingsLook.selection : Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isChosen ? SettingsLook.accent : SettingsLook.hairline, lineWidth: isChosen ? 1.5 : 0.5))
        .overlay(alignment: .topTrailing) {
            if isChosen {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(SettingsLook.accent).padding(5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
