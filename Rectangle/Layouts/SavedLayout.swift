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
}

struct SavedWindowPlacement: Codable, Equatable {
    var bundleIdentifier: String
    var title: String
    var frame: CGRect
    var displayID: UInt32
    var screenFrame: CGRect
}

struct SavedLayout: Codable, Equatable {
    var windows: [SavedWindowPlacement]
    var screens: [SavedScreen]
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
        var unused = Set(candidates.map(\.index))
        var result = [Int: Int]()

        for (placementIndex, placement) in placements.enumerated() {
            guard let match = candidates.first(where: {
                unused.contains($0.index)
                    && $0.bundleIdentifier == placement.bundleIdentifier
                    && !$0.title.isEmpty
                    && $0.title == placement.title
            }) else { continue }
            result[placementIndex] = match.index
            unused.remove(match.index)
        }

        for (placementIndex, placement) in placements.enumerated() where result[placementIndex] == nil {
            let sameApp = candidates.filter {
                unused.contains($0.index) && $0.bundleIdentifier == placement.bundleIdentifier
            }
            guard let match = sameApp.min(by: { distance($0.frame, placement.frame) < distance($1.frame, placement.frame) }) else {
                continue
            }
            result[placementIndex] = match.index
            unused.remove(match.index)
        }

        return result
    }

    private static func distance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let dx = lhs.midX - rhs.midX
        let dy = lhs.midY - rhs.midY
        return dx * dx + dy * dy
    }
}
