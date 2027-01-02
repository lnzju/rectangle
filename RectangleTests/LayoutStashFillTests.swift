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

    private func placement(_ title: String, x: CGFloat) -> SavedWindowPlacement {
        SavedWindowPlacement(bundleIdentifier: "app", title: title, frame: CGRect(x: x, y: 0, width: 100, height: 100), displayID: 1, screenFrame: .zero)
    }

    private func candidate(_ index: Int, _ title: String, x: CGFloat) -> LayoutCandidate {
        LayoutCandidate(index: index, bundleIdentifier: "app", title: title, frame: CGRect(x: x, y: 0, width: 100, height: 100))
    }

    func testIdenticalTitlesMatchByPosition() {
        let result = LayoutGeometry.assignments(placements: [placement("A", x: 0), placement("A", x: 1280)],
                                                candidates: [candidate(0, "A", x: 1280), candidate(1, "A", x: 0)])
        XCTAssertEqual(result, [0: 1, 1: 0])
    }

    func testClosestPairIsMatchedFirst() {
        let result = LayoutGeometry.assignments(placements: [placement("A", x: 700), placement("B", x: 900)],
                                                candidates: [candidate(0, "C", x: 850), candidate(1, "D", x: 0)])
        XCTAssertEqual(result, [0: 1, 1: 0])
    }

    func testScreenWithMostOverlapWins() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        XCTAssertEqual(LayoutGeometry.screenIndex(containing: CGRect(x: 950, y: 0, width: 400, height: 300), screens: screens), 1)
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

    func testRevealedWindowStaysUnderThePointer() {
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 25, width: 1360, height: 875)
        for edge in StashEdge.allCases {
            let stashed = StashGeometry.stashedFrame(window: window, screen: display, edge: edge, peek: 12)
            let peek = stashed.intersection(display)
            let revealed = StashGeometry.revealedFrame(window: window, visible: visible, edge: edge)
            let hold = StashGeometry.holdRect(revealed: revealed, screen: display, edge: edge)
            XCTAssertTrue(hold.contains(CGPoint(x: peek.midX, y: peek.midY)), edge.rawValue)
        }
    }

    func testStashOntoNeighbouringDisplayIsDetected() {
        let neighbour = CGRect(x: -1440, y: 25, width: 1440, height: 875)
        let left = StashGeometry.stashedFrame(window: window, screen: screen, edge: .left, peek: 12)
        let right = StashGeometry.stashedFrame(window: window, screen: screen, edge: .right, peek: 12)
        XCTAssertTrue(StashGeometry.spillsOntoOtherScreen(left, screen: screen, screens: [screen, neighbour]))
        XCTAssertFalse(StashGeometry.spillsOntoOtherScreen(right, screen: screen, screens: [screen, neighbour]))
    }

    func testSavedFrameOnAMissingDisplayMovesBackIntoView() {
        let onMissingDisplay = CGRect(x: 2000, y: 100, width: 400, height: 300)
        XCTAssertEqual(StashGeometry.reachableFrame(onMissingDisplay, screens: [screen], visible: screen),
                       CGRect(x: 1040, y: 100, width: 400, height: 300))
        XCTAssertEqual(StashGeometry.reachableFrame(window, screens: [screen], visible: screen), window)
        let tooBig = CGRect(x: 3000, y: 2000, width: 1600, height: 1000)
        XCTAssertEqual(StashGeometry.reachableFrame(tooBig, screens: [screen], visible: screen).origin, screen.origin)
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

    func testMaximizedWindowBehindIsIgnored() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let window = CGRect(x: 600, y: 300, width: 1000, height: 700)
        XCTAssertEqual(FillRemainingCalculation.filledFrame(window: window, screen: screen, obstacles: [screen], gap: 0), screen)
    }

    func testSlightOverlapIsTrimmedOnOneAxis() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let window = CGRect(x: 0, y: 0, width: 520, height: 400)
        let obstacle = CGRect(x: 500, y: 0, width: 500, height: 800)
        XCTAssertEqual(FillRemainingCalculation.filledFrame(window: window, screen: screen, obstacles: [obstacle], gap: 0),
                       CGRect(x: 0, y: 0, width: 500, height: 800))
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
        for key in ["savedLayoutOne", "savedLayoutTwo", "savedLayoutThree", "restoreLayoutOnDisplayChange", "lastLayoutSlot", "stashPeekSize"] {
            XCTAssertTrue(keys.contains(key), key)
        }
    }

    func testExportedLayoutsLeaveOutWindowTitles() throws {
        let saved = Defaults.layoutOne.typedValue
        defer { Defaults.layoutOne.typedValue = saved }
        let placement = SavedWindowPlacement(bundleIdentifier: "com.example.mail", title: "Private subject",
                                             frame: CGRect(x: 1, y: 2, width: 3, height: 4), displayID: 1, screenFrame: .zero)
        Defaults.layoutOne.typedValue = SavedLayout(windows: [placement], screens: [])

        let json = try XCTUnwrap(Defaults.encoded())
        XCTAssertFalse(json.contains("Private subject"))
        XCTAssertTrue(json.contains("com.example.mail"))
        XCTAssertEqual(Defaults.layoutOne.typedValue?.windows.first?.title, "Private subject")
        XCTAssertFalse(json.contains("stashedWindows"))
    }

    func testNewActionsHaveUrlNames() {
        let names = Set(WindowAction.active.map(\.name))
        for name in ["saveLayoutOne", "restoreLayoutThree", "stashBottom", "unstash", "fillRemaining"] {
            XCTAssertTrue(names.contains(name), name)
        }
    }
}
