/*
    AppDelegate.swift
    Phulcopy

    Created by Samiur Prapon on 31/5/25.
*/

import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

extension NSImage {
  fileprivate func imageWithVerticalOffset(_ offset: CGFloat) -> NSImage {
    NSImage(size: size, flipped: false) { rect in
      self.draw(in: rect.offsetBy(dx: 0, dy: offset))
      return true
    }
  }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  var statusItem: NSStatusItem?
  var popover: NSPopover?
  var clipboardManager = ClipboardManager(isInert: TestEnvironment.isActive, deferLoading: true)
  var updateService = UpdateService()
  let totpStore = TOTPStore()
  var hostingController: NSViewController?
  private var baseIcon: NSImage?
  private var lastPrivateMode: Bool = false
  private var defaultsObserver: (any NSObjectProtocol)?
  private var shortcutManager: GlobalShortcutManager?
  private var wasShortcutEnabled = false
  private var lastKeyCode = 0
  private var lastModifiers = 0
  /// The recorder writes three defaults in a row; this turns them into one re-registration.
  private var shortcutUpdatePending = false
  private var isRecordingShortcut = false
  private var lastPopoverWidth = AppConstants.UI.defaultPopoverWidth
  private var lastPopoverHeight = AppConstants.UI.defaultPopoverHeight
  /// Frame at show time. Without pinning to it, AppKit re-centers the popover on
  /// resize and it drifts away from the screen edge like a boat nobody tied up.
  private var popoverHomeFrame: NSRect?
  private var pasteTarget: NSRunningApplication?
  private var previousApp: NSRunningApplication?
  private var pasteOnSelect = false
  /// Opened by the global shortcut. Not a popover, because that would show an arrow.
  private var shortcutWindow: NSWindow?
  private var shortcutHost: NSViewController?
  private var shortcutShowID: UInt64 = 0

  func applicationDidFinishLaunching(_ notification: Notification) {
    UserDefaults.standard.register(defaults: [
      AppConstants.UserDefaultsKeys.globalShortcutEnabled: true,
      AppConstants.UserDefaultsKeys.globalShortcutKeyCode: GlobalShortcutManager.defaultKeyCode,
      AppConstants.UserDefaultsKeys.globalShortcutModifiers: GlobalShortcutManager.defaultModifiers,
      AppConstants.UserDefaultsKeys.globalShortcutLabel: GlobalShortcutManager.defaultLabel,
      AppConstants.UserDefaultsKeys.autoCheckUpdates: AppConstants.Update.defaultAutoCheckUpdates,
    ])

    guard !TestEnvironment.isActive else { return }

    Task {
      await clipboardManager.startLoading()
      finishLaunching()
    }
  }

  private func finishLaunching() {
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
      UserDefaults.standard.bool(forKey: AppConstants.UserDefaultsKeys.autoCheckUpdates)
    else { return }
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
    shortcutManager = manager
    let defaults = UserDefaults.standard
    wasShortcutEnabled = defaults.bool(forKey: AppConstants.UserDefaultsKeys.globalShortcutEnabled)
    lastKeyCode = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode)
    lastModifiers = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers)
    manager.setRegistration(wasShortcutEnabled)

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

  private func handleShortcutDefaultsChange(_ defaults: UserDefaults) {
    let enabled = defaults.bool(forKey: AppConstants.UserDefaultsKeys.globalShortcutEnabled)
    let keyCode = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode)
    let modifiers = defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers)
    guard
      enabled != wasShortcutEnabled
        || keyCode != lastKeyCode
        || modifiers != lastModifiers
    else { return }
    wasShortcutEnabled = enabled
    lastKeyCode = keyCode
    lastModifiers = modifiers
    if !shortcutUpdatePending {
      shortcutUpdatePending = true
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.shortcutUpdatePending = false
        self.applyShortcutRegistration()
      }
    }
  }

  private func applyShortcutRegistration() {
    shortcutManager?.setRegistration(wasShortcutEnabled && !isRecordingShortcut)
  }

  @objc private func handleGlobalShortcutPressed() {
    toggleShortcutWindow(targetApplication: NSWorkspace.shared.frontmostApplication)
  }

  /// Drops the hot key while recording, or pressing the current combination would fire it.
  @objc private func handleShortcutRecording(_ note: Notification) {
    isRecordingShortcut = note.userInfo?[AppConstants.Notifications.recordingKey] as? Bool ?? false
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
      let adjustedIcon = appIcon.imageWithVerticalOffset(AppConstants.UI.menuIconOffset)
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
    NSImage(size: image.size, flipped: false) { rect in
      image.draw(in: rect)
      let path = NSBezierPath()
      path.move(to: NSPoint(x: 1, y: 1))
      path.line(to: NSPoint(x: rect.width - 1, y: rect.height - 1))
      path.lineWidth = 2.5
      path.lineCapStyle = .round
      NSColor(srgbRed: 0.698, green: 0.227, blue: 0.227, alpha: 1.0).setStroke()
      path.stroke()
      return true
    }
  }

  /// `didChangeNotification` doesn't say which key changed, so each handler compares
  /// against its last value.
  private func observeDefaults() {
    defaultsObserver = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      // `queue: .main` guarantees the main thread.
      MainActor.assumeIsolated { self?.handleDefaultsChange() }
    }
  }

  private func handleDefaultsChange() {
    let defaults = UserDefaults.standard
    applyAppearance()
    let isPrivate = defaults.bool(forKey: AppConstants.UserDefaultsKeys.privateMode)
    if isPrivate != lastPrivateMode {
      updateStatusBarIcon()
      NotificationCenter.default.post(
        name: AppConstants.Notifications.privateModeChanged,
        object: nil,
        userInfo: [AppConstants.Notifications.privateModeKey: isPrivate]
      )
    }

    handleShortcutDefaultsChange(defaults)
    handleWindowSizeChange()
  }

  /// An unset size reads as 0 and falls back to the default.
  private func clampedWindowSize() -> NSSize {
    let rawW = UserDefaults.standard.integer(forKey: AppConstants.UserDefaultsKeys.popoverWidth)
    let rawH = UserDefaults.standard.integer(forKey: AppConstants.UserDefaultsKeys.popoverHeight)
    let w =
      rawW == 0
      ? AppConstants.UI.defaultPopoverWidth
      : min(max(rawW, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth)
    let h =
      rawH == 0
      ? AppConstants.UI.defaultPopoverHeight
      : min(max(rawH, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)
    return NSSize(width: w, height: h)
  }

  var shortcutWindowSize: NSSize? { shortcutWindow?.frame.size }

  func handleWindowSizeChange() {
    let size = clampedWindowSize()
    let newW = Int(size.width)
    let newH = Int(size.height)
    guard newW != lastPopoverWidth || newH != lastPopoverHeight else { return }
    lastPopoverWidth = newW
    lastPopoverHeight = newH

    if let popover, popover.isShown {
      popover.contentSize = size
      pinPopoverWindowToHome()
      DispatchQueue.main.async { [weak self] in
        self?.pinPopoverWindowToHome()  // layout can move it again on the next run loop
      }
    } else {
      popover?.contentSize = size
    }

    if let shortcutWindow {
      if shortcutWindow.isVisible {
        let grown = Self.resizedShortcutWindowFrame(
          current: shortcutWindow.frame,
          newSize: size,
          visibleFrame: shortcutWindow.screen?.visibleFrame
        )
        shortcutWindow.setFrame(grown, display: true, animate: false)
      } else {
        shortcutWindow.setContentSize(size)
      }
    }
  }

  /// Keeps the top-right corner in place while clamping inside the screen's visible frame.
  nonisolated static func resizedShortcutWindowFrame(
    current: NSRect,
    newSize: NSSize,
    visibleFrame: NSRect?
  ) -> NSRect {
    var x = current.maxX - newSize.width
    var y = current.maxY - newSize.height
    if let visibleFrame {
      let maxX = max(visibleFrame.minX, visibleFrame.maxX - newSize.width)
      let maxY = max(visibleFrame.minY, visibleFrame.maxY - newSize.height)
      x = min(max(x, visibleFrame.minX), maxX)
      y = min(max(y, visibleFrame.minY), maxY)
    }
    return NSRect(x: x, y: y, width: newSize.width, height: newSize.height)
  }

  /// Pins the top-right corner. Uses the window's size, which includes the arrow, so
  /// the tip stays on the menu bar.
  private func pinPopoverWindowToHome() {
    guard let win = popover?.contentViewController?.view.window,
      let home = popoverHomeFrame
    else { return }
    let f = win.frame
    let pinned = NSRect(
      x: home.maxX - f.width,
      y: home.maxY - f.height,
      width: f.width,
      height: f.height)
    win.setFrame(pinned, display: true, animate: false)
  }

  /// Runs on every defaults change, so it skips redundant sets.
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

  nonisolated enum PasteWaitAction: Equatable {
    case paste
    case retry
    case abort
  }

  nonisolated static func pasteWaitAction(
    isTerminated: Bool,
    isFrontmost: Bool,
    remainingAttempts: Int
  ) -> PasteWaitAction {
    guard !isTerminated else { return .abort }
    if isFrontmost { return .paste }
    return remainingAttempts > 0 ? .retry : .abort
  }

  static func resolvePasteTarget(
    frontmost: NSRunningApplication?,
    currentPID: pid_t,
    existingTarget: NSRunningApplication?,
    popoverPrevious: NSRunningApplication?
  ) -> NSRunningApplication? {
    guard let frontmost, frontmost.processIdentifier != currentPID else {
      return existingTarget ?? popoverPrevious
    }
    return frontmost
  }

  private func toggleShortcutWindow(targetApplication: NSRunningApplication?) {
    pasteTarget = Self.resolvePasteTarget(
      frontmost: targetApplication,
      currentPID: ProcessInfo.processInfo.processIdentifier,
      existingTarget: pasteTarget,
      popoverPrevious: previousApp
    )

    if let shortcutWindow, shortcutWindow.isVisible {
      closeShortcutWindow()
      return
    }
    if popover?.isShown == true {
      popover?.performClose(nil)
      return
    }
    showShortcutWindow()
  }

  @objc private func pasteToPreviousApplication() {
    guard pasteOnSelect, let targetApplication = pasteTarget else { return }

    pasteOnSelect = false
    pasteTarget = nil
    popover?.performClose(nil)
    closeShortcutWindow()

    // Not `AXIsProcessTrustedWithOptions`: its prompt is unreliable in the
    // App Sandbox. Requests the same Accessibility entry in System Settings.
    guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
      if NSApp.isActive {
        targetApplication.activate()
      }
      return
    }

    targetApplication.activate(options: [.activateAllWindows])
    waitForApplicationAndPaste(targetApplication, remainingAttempts: 12)
  }

  private func waitForApplicationAndPaste(
    _ targetApplication: NSRunningApplication,
    remainingAttempts: Int
  ) {
    let isFrontmost =
      NSWorkspace.shared.frontmostApplication?.processIdentifier
      == targetApplication.processIdentifier
    switch Self.pasteWaitAction(
      isTerminated: targetApplication.isTerminated,
      isFrontmost: isFrontmost,
      remainingAttempts: remainingAttempts
    ) {
    case .paste:
      Self.postPasteShortcut(to: targetApplication.processIdentifier)
    case .retry:
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
        self?.waitForApplicationAndPaste(
          targetApplication,
          remainingAttempts: remainingAttempts - 1
        )
      }
    case .abort:
      return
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

  /// Closes the shortcut window on a click in another app, like a transient popover.
  private func observeResignActive() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.closeShortcutWindow() }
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
    // Animations are off, so this is the final frame.
    popoverHomeFrame = popover?.contentViewController?.view.window?.frame
    postPopoverVisibility(true, in: .popover)
    // AppKit focuses the search field on open; it should take focus only on click.
    popover?.contentViewController?.view.window?.makeFirstResponder(nil)
  }

  func popoverDidClose(_ notification: Notification) {
    postPopoverVisibility(false, in: .popover)

    // Closed without picking anything: return focus to the previous app, unless
    // a click elsewhere has already activated another one.
    if NSApp.isActive {
      let appToRestore = pasteOnSelect ? pasteTarget : previousApp
      appToRestore?.activate()
    }
    pasteOnSelect = false
    pasteTarget = nil
    previousApp = nil
  }

  private func postPopoverVisibility(_ visible: Bool, in host: HostWindow) {
    NotificationCenter.default.post(
      name: AppConstants.Notifications.popoverVisibilityChanged,
      object: nil,
      userInfo: [
        AppConstants.Notifications.visibilityKey: visible,
        AppConstants.Notifications.hostKey: host,
        AppConstants.Notifications.pasteOnSelectKey: pasteOnSelect,
      ]
    )
  }

  private func postWillShow(_ host: HostWindow) {
    NotificationCenter.default.post(
      name: AppConstants.Notifications.hostWillShow,
      object: nil,
      userInfo: [AppConstants.Notifications.hostKey: host]
    )
  }

  private func getHostingController() -> NSViewController {
    if let existing = hostingController {
      return existing
    }

    // No `.frame()` here: `MainView` sizes itself from `@AppStorage`.
    let controller = NSHostingController(
      rootView: MainView()
        .environment(clipboardManager)
        .environment(totpStore)
        .environment(updateService)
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

  private func showPopover() {
    let frontmost = NSWorkspace.shared.frontmostApplication
    if frontmost?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
      previousApp = frontmost
    }
    pasteOnSelect = false
    pasteTarget = nil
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
      self.postWillShow(.popover)
      popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
    }
  }

  // MARK: - Shortcut Window

  /// Separate from the popover's, because a hosting controller can't have two parents.
  private func getShortcutHostingController() -> NSViewController {
    if let existing = shortcutHost {
      return existing
    }

    let controller = NSHostingController(
      rootView: MainView()
        .environment(clipboardManager)
        .environment(totpStore)
        .environment(updateService)
        .environment(\.hostWindow, .shortcut)
        .themedRoot()
    )
    // Only for the first layout pass; `MainView` sizes itself.
    controller.view.frame = NSRect(origin: .zero, size: clampedWindowSize())
    shortcutHost = controller
    return controller
  }

  func showShortcutWindow() {
    pasteOnSelect = pasteTarget != nil
    let window = shortcutWindow ?? makeShortcutWindow()
    shortcutWindow = window
    positionShortcutWindow(window)
    NSApplication.shared.activate(ignoringOtherApps: true)
    postWillShow(.shortcut)
    window.makeKeyAndOrderFront(nil)
    shortcutShowID &+= 1
    let generation = shortcutShowID
    // Wait until the window is on screen. If `MainView` takes focus earlier,
    // SwiftUI's `FocusState` gets out of sync with AppKit.
    DispatchQueue.main.async { [weak self] in
      guard let self,
        self.shortcutShowID == generation,
        self.shortcutWindow?.isVisible == true
      else { return }
      self.postPopoverVisibility(true, in: .shortcut)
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
    // Above full-screen apps too, on whichever Space is active.
    window.level = .statusBar
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    window.contentViewController = getShortcutHostingController()
    return window
  }

  /// Centers the window below the cursor, or above it when there is no room, and
  /// keeps it inside that screen's visible frame.
  private func positionShortcutWindow(_ window: NSWindow) {
    let size = clampedWindowSize()
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    guard let visible = screen?.visibleFrame else {
      window.setContentSize(size)
      return
    }

    let origin = Self.shortcutWindowOrigin(size: size, mouse: mouse, visibleFrame: visible)
    window.setFrame(NSRect(origin: origin, size: size), display: false, animate: false)
  }

  nonisolated static func shortcutWindowOrigin(
    size: NSSize,
    mouse: NSPoint,
    visibleFrame: NSRect
  ) -> NSPoint {
    let gap: CGFloat = 12
    let maxX = max(visibleFrame.minX, visibleFrame.maxX - size.width)
    let x = min(max(mouse.x - size.width / 2, visibleFrame.minX), maxX)
    let fitsBelow = mouse.y - size.height - gap >= visibleFrame.minY
    let rawY = fitsBelow ? mouse.y - size.height - gap : mouse.y + gap
    let maxY = max(visibleFrame.minY, visibleFrame.maxY - size.height)
    let y = min(max(rawY, visibleFrame.minY), maxY)
    return NSPoint(x: x, y: y)
  }

  func closeShortcutWindow() {
    guard let shortcutWindow, shortcutWindow.isVisible else { return }
    shortcutShowID &+= 1
    shortcutWindow.orderOut(nil)
    postPopoverVisibility(false, in: .shortcut)

    // Closed without picking anything: return focus to the previous app.
    if pasteOnSelect, let targetApplication = pasteTarget, NSApp.isActive {
      targetApplication.activate()
    }
    pasteOnSelect = false
    pasteTarget = nil
  }
}

/// Borderless windows refuse key status by default, but keyboard navigation and the
/// search field need it.
private final class ShortcutPanel: NSWindow {
  override var canBecomeKey: Bool { true }

  // Closes on an unhandled Esc, like `NSPopover`. Depending on focus, Esc arrives as
  // a key event or as `cancelOperation`.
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
