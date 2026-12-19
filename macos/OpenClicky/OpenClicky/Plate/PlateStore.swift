//
//  PlateStore.swift
//  OpenClicky
//
//  The day's cards on disk: `~/Library/Application Support/OpenClicky/Plate/today.json`, and the
//  batch before it as `previous.json`, which is what the next morning's request reads back.
//  `history.json` keeps what was said to each card for three weeks (`PlateLedger`), so a job that
//  was done is not offered again two mornings later.
//

import Foundation

struct PlateStore {
    let folder: URL

    static var standard: PlateStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return PlateStore(folder: support.appendingPathComponent("OpenClicky/Plate", isDirectory: true))
    }

    private var todayURL: URL { folder.appendingPathComponent("today.json") }
    private var previousURL: URL { folder.appendingPathComponent("previous.json") }

    func loadCurrent() -> PlateBatch? { load(todayURL) }
    func loadPrevious() -> PlateBatch? { load(previousURL) }

    private var historyURL: URL { folder.appendingPathComponent("history.json") }

    /// The cards decided in the last three weeks, oldest first.
    func loadLedger() -> [PlateLedgerEntry] {
        guard let data = try? Data(contentsOf: historyURL) else { return [] }
        return (try? JSONDecoder().decode([PlateLedgerEntry].self, from: data)) ?? []
    }

    /// Saves the batch. A batch for a new day moves the one on disk to `previous.json` first.
    func save(_ batch: PlateBatch, now: Date = Date()) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The batches already on disk go into the ledger too: an install from before the ledger
        // existed starts with what its two files still know.
        var ledger = loadLedger()
        for known in [loadPrevious(), loadCurrent(), batch].compactMap({ $0 }) {
            ledger = PlateLedger.merging(ledger, with: known, now: now)
        }
        if let current = loadCurrent(), current.dayKey != batch.dayKey {
            write(current, to: previousURL)
        }
        write(batch, to: todayURL)
        write(ledger, to: historyURL)
    }

    private func load(_ url: URL) -> PlateBatch? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PlateBatch.self, from: data)
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
