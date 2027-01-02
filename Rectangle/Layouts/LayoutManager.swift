/// LayoutManager.swift

import Cocoa

enum LayoutManager {

    private static var knownScreens = [SavedScreen]()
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
        knownScreens = currentScreens()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            // Dock and menu bar changes post this too; only act when displays change.
            let screens = currentScreens()
            guard screens != knownScreens else { return }
            knownScreens = screens
            scheduleDisplayRestore()
        }
    }

    static func save(_ slot: LayoutSlot) {
        let windows = ordinaryWindows().filter { !StashManager.isStashed($0) }
        guard !windows.isEmpty else {
            NSSound.beep()
            Logger.log("No windows to save in layout \(slot.rawValue)")
            return
        }

        let screens = currentScreens()

        let placements = windows.compactMap { window -> SavedWindowPlacement? in
            guard let bundleIdentifier = window.bundleIdentifier, !bundleIdentifier.isEmpty else { return nil }
            let screen = screen(containing: window.frame) ?? NSScreen.main
            guard let screen, let displayID = displayID(for: screen) else { return nil }
            return SavedWindowPlacement(
                bundleIdentifier: bundleIdentifier,
                title: window.title ?? "",
                frame: window.frame,
                displayID: displayID,
                screenFrame: screen.frame.screenFlipped,
                displayUUID: screen.freeformDisplayID
            )
        }

        guard !placements.isEmpty else {
            NSSound.beep()
            return
        }

        defaultFor(slot).typedValue = SavedLayout(windows: placements, screens: screens)
        Defaults.lastLayoutSlot.value = slot.rawValue
        Logger.log("Saved layout \(slot.rawValue) with \(placements.count) windows")
    }

    @discardableResult
    static func restore(_ slot: LayoutSlot, automatic: Bool = false) -> Bool {
        guard let layout = defaultFor(slot).typedValue, !layout.windows.isEmpty else {
            if !automatic { NSSound.beep() }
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
            if !automatic { NSSound.beep() }
            Logger.log("No open windows matched layout \(slot.rawValue)")
            return false
        }

        let moves = assignments.map { placementIndex, candidateIndex in
            (window: windows[candidateIndex], original: windows[candidateIndex].logicalFrame,
             target: targetFrame(for: layout.windows[placementIndex]))
        }
        WindowAnimator.shared.interrupt(moves.map(\.window)) {
            for move in moves {
                StashManager.forget(move.window)
                place(move.window, from: move.original, at: move.target, action: slot.restoreAction)
            }
        }

        Defaults.lastLayoutSlot.value = slot.rawValue
        Logger.log("Restored layout \(slot.rawValue), matched \(assignments.count) of \(layout.windows.count) windows")
        return true
    }

    /// Move a window and record where it was, so Restore can undo the move.
    static func place(_ window: AccessibilityElement, from original: CGRect, at frame: CGRect, action: WindowAction) {
        let id = window.getWindowId()
        window.setFrame(frame)
        guard let id else { return }
        rememberRestoreRect(id: id, original: original)
        AppDelegate.windowHistory.recordAction(windowId: id, resultingRect: window.frame, action: action,
                                               subAction: nil, incrementCount: false)
    }

    static func rememberRestoreRect(id: CGWindowID, original: CGRect) {
        let history = AppDelegate.windowHistory
        if history.restoreRects[id] == nil || history.lastRectangleActions[id]?.rect != original {
            history.restoreRects[id] = original
        }
    }

    static func ordinaryWindows() -> [AccessibilityElement] {
        let visible = WindowUtil.getWindowList(forceRefresh: true)
        let visibleIds = Set(visible.map(\.id))
        return AccessibilityElement.getAllWindowElements(from: visible).filter { window in
            if let id = window.windowId, !visibleIds.contains(id) { return false }
            return window.isWindow == true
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

    static func screen(containing frame: CGRect) -> NSScreen? {
        let screens = NSScreen.screens
        return LayoutGeometry.screenIndex(containing: frame, screens: screens.map { $0.frame.screenFlipped })
            .map { screens[$0] }
    }

    private static func currentScreens() -> [SavedScreen] {
        NSScreen.screens.compactMap { screen in
            guard let displayID = displayID(for: screen) else { return nil }
            return SavedScreen(displayID: displayID, frame: screen.frame, displayUUID: screen.freeformDisplayID)
        }
    }

    private static func targetFrame(for placement: SavedWindowPlacement) -> CGRect {
        let match = NSScreen.screens.first { screen in
            if let uuid = placement.displayUUID { return screen.freeformDisplayID == uuid }
            return displayID(for: screen) == placement.displayID
        }
        if let match {
            return LayoutGeometry.mappedFrame(placement.frame, from: placement.screenFrame,
                                              to: match.frame.screenFlipped)
        }
        guard let fallback = NSScreen.main ?? NSScreen.screens.first else { return placement.frame }
        let visible = fallback.freeformWorkArea().screenFlipped
        var frame = LayoutGeometry.mappedFrame(placement.frame, from: placement.screenFrame, to: visible)
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        return frame
    }

    private static func displayID(for screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func scheduleDisplayRestore() {
        guard Defaults.restoreLayoutOnDisplayChange.enabled,
              let slot = LayoutSlot(rawValue: Defaults.lastLayoutSlot.value) else { return }
        pendingRestore?.cancel()
        let work = DispatchWorkItem {
            restore(slot, automatic: true)
        }
        pendingRestore = work
        // macOS rearranges windows itself for a moment after displays change.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}
