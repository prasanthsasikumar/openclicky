//
//  PhoneDeckHandTrackingFiles.swift
//  OpenClicky
//
//  The hand tracker the phone runs: Google's MediaPipe (Apache 2.0), a script, its WebAssembly
//  and a model, about 23 MB together. They are not in the app, since most people never switch
//  hand gestures on. The Mac fetches them once, when the switch is first turned on, and serves
//  them to the phone itself, so the phone needs no internet and asks nobody outside for code.
//
//  Each file is one exact version and is kept only if its SHA-256 matches the one written here:
//  the script runs in the page that holds the deck's key, so nothing unexpected may be served.
//

import Combine
import CryptoKit
import Foundation

struct PhoneDeckHandTrackingFile: Equatable {
    /// The name it is kept under and served as ("/hands/<name>").
    let name: String
    let sourceURL: URL
    let sha256: String
    let contentType: String
}

@MainActor
final class PhoneDeckHandTrackingFiles: ObservableObject {
    enum State: Equatable {
        case missing
        case downloading
        case ready
        case failed(String)
    }

    nonisolated static let libraryVersion = "1.3.0"
    nonisolated private static let libraryURL = "https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@\(libraryVersion)"

    nonisolated static let standardFiles: [PhoneDeckHandTrackingFile] = [
        PhoneDeckHandTrackingFile(name: "vision_bundle.mjs", sourceURL: URL(string: libraryURL + "/vision_bundle.mjs")!,
                                  sha256: "3fafd86d571630b39ca04db9b4c86e78b08cee5aade8896f67e6adc806c058f6", contentType: "text/javascript; charset=utf-8"),
        PhoneDeckHandTrackingFile(name: "vision_wasm_internal.js", sourceURL: URL(string: libraryURL + "/wasm/vision_wasm_internal.js")!,
                                  sha256: "63ccda62678e13d5070d638e067406717c299a6e72936979d7c6efc4ae9c272d", contentType: "text/javascript; charset=utf-8"),
        PhoneDeckHandTrackingFile(name: "vision_wasm_internal.wasm", sourceURL: URL(string: libraryURL + "/wasm/vision_wasm_internal.wasm")!,
                                  sha256: "c17c385bfc0000852dacf350f92c19a0e4bc353c2e17d96a866259bc9f68fe8e", contentType: "application/wasm"),
        PhoneDeckHandTrackingFile(name: "hand_landmarker.task",
                                  sourceURL: URL(string: "https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task")!,
                                  sha256: "fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1", contentType: "application/octet-stream"),
    ]

    /// ~/Library/Application Support/OpenClicky/PhoneDeck/hand-tracking-<version>
    static var standardFolderURL: URL {
        PhoneDeckKey.standardFileURL.deletingLastPathComponent().appendingPathComponent("hand-tracking-\(libraryVersion)")
    }

    @Published private(set) var state: State = .missing

    private let folderURL: URL
    private let files: [PhoneDeckHandTrackingFile]
    private let fetch: (URL) async throws -> Data
    private var bytesByName: [String: Data] = [:]

    init(folderURL: URL, files: [PhoneDeckHandTrackingFile] = PhoneDeckHandTrackingFiles.standardFiles,
         fetch: @escaping (URL) async throws -> Data = { try await URLSession.shared.data(from: $0).0 }) {
        self.folderURL = folderURL
        self.files = files
        self.fetch = fetch
    }

    static func sha256(of bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// The file to serve under this name, once every file is here and checked.
    func file(named name: String) -> (bytes: Data, contentType: String)? {
        guard state == .ready, let file = files.first(where: { $0.name == name }), let bytes = bytesByName[name] else { return nil }
        return (bytes, file.contentType)
    }

    /// Reads the files kept earlier, and fetches whichever are missing or no longer match.
    func makeReady() {
        guard state != .downloading, state != .ready else { return }
        state = .downloading
        Task { [weak self] in await self?.readOrFetchEveryFile() }
    }

    /// Lets go of the files in memory; the copies on disk stay for the next time.
    func release() {
        bytesByName = [:]
        state = .missing
    }

    private func readOrFetchEveryFile() async {
        var collectedBytesByName: [String: Data] = [:]
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        for file in files {
            let keptFileURL = folderURL.appendingPathComponent(file.name)
            if let keptBytes = try? Data(contentsOf: keptFileURL), Self.sha256(of: keptBytes) == file.sha256 {
                collectedBytesByName[file.name] = keptBytes
                continue
            }
            do {
                let fetchedBytes = try await fetch(file.sourceURL)
                guard Self.sha256(of: fetchedBytes) == file.sha256 else {
                    AppLog.append("phone deck: \(file.name) is not the file expected, and was not kept")
                    state = .failed("\(file.name) was not the file expected.")
                    return
                }
                try? fetchedBytes.write(to: keptFileURL, options: .atomic)
                collectedBytesByName[file.name] = fetchedBytes
            } catch {
                AppLog.append("phone deck: \(file.name) could not be fetched (\(error.localizedDescription))")
                state = .failed("The hand tracker could not be downloaded. Check the internet connection and switch this off and on.")
                return
            }
        }
        // Switched off while the files were on their way: they are on disk, and that is enough.
        guard state == .downloading else { return }
        bytesByName = collectedBytesByName
        state = .ready
        AppLog.append("phone deck: the hand tracker is ready")
    }
}
