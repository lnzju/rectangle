/// SavedLayout.swift

import CoreGraphics
import Foundation

enum LayoutSlot: Int, CaseIterable, Codable {
    case one = 1
    case two = 2
    case three = 3

    var saveAction: WindowAction {
        switch self {
        case .one: return .saveLayoutOne
        case .two: return .saveLayoutTwo
        case .three: return .saveLayoutThree
        }
    }

    var restoreAction: WindowAction {
        switch self {
        case .one: return .restoreLayoutOne
        case .two: return .restoreLayoutTwo
        case .three: return .restoreLayoutThree
        }
    }

    static func slot(saving action: WindowAction) -> LayoutSlot? {
        allCases.first { $0.saveAction == action }
    }

    static func slot(restoring action: WindowAction) -> LayoutSlot? {
        allCases.first { $0.restoreAction == action }
    }
}

struct SavedScreen: Codable, Equatable {
    var displayID: UInt32
    var frame: CGRect
    var displayUUID: UUID? = nil
}

struct SavedWindowPlacement: Codable, Equatable {
    var bundleIdentifier: String
    var title: String
    var frame: CGRect
    var displayID: UInt32
    var screenFrame: CGRect
    /// Stays the same when a display reconnects, unlike `displayID`.
    var displayUUID: UUID? = nil
}

struct SavedLayout: Codable, Equatable {
    var windows: [SavedWindowPlacement]
    var screens: [SavedScreen]

    /// For exported settings, which people share: window titles can name documents, pages and people.
    /// Without titles, windows still match by app and position.
    var withoutTitles: SavedLayout {
        var copy = self
        for index in copy.windows.indices { copy.windows[index].title = "" }
        return copy
    }
}

struct LayoutCandidate: Equatable {
    var index: Int
    var bundleIdentifier: String
    var title: String
    var frame: CGRect
}

enum LayoutGeometry {

    /// Place a saved frame onto the screen that holds it now.
    /// Same-size screens only shift by the origin change. A different size scales
    /// the frame so the arrangement keeps its proportions.
    static func mappedFrame(_ frame: CGRect, from source: CGRect, to destination: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0, destination.width > 0, destination.height > 0 else {
            return frame
        }
        if source.size == destination.size {
            return frame.offsetBy(dx: destination.minX - source.minX, dy: destination.minY - source.minY)
        }
        let scaleX = destination.width / source.width
        let scaleY = destination.height / source.height
        return CGRect(
            x: destination.minX + (frame.minX - source.minX) * scaleX,
            y: destination.minY + (frame.minY - source.minY) * scaleY,
            width: frame.width * scaleX,
            height: frame.height * scaleY
        )
    }

    /// Match saved windows to the windows that are open now.
    /// Exact app-and-title matches win. Remaining windows of the same app take
    /// the closest unused candidate, so a renamed document still lands nearby.
    static func assignments(placements: [SavedWindowPlacement], candidates: [LayoutCandidate]) -> [Int: Int] {
        var pairs = [(placement: Int, candidate: Int, distance: CGFloat, sameTitle: Bool)]()
        for (placementIndex, placement) in placements.enumerated() {
            for candidate in candidates where candidate.bundleIdentifier == placement.bundleIdentifier {
                pairs.append((placementIndex, candidate.index, distance(candidate.frame, placement.frame),
                              !candidate.title.isEmpty && candidate.title == placement.title))
            }
        }
        // Closest pairs first, so one window can't take a neighbour's better match.
        pairs.sort { ($0.distance, $0.placement, $0.candidate) < ($1.distance, $1.placement, $1.candidate) }

        var used = Set<Int>()
        var result = [Int: Int]()
        for pair in pairs.filter({ $0.sameTitle }) + pairs.filter({ !$0.sameTitle })
        where result[pair.placement] == nil && !used.contains(pair.candidate) {
            result[pair.placement] = pair.candidate
            used.insert(pair.candidate)
        }
        return result
    }

    /// Index of the screen holding most of `frame`.
    static func screenIndex(containing frame: CGRect, screens: [CGRect]) -> Int? {
        var best: (index: Int, area: CGFloat)?
        for (index, screen) in screens.enumerated() {
            let overlap = frame.intersection(screen)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) { best = (index, area) }
        }
        return best?.index
    }

    private static func distance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let dx = lhs.midX - rhs.midX
        let dy = lhs.midY - rhs.midY
        return dx * dx + dy * dy
    }
}
