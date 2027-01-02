/// StashGeometry.swift

import CoreGraphics

/// macOS keeps a window's title bar below the top of the display, so there is no top edge.
enum StashEdge: String, Codable, CaseIterable {
    case left
    case right
    case bottom

    var action: WindowAction {
        switch self {
        case .left: return .stashLeft
        case .right: return .stashRight
        case .bottom: return .stashBottom
        }
    }

    static func edge(for action: WindowAction) -> StashEdge? {
        allCases.first { $0.action == action }
    }
}

enum StashGeometry {

    /// Leave `peek` points of the window on `screen`. Coordinates are AX
    /// (origin at the top-left of the primary display, y grows downward).
    static func stashedFrame(window: CGRect, screen: CGRect, edge: StashEdge, peek: CGFloat) -> CGRect {
        let peek = max(1, min(peek, min(window.width, window.height)))
        var frame = window
        switch edge {
        case .left:
            frame.origin.x = screen.minX - window.width + peek
            frame.origin.y = clamped(window.minY, min: screen.minY, max: screen.maxY - window.height)
        case .right:
            frame.origin.x = screen.maxX - peek
            frame.origin.y = clamped(window.minY, min: screen.minY, max: screen.maxY - window.height)
        case .bottom:
            frame.origin.y = screen.maxY - peek
            frame.origin.x = clamped(window.minX, min: screen.minX, max: screen.maxX - window.width)
        }
        return frame
    }

    /// Where a hovered window slides out: flush with its edge, so it stays under the pointer.
    static func revealedFrame(window: CGRect, visible: CGRect, edge: StashEdge) -> CGRect {
        var frame = window
        frame.origin.x = clamped(window.minX, min: visible.minX, max: visible.maxX - window.width)
        frame.origin.y = clamped(window.minY, min: visible.minY, max: visible.maxY - window.height)
        switch edge {
        case .left: frame.origin.x = visible.minX
        case .right: frame.origin.x = max(visible.minX, visible.maxX - window.width)
        case .bottom: frame.origin.y = max(visible.minY, visible.maxY - window.height)
        }
        return frame
    }

    /// The area that keeps a revealed window open, reaching all the way to the display edge.
    static func holdRect(revealed: CGRect, screen: CGRect, edge: StashEdge, slop: CGFloat = 12) -> CGRect {
        var rect = revealed
        switch edge {
        case .left: rect = rect.union(CGRect(x: screen.minX, y: revealed.minY, width: 1, height: revealed.height))
        case .right: rect = rect.union(CGRect(x: screen.maxX - 1, y: revealed.minY, width: 1, height: revealed.height))
        case .bottom: rect = rect.union(CGRect(x: revealed.minX, y: screen.maxY - 1, width: revealed.width, height: 1))
        }
        return rect.insetBy(dx: -slop, dy: -slop)
    }

    /// The strip of a stashed window that stays on screen, grown so the cursor can hit it.
    static func peekRect(stashed: CGRect, screen: CGRect, slop: CGFloat = 6) -> CGRect {
        let visible = stashed.intersection(screen)
        guard !visible.isNull else { return .null }
        return visible.insetBy(dx: -slop, dy: -slop)
    }

    /// Whether a stashed window would land on a neighbouring display.
    static func spillsOntoOtherScreen(_ stashed: CGRect, screen: CGRect, screens: [CGRect]) -> Bool {
        screens.contains { $0 != screen && area(stashed.intersection($0)) > 0 }
    }

    static func isMostlyOffscreen(_ frame: CGRect, screens: [CGRect]) -> Bool {
        let total = area(frame)
        guard total > 0 else { return true }
        let visible = screens.reduce(CGFloat(0)) { $0 + area(frame.intersection($1)) }
        return visible < total * 0.5
    }

    /// A frame to put a window back at. A saved frame can lie on a display that is gone,
    /// in which case the window goes inside `visible`, with its top-left corner in view.
    static func reachableFrame(_ frame: CGRect, screens: [CGRect], visible: CGRect) -> CGRect {
        guard isMostlyOffscreen(frame, screens: screens) else { return frame }
        var fitted = frame
        fitted.origin.x = clamped(frame.minX, min: visible.minX, max: visible.maxX - frame.width)
        fitted.origin.y = clamped(frame.minY, min: visible.minY, max: visible.maxY - frame.height)
        return fitted
    }

    static func framesMatch(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 8) -> Bool {
        guard !lhs.isNull, !rhs.isNull else { return false }
        return abs(lhs.minX - rhs.minX) <= tolerance && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull ? 0 : rect.width * rect.height
    }

    private static func clamped(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        guard upper >= lower else { return lower }
        return min(max(value, lower), upper)
    }
}
