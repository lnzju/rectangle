/// LayoutStashFillTests.swift

import XCTest
@testable import Rectangle

final class LayoutGeometryTests: XCTestCase {

    func testSameSizeScreenOnlyShiftsTheFrame() {
        let saved = CGRect(x: 100, y: 40, width: 400, height: 300)
        let source = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let destination = CGRect(x: 1440, y: 0, width: 1440, height: 900)
        let mapped = LayoutGeometry.mappedFrame(saved, from: source, to: destination)
        XCTAssertEqual(mapped, CGRect(x: 1540, y: 40, width: 400, height: 300))
    }

    func testDifferentScreenSizeScalesTheFrame() {
        let saved = CGRect(x: 0, y: 0, width: 720, height: 450)
        let source = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let destination = CGRect(x: 0, y: 0, width: 2880, height: 1800)
        let mapped = LayoutGeometry.mappedFrame(saved, from: source, to: destination)
        XCTAssertEqual(mapped, CGRect(x: 0, y: 0, width: 1440, height: 900))
    }

    func testTitleMatchBeatsACloserWindowOfTheSameApp() {
        let placements = [
            SavedWindowPlacement(bundleIdentifier: "com.apple.Safari", title: "Docs", frame: CGRect(x: 0, y: 0, width: 100, height: 100), displayID: 1, screenFrame: .zero)
        ]
        let candidates = [
            LayoutCandidate(index: 0, bundleIdentifier: "com.apple.Safari", title: "Mail", frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
            LayoutCandidate(index: 1, bundleIdentifier: "com.apple.Safari", title: "Docs", frame: CGRect(x: 800, y: 0, width: 100, height: 100))
        ]
        XCTAssertEqual(LayoutGeometry.assignments(placements: placements, candidates: candidates), [0: 1])
    }

    func testSameAppFallsBackToTheClosestUnusedWindow() {
        let placements = [
            SavedWindowPlacement(bundleIdentifier: "com.apple.Terminal", title: "Old", frame: CGRect(x: 10, y: 10, width: 200, height: 200), displayID: 1, screenFrame: .zero),
            SavedWindowPlacement(bundleIdentifier: "com.apple.Terminal", title: "Other", frame: CGRect(x: 500, y: 10, width: 200, height: 200), displayID: 1, screenFrame: .zero)
        ]
        let candidates = [
            LayoutCandidate(index: 0, bundleIdentifier: "com.apple.Terminal", title: "Now", frame: CGRect(x: 480, y: 20, width: 200, height: 200)),
            LayoutCandidate(index: 1, bundleIdentifier: "com.apple.Terminal", title: "Also", frame: CGRect(x: 20, y: 20, width: 200, height: 200))
        ]
        XCTAssertEqual(LayoutGeometry.assignments(placements: placements, candidates: candidates), [0: 1, 1: 0])
    }

    func testUnmatchedPlacementIsLeftOut() {
        let placements = [
            SavedWindowPlacement(bundleIdentifier: "com.apple.Safari", title: "Docs", frame: .zero, displayID: 1, screenFrame: .zero)
        ]
        let candidates = [
            LayoutCandidate(index: 0, bundleIdentifier: "com.apple.Notes", title: "Docs", frame: .zero)
        ]
        XCTAssertTrue(LayoutGeometry.assignments(placements: placements, candidates: candidates).isEmpty)
    }
}

final class StashGeometryTests: XCTestCase {

    private let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    private let window = CGRect(x: 200, y: 100, width: 400, height: 300)

    func testLeftStashLeavesAPeekOnScreen() {
        let stashed = StashGeometry.stashedFrame(window: window, screen: screen, edge: .left, peek: 12)
        XCTAssertEqual(stashed.maxX, screen.minX + 12)
        XCTAssertEqual(stashed.origin.y, window.origin.y)
        XCTAssertEqual(stashed.size, window.size)
    }

    func testRightAndBottomStashUseTheFarEdges() {
        let right = StashGeometry.stashedFrame(window: window, screen: screen, edge: .right, peek: 10)
        XCTAssertEqual(right.minX, screen.maxX - 10)
        let bottom = StashGeometry.stashedFrame(window: window, screen: screen, edge: .bottom, peek: 10)
        XCTAssertEqual(bottom.minY, screen.maxY - 10)
    }

    func testMostlyOffscreenWindowIsDetected() {
        let screens = [screen]
        XCTAssertFalse(StashGeometry.isMostlyOffscreen(window, screens: screens))
        let hidden = CGRect(x: -380, y: 100, width: 400, height: 300)
        XCTAssertTrue(StashGeometry.isMostlyOffscreen(hidden, screens: screens))
    }
}

final class FillRemainingTests: XCTestCase {

    func testWindowGrowsIntoTheEmptySideOfTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let window = CGRect(x: 0, y: 0, width: 400, height: 800)
        let obstacle = CGRect(x: 700, y: 0, width: 300, height: 800)
        let filled = FillRemainingCalculation.filledFrame(window: window, screen: screen, obstacles: [obstacle], gap: 0)
        XCTAssertEqual(filled, CGRect(x: 0, y: 0, width: 700, height: 800))
    }

    func testGapIsKeptBesideAnObstacle() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let window = CGRect(x: 0, y: 0, width: 200, height: 400)
        let obstacle = CGRect(x: 600, y: 0, width: 400, height: 800)
        let filled = FillRemainingCalculation.filledFrame(window: window, screen: screen, obstacles: [obstacle], gap: 10)
        XCTAssertEqual(filled.minX, 10)
        XCTAssertEqual(filled.maxX, 590)
    }
}

final class NewWindowActionFeatureTests: XCTestCase {

    func testLayoutStashAndFillAreNotAppliedToNewWindows() {
        for name in ["save-layout-one", "restore-layout-one", "stash-left", "unstash", "fill-remaining"] {
            XCTAssertNil(NewWindowActionPolicy.action(named: name), name)
        }
    }

    func testNewActionsExportWithTheRestOfTheDefaults() {
        let keys = Defaults.array.map(\.key)
        for key in ["savedLayoutOne", "savedLayoutTwo", "savedLayoutThree", "restoreLayoutOnDisplayChange", "stashedWindows", "stashPeekSize"] {
            XCTAssertTrue(keys.contains(key), key)
        }
    }

    func testNewActionsHaveUrlNames() {
        let names = Set(WindowAction.active.map(\.name))
        for name in ["saveLayoutOne", "restoreLayoutThree", "stashTop", "unstash", "fillRemaining"] {
            XCTAssertTrue(names.contains(name), name)
        }
    }
}
