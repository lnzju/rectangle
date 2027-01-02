/// StashManager.swift

import Cocoa

/// What survives an unexpected exit, so windows left off screen can be brought back.
struct StashRecord: Codable, Equatable {
    var windowId: UInt32
    var pid: Int32
    var restoredFrame: CGRect
}

enum StashManager {

    private final class Stashed {
        let window: AccessibilityElement
        let id: CGWindowID
        let hasRealId: Bool
        let restoredFrame: CGRect
        let edge: StashEdge
        let screen: CGRect
        let visible: CGRect
        var stashedFrame: CGRect
        var revealedFrame: CGRect?
        var settlesAt = Date.distantPast
        /// False until the pointer has left the strip once, so stashing under it doesn't reopen.
        var armed = true

        init(window: AccessibilityElement, id: CGWindowID, restoredFrame: CGRect, edge: StashEdge,
             screen: CGRect, visible: CGRect) {
            self.window = window
            self.id = id
            self.hasRealId = window.windowId != nil
            self.restoredFrame = restoredFrame
            self.edge = edge
            self.screen = screen
            self.visible = visible
            self.stashedFrame = restoredFrame
        }

        var peekRect: CGRect { StashGeometry.peekRect(stashed: stashedFrame, screen: screen) }
    }

    private static var stashed = [Stashed]()
    private static var mouseMonitor: PassiveEventMonitor?
    private static var observers = [NSObjectProtocol]()

    private static var cursor: CGPoint { NSEvent.mouseLocation.screenFlipped }

    static func start() {
        guard observers.isEmpty else { return }
        for record in Defaults.stashedWindows.typedValue ?? [] {
            guard let window = AccessibilityElement.getWindowElement(record.windowId), window.pid == record.pid,
                  StashGeometry.isMostlyOffscreen(window.frame, screens: screenFrames) else { continue }
            window.setFrame(reachable(record.restoredFrame, for: window))
        }
        Defaults.stashedWindows.typedValue = nil

        let center = NotificationCenter.default
        for name in [NSApplication.willTerminateNotification, NSApplication.didChangeScreenParametersNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                if name == NSApplication.willTerminateNotification || stashed.contains(where: { !screenFrames.contains($0.screen) }) {
                    releaseAll()
                }
            })
        }
    }

    static func isStashed(_ window: AccessibilityElement) -> Bool {
        entry(for: window) != nil
    }

    /// Stop tracking a window that another action is about to place.
    static func forget(_ window: AccessibilityElement) {
        guard let entry = entry(for: window) else { return }
        remove(entry)
    }

    static func stash(_ edge: StashEdge, windowElement: AccessibilityElement?) {
        guard let window = targetWindow(windowElement), let id = window.getWindowId() else {
            NSSound.beep()
            return
        }
        let current = window.logicalFrame
        WindowAnimator.shared.interrupt([window]) {
            stash(edge, window: window, id: id, current: current)
        }
    }

    private static func stash(_ edge: StashEdge, window: AccessibilityElement, id: CGWindowID, current: CGRect) {
        prune()
        let existing = entry(for: window)
        if let existing, existing.edge == edge {
            release(existing)
            return
        }

        let restored = existing?.restoredFrame ?? current
        guard let screen = LayoutManager.screen(containing: restored) ?? NSScreen.main else {
            NSSound.beep()
            return
        }
        let screenFrame = screen.frame.screenFlipped
        let target = StashGeometry.stashedFrame(window: restored, screen: screenFrame, edge: edge,
                                                peek: Defaults.stashPeekSize.cgFloat)
        guard !StashGeometry.spillsOntoOtherScreen(target, screen: screenFrame, screens: screenFrames) else {
            Logger.log("Not stashing: another display is beyond that edge")
            NSSound.beep()
            return
        }

        let entry = Stashed(window: window, id: id, restoredFrame: restored, edge: edge, screen: screenFrame,
                            visible: screen.freeformWorkArea().screenFlipped)
        hide(entry)
        guard StashGeometry.isMostlyOffscreen(entry.stashedFrame, screens: [screenFrame]) else {
            Logger.log("Not stashing: the window did not move off screen")
            window.setFrame(restored)
            if let existing { remove(existing) }
            NSSound.beep()
            return
        }

        if let existing {
            remove(existing)
        } else {
            LayoutManager.rememberRestoreRect(id: id, original: restored)
        }
        stashed.append(entry)
        recordHistory(entry, action: edge.action)
        changed()
    }

    static func unstash(windowElement: AccessibilityElement?) {
        prune()
        let window = targetWindow(windowElement)
        if let window, let entry = entry(for: window) {
            release(entry)
            return
        }

        if let window, StashGeometry.isMostlyOffscreen(window.frame, screens: screenFrames) {
            window.setFrame(reachable(window.frame, for: window))
            AppDelegate.windowHistory.recordAction(windowId: window.getWindowId(), resultingRect: window.frame,
                                                   action: .unstash, subAction: nil)
            return
        }

        // The focused window isn't stashed, so bring back the one stashed last.
        guard let entry = stashed.last else {
            NSSound.beep()
            return
        }
        release(entry)
        entry.window.raise()
        entry.window.bringToFront()
    }

    private static var screenFrames: [CGRect] { NSScreen.screens.map { $0.frame.screenFlipped } }

    private static func reachable(_ frame: CGRect, for window: AccessibilityElement) -> CGRect {
        guard let screen = LayoutManager.screen(containing: frame) ?? LayoutManager.screen(containing: window.frame)
                ?? NSScreen.main ?? NSScreen.screens.first else { return frame }
        return StashGeometry.reachableFrame(frame, screens: screenFrames, visible: screen.freeformWorkArea().screenFlipped)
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

    private static func entry(for window: AccessibilityElement) -> Stashed? {
        stashed.first { $0.window == window }
    }

    private static func move(_ entry: Stashed, to frame: CGRect) -> CGRect {
        entry.window.setImmediateFrame(frame, from: entry.window.frame, sizeFirst: false)
        entry.settlesAt = Date().addingTimeInterval(0.5)
        let achieved = entry.window.frame
        return achieved.isNull ? frame : achieved
    }

    private static func hide(_ entry: Stashed) {
        let target = StashGeometry.stashedFrame(window: entry.restoredFrame, screen: entry.screen, edge: entry.edge,
                                                peek: Defaults.stashPeekSize.cgFloat)
        let before = entry.window.frame
        let achieved = move(entry, to: target)
        // Some apps apply the move later; trust the request until it settles.
        let pending = achieved == before && achieved != target
        entry.stashedFrame = pending ? target : achieved
        entry.revealedFrame = nil
        entry.armed = !entry.peekRect.contains(cursor)
        if pending {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard entry.revealedFrame == nil, stashed.contains(where: { $0 === entry }) else { return }
                let frame = entry.window.frame
                if StashGeometry.isMostlyOffscreen(frame, screens: [entry.screen]), !frame.isNull {
                    entry.stashedFrame = frame
                } else {
                    remove(entry)
                }
            }
        }
    }

    private static func reveal(_ entry: Stashed) {
        let target = StashGeometry.revealedFrame(window: entry.restoredFrame, visible: entry.visible, edge: entry.edge)
        let before = entry.window.frame
        let achieved = move(entry, to: target)
        entry.revealedFrame = achieved == before ? target : achieved
        entry.window.raise()
        entry.window.bringToFront()
        recordHistory(entry, action: entry.edge.action)
    }

    private static func release(_ entry: Stashed) {
        entry.window.setFrame(reachable(entry.restoredFrame, for: entry.window))
        recordHistory(entry, action: .unstash)
        remove(entry)
    }

    private static func releaseAll() {
        stashed.forEach(release)
    }

    private static func remove(_ entry: Stashed) {
        stashed.removeAll { $0 === entry }
        changed()
    }

    private static func recordHistory(_ entry: Stashed, action: WindowAction) {
        AppDelegate.windowHistory.recordAction(windowId: entry.id, resultingRect: entry.window.frame,
                                               action: action, subAction: nil, incrementCount: false)
    }

    /// Drop windows that were closed or that the user or another action moved.
    private static func prune() {
        for entry in stashed {
            let frame = entry.window.frame
            if frame.isNull || !isInPlace(entry, frame: frame) { remove(entry) }
        }
    }

    private static func isInPlace(_ entry: Stashed, frame: CGRect) -> Bool {
        if Date() < entry.settlesAt { return true }
        if let revealed = entry.revealedFrame {
            return StashGeometry.framesMatch(frame, revealed, tolerance: 24)
        }
        return StashGeometry.framesMatch(frame, entry.stashedFrame)
    }

    private static func changed() {
        let records = stashed.compactMap { entry -> StashRecord? in
            guard entry.hasRealId, let pid = entry.window.pid else { return nil }
            return StashRecord(windowId: entry.id, pid: pid, restoredFrame: entry.restoredFrame)
        }
        Defaults.stashedWindows.typedValue = records.isEmpty ? nil : records

        if stashed.isEmpty {
            mouseMonitor?.stop()
            mouseMonitor = nil
        } else if mouseMonitor == nil {
            let monitor = PassiveEventMonitor(mask: [.mouseMoved]) { _ in handleMouseMoved() }
            monitor.start()
            mouseMonitor = monitor
        }
    }

    /// Runs on every pointer move, so it only asks a window for its frame when acting on it.
    private static func handleMouseMoved() {
        guard NSEvent.pressedMouseButtons == 0, !NSScreen.screens.isEmpty else { return }
        let cursor = cursor

        if let entry = stashed.first(where: { $0.revealedFrame != nil }), let revealed = entry.revealedFrame {
            guard !StashGeometry.holdRect(revealed: revealed, screen: entry.screen, edge: entry.edge).contains(cursor) else { return }
            let frame = entry.window.frame
            guard !frame.isNull, isInPlace(entry, frame: frame) else {
                remove(entry)
                return
            }
            hide(entry)
            recordHistory(entry, action: entry.edge.action)
            return
        }

        for entry in stashed {
            guard entry.peekRect.contains(cursor) else {
                entry.armed = true
                continue
            }
            guard entry.armed else { continue }
            let frame = entry.window.frame
            guard !frame.isNull, isInPlace(entry, frame: frame) else {
                remove(entry)
                return
            }
            if entry.hasRealId, WindowUtil.getWindowList(ids: [entry.id], forceRefresh: true).first?.isOnScreen == false {
                continue
            }
            reveal(entry)
            return
        }
    }
}
