//
//  AgentJobsTests.swift
//  OpenClickyTests
//
//  The menu bar's "Finished Jobs" list: which threads are jobs, and what a row says.
//

import Foundation
import Testing
@testable import OpenClicky

struct AgentJobsTests {
    private func thread(_ id: String, _ preview: String, cwd: String = "/Users/x/OpenClicky", updatedAt: Double) -> OpenClickyThreadSummary {
        OpenClickyThreadSummary(id: id, preview: preview, cwd: cwd, createdAt: updatedAt - 60, updatedAt: updatedAt, status: "notLoaded", modelProvider: "openclicky")
    }

    @Test func onlyTheWorkFoldersThreadsNewestFirst() {
        let threads = [
            thread("old", "a", updatedAt: 100),
            thread("elsewhere", "b", cwd: "/Users/x/Documents/project", updatedAt: 300),
            thread("new", "c", cwd: "/Users/x/OpenClicky/", updatedAt: 200),
        ]
        #expect(AgentJobsMenu.jobs(in: threads, workspace: "/Users/x/OpenClicky").map(\.id) == ["new", "old"])
        #expect(AgentJobsMenu.jobs(in: threads, workspace: "/Users/x/OpenClicky", limit: 1).map(\.id) == ["new"])
    }

    @Test func aRowSaysWhatWasAskedInOneShortLine() {
        #expect(AgentJobsMenu.title(for: "Goal: produce a shortlist of 8 designs.\n\nContext: …") == "Produce a shortlist of 8 designs.")
        #expect(AgentJobsMenu.title(for: "open my downloads folder") == "Open my downloads folder")
        #expect(AgentJobsMenu.title(for: "  \n") == "A job")
        let long = AgentJobsMenu.title(for: "Goal: produce a factual, sourced report on how long the EB-1A (extraordinary ability) US green card route currently takes")
        #expect(long == "Produce a factual, sourced report on how long the EB-1A…")
        #expect(long.count <= AgentJobsMenu.maximumTitleLength + 1)
    }

    @Test func whenItFinishedReadsAsTodayYesterdayOrADate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let locale = Locale(identifier: "en_GB")
        func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let now = date(8, 11)
        #expect(AgentJobsMenu.when(date(8, 10, 5), now: now, calendar: calendar, locale: locale) == "10:05")
        #expect(AgentJobsMenu.when(date(7, 23), now: now, calendar: calendar, locale: locale) == "Yesterday")
        #expect(AgentJobsMenu.when(date(6, 11), now: now, calendar: calendar, locale: locale) == "6 Dec")
        let row = AgentJobsMenu.rowTitle(for: thread("a", "Goal: rank the fixes", updatedAt: date(6, 11).timeIntervalSince1970), now: now, calendar: calendar, locale: locale)
        #expect(row == "Rank the fixes  ·  6 Dec")
    }

    /// A web job is named as one; a files job is the tool's default, so an older tool still runs it.
    @Test func aWebJobSaysSoToTheTool() {
        let plain = OpenClickyAgentClient.runArguments(task: "tidy downloads", workspace: "/w", screenshotPath: nil, threadId: nil, model: nil, access: .files)
        #expect(plain == ["run", "tidy downloads", "--events", "--cwd", "/w"])
        let web = OpenClickyAgentClient.runArguments(task: "t", workspace: "/w", screenshotPath: "/s.jpg", threadId: "th", model: "m", access: .web)
        #expect(web == ["run", "t", "--events", "--cwd", "/w", "--access", "web", "--image", "/s.jpg", "--thread", "th", "--model", "m"])
    }
}
