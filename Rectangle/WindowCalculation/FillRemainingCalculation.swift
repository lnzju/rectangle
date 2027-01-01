/// FillRemainingCalculation.swift

import CoreGraphics

enum FillRemainingCalculation {

    /// Grow `window` until it meets another window or the usable screen edge.
    /// Horizontal growth happens first, then vertical growth uses the new width.
    /// Coordinates are AX. `gap` is left between the window and each obstacle or edge.
    static func filledFrame(window: CGRect, screen: CGRect, obstacles: [CGRect], gap: CGFloat) -> CGRect {
        let gap = max(0, gap)
        let bounds = screen.insetBy(dx: gap, dy: gap)
        guard bounds.width > 0, bounds.height > 0 else { return window }

        let blockers = obstacles.filter { obstacle in
            !obstacle.isNull && obstacle.width > 1 && obstacle.height > 1 && !window.contains(obstacle)
        }

        var left = bounds.minX
        var right = bounds.maxX
        for obstacle in blockers where overlapsVertically(window, obstacle) {
            if obstacle.maxX <= window.minX + 1 {
                left = max(left, obstacle.maxX + gap)
            } else if obstacle.minX >= window.maxX - 1 {
                right = min(right, obstacle.minX - gap)
            } else if obstacle.midX < window.midX {
                left = max(left, obstacle.maxX + gap)
            } else {
                right = min(right, obstacle.minX - gap)
            }
        }

        var frame = window
        if right - left >= 1 {
            frame.origin.x = left
            frame.size.width = right - left
        }

        var top = bounds.minY
        var bottom = bounds.maxY
        for obstacle in blockers where overlapsHorizontally(frame, obstacle) {
            if obstacle.maxY <= window.minY + 1 {
                top = max(top, obstacle.maxY + gap)
            } else if obstacle.minY >= window.maxY - 1 {
                bottom = min(bottom, obstacle.minY - gap)
            } else if obstacle.midY < window.midY {
                top = max(top, obstacle.maxY + gap)
            } else {
                bottom = min(bottom, obstacle.minY - gap)
            }
        }

        if bottom - top >= 1 {
            frame.origin.y = top
            frame.size.height = bottom - top
        }
        return frame
    }

    private static func overlapsVertically(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        lhs.minY < rhs.maxY && rhs.minY < lhs.maxY
    }

    private static func overlapsHorizontally(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        lhs.minX < rhs.maxX && rhs.minX < lhs.maxX
    }
}

enum FillRemainingManager {
    static func execute(windowElement: AccessibilityElement?) {
        guard let window = windowElement ?? AccessibilityElement.getFrontWindowElement(),
              window.isWindow == true,
              !window.frame.isNull,
              let screen = ScreenDetection().detectScreens(using: window)?.currentScreen
        else {
            NSSound.beep()
            return
        }

        let screenFrame = screen.adjustedVisibleFrame(true).screenFlipped
        let obstacles = LayoutManager.ordinaryWindows()
            .filter { $0 != window && $0.frame.intersects(screen.frame.screenFlipped) }
            .map(\.frame)
        let filled = FillRemainingCalculation.filledFrame(
            window: window.frame,
            screen: screenFrame,
            obstacles: obstacles,
            gap: Defaults.gapSize.cgFloat
        )
        window.setFrame(filled)
        if let windowId = window.getWindowId() {
            AppDelegate.windowHistory.recordAction(windowId: windowId, resultingRect: window.frame, action: .fillRemaining, subAction: nil)
        }
    }
}
