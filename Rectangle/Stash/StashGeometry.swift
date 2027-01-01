/// StashGeometry.swift

import CoreGraphics

enum StashEdge: String, Codable, CaseIterable {
    case left
    case right
    case top
    case bottom

    var action: WindowAction {
        switch self {
        case .left: return .stashLeft
        case .right: return .stashRight
        case .top: return .stashTop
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
        case .top:
            frame.origin.y = screen.minY - window.height + peek
            frame.origin.x = clamped(window.minX, min: screen.minX, max: screen.maxX - window.width)
        case .bottom:
            frame.origin.y = screen.maxY - peek
            frame.origin.x = clamped(window.minX, min: screen.minX, max: screen.maxX - window.width)
        }
        return frame
    }

    /// The strip of a stashed window that stays on screen, grown so the cursor can hit it.
    static func peekRect(stashed: CGRect, screen: CGRect, edge: StashEdge, slop: CGFloat = 6) -> CGRect {
        let visible = stashed.intersection(screen)
        guard !visible.isNull else { return .null }
        switch edge {
        case .left, .right:
            return visible.insetBy(dx: -slop, dy: -slop)
        case .top, .bottom:
            return visible.insetBy(dx: -slop, dy: -slop)
        }
    }

    static func isMostlyOffscreen(_ frame: CGRect, screens: [CGRect]) -> Bool {
        let visible = screens.reduce(CGRect.null) { $0.union(frame.intersection($1)) }
        guard !visible.isNull, frame.width > 0, frame.height > 0 else { return true }
        return (visible.width * visible.height) < (frame.width * frame.height * 0.5)
    }

    private static func clamped(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        guard upper >= lower else { return lower }
        return min(max(value, lower), upper)
    }
}
