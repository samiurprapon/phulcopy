/*
 Measure.swift
 Phulcopy

 Compile this same probe alongside each tag's search and storage code.
*/

import AppKit

@main
struct Measure {
  static func usage(_ pid: pid_t) -> rusage_info_v6 {
    var info = rusage_info_v6()
    let status = withUnsafeMutablePointer(to: &info) {
      proc_pid_rusage(pid, RUSAGE_INFO_V6, UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
    }
    precondition(status == 0)
    return info
  }

  static func elapsed(_ start: UInt64) -> Double {
    Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
  }

  static func time(_ work: () -> Void) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    autoreleasepool(invoking: work)
    return elapsed(start) * 1000
  }

  @MainActor
  static func cycle(heavy: Bool) throws -> [String: Double] {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let text = String(repeating: "abcD12345\n", count: heavy ? 100_000 : 8)
    let items = (0..<(heavy ? 32 : 1000)).map { ClipboardItem(content: text + String($0), timestamp: .now) }
    let store = ClipboardHistoryStore(directory: root)
    precondition(store.save(items, as: .clipboard))
    var results: [String: Double] = [:]
    let before = usage(getpid())
    let cpu = clock()
    let start = DispatchTime.now().uptimeNanoseconds
    results["miss"] = time {
      precondition(fuzzyFilter(items, query: "zzz", text: \.content).isEmpty)
    }
    results["match"] = time {
      precondition(fuzzyFilter(items, query: "abc", text: \.content).count == items.count)
    }
    let updated = [ClipboardItem(content: "short addition", timestamp: .now)] + items
    results["save"] = time { precondition(store.save(updated, as: .clipboard)) }
    var restored: [ClipboardItem] = []
    results["load"] = time {
      guard case .loaded(let history) = store.load(.clipboard) else { fatalError("History failed to load") }
      restored = history
    }
    results["cpu"] = 100 * Double(clock() - cpu) / Double(CLOCKS_PER_SEC) / elapsed(start)
    let after = usage(getpid())
    precondition(restored.map(\.content) == updated.map(\.content))
    results["ram"] = Double(after.ri_lifetime_max_phys_footprint) / 1_048_576
    if after.ri_energy_nj > before.ri_energy_nj {
      results["energy"] = Double(after.ri_energy_nj - before.ri_energy_nj) / 1e9
    }
    return results
  }

  static func idle(executable: String) throws -> [String: Double] {
    let app = Process()
    app.executableURL = URL(fileURLWithPath: executable)
    app.arguments = ["-globalShortcutEnabled", "NO", "-autoCheckUpdates", "NO"]
    app.standardOutput = FileHandle.nullDevice
    try app.run()
    defer { if app.isRunning { app.terminate() } }
    Thread.sleep(forTimeInterval: 10)
    guard app.isRunning else { throw CocoaError(.executableLoad) }
    let start = DispatchTime.now().uptimeNanoseconds
    let before = usage(app.processIdentifier)
    Thread.sleep(forTimeInterval: 60)
    guard app.isRunning else { throw CocoaError(.executableLoad) }
    let after = usage(app.processIdentifier)
    let seconds = elapsed(start)
    var scale = mach_timebase_info_data_t()
    mach_timebase_info(&scale)
    let ticks = (after.ri_user_time - before.ri_user_time) + (after.ri_system_time - before.ri_system_time)
    let nanos = Double(ticks) * Double(scale.numer) / Double(scale.denom)
    var result = ["cpu": nanos / 1e7 / seconds, "ram": Double(after.ri_phys_footprint) / 1_048_576]
    if after.ri_instructions > before.ri_instructions {
      result["instructions"] = Double(after.ri_instructions - before.ri_instructions) * 60 / seconds / 1e6
    }
    if after.ri_energy_nj > before.ri_energy_nj {
      result["energy"] = Double(after.ri_energy_nj - before.ri_energy_nj) * 60 / seconds / 1e6
    }
    return result
  }

  @MainActor
  static func main() throws {
    let args = CommandLine.arguments
    let result = try args[1] == "idle" ? idle(executable: args[2]) : cycle(heavy: args[1] == "heavy")
    FileHandle.standardOutput.write(try JSONEncoder().encode(result))
  }
}
