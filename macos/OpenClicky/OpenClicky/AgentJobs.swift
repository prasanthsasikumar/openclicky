//
//  AgentJobs.swift
//  OpenClicky
//
//  The jobs the agent has finished, for the menu bar's "Finished Jobs" list. A job's card on the
//  island is only up while it runs, and the notice that it is done lasts ten seconds; after that
//  this list is where it can be found again. Each row opens the same result card the notice does.
//
//  The list is the agent's own threads (`openclicky threads list`), kept here so the menu opens
//  with it already filled in: read when the app starts, when a job ends, and when the menu opens.
//

import Combine
import Foundation

/// The pure part: which threads are jobs, and what a row says.
enum AgentJobsMenu {
    static let maximumRows = 10
    static let maximumTitleLength = 64

    /// The threads run in the work folder, newest first. Anything run elsewhere (a developer's own
    /// `openclicky run` in a project) is not one of this app's jobs.
    static func jobs(in threads: [OpenClickyThreadSummary], workspace: String, limit: Int = maximumRows) -> [OpenClickyThreadSummary] {
        let folder = URL(fileURLWithPath: workspace).standardizedFileURL.path
        return Array(threads
            .filter { URL(fileURLWithPath: $0.cwd).standardizedFileURL.path == folder }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(limit))
    }

    /// What was asked, as one short line: the first line of the request, without a brief's
    /// "Goal:" label, cut at a word.
    static func title(for preview: String) -> String {
        var line = preview.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        if line.lowercased().hasPrefix("goal:") { line = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        guard !line.isEmpty else { return "A job" }
        line = line.prefix(1).uppercased() + line.dropFirst()
        guard line.count > maximumTitleLength else { return line }
        let cut = String(line.prefix(maximumTitleLength))
        let atWord = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? cut
        return atWord.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
    }

    /// "10:05" for today, "Yesterday", else "6 Dec".
    static func when(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        if calendar.isDate(date, inSameDayAs: now) {
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday" }
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }

    static func rowTitle(for thread: OpenClickyThreadSummary, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        "\(title(for: thread.preview))  ·  \(when(thread.updatedDate, now: now, calendar: calendar, locale: locale))"
    }
}

/// The finished jobs, kept current for the menu.
@MainActor
final class AgentJobsStore {
    private(set) var jobs: [OpenClickyThreadSummary] = []
    private let agentClient = OpenClickyAgentClient()
    private var isRefreshing = false
    private var resultSubscription: AnyCancellable?

    init(companionManager: CompanionManager) {
        resultSubscription = companionManager.$lastAgentResult
            .dropFirst()
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    func refresh() {
        guard !isRefreshing, OpenClickyAgentClient.isToolInstalled else { return }
        isRefreshing = true
        Task {
            defer { isRefreshing = false }
            guard let threads = try? await agentClient.listThreads() else { return }
            jobs = AgentJobsMenu.jobs(in: threads, workspace: OpenClickyConfiguration.workspacePath)
        }
    }
}
