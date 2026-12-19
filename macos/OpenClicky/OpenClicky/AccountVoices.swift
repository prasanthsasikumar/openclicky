//
//  AccountVoices.swift
//  OpenClicky
//
//  The free voice's gallery: the ElevenLabs voices an account can pick from, read from the bundled
//  account-voices.json (a copy of config/account-voices.json; `npm run check:voices` keeps the
//  backend, Mac and Windows lists equal), with a short recorded sample of each. The backend
//  refuses any voice off its own copy of the list and speaks the default instead.
//

import Foundation

/// One voice in the gallery. `icon` is a neutral key the Settings tile maps to a symbol.
struct AccountVoice: Decodable, Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let trait: String
    let icon: String
    let accent: String
}

enum AccountVoices {
    private struct List: Decodable {
        let `default`: String
        let voices: [AccountVoice]
    }

    /// The bundled list, read once. The file ships with the app, so a missing or broken one is a
    /// build mistake; the gallery is then just empty and the backend speaks its default.
    private static let list: List = {
        guard let url = Bundle.main.url(forResource: "account-voices", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode(List.self, from: data) else {
            AppLog.append("voice: account-voices.json is missing from the app")
            return List(default: "EXAVITQu4vr4xnSDxMaL", voices: [])
        }
        return list
    }()

    static var all: [AccountVoice] { list.voices }
    static var defaultID: String { list.default }

    /// The voice a stored choice means: itself when it is still on the list, else the default.
    static func resolved(_ stored: String?) -> AccountVoice {
        let fallback = AccountVoice(id: defaultID, name: "Sarah", trait: "", icon: "leaf", accent: "")
        return all.first { $0.id == stored } ?? all.first { $0.id == defaultID } ?? fallback
    }

    /// The bundled sample of `voice` saying a line, or nil when it is missing.
    static func sampleURL(for voice: AccountVoice) -> URL? {
        Bundle.main.url(forResource: voice.id, withExtension: "mp3")
    }
}
