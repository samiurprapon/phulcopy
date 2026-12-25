/*
 PasteboardMonitor.swift
 Phulcopy

 Polls the pasteboard and reports each new copy once.
*/

import AppKit

final class PasteboardMonitor {
  enum AwayReason {
    case displayAsleep
    case otherUserActive
  }

  private let pasteboard: NSPasteboard
  private var onChange: ((NSPasteboard) -> Void)?

  /// Asked each time, because the setting changes before its notification arrives.
  private var isPrivateMode: () -> Bool = { false }

  /// The baseline: polling reports only a `changeCount` that differs from it.
  private var lastChangeCount: Int?
  private var emptyRevision: Int?
  private let privateCountKey: String
  private var privateRevision: Int?
  private var countWhenPaused: Int?
  private var timer: Timer?

  /// Polling runs only while this is empty. A set, because both reasons can
  /// apply at once and end separately.
  private var awayReasons: Set<AwayReason> = []

  private var privateModeObserver: (any NSObjectProtocol)?
  private var awayObservers: [any NSObjectProtocol] = []

  var isPolling: Bool { timer != nil }

  init(pasteboard: NSPasteboard = .general) {
    self.pasteboard = pasteboard
    privateCountKey = AppConstants.UserDefaultsKeys.privateCopyCount + "." + pasteboard.name.rawValue
    // Only the pasteboard revision survives restart. Never read or save the private payload.
    privateRevision = UserDefaults.standard.object(forKey: privateCountKey) as? Int
    lastChangeCount = privateRevision
  }

  /// The first poll includes pre-existing content unless it is still the private copy.
  func start(isPrivateMode: @escaping () -> Bool, onChange: @escaping (NSPasteboard) -> Void) {
    self.isPrivateMode = isPrivateMode
    self.onChange = onChange
    if !isPrivateMode() {
      startPolling()
    }
    observePrivateMode()
    observeAway()
  }

  /// Call with the `changeCount` of every write by the app itself, so polling
  /// doesn't report it.
  @discardableResult
  func markSeen(_ changeCount: Int?) -> Bool {
    guard let changeCount else { return false }
    lastChangeCount = changeCount
    if privateRevision != nil, privateRevision != changeCount {
      privateRevision = nil
      UserDefaults.standard.removeObject(forKey: privateCountKey)
    }
    return true
  }

  func stop() {
    pausePolling()
    if let privateModeObserver {
      NotificationCenter.default.removeObserver(privateModeObserver)
      self.privateModeObserver = nil
    }
    let center = NSWorkspace.shared.notificationCenter
    for observer in awayObservers {
      center.removeObserver(observer)
    }
    awayObservers.removeAll()
  }

  // MARK: - Polling

  private func startPolling() {
    guard timer == nil, awayReasons.isEmpty else { return }
    // No `tolerance`: measured on macOS 27, setting one doubled the CPU work of each poll
    // and saved no wakeups.
    timer = Timer.scheduledTimer(withTimeInterval: AppConstants.Clipboard.pollingInterval, repeats: true) {
      [weak self] _ in
      // Scheduled on the main run loop, so it fires on the main thread.
      MainActor.assumeIsolated { self?.poll() }
    }
  }

  private func pausePolling() {
    timer?.invalidate()
    timer = nil
  }

  func poll() {
    let count = pasteboard.changeCount
    guard count != lastChangeCount else { return }
    // Apps clear the pasteboard and then fill it, and only the clear changes the count.
    // Leave an empty one unseen, or a copy caught between the two steps is lost.
    let empty = pasteboard.types?.isEmpty != false
    if empty, emptyRevision == count { return }
    guard !isPrivateMode() else {
      markSeen(count)
      return
    }
    if empty {
      emptyRevision = count
      return
    }
    emptyRevision = nil
    markSeen(count)
    onChange?(pasteboard)
  }

  // MARK: - Private Mode

  private func observePrivateMode() {
    privateModeObserver = NotificationCenter.default.addObserver(
      forName: AppConstants.Notifications.privateModeChanged,
      object: nil,
      queue: .main
    ) { [weak self] note in
      guard let enabled = note.userInfo?[AppConstants.Notifications.privateModeKey] as? Bool else { return }
      MainActor.assumeIsolated { self?.privateModeDidChange(enabled: enabled) }
    }
  }

  /// Resuming resets the `changeCount` baseline, so anything copied during
  /// Private Mode is never captured afterwards.
  func privateModeDidChange(enabled: Bool) {
    if enabled {
      countWhenPaused = pasteboard.changeCount
      pausePolling()
    } else {
      let count = pasteboard.changeCount
      if count != countWhenPaused {
        privateRevision = count
        UserDefaults.standard.set(count, forKey: privateCountKey)
      }
      countWhenPaused = nil
      lastChangeCount = count
      startPolling()
    }
  }

  // MARK: - Away

  /// Polling only wastes power while the display is off or another user is
  /// switched in.
  private func observeAway() {
    let changes: [(Notification.Name, AwayReason, Bool)] = [
      (NSWorkspace.screensDidSleepNotification, .displayAsleep, true),
      (NSWorkspace.screensDidWakeNotification, .displayAsleep, false),
      (NSWorkspace.sessionDidResignActiveNotification, .otherUserActive, true),
      (NSWorkspace.sessionDidBecomeActiveNotification, .otherUserActive, false),
    ]
    // These are posted only on the workspace's own center.
    let center = NSWorkspace.shared.notificationCenter
    awayObservers = changes.map { name, reason, isAway in
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.setAway(isAway, for: reason) }
      }
    }
  }

  /// Unlike leaving Private Mode, returning keeps the `changeCount` baseline, so
  /// the latest copy made while away is still captured. Earlier ones are lost.
  func setAway(_ isAway: Bool, for reason: AwayReason) {
    if isAway {
      awayReasons.insert(reason)
      guard isPolling else { return }
      // Catch a copy made since the last poll.
      poll()
      pausePolling()
    } else {
      awayReasons.remove(reason)
      guard awayReasons.isEmpty, !isPolling, !isPrivateMode() else { return }
      poll()
      startPolling()
    }
  }
}
