//
//  AccountVoicesTests.swift
//  OpenClickyTests
//
//  The free voice's gallery (AccountVoices.swift): the bundled list, what a stored choice resolves
//  to, the samples, the /tts body, and that choosing a voice also makes the free voice speak.
//

import AVFoundation
import Foundation
import Testing
@testable import OpenClicky

struct AccountVoicesTests {
    @Test func theBundledListHasSixteenVoicesWithSarahFirstAndDefault() {
        #expect(AccountVoices.all.count == 16)
        #expect(AccountVoices.all.first?.name == "Sarah")
        #expect(AccountVoices.defaultID == "EXAVITQu4vr4xnSDxMaL")
    }

    @Test func aMissingOrRetiredChoiceResolvesToTheDefault() {
        #expect(AccountVoices.resolved(nil).id == AccountVoices.defaultID)
        #expect(AccountVoices.resolved("21m00Tcm4TlvDq8ikWAM").id == AccountVoices.defaultID)
        #expect(AccountVoices.resolved("SAz9YHcvj6GT2YYXdXww").name == "River")
    }

    @Test func everyVoiceHasABundledSample() {
        for voice in AccountVoices.all { #expect(AccountVoices.sampleURL(for: voice) != nil, "\(voice.name)") }
    }

    @Test func theFreeVoiceBodyCarriesTextVoiceAndLanguageOnly() throws {
        let data = try CloudVoiceRequests.accountSpeechBody(text: "hi", voiceID: "SAz9YHcvj6GT2YYXdXww", languageCode: "ml")
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(body == ["text": "hi", "voice_id": "SAz9YHcvj6GT2YYXdXww", "language": "ml"])
    }

    @Test func theChosenVoiceSurvivesSavingTheSettings() throws {
        var settings = OpenClickyShellSettings()
        settings.accountVoiceID = "JBFqnCBsd6RMkjVDRZzb"
        let decoded = try JSONDecoder().decode(OpenClickyShellSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.accountVoiceID == "JBFqnCBsd6RMkjVDRZzb")
    }

    @Test func choosingAVoiceAlsoMakesTheFreeVoiceSpeak() {
        var settings = OpenClickyShellSettings()
        settings.speechVoice = "openai"
        let river = AccountVoices.resolved("SAz9YHcvj6GT2YYXdXww")
        AccountVoiceChoice.apply(river, to: &settings)
        #expect(settings.accountVoiceID == river.id)
        #expect(SpeechVoiceChoice(stored: settings.speechVoice) == .account)
    }

    @Test @MainActor func aMissingSampleIsSkippedNotFatal() {
        let player = AccountVoiceSamplePlayer()
        #expect(!player.play(AccountVoices.resolved(nil), sampleURL: nil))
    }

    @Test @MainActor func aNewSampleStopsTheOneBeforeIt() throws {
        let player = AccountVoiceSamplePlayer()
        let sarah = AccountVoices.resolved(nil), river = AccountVoices.resolved("SAz9YHcvj6GT2YYXdXww")
        #expect(player.play(sarah, sampleURL: AccountVoices.sampleURL(for: sarah), volume: 0))
        let first = try #require(player.current)
        #expect(player.play(river, sampleURL: AccountVoices.sampleURL(for: river), volume: 0))
        #expect(!first.isPlaying)
        #expect(player.current !== first)
        player.stop()
    }

    @Test func theGalleryShowsOnlyWhileTheFreeVoiceSpeaks() {
        #expect(AccountVoiceGallery.isShown(hasAccount: true, speaking: .account))
        #expect(!AccountVoiceGallery.isShown(hasAccount: true, speaking: .kokoro))
        #expect(!AccountVoiceGallery.isShown(hasAccount: true, speaking: .openAI))
        #expect(!AccountVoiceGallery.isShown(hasAccount: false, speaking: .account))
    }
}
