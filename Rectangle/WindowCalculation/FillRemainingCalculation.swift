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

        // A window that largely overlaps this one is stacked with it, so it isn't a neighbour.
        let blockers = obstacles.filter { obstacle in
            guard !obstacle.isNull, obstacle.width > 1, obstacle.height > 1 else { return false }
            let overlap = obstacle.intersection(window)
            guard !overlap.isNull, overlap.width > 1, overlap.height > 1 else { return true }
            let share = min(overlap.width / min(window.width, obstacle.width),
                            overlap.height / min(window.height, obstacle.height))
            return share <= 0.25
        }

        var left = bounds.minX
        var right = bounds.maxX
        for obstacle in blockers where overlapsVertically(window, obstacle) {
            if obstacle.maxX <= window.minX + 1 {
                left = max(left, obstacle.maxX + gap)
            } else if obstacle.minX >= window.maxX - 1 {
                right = min(right, obstacle.minX - gap)
            } else if trimsHorizontally(window, obstacle) {
                if obstacle.midX < window.midX {
                    left = max(left, obstacle.maxX + gap)
                } else {
                    right = min(right, obstacle.minX - gap)
                }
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
            } else if overlapsHorizontally(window, obstacle) {
                if obstacle.midY < window.midY {
                    top = max(top, obstacle.maxY + gap)
                } else {
                    bottom = min(bottom, obstacle.minY - gap)
                }
            }
        }

        if bottom - top >= 1 {
            frame.origin.y = top
            frame.size.height = bottom - top
        }
        return frame
    }

    /// Resolve a slight overlap along the axis where it is shallower.
    private static func trimsHorizontally(_ window: CGRect, _ obstacle: CGRect) -> Bool {
        let overlap = obstacle.intersection(window)
        return overlap.width / min(window.width, obstacle.width) <= overlap.height / min(window.height, obstacle.height)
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
              window.isFullScreen != true,
              !window.frame.isNull,
              // A fixed-size window would only jump to the corner of the free space.
              window.isResizable(),
              let screen = ScreenDetection().detectScreens(using: window)?.currentScreen
        else {
            NSSound.beep()
            return
        }

        let current = window.logicalFrame
        let screenFrame = screen.adjustedVisibleFrame(TodoManager.isTodoWindow(window)).screenFlipped
        let obstacles = LayoutManager.ordinaryWindows()
            .filter { $0 != window && !StashManager.isStashed($0) }
            .map(\.frame)
            .filter { $0.intersects(screenFrame) }
        let filled = FillRemainingCalculation.filledFrame(
            window: current,
            screen: screenFrame,
            obstacles: obstacles,
            gap: Defaults.gapSize.cgFloat
        )
        WindowAnimator.shared.interrupt([window]) {
            StashManager.forget(window)
            LayoutManager.place(window, from: current, at: filled, action: .fillRemaining)
        }
    }
}
