/*
    AppDelegate.swift
    Phulcopy

    Created by Samiur Prapon on 31/5/25.
*/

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
    var hostingController: NSViewController?
    private var baseIcon: NSImage?
    private var lastPrivateMode: Bool = false
    private var defaultsObserver: NSObjectProtocol?
    private var globalShortcutManager: GlobalShortcutManager?
    private var anchorWindow: NSWindow?
    private var activatedForHotKey = false
    private var lastShortcutEnabled = false
    private var lastShortcutKeyCode = 0
    private var lastShortcutModifiers = 0
    private var shortcutReregisterPending = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            AppConstants.UserDefaultsKeys.globalShortcutEnabled: true,
            AppConstants.UserDefaultsKeys.globalShortcutKeyCode: GlobalShortcutManager.defaultKeyCode,
            AppConstants.UserDefaultsKeys.globalShortcutModifiers: GlobalShortcutManager.defaultModifiers,
            AppConstants.UserDefaultsKeys.globalShortcutLabel: GlobalShortcutManager.defaultLabel,
            AppConstants.UserDefaultsKeys.focusSearchOnOpen: true
        ])

        // One-time: rewrite the label stored before the "key + key" format.
        if UserDefaults.standard.string(forKey: AppConstants.UserDefaultsKeys.globalShortcutLabel) == "⌥V" {
            UserDefaults.standard.set(GlobalShortcutManager.defaultLabel, forKey: AppConstants.UserDefaultsKeys.globalShortcutLabel)
        }

        setupMenuBar()
        setupGlobalShortcut()
        observeDefaults()
        observeDismissPopover()
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardManager.flushPersist()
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
        guard let appIcon = NSImage(named: "Phulcopy") else { return nil }
        appIcon.size = NSSize(width: AppConstants.UI.menuBarIconSize, height: AppConstants.UI.menuBarIconSize)
        let adjustedIcon = appIcon.imageWithVerticalOffset(AppConstants.UI.menuBarIconVerticalOffset)
        adjustedIcon.isTemplate = false
        return adjustedIcon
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

    /// Single UserDefaults.didChange observer with two diff guards: the
    /// Private Mode icon + fanout, and live hot-key re-registration.
    private func observeDefaults() {
        let defaults = UserDefaults.standard
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }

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

    @objc func dismissPopover() {
        popover?.performClose(nil)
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
            selector: #selector(handleGlobalShortcut),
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
    private func handleShortcutDefaultsChange(_ defaults: UserDefaults) {
        let enabled = defaults.bool(forKey: AppConstants.UserDefaultsKeys.globalShortcutEnabled)
        let keyCode = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode)
        let modifiers = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers)
        guard enabled != lastShortcutEnabled
            || keyCode != lastShortcutKeyCode
            || modifiers != lastShortcutModifiers else { return }
        lastShortcutEnabled = enabled
        lastShortcutKeyCode = keyCode
        lastShortcutModifiers = modifiers
        // A recording writes code/modifiers/label as three separate defaults
        // (three didChange posts); the first post would re-register a mixed
        // code+old-modifiers combination. Coalesce the burst into one apply
        // on the next runloop turn, after all three writes landed.
        if !shortcutReregisterPending {
            shortcutReregisterPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.shortcutReregisterPending = false
                self.globalShortcutManager?.setRegistration(self.lastShortcutEnabled)
            }
        }
    }

    /// Drops the hot key while the Settings recorder has focus — otherwise
    /// recording the current combination would fire it and toggle the popover.
    @objc private func handleShortcutRecording(_ note: Notification) {
        let recording = note.userInfo?[AppConstants.Notifications.shortcutRecordingUserInfoKey] as? Bool ?? false
        globalShortcutManager?.setRegistration(recording ? false : lastShortcutEnabled)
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
        // OFF: release the auto-grabbed firstResponder so the field is
        // click-to-focus. ON: skip the resign — MainView's onReceive sets the
        // FocusState right after this delegate call returns, and SwiftUI
        // applies focus on its next update pass, i.e. strictly afterwards.
        if !UserDefaults.standard.bool(forKey: AppConstants.UserDefaultsKeys.focusSearchOnOpen) {
            popover?.contentViewController?.view.window?.makeFirstResponder(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        postPopoverVisibility(false)
        teardownAnchorWindow()

        // Return focus to the previously active app, but only when the hot key
        // path activated us; no-op for status-item presentation.
        if activatedForHotKey {
            activatedForHotKey = false
            NSApp.deactivate()
        }
    }

    private func postPopoverVisibility(_ visible: Bool) {
        NotificationCenter.default.post(
            name: AppConstants.Notifications.popoverVisibilityChanged,
            object: nil,
            userInfo: [AppConstants.Notifications.popoverVisibleUserInfoKey: visible]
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
                .environmentObject(updateService)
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
        } else if let statusButton = statusItem?.button {
            presentPopover {
                popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
            }
        }
    }

    @objc private func handleGlobalShortcut() {
        guard let popover = popover else { return }

        if popover.isShown {
            // isShown is anchor-agnostic, so the hot key toggles a status-item popover too
            popover.performClose(nil)
        } else {
            showPopoverAtCursor()
        }
    }

    private func presentPopover(_ show: @escaping () -> Void) {
        guard let popover = popover else { return }

        // Defer to next run loop to avoid layout recursion
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            popover.contentViewController = self.getHostingController()
            show()
        }
    }

    private func showPopoverAtCursor() {
        let size = AppConstants.UI.popoverSize
        let mouse = NSEvent.mouseLocation

        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }

        // Desired rect: top-left corner at the cursor, clamped so the popover
        // stays inside the screen's visible frame (menu bar and dock aware).
        var origin = NSPoint(x: mouse.x, y: mouse.y - size.height)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

        // NSPopover has no show(at:); anchor it to a transparent borderless
        // window at the target point. Borderless windows cannot become key,
        // so the anchor never steals focus from the frontmost app.
        let anchor = NSWindow(
            contentRect: NSRect(x: origin.x, y: origin.y, width: size.width, height: 2),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        anchor.backgroundColor = .clear
        anchor.isOpaque = false
        anchor.hasShadow = false
        anchor.level = .statusBar
        anchor.ignoresMouseEvents = true
        anchor.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        anchorWindow = anchor

        presentPopover { [weak self] in
            guard let self,
                  let contentView = anchor.contentView,
                  let popover = self.popover else { return }
            // LSUIElement app is background when the hot key fires; without
            // activating, keystrokes keep going to the previously focused app.
            NSApp.activate(ignoringOtherApps: true)
            self.activatedForHotKey = true
            anchor.orderFrontRegardless()
            popover.show(relativeTo: contentView.bounds, of: contentView, preferredEdge: .minY)
        }
    }

    private func teardownAnchorWindow() {
        anchorWindow?.orderOut(nil)
        anchorWindow = nil
    }
}
