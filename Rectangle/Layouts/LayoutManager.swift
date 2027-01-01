/// LayoutManager.swift

import Cocoa

enum LayoutManager {

    private static var lastRestoredSlot: LayoutSlot?
    private static var screenObserver: NSObjectProtocol?
    private static var pendingRestore: DispatchWorkItem?

    static func defaultFor(_ slot: LayoutSlot) -> JSONDefault<SavedLayout> {
        switch slot {
        case .one: return Defaults.layoutOne
        case .two: return Defaults.layoutTwo
        case .three: return Defaults.layoutThree
        }
    }

    static func start() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            scheduleDisplayRestore()
        }
    }

    static func save(_ slot: LayoutSlot) {
        let windows = ordinaryWindows()
        guard !windows.isEmpty else {
            NSSound.beep()
            Logger.log("No windows to save in layout \(slot.rawValue)")
            return
        }

        let screens = NSScreen.screens.compactMap { screen -> SavedScreen? in
            guard let displayID = displayID(for: screen) else { return nil }
            return SavedScreen(displayID: displayID, frame: screen.frame.screenFlipped)
        }

        let placements = windows.compactMap { window -> SavedWindowPlacement? in
            guard let bundleIdentifier = window.bundleIdentifier, !bundleIdentifier.isEmpty else { return nil }
            let screen = screen(containing: window.frame) ?? NSScreen.main
            guard let screen, let displayID = displayID(for: screen) else { return nil }
            return SavedWindowPlacement(
                bundleIdentifier: bundleIdentifier,
                title: window.title ?? "",
                frame: window.frame,
                displayID: displayID,
                screenFrame: screen.frame.screenFlipped
            )
        }

        guard !placements.isEmpty else {
            NSSound.beep()
            return
        }

        defaultFor(slot).typedValue = SavedLayout(windows: placements, screens: screens)
        Logger.log("Saved layout \(slot.rawValue) with \(placements.count) windows")
    }

    @discardableResult
    static func restore(_ slot: LayoutSlot) -> Bool {
        guard let layout = defaultFor(slot).typedValue, !layout.windows.isEmpty else {
            NSSound.beep()
            Logger.log("Layout \(slot.rawValue) is empty")
            return false
        }

        let windows = ordinaryWindows()
        let candidates = windows.enumerated().compactMap { index, window -> LayoutCandidate? in
            guard let bundleIdentifier = window.bundleIdentifier else { return nil }
            return LayoutCandidate(
                index: index,
                bundleIdentifier: bundleIdentifier,
                title: window.title ?? "",
                frame: window.frame
            )
        }

        let assignments = LayoutGeometry.assignments(placements: layout.windows, candidates: candidates)
        guard !assignments.isEmpty else {
            NSSound.beep()
            Logger.log("No open windows matched layout \(slot.rawValue)")
            return false
        }

        for (placementIndex, candidateIndex) in assignments {
            let placement = layout.windows[placementIndex]
            let window = windows[candidateIndex]
            let target = targetFrame(for: placement)
            window.setFrame(target)
            if let windowId = window.getWindowId() {
                AppDelegate.windowHistory.restoreRects[windowId] = placement.frame
                AppDelegate.windowHistory.recordAction(
                    windowId: windowId,
                    resultingRect: window.frame,
                    action: slot.restoreAction,
                    subAction: nil
                )
            }
        }

        lastRestoredSlot = slot
        Logger.log("Restored layout \(slot.rawValue), matched \(assignments.count) of \(layout.windows.count) windows")
        return true
    }

    static func ordinaryWindows() -> [AccessibilityElement] {
        AccessibilityElement.getAllWindowElements().filter { window in
            window.isWindow == true
                && window.isSheet != true
                && window.isMinimized != true
                && window.isHidden != true
                && window.isSystemDialog != true
                && window.isFullScreen != true
                && !window.frame.isNull
                && window.bundleIdentifier != Bundle.main.bundleIdentifier
                && !(Defaults.todo.userEnabled && TodoManager.isTodoWindow(window))
        }
    }

    private static func targetFrame(for placement: SavedWindowPlacement) -> CGRect {
        if let screen = NSScreen.screens.first(where: { displayID(for: $0) == placement.displayID }) {
            return LayoutGeometry.mappedFrame(
                placement.frame,
                from: placement.screenFrame,
                to: screen.frame.screenFlipped
            )
        }
        let fallback = NSScreen.main ?? NSScreen.screens.first
        guard let fallback else { return placement.frame }
        return LayoutGeometry.mappedFrame(
            placement.frame,
            from: placement.screenFrame,
            to: fallback.adjustedVisibleFrame().screenFlipped
        )
    }

    private static func screen(containing frame: CGRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.screenFlipped.intersects(frame) }
    }

    private static func displayID(for screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func scheduleDisplayRestore() {
        guard Defaults.restoreLayoutOnDisplayChange.enabled, let slot = lastRestoredSlot else { return }
        pendingRestore?.cancel()
        let work = DispatchWorkItem {
            restore(slot)
        }
        pendingRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }
}
