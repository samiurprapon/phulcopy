/*
    AppDelegate.swift
    Phulcopy

    Created by Samiur Prapon on 31/5/25.
*/

import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

private extension NSImage {
    func imageWithVerticalOffset(_ offset: CGFloat) -> NSImage {
        let newImage = NSImage(size: self.size)
        newImage.lockFocus()
        let drawRect = NSRect(x: 0, y: offset, width: self.size.width, height: self.size.height)
        self.draw(in: drawRect)
        newImage.unlockFocus()
        return newImage
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    var statusItem: NSStatusItem?
    var popover: NSPopover?
    var clipboardManager = ClipboardManager(isInert: TestEnvironment.isActive)
    var updateService = UpdateService()
    let totpStore = TOTPStore()
    var hostingController: NSViewController?
    private var baseIcon: NSImage?
    private var lastPrivateMode: Bool = false
    private var defaultsObserver: NSObjectProtocol?
    private var globalShortcutManager: GlobalShortcutManager?
    private var lastShortcutEnabled = false
    private var lastShortcutKeyCode = 0
    private var lastShortcutModifiers = 0
    /// Coalesces the burst of didChange posts a recorder write produces
    /// (code, modifiers, label) into one re-registration.
    private var shortcutReregisterPending = false
    private var isRecordingShortcut = false
    private var lastPopoverWidth = AppConstants.UI.defaultPopoverWidth
    private var lastPopoverHeight = AppConstants.UI.defaultPopoverHeight
    /// Popover's screen frame at show time. We pin to this on resize so it
    /// stays put — otherwise AppKit re-centers and drifts a right-edge
    /// popover left.
    private var popoverHomeFrame: NSRect?
    private var pasteTargetApplication: NSRunningApplication?
    private var pasteAfterSelection = false
    /// Borderless panel Option+C opens at the cursor — a plain window, so it
    /// carries no popover arrow.
    private var shortcutWindow: NSWindow?
    private var shortcutHostingController: NSViewController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            AppConstants.UserDefaultsKeys.globalShortcutEnabled: true,
            AppConstants.UserDefaultsKeys.globalShortcutKeyCode: GlobalShortcutManager.defaultKeyCode,
            AppConstants.UserDefaultsKeys.globalShortcutModifiers: GlobalShortcutManager.defaultModifiers,
            AppConstants.UserDefaultsKeys.globalShortcutLabel: GlobalShortcutManager.defaultLabel,
            AppConstants.UserDefaultsKeys.autoCheckUpdates: AppConstants.Update.defaultAutoCheckUpdates
        ])

        guard !TestEnvironment.isActive else { return }

        applyAppearance()
        setupMenuBar()
        setupGlobalShortcut()
        observeDefaults()
        observeDismissPopover()
        observePasteToPreviousApplication()
        observeResignActive()
        checkForUpdatesAtLaunch()
    }

    /// Failures stay silent here; the Updates pane shows the status message.
    private func checkForUpdatesAtLaunch() {
        guard AppConstants.Update.isLaunchCheckAvailable,
              UserDefaults.standard.bool(forKey: AppConstants.UserDefaultsKeys.autoCheckUpdates) else { return }
        Task { [updateService] in
            try? await updateService.checkForUpdates()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardManager.flushPersist()
    }

    // MARK: - Global Shortcut

    private func setupGlobalShortcut() {
        let manager = GlobalShortcutManager()
        globalShortcutManager = manager
        let defaults = UserDefaults.standard
        lastShortcutEnabled = defaults.bool(forKey: AppConstants.UserDefaultsKeys.globalShortcutEnabled)
        lastShortcutKeyCode = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode)
        lastShortcutModifiers = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers)
        manager.setRegistration(lastShortcutEnabled)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleGlobalShortcutPressed),
            name: AppConstants.Notifications.globalShortcutPressed,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleShortcutRecording(_:)),
            name: AppConstants.Notifications.shortcutRecordingChanged,
            object: nil
        )
    }

    /// Settings changes apply live: register/unregister without a restart.
    @objc private func handleShortcutDefaultsChange(_ defaults: UserDefaults) {
        let enabled = defaults.bool(forKey: AppConstants.UserDefaultsKeys.globalShortcutEnabled)
        let keyCode = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode)
        let modifiers = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers)
        guard enabled != lastShortcutEnabled
            || keyCode != lastShortcutKeyCode
            || modifiers != lastShortcutModifiers else { return }
        lastShortcutEnabled = enabled
        lastShortcutKeyCode = keyCode
        lastShortcutModifiers = modifiers
        if !shortcutReregisterPending {
            shortcutReregisterPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.shortcutReregisterPending = false
                self.applyShortcutRegistration()
            }
        }
    }

    private func applyShortcutRegistration() {
        globalShortcutManager?.setRegistration(lastShortcutEnabled && !isRecordingShortcut)
    }

    @objc private func handleGlobalShortcutPressed() {
        toggleShortcutWindow(targetApplication: NSWorkspace.shared.frontmostApplication)
    }

    /// Drops the hot key while the Settings recorder has focus — otherwise
    /// recording the current combination would fire it and toggle the panel.
    @objc private func handleShortcutRecording(_ note: Notification) {
        isRecordingShortcut = note.userInfo?[AppConstants.Notifications.shortcutRecordingUserInfoKey] as? Bool ?? false
        applyShortcutRegistration()
    }

    // MARK: - Menu Bar

private func setupMenuBar() {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    if let statusButton = statusItem?.button {
        baseIcon = makeBaseIcon()
        statusButton.action = #selector(togglePopover)
        statusButton.target = self
        updateStatusBarIcon()
    }

    setupPopover()
}

    private func makeBaseIcon() -> NSImage? {
        if let appIcon = NSImage(named: "Phulcopy") {
            appIcon.size = NSSize(width: AppConstants.UI.menuBarIconSize, height: AppConstants.UI.menuBarIconSize)
            let adjustedIcon = appIcon.imageWithVerticalOffset(AppConstants.UI.menuBarIconVerticalOffset)
            adjustedIcon.isTemplate = false
            return adjustedIcon
        } else if let defaultIcon = NSApplication.shared.applicationIconImage.copy() as? NSImage {
            defaultIcon.size = NSSize(width: AppConstants.UI.menuBarIconSize, height: AppConstants.UI.menuBarIconSize)
            defaultIcon.isTemplate = false
            return defaultIcon
        }
        return nil
    }

    private func updateStatusBarIcon() {
        guard let statusButton = statusItem?.button, let base = baseIcon else { return }
        let isPrivate = UserDefaults.standard.bool(forKey: AppConstants.UserDefaultsKeys.privateMode)
        lastPrivateMode = isPrivate
        statusButton.image = isPrivate ? applyPrivateModeSlash(to: base) : base
        statusButton.image?.isTemplate = false
    }

    private func applyPrivateModeSlash(to image: NSImage) -> NSImage {
        let size = image.size
        let slashed = NSImage(size: size)
        slashed.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 1, y: 1))
        path.line(to: NSPoint(x: size.width - 1, y: size.height - 1))
        path.lineWidth = 2.5
        path.lineCapStyle = .round
        NSColor(srgbRed: 0.698, green: 0.227, blue: 0.227, alpha: 1.0).setStroke()
        path.stroke()
        slashed.unlockFocus()
        return slashed
    }

    /// Single UserDefaults.didChange observer with three diff guards: the
    /// Private Mode icon + fanout, live hot-key re-registration, and
    /// live popover/window resizing.
    private func observeDefaults() {
        let defaults = UserDefaults.standard
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.applyAppearance()
            let isPrivate = defaults.bool(forKey: AppConstants.UserDefaultsKeys.privateMode)
            if isPrivate != self.lastPrivateMode {
                self.updateStatusBarIcon()
                NotificationCenter.default.post(
                    name: AppConstants.Notifications.privateModeChanged,
                    object: nil,
                    userInfo: [AppConstants.Notifications.privateModeUserInfoKey: isPrivate]
                )
            }

            self.handleShortcutDefaultsChange(defaults)
            self.handleWindowSizeChange()
        }
    }

    /// Reads the saved window width/height from UserDefaults and clamps each
    /// to its allowed range. A missing value (0) falls back to the default.
    private func clampedWindowSize() -> NSSize {
        let rawW = UserDefaults.standard.integer(forKey: AppConstants.UserDefaultsKeys.popoverWidth)
        let rawH = UserDefaults.standard.integer(forKey: AppConstants.UserDefaultsKeys.popoverHeight)
        let w = rawW == 0 ? AppConstants.UI.defaultPopoverWidth
                          : min(max(rawW, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth)
        let h = rawH == 0 ? AppConstants.UI.defaultPopoverHeight
                          : min(max(rawH, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)
        return NSSize(width: w, height: h)
    }

    /// Live-resize the popover and the shortcut window when the saved
    /// width/height change in Settings.
    private func handleWindowSizeChange() {
        let size = clampedWindowSize()
        let newW = Int(size.width)
        let newH = Int(size.height)
        guard newW != lastPopoverWidth || newH != lastPopoverHeight else { return }
        lastPopoverWidth = newW
        lastPopoverHeight = newH

        if let popover, popover.isShown {
            // Resize in place: pin to where it first popped.
            popover.contentSize = size
            pinPopoverWindowToHome()
            DispatchQueue.main.async { [weak self] in
                self?.pinPopoverWindowToHome() // re-pin if layout drifts it next runloop
            }
        } else {
            popover?.contentSize = size
        }

        if let shortcutWindow, shortcutWindow.isVisible {
            // Keep the top-left corner anchored while the size changes.
            let frame = shortcutWindow.frame
            let grown = NSRect(
                x: frame.maxX - size.width,
                y: frame.maxY - size.height,
                width: size.width,
                height: size.height
            )
            shortcutWindow.setFrame(grown, display: true, animate: false)
        }
    }

    /// Pin the popover's top-right corner to the home frame. Uses the real
    /// window size (arrow included) so the tip stays on the menu bar.
    private func pinPopoverWindowToHome() {
        guard let win = popover?.contentViewController?.view.window,
              let home = popoverHomeFrame else { return }
        let f = win.frame
        let pinned = NSRect(x: home.maxX - f.width,   // keep right edge
                            y: home.maxY - f.height,  // keep top edge (arrow tip)
                            width: f.width,
                            height: f.height)
        win.setFrame(pinned, display: true, animate: false)
    }

    /// Applies the Light/Dark/System preference app-wide (the popover follows
    /// NSApp). Skips redundant sets — this runs on every defaults change.
    private func applyAppearance() {
        let appearance = AppearanceMode.current.nsAppearance
        if NSApp.appearance?.name != appearance?.name {
            NSApp.appearance = appearance
        }
    }

    private func observeDismissPopover() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(dismissPopover),
            name: AppConstants.Notifications.dismissPopover,
            object: nil
        )
    }

    private func observePasteToPreviousApplication() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pasteToPreviousApplication),
            name: AppConstants.Notifications.pasteToPreviousApplication,
            object: nil
        )
    }

    private func toggleShortcutWindow(targetApplication: NSRunningApplication?) {
        let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        pasteTargetApplication = targetApplication?.processIdentifier == currentProcessIdentifier
            ? pasteTargetApplication
            : targetApplication

        if let shortcutWindow, shortcutWindow.isVisible {
            closeShortcutWindow()
            return
        }
        // Toggle semantics: the shortcut first dismisses an open popover.
        if popover?.isShown == true {
            popover?.performClose(nil)
            return
        }
        showShortcutWindow()
    }

    @objc private func pasteToPreviousApplication() {
        guard pasteAfterSelection, let targetApplication = pasteTargetApplication else { return }

        pasteAfterSelection = false
        pasteTargetApplication = nil
        popover?.performClose(nil)
        closeShortcutWindow()

        let accessibilityOptions = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary
        let canPostKeyboardEvents = AXIsProcessTrustedWithOptions(accessibilityOptions)
        guard canPostKeyboardEvents else { return }

        targetApplication.activate(options: [.activateAllWindows])
        waitForApplicationAndPaste(targetApplication, remainingAttempts: 12)
    }

    private func waitForApplicationAndPaste(
        _ targetApplication: NSRunningApplication,
        remainingAttempts: Int
    ) {
        guard !targetApplication.isTerminated else { return }

        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
            == targetApplication.processIdentifier
        if isFrontmost || remainingAttempts == 0 {
            Self.postPasteShortcut(to: targetApplication.processIdentifier)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.waitForApplicationAndPaste(
                targetApplication,
                remainingAttempts: remainingAttempts - 1
            )
        }
    }

    private static func postPasteShortcut(to processIdentifier: pid_t) {
        guard let source = CGEventSource(stateID: .combinedSessionState),
            let keyDown = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(kVK_ANSI_V),
                keyDown: true
            ),
            let keyUp = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(kVK_ANSI_V),
                keyDown: false
            )
        else { return }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(processIdentifier)
        keyUp.postToPid(processIdentifier)
    }

    @objc func dismissPopover() {
        popover?.performClose(nil)
        closeShortcutWindow()
    }

    /// The shortcut window mimics the popover's transient behavior: closing
    /// when the app loses active status (a click elsewhere changed apps).
    private func observeResignActive() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.closeShortcutWindow()
        }
    }

    // MARK: - Popover

    private func setupPopover() {
        let size = clampedWindowSize()
        lastPopoverWidth = Int(size.width)
        lastPopoverHeight = Int(size.height)
        popover = NSPopover()
        popover?.contentSize = size
        popover?.behavior = .transient
        popover?.animates = false
        popover?.delegate = self
    }

    // MARK: - NSPopoverDelegate

    func popoverDidShow(_ notification: Notification) {
        // Grab the final frame (animations are off, so it's already positioned).
        popoverHomeFrame = popover?.contentViewController?.view.window?.frame
        postPopoverVisibility(true, in: .popover)
        // Release any auto-grabbed firstResponder (e.g. the search field) so the
        // field is click-to-focus, not focused on open.
        popover?.contentViewController?.view.window?.makeFirstResponder(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        postPopoverVisibility(false, in: .popover)

        // Closed from the shortcut without picking anything (Esc, or the
        // shortcut again): hand focus back to the app the user was in. A
        // click elsewhere has already activated another app, so skip that.
        if pasteAfterSelection,
            let targetApplication = pasteTargetApplication,
            NSApp.isActive
        {
            targetApplication.activate()
        }
        pasteAfterSelection = false
        pasteTargetApplication = nil
    }

    private func postPopoverVisibility(_ visible: Bool, in host: HostWindow) {
        NotificationCenter.default.post(
            name: AppConstants.Notifications.popoverVisibilityChanged,
            object: nil,
            userInfo: [
                AppConstants.Notifications.popoverVisibleUserInfoKey: visible,
                AppConstants.Notifications.hostWindowUserInfoKey: host,
                AppConstants.Notifications.pasteAfterSelectionUserInfoKey: pasteAfterSelection
            ]
        )
    }

    private func getHostingController() -> NSViewController {
        if let existing = hostingController {
            return existing
        }

        // No AnyView: the controller's generic Content is inferred from the
        // concrete view tree, and the instance is held via its NSViewController
        // superclass so SwiftUI diffs real types instead of an erased root.
        // MainView owns its own frame (reading @AppStorage), so no .frame() here.
        let controller = NSHostingController(
            rootView: MainView()
                .environment(clipboardManager)
                .environment(totpStore)
                .environmentObject(updateService)
                .themedRoot()
        )
        let size = clampedWindowSize()
        controller.view.frame = NSRect(origin: .zero, size: size)
        hostingController = controller
        return controller
    }

    @objc func togglePopover() {
        guard let popover = popover else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    /// Shows the popover under the status item.
    private func showPopover() {
        pasteAfterSelection = false
        pasteTargetApplication = nil
        // Only one panel at a time — the status item wins over the window.
        closeShortcutWindow()
        guard let popover, let statusButton = statusItem?.button else { return }

        if popover.isShown {
            postPopoverVisibility(true, in: .popover)
            return
        }

        NSApplication.shared.activate(ignoringOtherApps: true)
        // Defer to the next run loop to avoid layout recursion.
        DispatchQueue.main.async { [weak self] in
            guard let self, !popover.isShown else { return }
            popover.contentViewController = self.getHostingController()
            popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
        }
    }

    // MARK: - Shortcut window

    /// MainView hosted in the shortcut window — a separate instance from the
    /// popover's; one NSHostingController cannot live in two parents.
    private func getShortcutHostingController() -> NSViewController {
        if let existing = shortcutHostingController {
            return existing
        }

        let controller = NSHostingController(
            rootView: MainView()
                .environment(clipboardManager)
                .environment(totpStore)
                .environmentObject(updateService)
                .environment(\.hostWindow, .shortcut)
                .themedRoot()
        )
        // MainView sizes itself from @AppStorage; this frame just seeds the
        // initial layout pass.
        controller.view.frame = NSRect(origin: .zero, size: clampedWindowSize())
        shortcutHostingController = controller
        return controller
    }

    private func showShortcutWindow() {
        pasteAfterSelection = pasteTargetApplication != nil
        let window = shortcutWindow ?? makeShortcutWindow()
        shortcutWindow = window
        positionShortcutWindow(window)
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Let the window reach the screen before MainView claims keyboard
        // focus — the popover path waits for popoverDidShow for the same
        // reason (posting while the window is still ordering front leaves
        // SwiftUI's FocusState out of sync with AppKit).
        DispatchQueue.main.async { [weak self] in
            self?.postPopoverVisibility(true, in: .shortcut)
        }
    }

    private func makeShortcutWindow() -> NSWindow {
        let window = ShortcutPanel(
            contentRect: NSRect(origin: .zero, size: clampedWindowSize()),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        // Above normal and full-screen app windows, on whichever Space is active.
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.contentViewController = getShortcutHostingController()
        return window
    }

    /// Centres the window just below the cursor, flipping above when there is
    /// no room below; clamped into the cursor screen's visible frame
    /// (menu bar and Dock aware).
    private func positionShortcutWindow(_ window: NSWindow) {
        let size = window.frame.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }

        let gap: CGFloat = 12
        let x = min(max(mouse.x - size.width / 2, visible.minX), visible.maxX - size.width)
        let fitsBelow = mouse.y - size.height - gap >= visible.minY
        let y = fitsBelow
            ? mouse.y - size.height - gap
            : min(mouse.y + gap, visible.maxY - size.height)
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func closeShortcutWindow() {
        guard let shortcutWindow, shortcutWindow.isVisible else { return }
        shortcutWindow.orderOut(nil)
        postPopoverVisibility(false, in: .shortcut)

        // Closed without picking (Esc, the shortcut again, or a click
        // elsewhere): hand focus back to the app the user came from.
        if pasteAfterSelection, let targetApplication = pasteTargetApplication, NSApp.isActive {
            targetApplication.activate()
        }
        pasteAfterSelection = false
        pasteTargetApplication = nil
    }
}

/// Borderless windows refuse key status by default; the shortcut window needs
/// it for MainView's keyboard navigation and the search field.
private final class ShortcutPanel: NSWindow {
    override var canBecomeKey: Bool { true }

    // Esc that no view handled (e.g. in Settings) closes the window, matching
    // NSPopover. It arrives raw or as `cancelOperation` depending on focus.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            requestDismiss()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        requestDismiss()
    }

    private func requestDismiss() {
        NotificationCenter.default.post(name: AppConstants.Notifications.dismissPopover, object: nil)
    }
}
