import BackgroundTasks
import Foundation
import LiteRTLM
import UIKit

internal struct BackgroundJobEntry: Codable, Sendable {
  let jobNumber: Int
  let appState: String
  let backend: String
  let prompt: String
  let output: String
  let durationMs: Int
  let error: String?
  let timestampMs: Double

  var dictionary: [String: Any] {
    var dict: [String: Any] = [
      "jobNumber": jobNumber,
      "appState": appState,
      "backend": backend,
      "prompt": prompt,
      "output": output,
      "durationMs": durationMs,
      "timestampMs": timestampMs,
    ]
    if let error {
      dict["error"] = error
    }
    return dict
  }
}

/// Manages real iOS background text-job execution using both `UIApplication.beginBackgroundTask`
/// (for immediate app-backgrounding tests) and `BGProcessingTask` (for OS-scheduled runs).
internal final class LiteRTBackgroundRunner: @unchecked Sendable {
  static let taskIdentifier = "com.litertlm.bg-text-loop"

  static let defaultPrompts: [String] = [
    "Classify as billing, bug, or feature (one word): 'My invoice charged twice.'",
    "Extract JSON {action, due}: 'Remind me to renew my passport next Friday.'",
    "Summarize in <= 10 words: 'On-device AI runs privately with zero network latency.'",
    "Generate 3 comma-separated tags for: 'Sourdough focaccia with rosemary and sea salt.'",
  ]

  private let lock = NSLock()
  private var loopTask: Task<Void, Never>?
  private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
  private var isRegistered = false
  private var entries: [BackgroundJobEntry] = []

  private let logFileURL: URL

  init(modelsDirectory: URL) {
    self.logFileURL = modelsDirectory
      .deletingLastPathComponent()
      .appendingPathComponent("bg-loop-log.json")
    self.entries = Self.loadPersistedEntries(from: logFileURL)
  }

  var isRunning: Bool {
    lock.lock()
    defer { lock.unlock() }
    return loopTask != nil
  }

  func getEntries() -> [BackgroundJobEntry] {
    lock.lock()
    defer { lock.unlock() }
    return entries
  }

  func clearEntries() {
    lock.lock()
    entries.removeAll()
    lock.unlock()
    try? FileManager.default.removeItem(at: logFileURL)
  }

  func registerBGTaskIfNeeded(
    onLaunch: @escaping @Sendable (BGProcessingTask) -> Void
  ) {
    lock.lock()
    if isRegistered {
      lock.unlock()
      return
    }
    isRegistered = true
    lock.unlock()

    BGTaskScheduler.shared.register(
      forTaskWithIdentifier: Self.taskIdentifier,
      using: nil
    ) { task in
      guard let processingTask = task as? BGProcessingTask else {
        task.setTaskCompleted(success: false)
        return
      }
      onLaunch(processingTask)
    }
  }

  func scheduleBGProcessingTask(requiresExternalPower: Bool) throws {
    let request = BGProcessingTaskRequest(identifier: Self.taskIdentifier)
    request.requiresNetworkConnectivity = false
    request.requiresExternalPower = requiresExternalPower
    request.earliestBeginDate = Date(timeIntervalSinceNow: 5)
    try BGTaskScheduler.shared.submit(request)
  }

  func startLoop(
    intervalSeconds: Double,
    backendLabel: String,
    prompts: [String],
    runPrompt: @escaping @Sendable (String) async throws -> String,
    onJob: @escaping @Sendable (BackgroundJobEntry) -> Void
  ) {
    stopLoop()

    let effectivePrompts = prompts.isEmpty ? Self.defaultPrompts : prompts
    let sleepNs = UInt64(max(0.2, intervalSeconds) * 1_000_000_000)

    // Request iOS background execution time so the loop continues running
    // immediately after the user backgrounds the app.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let id = UIApplication.shared.beginBackgroundTask(withName: "LiteRTLMBackgroundLoop") {
        [weak self] in
        self?.endBackgroundTaskIfNeeded()
      }
      self.lock.lock()
      self.bgTaskId = id
      self.lock.unlock()
    }

    let task = Task.detached(priority: .utility) { [weak self] in
      guard let self else { return }
      var index = 0
      while !Task.isCancelled {
        let prompt = effectivePrompts[index % effectivePrompts.count]
        index += 1

        let appState = await Self.currentAppStateString()
        let start = Date()
        let entry: BackgroundJobEntry
        do {
          let reply = try await runPrompt(prompt)
          let ms = Int(Date().timeIntervalSince(start) * 1000)
          entry = BackgroundJobEntry(
            jobNumber: self.nextJobNumber(),
            appState: appState,
            backend: backendLabel,
            prompt: prompt,
            output: reply.trimmingCharacters(in: .whitespacesAndNewlines),
            durationMs: ms,
            error: nil,
            timestampMs: Date().timeIntervalSince1970 * 1000
          )
        } catch {
          let ms = Int(Date().timeIntervalSince(start) * 1000)
          entry = BackgroundJobEntry(
            jobNumber: self.nextJobNumber(),
            appState: appState,
            backend: backendLabel,
            prompt: prompt,
            output: "",
            durationMs: ms,
            error: error.localizedDescription,
            timestampMs: Date().timeIntervalSince1970 * 1000
          )
        }

        self.appendEntry(entry)
        onJob(entry)

        if Task.isCancelled { break }
        try? await Task.sleep(nanoseconds: sleepNs)
      }
      self.endBackgroundTaskIfNeeded()
    }

    lock.lock()
    self.loopTask = task
    lock.unlock()
  }

  func stopLoop() {
    lock.lock()
    let task = loopTask
    loopTask = nil
    lock.unlock()

    task?.cancel()
    endBackgroundTaskIfNeeded()
  }

  private func endBackgroundTaskIfNeeded() {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.lock.lock()
      let id = self.bgTaskId
      self.bgTaskId = .invalid
      self.lock.unlock()
      if id != .invalid {
        UIApplication.shared.endBackgroundTask(id)
      }
    }
  }

  private func nextJobNumber() -> Int {
    lock.lock()
    defer { lock.unlock() }
    return (entries.first?.jobNumber ?? 0) + 1
  }

  private func appendEntry(_ entry: BackgroundJobEntry) {
    lock.lock()
    entries.insert(entry, at: 0)
    if entries.count > 100 {
      entries.removeLast(entries.count - 100)
    }
    let snapshot = entries
    lock.unlock()

    if let data = try? JSONEncoder().encode(snapshot) {
      let dir = logFileURL.deletingLastPathComponent()
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try? data.write(to: logFileURL, options: .atomic)
    }
  }

  private static func loadPersistedEntries(from url: URL) -> [BackgroundJobEntry] {
    guard let data = try? Data(contentsOf: url),
      let decoded = try? JSONDecoder().decode([BackgroundJobEntry].self, from: data)
    else {
      return []
    }
    return decoded
  }

  @MainActor
  private static func currentAppStateString() -> String {
    switch UIApplication.shared.applicationState {
    case .active:
      return "foreground"
    case .inactive:
      return "inactive"
    case .background:
      return "background"
    @unknown default:
      return "unknown"
    }
  }
}
