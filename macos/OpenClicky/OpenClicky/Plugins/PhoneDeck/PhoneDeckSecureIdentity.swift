//
//  PhoneDeckSecureIdentity.swift
//  OpenClicky
//
//  The certificate behind the phone deck's encrypted listener. A phone's browser hands a page
//  the camera only over https, so hand gestures need one. No authority vouches for a Mac on
//  somebody's Wi-Fi, so the certificate is signed by itself: made once on this Mac, kept beside
//  the deck's key, and the phone shows its "not private" warning the first time, which the
//  person accepts. What it buys is the camera and an encrypted link; who may use the deck is
//  still decided by pairing.
//
//  The certificate is made by the system's own `openssl`, which every Mac has, rather than by
//  several hundred lines of certificate encoding here.
//

import Foundation
import Security

enum PhoneDeckSecureIdentity {
    /// Phones refuse outright a certificate that claims to last longer than this many days.
    static let certificateLifetimeDays = 397
    /// A stored certificate older than this is replaced before it runs out.
    static let replacedAfterDays = 360
    /// The file holds its own private key, so the passphrase protects nothing; the file is
    /// readable by this account only.
    private static let filePassphrase = "openclicky-phone-deck"

    /// ~/Library/Application Support/OpenClicky/PhoneDeck/secure-identity.p12
    static var standardFileURL: URL {
        PhoneDeckKey.standardFileURL.deletingLastPathComponent().appendingPathComponent("secure-identity.p12")
    }

    /// The stored identity, or a new one if there is none, it is old, or it no longer reads.
    /// Nil if one could not be made; the deck then has no encrypted listener.
    static func loadOrCreate(at fileURL: URL, now: Date = Date()) -> SecIdentity? {
        if let fileAttributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let madeAt = fileAttributes[.creationDate] as? Date,
           now.timeIntervalSince(madeAt) < TimeInterval(replacedAfterDays) * 86_400,
           let storedIdentity = identity(fromFileAt: fileURL) {
            return storedIdentity
        }
        guard makeIdentityFile(at: fileURL) else { return nil }
        return identity(fromFileAt: fileURL)
    }

    static func identity(fromFileAt fileURL: URL) -> SecIdentity? {
        guard let fileBytes = try? Data(contentsOf: fileURL) else { return nil }
        var importOptions: [String: Any] = [kSecImportExportPassphrase as String: filePassphrase]
        // Read into memory only: the identity has no business in the person's keychain. Before
        // macOS 15 there is no such choice and it is added there.
        if #available(macOS 15.0, *) { importOptions[kSecImportToMemoryOnly as String] = true }
        var importedItems: CFArray?
        guard SecPKCS12Import(fileBytes as CFData, importOptions as CFDictionary, &importedItems) == errSecSuccess,
              let firstItem = (importedItems as? [[String: Any]])?.first,
              let importedIdentity = firstItem[kSecImportItemIdentity as String] else { return nil }
        // The dictionary's value is typed Any; it is always a SecIdentity for this key.
        return (importedIdentity as! SecIdentity)
    }

    private static func makeIdentityFile(at fileURL: URL) -> Bool {
        let fileManager = FileManager.default
        let workFolderURL = fileManager.temporaryDirectory.appendingPathComponent("openclicky-phone-deck-\(UUID().uuidString)")
        guard (try? fileManager.createDirectory(at: workFolderURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return false }
        defer { try? fileManager.removeItem(at: workFolderURL) }
        let privateKeyPath = workFolderURL.appendingPathComponent("key.pem").path
        let certificatePath = workFolderURL.appendingPathComponent("certificate.pem").path
        let newFilePath = workFolderURL.appendingPathComponent("identity.p12").path

        guard runOpenSSL(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", privateKeyPath, "-out", certificatePath,
                          "-days", String(certificateLifetimeDays), "-subj", "/CN=OpenClicky phone deck",
                          "-addext", "subjectAltName=DNS:openclicky.local", "-addext", "extendedKeyUsage=serverAuth"]),
              runOpenSSL(["pkcs12", "-export", "-inkey", privateKeyPath, "-in", certificatePath, "-out", newFilePath, "-passout", "pass:" + filePassphrase]) else {
            AppLog.append("phone deck: the certificate for the encrypted listener could not be made")
            return false
        }
        try? fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: fileURL)
        guard (try? fileManager.moveItem(atPath: newFilePath, toPath: fileURL.path)) != nil else { return false }
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        AppLog.append("phone deck: made a certificate for the encrypted listener")
        return true
    }

    private static func runOpenSSL(_ arguments: [String]) -> Bool {
        let openSSL = Process()
        openSSL.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        openSSL.arguments = arguments
        openSSL.standardOutput = FileHandle.nullDevice
        openSSL.standardError = FileHandle.nullDevice
        guard (try? openSSL.run()) != nil else { return false }
        openSSL.waitUntilExit()
        return openSSL.terminationStatus == 0
    }
}
