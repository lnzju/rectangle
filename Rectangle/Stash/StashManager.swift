/// StashManager.swift

import Cocoa

struct StashRecord: Codable, Equatable {
    var bundleIdentifier: String
    var title: String
    var restoredFrame: CGRect
    var edge: StashEdge
}

enum StashManager {

    private static var records = [StashRecord]()
    private static var revealed: StashRecord?
    private static var mouseMonitor: PassiveEventMonitor?
    private static var loaded = false

    static func start() {
        load()
        refreshMonitor()
    }

    static func stash(_ edge: StashEdge, windowElement: AccessibilityElement?) {
        load()
        guard let window = targetWindow(windowElement) else {
            NSSound.beep()
            return
        }
        guard let screen = screen(for: window) else {
            NSSound.beep()
            return
        }

        if let existing = record(for: window), existing.edge == edge, revealed != existing {
            unstash(windowElement: window)
            return
        }

        let restored = record(for: window)?.restoredFrame ?? window.frame
        let screenFrame = screen.adjustedVisibleFrame().screenFlipped
        let peek = Defaults.stashPeekSize.cgFloat
        let stashed = StashGeometry.stashedFrame(window: restored, screen: screenFrame, edge: edge, peek: peek)

        remember(window, restoredFrame: restored, edge: edge)
        window.setFrame(stashed)
        recordHistory(window, action: edge.action)
        revealed = nil
        refreshMonitor()
    }

    static func unstash(windowElement: AccessibilityElement?) {
        load()
        guard let window = targetWindow(windowElement) else {
            NSSound.beep()
            return
        }

        if let record = record(for: window) {
            window.setFrame(record.restoredFrame)
            forget(window)
            recordHistory(window, action: .unstash)
            refreshMonitor()
            return
        }

        let screens = NSScreen.screens.map { $0.frame.screenFlipped }
        guard StashGeometry.isMostlyOffscreen(window.frame, screens: screens),
              let screen = screen(for: window) ?? NSScreen.main
        else {
            NSSound.beep()
            return
        }

        var frame = window.frame
        let visible = screen.adjustedVisibleFrame().screenFlipped
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - frame.height)
        window.setFrame(frame)
        recordHistory(window, action: .unstash)
    }

    private static func targetWindow(_ windowElement: AccessibilityElement?) -> AccessibilityElement? {
        let window = windowElement ?? AccessibilityElement.getFrontWindowElement()
        guard let window,
              window.isWindow == true,
              window.isSheet != true,
              window.isMinimized != true,
              window.isFullScreen != true,
              !window.frame.isNull
        else { return nil }
        return window
    }

    private static func screen(for window: AccessibilityElement) -> NSScreen? {
        ScreenDetection().detectScreens(using: window)?.currentScreen
    }

    private static func record(for window: AccessibilityElement) -> StashRecord? {
        guard let bundleIdentifier = window.bundleIdentifier else { return nil }
        let title = window.title ?? ""
        return records.first { $0.bundleIdentifier == bundleIdentifier && $0.title == title }
    }

    private static func remember(_ window: AccessibilityElement, restoredFrame: CGRect, edge: StashEdge) {
        guard let bundleIdentifier = window.bundleIdentifier else { return }
        let title = window.title ?? ""
        records.removeAll { $0.bundleIdentifier == bundleIdentifier && $0.title == title }
        records.append(StashRecord(bundleIdentifier: bundleIdentifier, title: title, restoredFrame: restoredFrame, edge: edge))
        save()
    }

    private static func forget(_ window: AccessibilityElement) {
        guard let bundleIdentifier = window.bundleIdentifier else { return }
        let title = window.title ?? ""
        records.removeAll { $0.bundleIdentifier == bundleIdentifier && $0.title == title }
        if revealed?.bundleIdentifier == bundleIdentifier && revealed?.title == title {
            revealed = nil
        }
        save()
    }

    private static func recordHistory(_ window: AccessibilityElement, action: WindowAction) {
        guard let windowId = window.getWindowId() else { return }
        AppDelegate.windowHistory.recordAction(windowId: windowId, resultingRect: window.frame, action: action, subAction: nil)
    }

    private static func load() {
        guard !loaded else { return }
        loaded = true
        records = Defaults.stashedWindows.typedValue ?? []
    }

    private static func save() {
        Defaults.stashedWindows.typedValue = records
    }

    private static func refreshMonitor() {
        if records.isEmpty {
            mouseMonitor?.stop()
            mouseMonitor = nil
            return
        }
        guard mouseMonitor == nil else { return }
        let monitor = PassiveEventMonitor(mask: [.mouseMoved, .leftMouseDragged]) { _ in
            handleMouseMoved()
        }
        monitor.start()
        mouseMonitor = monitor
    }

    private static func handleMouseMoved() {
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let cursor = NSEvent.mouseLocation.screenFlipped

        if let revealed, let window = window(matching: revealed) {
            let moved = hypot(window.frame.minX - revealed.restoredFrame.minX, window.frame.minY - revealed.restoredFrame.minY) > 8
                || abs(window.frame.width - revealed.restoredFrame.width) > 8
                || abs(window.frame.height - revealed.restoredFrame.height) > 8
            if moved {
                forget(window)
                refreshMonitor()
                return
            }
            if !window.frame.insetBy(dx: -8, dy: -8).contains(cursor) {
                let screenFrame = (screen(for: window) ?? NSScreen.main)?.adjustedVisibleFrame().screenFlipped ?? window.frame
                let stashed = StashGeometry.stashedFrame(
                    window: revealed.restoredFrame,
                    screen: screenFrame,
                    edge: revealed.edge,
                    peek: Defaults.stashPeekSize.cgFloat
                )
                window.setFrame(stashed)
                StashManager.revealed = nil
            }
            return
        }

        for record in records {
            guard let window = window(matching: record),
                  let screen = screen(for: window)
            else { continue }
            let screenFrame = screen.adjustedVisibleFrame().screenFlipped
            let peek = StashGeometry.peekRect(stashed: window.frame, screen: screenFrame, edge: record.edge)
            if peek.contains(cursor) {
                window.setFrame(record.restoredFrame)
                revealed = record
                return
            }
        }
    }

    private static func window(matching record: StashRecord) -> AccessibilityElement? {
        LayoutManager.ordinaryWindows().first {
            $0.bundleIdentifier == record.bundleIdentifier && ($0.title ?? "") == record.title
        }
    }
}
