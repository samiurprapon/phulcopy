/*
 SingleShotTimer.swift
 Phulcopy

 Cancellable single-shot main-actor timer with generation tracking.
*/

import Foundation

final class SingleShotTimer {
  private var task: Task<Void, Never>?
  private(set) var generation: UInt64 = 0

  var isArmed: Bool { task != nil }

  @discardableResult
  func schedule(after duration: Duration, action: @escaping @MainActor () -> Void) -> UInt64 {
    cancel()
    let token = generation
    task = Task { [weak self] in
      try? await Task.sleep(for: duration)
      guard let self, !Task.isCancelled, self.generation == token else { return }
      self.task = nil
      action()
    }
    return token
  }

  func cancel() {
    generation &+= 1
    task?.cancel()
    task = nil
  }
}
