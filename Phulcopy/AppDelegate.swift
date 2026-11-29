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
    var clipboardManager = ClipboardManager()
    var updateService = UpdateService()
    let totpStore = TOTPStore()
    var hostingController: NSViewController?
    private var baseIcon: NSImage?
    private var lastPrivateMode: Bool = false
    private var defaultsObserver: NSObjectProtocol?
    private var shortcutHotKey: EventHotKeyRef?
    private var shortcutHandler: EventHandlerRef?
    private var pasteTargetApplication: NSRunningApplication?
    private var pasteAfterSelection = false
    /// Invisible 1x1 window at the cursor that a shortcut-opened popover
    /// points at. NSPopover can only anchor to a view, never a screen point.
    private var cursorAnchorWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyAppearance()
        setupMenuBar()
        registerGlobalShortcut()
        observePrivateMode()
        observeDismissPopover()
        observePasteToPreviousApplication()
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardManager.flushPersist()
        if let shortcutHotKey {
            UnregisterEventHotKey(shortcutHotKey)
        }
        if let shortcutHandler {
            RemoveEventHandler(shortcutHandler)
        }
    }

    private func registerGlobalShortcut() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
                let targetApplication = NSWorkspace.shared.frontmostApplication
                DispatchQueue.main.async {
                    appDelegate.showPopoverFromShortcut(targetApplication: targetApplication)
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &shortcutHandler
        )
        guard handlerStatus == noErr else {
            NSLog("Unable to install Option+C shortcut handler: %d", handlerStatus)
            return
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x5048554C), id: 1) // PHUL
        let registrationStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_C),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &shortcutHotKey
        )
        if registrationStatus != noErr {
            NSLog("Unable to register Option+C shortcut: %d", registrationStatus)
            if let shortcutHandler {
                RemoveEventHandler(shortcutHandler)
                self.shortcutHandler = nil
            }
        }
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

    private func observePrivateMode() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.applyAppearance()
            let isPrivate = UserDefaults.standard.bool(forKey: AppConstants.UserDefaultsKeys.privateMode)
            if isPrivate != self.lastPrivateMode {
                self.updateStatusBarIcon()
                NotificationCenter.default.post(
                    name: AppConstants.Notifications.privateModeChanged,
                    object: nil,
                    userInfo: [AppConstants.Notifications.privateModeUserInfoKey: isPrivate]
                )
            }
        }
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

    private func showPopoverFromShortcut(targetApplication: NSRunningApplication?) {
        let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        pasteTargetApplication = targetApplication?.processIdentifier == currentProcessIdentifier
            ? pasteTargetApplication
            : targetApplication
        if popover?.isShown == true {
            popover?.performClose(nil)
            return
        }
        showPopover(pasteAfterSelection: pasteTargetApplication != nil, atCursor: true)
    }

    @objc private func pasteToPreviousApplication() {
        guard pasteAfterSelection, let targetApplication = pasteTargetApplication else { return }

        pasteAfterSelection = false
        pasteTargetApplication = nil
        popover?.performClose(nil)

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
    }

    // MARK: - Popover

    private func setupPopover() {
        popover = NSPopover()
        popover?.contentSize = AppConstants.UI.popoverSize
        popover?.behavior = .transient
        popover?.animates = false
        popover?.delegate = self
    }

    // MARK: - NSPopoverDelegate

    func popoverDidShow(_ notification: Notification) {
        postPopoverVisibility(true)
        // Release any auto-grabbed firstResponder (e.g. the search field) so the
        // field is click-to-focus, not focused on open.
        popover?.contentViewController?.view.window?.makeFirstResponder(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        postPopoverVisibility(false)
        removeCursorAnchor()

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

    private func postPopoverVisibility(_ visible: Bool) {
        NotificationCenter.default.post(
            name: AppConstants.Notifications.popoverVisibilityChanged,
            object: nil,
            userInfo: [
                AppConstants.Notifications.popoverVisibleUserInfoKey: visible,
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
        let controller = NSHostingController(
            rootView: MainView()
                .environment(clipboardManager)
                .environment(totpStore)
                .environmentObject(updateService)
                .themedRoot()
                .frame(width: AppConstants.UI.popoverSize.width, height: AppConstants.UI.popoverSize.height)
        )
        controller.view.frame = NSRect(x: 0, y: 0, width: AppConstants.UI.popoverSize.width, height: AppConstants.UI.popoverSize.height)
        hostingController = controller
        return controller
    }

    @objc func togglePopover() {
        guard let popover = popover else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(pasteAfterSelection: false, atCursor: false)
        }
    }

    /// Shows the popover under the status item, or at the mouse cursor when
    /// opened from the global shortcut.
    private func showPopover(pasteAfterSelection: Bool, atCursor: Bool) {
        self.pasteAfterSelection = pasteAfterSelection
        if !pasteAfterSelection {
            pasteTargetApplication = nil
        }
        guard let popover, let statusButton = statusItem?.button else { return }

        if popover.isShown {
            postPopoverVisibility(true)
            return
        }

        NSApplication.shared.activate(ignoringOtherApps: true)
        // Defer to the next run loop to avoid layout recursion.
        DispatchQueue.main.async { [weak self] in
            guard let self, !popover.isShown else { return }
            popover.contentViewController = self.getHostingController()
            if atCursor, let (anchorView, edge) = self.makeCursorAnchor() {
                popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: edge)
            } else {
                popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
            }
        }
    }

    // MARK: - Cursor anchor

    /// Places the invisible anchor window at the mouse cursor and returns its
    /// view plus the edge to open from. The anchor is shifted inward so the
    /// whole popover fits on the cursor's screen (menu bar and Dock aware).
    private func makeCursorAnchor() -> (NSView, NSRectEdge)? {
        removeCursorAnchor()

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return nil }

        let size = AppConstants.UI.popoverSize
        // Room for the popover's arrow and frame between anchor and content.
        let arrowAllowance: CGFloat = 20

        // NSPopover centres itself horizontally on the anchor.
        let halfWidth = size.width / 2
        let x = min(max(mouse.x, visible.minX + halfWidth), visible.maxX - halfWidth)

        // Prefer opening below the cursor; flip above when there is no room.
        let fitsBelow = mouse.y - size.height - arrowAllowance >= visible.minY
        let edge: NSRectEdge = fitsBelow ? .minY : .maxY
        let y = fitsBelow
            ? min(mouse.y, visible.maxY)
            : min(mouse.y, visible.maxY - size.height - arrowAllowance)

        let window = NSWindow(
            contentRect: NSRect(x: x, y: y, width: 1, height: 1),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        // Above normal and full-screen app windows, on whichever Space is active.
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.orderFrontRegardless()

        cursorAnchorWindow = window
        guard let contentView = window.contentView else { return nil }
        return (contentView, edge)
    }

    private func removeCursorAnchor() {
        cursorAnchorWindow?.orderOut(nil)
        cursorAnchorWindow = nil
    }
}
