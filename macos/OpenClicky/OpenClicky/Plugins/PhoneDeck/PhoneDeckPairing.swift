//
//  PhoneDeckPairing.swift
//  OpenClicky
//
//  Who may use the phone deck. A phone proves it is the person's by typing a six-digit code the
//  Mac is showing; it is then handed the deck's key, which it sends with everything after. The
//  code works once, for ten minutes, and five wrong guesses end it. The key is long and random,
//  kept in a file only this user can read, and replaced when the person asks to forget all
//  phones. Pure apart from the key's file: the clock and the random numbers are passed in.
//

import Foundation

struct PhoneDeckPairing {
    static let codeLifetimeSeconds: TimeInterval = 600
    static let wrongGuessesAllowed = 5

    enum RedeemResult: Equatable {
        case accepted
        case wrongCode
        /// No code is showing, or it ran out, or it was guessed at too often.
        case noCodeIsActive
    }

    private(set) var activeCode: String?
    private(set) var activeCodeExpiresAt: Date?
    private var wrongGuessCount = 0

    /// Shows a new code, replacing any other.
    mutating func startNewCode(now: Date, randomSixDigits: () -> Int = { Int.random(in: 0..<1_000_000) }) -> String {
        let newCode = String(format: "%06d", randomSixDigits() % 1_000_000)
        activeCode = newCode
        activeCodeExpiresAt = now.addingTimeInterval(Self.codeLifetimeSeconds)
        wrongGuessCount = 0
        return newCode
    }

    /// The code still showing at `now`, nil once it ran out.
    mutating func codeStillShowing(now: Date) -> String? {
        if let activeCodeExpiresAt, now >= activeCodeExpiresAt { clear() }
        return activeCode
    }

    mutating func redeem(code typedCode: String, now: Date) -> RedeemResult {
        guard let codeShowing = codeStillShowing(now: now) else { return .noCodeIsActive }
        guard PhoneDeckKey.matches(typedCode, codeShowing) else {
            wrongGuessCount += 1
            if wrongGuessCount >= Self.wrongGuessesAllowed { clear() }
            return .wrongCode
        }
        clear()
        return .accepted
    }

    mutating func clear() {
        activeCode = nil
        activeCodeExpiresAt = nil
        wrongGuessCount = 0
    }
}

/// The deck's key: what a paired phone sends with every request.
enum PhoneDeckKey {
    /// Compares every character whatever the first difference, so the time taken says nothing
    /// about how much of a guess was right.
    static func matches(_ candidate: String, _ expected: String) -> Bool {
        let candidateBytes = Array(candidate.utf8), expectedBytes = Array(expected.utf8)
        guard candidateBytes.count == expectedBytes.count else { return false }
        var difference: UInt8 = 0
        for byteIndex in 0..<expectedBytes.count {
            difference |= candidateBytes[byteIndex] ^ expectedBytes[byteIndex]
        }
        return difference == 0
    }

    static func makeNew() -> String {
        var randomBytes = [UInt8](repeating: 0, count: 24)
        for byteIndex in randomBytes.indices { randomBytes[byteIndex] = UInt8.random(in: 0...255) }
        return randomBytes.map { String(format: "%02x", $0) }.joined()
    }

    /// ~/Library/Application Support/OpenClicky/PhoneDeck/key
    static var standardFileURL: URL {
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return applicationSupport.appendingPathComponent("OpenClicky/PhoneDeck/key")
    }

    /// The key in `fileURL`, made and written (readable by this user only) the first time.
    static func loadOrCreate(at fileURL: URL) -> String {
        if let storedKey = try? String(contentsOf: fileURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), storedKey.count >= 32 {
            return storedKey
        }
        return replace(at: fileURL)
    }

    /// A new key in `fileURL`: every phone paired before must pair again.
    @discardableResult
    static func replace(at fileURL: URL) -> String {
        let newKey = makeNew()
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: fileURL.path, contents: Data(newKey.utf8), attributes: [.posixPermissions: 0o600])
        return newKey
    }
}
