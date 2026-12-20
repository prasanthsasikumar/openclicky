import CoreGraphics
import Testing
@testable import OpenClicky

struct WindowLayoutTests {
    let area = CGRect(x: 0, y: 25, width: 1200, height: 800)

    @Test func twoWindowsAreLeftAndRightHalves() {
        #expect(WindowLayout.frames(count: 2, in: area) == [
            CGRect(x: 0, y: 25, width: 600, height: 800),
            CGRect(x: 600, y: 25, width: 600, height: 800),
        ])
    }

    @Test func threeWindowsAreThirdsSideBySide() {
        let frames = WindowLayout.frames(count: 3, in: area)
        #expect(frames.map(\.width) == [400, 400, 400])
        #expect(frames.map(\.minX) == [0, 400, 800])
        #expect(frames.allSatisfy { $0.height == 800 })
    }

    @Test func sixWindowsAreThreeAcrossTwoDown() {
        let frames = WindowLayout.frames(count: 6, in: area)
        #expect(frames.count == 6)
        #expect(frames.allSatisfy { $0.width == 400 && $0.height == 400 })
        #expect(frames[3] == CGRect(x: 0, y: 425, width: 400, height: 400))
    }

    @Test func fiveWindowsFillTheLastRowWider() {
        let frames = WindowLayout.frames(count: 5, in: area)
        #expect(frames.prefix(3).allSatisfy { $0.width == 400 })
        #expect(frames.suffix(2).allSatisfy { $0.width == 600 && $0.minY == 425 })
    }

    @Test func noWindowsNoFrames() {
        #expect(WindowLayout.frames(count: 0, in: area).isEmpty)
        #expect(WindowLayout.frames(count: 1, in: area) == [area])
    }

    @Test func theTerminalMeansITermWhenOnlyITermRuns() {
        let apps = [RunningAppName(processIdentifier: 7, localizedName: "iTerm2", bundleIdentifier: "com.googlecode.iterm2"),
                    RunningAppName(processIdentifier: 8, localizedName: "Google Chrome", bundleIdentifier: "com.google.Chrome")]
        #expect(WindowLayout.processIDs(ofAppNamed: "the terminal", among: apps) == [7])
        #expect(WindowLayout.processIDs(ofAppNamed: "iterm", among: apps) == [7])
        #expect(WindowLayout.processIDs(ofAppNamed: "chrome", among: apps) == [8])
    }

    @Test func premiereIsFoundFromItsShortName() {
        let apps = [RunningAppName(processIdentifier: 9, localizedName: "Adobe Premiere Pro 2026", bundleIdentifier: "com.adobe.PremierePro.26")]
        #expect(WindowLayout.processIDs(ofAppNamed: "Premiere Pro", among: apps) == [9])
        #expect(WindowLayout.processIDs(ofAppNamed: "premiere", among: apps) == [9])
    }

    @Test func theNamedWindowTakesItsSideAndTheOtherTheRest() {
        let halves = WindowLayout.frames(namedOn: .right, in: area)
        #expect(halves.named == CGRect(x: 600, y: 25, width: 600, height: 800))
        #expect(halves.other == CGRect(x: 0, y: 25, width: 600, height: 800))
        #expect(WindowLayout.frames(namedOn: .left, in: area).named.minX == 0)
    }
}
