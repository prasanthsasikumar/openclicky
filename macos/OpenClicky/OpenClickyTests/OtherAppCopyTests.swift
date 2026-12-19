//
//  OtherAppCopyTests.swift
//  OpenClickyTests
//

import Testing
@testable import OpenClicky

struct OtherAppCopyTests {
    @Test func ourOwnProcessIsNotAnotherCopy() {
        #expect(!OtherAppCopy.otherCopy(processIdentifier: 42, isTerminated: false, ownProcessIdentifier: 42))
    }

    @Test func aDifferentLiveProcessIsAnotherCopy() {
        #expect(OtherAppCopy.otherCopy(processIdentifier: 7, isTerminated: false, ownProcessIdentifier: 42))
    }

    @Test func aQuittingCopyDoesNotCount() {
        #expect(!OtherAppCopy.otherCopy(processIdentifier: 7, isTerminated: true, ownProcessIdentifier: 42))
    }

    @Test func noBundleIdentifierMeansNoOtherCopy() {
        #expect(OtherAppCopy.running(bundleIdentifier: nil, ownProcessIdentifier: 42) == nil)
    }
}
