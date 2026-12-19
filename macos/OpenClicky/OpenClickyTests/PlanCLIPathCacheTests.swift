//
//  PlanCLIPathCacheTests.swift
//  OpenClickyTests
//
//  Where a plan's command-line tool was found is remembered between questions: looking it up
//  starts a login shell and each copy's `--version`, about half a second before every answer.
//

import Foundation
import Testing
@testable import OpenClicky

/// Counts lookups and answers with whatever path it currently holds.
private actor CountingLocator {
    private(set) var lookupCount = 0
    var pathToReturn: String?
    var delayNanoseconds: UInt64 = 0

    init(pathToReturn: String?) { self.pathToReturn = pathToReturn }

    func setPath(_ path: String?) { pathToReturn = path }
    func setDelay(nanoseconds: UInt64) { delayNanoseconds = nanoseconds }

    func locate() async -> String? {
        lookupCount += 1
        if delayNanoseconds > 0 { try? await Task.sleep(nanoseconds: delayNanoseconds) }
        return pathToReturn
    }
}

struct PlanCLIPathCacheTests {
    private let everyFileIsThere: @Sendable (String) -> Bool = { _ in true }

    @Test func aSecondQuestionReusesThePathWithoutLookingAgain() async {
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: everyFileIsThere)
        let locator = CountingLocator(pathToReturn: "/fake/bin/claude")
        let start = Date()

        let first = await cache.path(named: "claude", now: start) { await locator.locate() }
        let second = await cache.path(named: "claude", now: start.addingTimeInterval(30)) { await locator.locate() }

        #expect(first == "/fake/bin/claude")
        #expect(second == "/fake/bin/claude")
        #expect(await locator.lookupCount == 1)
    }

    @Test func thePathIsLookedUpAgainOnceItIsOld() async {
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: everyFileIsThere)
        let locator = CountingLocator(pathToReturn: "/old/bin/claude")
        let start = Date()

        _ = await cache.path(named: "claude", now: start) { await locator.locate() }
        await locator.setPath("/new/bin/claude")
        let later = await cache.path(named: "claude", now: start.addingTimeInterval(601)) { await locator.locate() }

        #expect(later == "/new/bin/claude")
        #expect(await locator.lookupCount == 2)
    }

    @Test func aRemovedToolIsLookedUpAgainAtOnce() async {
        let removedPaths = RemovedPaths()
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: { !removedPaths.contains($0) })
        let locator = CountingLocator(pathToReturn: "/old/bin/claude")
        let start = Date()

        _ = await cache.path(named: "claude", now: start) { await locator.locate() }
        removedPaths.insert("/old/bin/claude")
        await locator.setPath("/new/bin/claude")
        let afterRemoval = await cache.path(named: "claude", now: start.addingTimeInterval(5)) { await locator.locate() }

        #expect(afterRemoval == "/new/bin/claude")
        #expect(await locator.lookupCount == 2)
    }

    @Test func notFoundIsNeverRemembered() async {
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: everyFileIsThere)
        let locator = CountingLocator(pathToReturn: nil)
        let start = Date()

        let beforeInstall = await cache.path(named: "claude", now: start) { await locator.locate() }
        await locator.setPath("/fake/bin/claude")
        let afterInstall = await cache.path(named: "claude", now: start.addingTimeInterval(1)) { await locator.locate() }

        #expect(beforeInstall == nil)
        #expect(afterInstall == "/fake/bin/claude")
    }

    @Test func refreshingLooksAgainAndReplacesWhatWasRemembered() async {
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: everyFileIsThere)
        let locator = CountingLocator(pathToReturn: "/old/bin/claude")
        let start = Date()

        _ = await cache.path(named: "claude", now: start) { await locator.locate() }
        await locator.setPath("/new/bin/claude")
        let refreshed = await cache.path(named: "claude", refreshing: true, now: start.addingTimeInterval(1)) { await locator.locate() }
        let afterRefresh = await cache.path(named: "claude", now: start.addingTimeInterval(2)) { await locator.locate() }

        #expect(refreshed == "/new/bin/claude")
        #expect(afterRefresh == "/new/bin/claude")
        #expect(await locator.lookupCount == 2)
    }

    @Test func twoQuestionsAtOnceShareOneLookup() async {
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: everyFileIsThere)
        let locator = CountingLocator(pathToReturn: "/fake/bin/claude")
        await locator.setDelay(nanoseconds: 200_000_000)

        async let first = cache.path(named: "claude") { await locator.locate() }
        async let second = cache.path(named: "claude") { await locator.locate() }
        let paths = await [first, second]

        #expect(paths == ["/fake/bin/claude", "/fake/bin/claude"])
        #expect(await locator.lookupCount == 1)
    }

    @Test func eachToolIsRememberedByItsOwnName() async {
        let cache = PlanCLIPathCache(lifetimeSeconds: 600, isExecutableFile: everyFileIsThere)

        let claude = await cache.path(named: "claude") { "/fake/bin/claude" }
        let codex = await cache.path(named: "codex") { "/fake/bin/codex" }

        #expect(claude == "/fake/bin/claude")
        #expect(codex == "/fake/bin/codex")
    }
}

/// Paths a test has "uninstalled", readable from the cache's file check.
private final class RemovedPaths: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: Set<String> = []
    func insert(_ path: String) { lock.lock(); paths.insert(path); lock.unlock() }
    func contains(_ path: String) -> Bool { lock.lock(); defer { lock.unlock() }; return paths.contains(path) }
}
