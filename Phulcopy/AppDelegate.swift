//
//  AppDelegate.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//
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
    private var lastPopoverWidth: Int = AppConstants.UI.defaultPopoverWidth
    private var lastPopoverHeight: Int = AppConstants.UI.defaultPopoverHeight
    /// Popover's screen frame at show time. We pin to this on resize so it stays
    /// put — otherwise AppKit re-centers and drifts a right-edge popover left.
    private var popoverHomeFrame: NSRect?
    private var defaultsObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        observePrivateMode()
        observeDismissPopover()
    }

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
            let isPrivate = UserDefaults.standard.bool(forKey: AppConstants.UserDefaultsKeys.privateMode)
            if isPrivate != self.lastPrivateMode {
                self.updateStatusBarIcon()
                NotificationCenter.default.post(
                    name: AppConstants.Notifications.privateModeChanged,
                    object: nil,
                    userInfo: [AppConstants.Notifications.privateModeUserInfoKey: isPrivate]
                )
            }

            // Live-resize the popover when the saved width/height change.
            let size = self.clampedPopoverSize()
            let newW = Int(size.width)
            let newH = Int(size.height)
            if newW != self.lastPopoverWidth || newH != self.lastPopoverHeight {
                self.lastPopoverWidth = newW
                self.lastPopoverHeight = newH
                if let popover = self.popover, popover.isShown {
                    // Resize in place: pin to where it first popped.
                    self.repositionPopover(to: size)
                } else {
                    // Closed: size for next open.
                    self.popover?.contentSize = size
                }
            }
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

    /// Reads the saved popover width/height from UserDefaults and clamps each
    /// to its allowed range. A missing value (0) falls back to the default.
    private func clampedPopoverSize() -> NSSize {
        let rawW = UserDefaults.standard.integer(forKey: AppConstants.UserDefaultsKeys.popoverWidth)
        let rawH = UserDefaults.standard.integer(forKey: AppConstants.UserDefaultsKeys.popoverHeight)
        let w = rawW == 0 ? AppConstants.UI.defaultPopoverWidth
                          : min(max(rawW, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth)
        let h = rawH == 0 ? AppConstants.UI.defaultPopoverHeight
                          : min(max(rawH, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)
        return NSSize(width: w, height: h)
    }

    /// Resize the open popover without moving it. `contentSize` makes AppKit
    /// reposition (and drift left); we then pin the frame back.
    private func repositionPopover(to size: NSSize) {
        guard let popover = popover else { return }
        popover.contentSize = size            // AppKit repositions here
        pinPopoverWindowToHome()              // move it back to the pinned spot
        DispatchQueue.main.async { [weak self] in
            self?.pinPopoverWindowToHome()    // re-pin if layout drifts it back next runloop
        }
    }

    /// Pin the popover's top-right corner to the home frame. Uses the real window
    /// size (arrow included) so the tip stays on the menu bar.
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

    private func setupPopover() {
        popover = NSPopover()
        let size = clampedPopoverSize()
        popover?.contentSize = size
        lastPopoverWidth = Int(size.width)
        lastPopoverHeight = Int(size.height)
        popover?.behavior = .transient
        popover?.animates = false
        popover?.delegate = self
    }

    // MARK: - NSPopoverDelegate

    func popoverDidShow(_ notification: Notification) {
        // Grab the final frame (animations are off, so it's already positioned).
        popoverHomeFrame = popover?.contentViewController?.view.window?.frame
        postPopoverVisibility(true)
        // Release any auto-grabbed firstResponder (e.g. the search field) so the
        // field is click-to-focus, not focused on open.
        popover?.contentViewController?.view.window?.makeFirstResponder(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        postPopoverVisibility(false)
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
        // MainView owns its own frame (reading @AppStorage), so no .frame() here.
        let controller = NSHostingController(
            rootView: MainView()
                .environment(clipboardManager)
                .environmentObject(updateService)
        )
        let size = clampedPopoverSize()
        controller.view.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
        hostingController = controller
        return controller
    }

    @objc func togglePopover() {
        guard let popover = popover else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            if let statusButton = statusItem?.button {
                // Defer to next run loop to avoid layout recursion
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    popover.contentViewController = self.getHostingController()
                    popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
                }
            }
        }
    }
}
