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

internal struct BackgroundCheckpoint: Codable, Sendable {
  var active: Bool
  var modelPath: String
  var backend: String
  var intervalSeconds: Double
  var prompts: [String]
  var nextIndex: Int
  var completedCount: Int
  var updatedAtMs: Double

  var dictionary: [String: Any] {
    [
      "active": active,
      "modelPath": modelPath,
      "backend": backend,
      "intervalSeconds": intervalSeconds,
      "prompts": prompts,
      "nextIndex": nextIndex,
      "completedCount": completedCount,
      "updatedAtMs": updatedAtMs,
    ]
  }
}

/// Manages real iOS background text-job execution with disk checkpointing (auto-resume on reopen),
/// `UIApplication.beginBackgroundTask`, `BGProcessingTask`, and iOS 26+ `BGContinuedProcessingTask`.
internal final class LiteRTBackgroundRunner: @unchecked Sendable {
  static let taskIdentifier = "com.litertlm.bg-text-loop"

  static var continuedTaskPrefix: String {
    let bundleID = Bundle.main.bundleIdentifier ?? "com.litertlm.app"
    return "\(bundleID).litertlm.continued"
  }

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
  private var checkpoint: BackgroundCheckpoint?

  private let logFileURL: URL
  private let checkpointFileURL: URL

  init(modelsDirectory: URL) {
    let root = modelsDirectory.deletingLastPathComponent()
    self.logFileURL = root.appendingPathComponent("bg-loop-log.json")
    self.checkpointFileURL = root.appendingPathComponent("bg-checkpoint.json")
    self.entries = Self.loadJSON([BackgroundJobEntry].self, from: logFileURL) ?? []
    self.checkpoint = Self.loadJSON(BackgroundCheckpoint.self, from: checkpointFileURL)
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

  func getCheckpoint() -> BackgroundCheckpoint? {
    lock.lock()
    defer { lock.unlock() }
    return checkpoint
  }

  func clearEntries() {
    lock.lock()
    entries.removeAll()
    lock.unlock()
    try? FileManager.default.removeItem(at: logFileURL)
  }

  func clearCheckpoint() {
    lock.lock()
    checkpoint = nil
    lock.unlock()
    try? FileManager.default.removeItem(at: checkpointFileURL)
  }

  private func saveCheckpoint(_ cp: BackgroundCheckpoint) {
    lock.lock()
    checkpoint = cp
    lock.unlock()
    if let data = try? JSONEncoder().encode(cp) {
      let dir = checkpointFileURL.deletingLastPathComponent()
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try? data.write(to: checkpointFileURL, options: .atomic)
    }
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

  /// Submits an iOS 26+ `BGContinuedProcessingTask` (with Live Activity progress & optional GPU access).
  @available(iOS 26.0, *)
  func startContinuedProcessingTask(
    title: String,
    subtitle: String,
    prompts: [String],
    backendLabel: String,
    requestGPU: Bool,
    runPrompt: @escaping @Sendable (String) async throws -> String,
    onJob: @escaping @Sendable (BackgroundJobEntry) -> Void
  ) throws -> String {
    let effectivePrompts = prompts.isEmpty ? Self.defaultPrompts : prompts
    let taskID = "\(Self.continuedTaskPrefix).\(UUID().uuidString.prefix(8))"

    BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { [weak self] task in
      guard let self, let continuedTask = task as? BGContinuedProcessingTask else {
        task.setTaskCompleted(success: false)
        return
      }

      continuedTask.progress.totalUnitCount = Int64(effectivePrompts.count)
      continuedTask.progress.completedUnitCount = 0

      let work = Task.detached(priority: .utility) {
        var succeededAll = true
        for (idx, prompt) in effectivePrompts.enumerated() {
          if Task.isCancelled {
            succeededAll = false
            break
          }
          let appState = await Self.currentAppStateString()
          let start = Date()
          let entry: BackgroundJobEntry
          do {
            let reply = try await runPrompt(prompt)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            entry = BackgroundJobEntry(
              jobNumber: self.nextJobNumber(),
              appState: appState,
              backend: "\(backendLabel) (continued)",
              prompt: prompt,
              output: reply.trimmingCharacters(in: .whitespacesAndNewlines),
              durationMs: ms,
              error: nil,
              timestampMs: Date().timeIntervalSince1970 * 1000
            )
          } catch {
            succeededAll = false
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            entry = BackgroundJobEntry(
              jobNumber: self.nextJobNumber(),
              appState: appState,
              backend: "\(backendLabel) (continued)",
              prompt: prompt,
              output: "",
              durationMs: ms,
              error: error.localizedDescription,
              timestampMs: Date().timeIntervalSince1970 * 1000
            )
          }
          self.appendEntry(entry)
          onJob(entry)
          continuedTask.progress.completedUnitCount = Int64(idx + 1)
        }
        continuedTask.setTaskCompleted(success: succeededAll)
      }

      continuedTask.expirationHandler = {
        work.cancel()
      }
    }

    let request = BGContinuedProcessingTaskRequest(
      identifier: taskID,
      title: title,
      subtitle: subtitle
    )
    if requestGPU && BGTaskScheduler.supportedResources.contains(.gpu) {
      request.requiredResources = .gpu
    }
    try BGTaskScheduler.shared.submit(request)
    return taskID
  }

  func startLoop(
    modelPath: String,
    intervalSeconds: Double,
    backendLabel: String,
    prompts: [String],
    startIndex: Int = 0,
    runPrompt: @escaping @Sendable (String) async throws -> String,
    onJob: @escaping @Sendable (BackgroundJobEntry) -> Void
  ) {
    stopLoop(markInactive: false)

    let effectivePrompts = prompts.isEmpty ? Self.defaultPrompts : prompts
    let sleepNs = UInt64(max(0.2, intervalSeconds) * 1_000_000_000)

    let initialCP = BackgroundCheckpoint(
      active: true,
      modelPath: modelPath,
      backend: backendLabel,
      intervalSeconds: intervalSeconds,
      prompts: effectivePrompts,
      nextIndex: startIndex,
      completedCount: getCheckpoint()?.completedCount ?? 0,
      updatedAtMs: Date().timeIntervalSince1970 * 1000
    )
    saveCheckpoint(initialCP)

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
      var index = startIndex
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
        self.saveCheckpoint(
          BackgroundCheckpoint(
            active: true,
            modelPath: modelPath,
            backend: backendLabel,
            intervalSeconds: intervalSeconds,
            prompts: effectivePrompts,
            nextIndex: index,
            completedCount: (self.getCheckpoint()?.completedCount ?? 0) + 1,
            updatedAtMs: Date().timeIntervalSince1970 * 1000
          )
        )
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

  func stopLoop(markInactive: Bool = true) {
    lock.lock()
    let task = loopTask
    loopTask = nil
    lock.unlock()

    task?.cancel()
    endBackgroundTaskIfNeeded()

    if markInactive, var cp = getCheckpoint() {
      cp.active = false
      cp.updatedAtMs = Date().timeIntervalSince1970 * 1000
      saveCheckpoint(cp)
    }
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

  private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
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
