import ExpoModulesCore
import Foundation
import LiteRTLM

struct LoadModelOptions: Record {
  /// Absolute file path OR a managed filename downloaded via `downloadModel()`.
  @Field var modelPath: String = ""
  @Field var backend: String?
  @Field var visionBackend: String?
  @Field var audioBackend: String?
  @Field var maxNumTokens: Int?
  @Field var cacheDir: String?
}

struct AttachmentRecord: Record {
  @Field var type: String = "image"
  @Field var path: String = ""
}

struct SendMessageOptions: Record {
  @Field var attachments: [AttachmentRecord]?
  @Field var maxOutputTokens: Int?
}

struct LoadEmbeddingOptions: Record {
  /// Absolute file path OR a managed filename downloaded via `downloadModel()`.
  @Field var modelPath: String = ""
  @Field var backend: String?
  @Field var visionBackend: String?
  @Field var audioBackend: String?
  @Field var cacheDir: String?
}

struct EmbeddingInputRecord: Record {
  @Field var type: String = "text"
  @Field var text: String?
  @Field var path: String?
}

struct BackgroundLoopOptions: Record {
  @Field var intervalSeconds: Double = 1.5
  @Field var prompts: [String]?
}

struct ScheduleBackgroundTaskOptions: Record {
  @Field var requiresExternalPower: Bool = false
}

struct ContinuedBackgroundTaskOptions: Record {
  @Field var title: String = "LiteRT-LM Background Jobs"
  @Field var subtitle: String = "Processing text prompts on-device"
  @Field var prompts: [String]?
  @Field var requestGPU: Bool = true
}

private actor LiteRTState {
  let modelStore = LiteRTModelStore()
  lazy var backgroundRunner = LiteRTBackgroundRunner(modelsDirectory: modelStore.modelsDirectoryURL)

  var engine: Engine?
  var conversation: Conversation?
  var loadedModelPath: String?
  var loadedBackendLabel: String = "default"

  var embeddingEngine: EmbeddingEngine?
  var loadedEmbeddingPath: String?

  func loadModel(_ options: LoadModelOptions) async throws -> [String: Any] {
    unloadModel()
    try modelStore.ensureDirectories()

    let backend = parseBackend(options.backend)
    if backend == .npu, let reason = Self.npuUnavailableReason() {
      throw NpuUnavailableException(reason)
    }

    let resolvedPath = try modelStore.resolveModelPath(options.modelPath)
    let resolvedCacheDir = options.cacheDir ?? modelStore.cacheDirectoryURL.path

    let start = Date()
    let config = try EngineConfig(
      modelPath: resolvedPath,
      backend: backend,
      visionBackend: parseBackend(options.visionBackend),
      audioBackend: parseBackend(options.audioBackend),
      maxNumTokens: options.maxNumTokens,
      cacheDir: resolvedCacheDir
    )

    let newEngine = Engine(engineConfig: config)
    try await newEngine.initialize()
    let newConversation = try await newEngine.createConversation()

    self.engine = newEngine
    self.conversation = newConversation
    self.loadedModelPath = resolvedPath
    self.loadedBackendLabel = options.backend ?? "default"

    let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
    return [
      "modelPath": resolvedPath,
      "loadTimeMs": elapsedMs,
    ]
  }

  func unloadModel() {
    conversation?.close()
    conversation = nil
    engine = nil
    loadedModelPath = nil
  }

  func resetConversation() async throws {
    guard let engine else {
      throw ModelNotLoadedException()
    }
    conversation?.close()
    conversation = try await engine.createConversation()
  }

  func cancelGeneration() throws {
    try conversation?.cancel()
  }

  func sendMessage(
    prompt: String,
    options: SendMessageOptions?,
    onToken: @escaping @Sendable ([String: Any]) -> Void
  ) async throws -> [String: Any] {
    guard let conversation else {
      throw ModelNotLoadedException()
    }

    var parts: [Content] = []
    if let attachments = options?.attachments {
      for att in attachments {
        let resolvedPath = normalizeLocalPath(att.path)
        switch att.type.lowercased() {
        case "audio":
          parts.append(.audioFile(resolvedPath))
        default:
          parts.append(.imageFile(resolvedPath))
        }
      }
    }
    parts.append(.text(prompt))

    let message = Message(contents: parts, role: .user)
    let start = Date()
    var accumulated = ""
    var finalFinishReason: String?

    let stream = conversation.sendMessageStream(
      message,
      maxOutputTokens: options?.maxOutputTokens
    )

    for try await chunk in stream {
      let chunkText = extractText(from: chunk)
      if !chunkText.isEmpty {
        accumulated.append(chunkText)
        onToken([
          "text": chunkText,
          "isFinal": false,
        ])
      }
      if let reason = chunk.finishReason {
        finalFinishReason = reason
      }
    }

    let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
    onToken([
      "text": "",
      "isFinal": true,
      "finishReason": finalFinishReason ?? "stop",
    ])

    return [
      "text": accumulated,
      "finishReason": finalFinishReason ?? "stop",
      "durationMs": elapsedMs,
    ]
  }

  func loadEmbeddingModel(_ options: LoadEmbeddingOptions) async throws -> [String: Any] {
    await unloadEmbeddingModel()
    try modelStore.ensureDirectories()

    let backend = parseBackend(options.backend)
    if backend == .npu, let reason = Self.npuUnavailableReason() {
      throw NpuUnavailableException(reason)
    }

    let resolvedPath = try modelStore.resolveModelPath(options.modelPath)
    let resolvedCacheDir = options.cacheDir ?? modelStore.cacheDirectoryURL.path

    let start = Date()
    let config = EmbeddingEngineConfig(
      modelPath: resolvedPath,
      backend: backend,
      visionBackend: parseBackend(options.visionBackend),
      audioBackend: parseBackend(options.audioBackend),
      cacheDir: resolvedCacheDir
    )

    let newEngine = EmbeddingEngine(config: config)
    try await newEngine.initialize()

    self.embeddingEngine = newEngine
    self.loadedEmbeddingPath = resolvedPath

    let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
    return [
      "modelPath": resolvedPath,
      "loadTimeMs": elapsedMs,
    ]
  }

  func unloadEmbeddingModel() async {
    await embeddingEngine?.close()
    embeddingEngine = nil
    loadedEmbeddingPath = nil
  }

  func computeEmbedding(_ inputs: [EmbeddingInputRecord]) async throws -> [String: Any] {
    guard let embeddingEngine else {
      throw EmbeddingModelNotLoadedException()
    }

    var contents: [Content] = []
    for item in inputs {
      switch item.type.lowercased() {
      case "image":
        if let path = item.path { contents.append(.imageFile(normalizeLocalPath(path))) }
      case "audio":
        if let path = item.path { contents.append(.audioFile(normalizeLocalPath(path))) }
      default:
        if let text = item.text { contents.append(.text(text)) }
      }
    }

    let start = Date()
    let response = try await embeddingEngine.computeEmbedding(contents: contents)
    let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
    let values = response.embedding.map { Double($0) }

    return [
      "embedding": values,
      "dimensions": values.count,
      "durationMs": elapsedMs,
    ]
  }

  func runSingleBackgroundPrompt(_ prompt: String) async throws -> String {
    guard let engine else {
      throw ModelNotLoadedException()
    }
    let conv = try await engine.createConversation()
    defer { conv.close() }
    let message = Message(contents: [.text(prompt)], role: .user)
    let reply = try await conv.sendMessage(message)
    return extractText(from: reply)
  }

  func shutdownAll() async {
    // Keep checkpoint active on OS termination so the app can auto-resume on reopen.
    backgroundRunner.stopLoop(markInactive: false)
    modelStore.cancelAllDownloads()
    unloadModel()
    await unloadEmbeddingModel()
  }

  private func normalizeLocalPath(_ raw: String) -> String {
    if raw.hasPrefix("file://"), let url = URL(string: raw) {
      return url.path
    }
    return raw
  }

  private func parseBackend(_ name: String?) -> Backend? {
    guard let name = name?.lowercased() else { return nil }
    switch name {
    case "cpu":
      return .cpu()
    case "gpu":
      return .gpu
    case "npu":
      return .npu
    default:
      return nil
    }
  }

  static func npuUnavailableReason() -> String? {
    #if targetEnvironment(simulator)
      return "Apple Core AI (NPU/ANE) is not available in the iOS Simulator (CLiteRTLM only enables CPU and GPU on Simulator). Use a GPU/CPU model like Gemma 4 E2B (Metal GPU) in the Simulator, or run on a physical iOS 27+ device for ANE."
    #else
      let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
      if major < 27 {
        return "Apple Core AI (NPU/ANE) requires iOS 27.0 or newer (current device is iOS \(major)). Use a Metal GPU model instead."
      }
      return nil
    #endif
  }

  static func capabilitiesDictionary() -> [String: Any] {
    #if targetEnvironment(simulator)
      let isSimulator = true
    #else
      let isSimulator = false
    #endif
    let reason = npuUnavailableReason()
    let npuSupported = reason == nil
    var dict: [String: Any] = [
      "isSimulator": isSimulator,
      "npuSupported": npuSupported,
      "supportedBackends": npuSupported ? ["cpu", "gpu", "npu"] : ["cpu", "gpu"],
    ]
    if let reason {
      dict["npuUnavailableReason"] = reason
    }
    return dict
  }

  private func extractText(from message: Message) -> String {
    var result = ""
    for content in message.contents {
      if case .text(let s) = content {
        result.append(s)
      }
    }
    return result
  }
}

public class ExpoLiteRTLMModule: Module {
  private let state = LiteRTState()

  public func definition() -> ModuleDefinition {
    Name("ExpoLiteRTLM")

    Events("onToken", "onDownloadProgress", "onBackgroundJob")

    Function("getCapabilities") { () -> [String: Any] in
      LiteRTState.capabilitiesDictionary()
    }

    OnCreate {
      let state = self.state
      Task {
        let runner = await state.backgroundRunner
        runner.registerBGTaskIfNeeded { task in
          let work = Task {
            do {
              _ = try await state.runSingleBackgroundPrompt(
                LiteRTBackgroundRunner.defaultPrompts[0]
              )
              task.setTaskCompleted(success: true)
            } catch {
              task.setTaskCompleted(success: false)
            }
          }
          task.expirationHandler = {
            work.cancel()
          }
        }
      }
    }

    OnDestroy {
      let state = self.state
      Task {
        await state.shutdownAll()
      }
    }

    // MARK: - Native Model Download & Storage

    AsyncFunction("downloadModel") { (url: String, filename: String) async throws -> [String: Any] in
      let info = try await self.state.modelStore.downloadModel(
        from: url,
        filename: filename
      ) { [weak self] payload in
        self?.sendEvent("onDownloadProgress", payload.dictionary)
      }
      return info.dictionary
    }

    AsyncFunction("cancelDownload") { (filename: String) in
      self.state.modelStore.cancelDownload(filename: filename)
    }

    AsyncFunction("deleteModel") { (filename: String) async throws in
      let targetPath = self.state.modelStore.modelURL(forFilename: filename).path
      if await self.state.loadedModelPath == targetPath {
        await self.state.unloadModel()
      }
      if await self.state.loadedEmbeddingPath == targetPath {
        await self.state.unloadEmbeddingModel()
      }
      try self.state.modelStore.deleteModel(filename: filename)
    }

    AsyncFunction("listDownloadedModels") { () -> [[String: Any]] in
      self.state.modelStore.listDownloadedModels().map { $0.dictionary }
    }

    // MARK: - LLM Engine & Streaming Conversation

    AsyncFunction("loadModel") { (options: LoadModelOptions) async throws -> [String: Any] in
      try await self.state.loadModel(options)
    }

    AsyncFunction("unloadModel") { () async in
      await self.state.unloadModel()
    }

    AsyncFunction("resetConversation") { () async throws in
      try await self.state.resetConversation()
    }

    AsyncFunction("cancelGeneration") { () async throws in
      try await self.state.cancelGeneration()
    }

    AsyncFunction("sendMessage") { (prompt: String, options: SendMessageOptions?) async throws -> [String: Any] in
      try await self.state.sendMessage(prompt: prompt, options: options) { [weak self] payload in
        self?.sendEvent("onToken", payload)
      }
    }

    // MARK: - Background Text-Job Loop (iOS Background Test + Checkpoint Auto-Resume)

    AsyncFunction("startBackgroundLoop") { (options: BackgroundLoopOptions?) async throws in
      guard let modelPath = await self.state.loadedModelPath else {
        throw ModelNotLoadedException()
      }
      let runner = await self.state.backgroundRunner
      let backendLabel = await self.state.loadedBackendLabel
      let interval = options?.intervalSeconds ?? 1.5
      let prompts = options?.prompts ?? []

      runner.startLoop(
        modelPath: modelPath,
        intervalSeconds: interval,
        backendLabel: backendLabel,
        prompts: prompts,
        runPrompt: { [state = self.state] prompt in
          try await state.runSingleBackgroundPrompt(prompt)
        },
        onJob: { [weak self] entry in
          self?.sendEvent("onBackgroundJob", entry.dictionary)
        }
      )
    }

    AsyncFunction("stopBackgroundLoop") { () async in
      let runner = await self.state.backgroundRunner
      runner.stopLoop(markInactive: true)
    }

    AsyncFunction("getBackgroundLoopLog") { () async -> [[String: Any]] in
      let runner = await self.state.backgroundRunner
      return runner.getEntries().map { $0.dictionary }
    }

    AsyncFunction("clearBackgroundLoopLog") { () async in
      let runner = await self.state.backgroundRunner
      runner.clearEntries()
    }

    AsyncFunction("getBackgroundCheckpoint") { () async -> [String: Any]? in
      let runner = await self.state.backgroundRunner
      return runner.getCheckpoint()?.dictionary
    }

    AsyncFunction("resumeBackgroundLoopIfNeeded") { () async throws -> [String: Any] in
      let runner = await self.state.backgroundRunner
      guard let cp = runner.getCheckpoint(), cp.active else {
        return ["resumed": false]
      }
      if runner.isRunning {
        return ["resumed": true, "checkpoint": cp.dictionary]
      }

      // Reload the checkpointed model if iOS terminated the process in the background
      if await self.state.loadedModelPath != cp.modelPath {
        var opts = LoadModelOptions()
        opts.modelPath = cp.modelPath
        opts.backend = cp.backend == "default" ? nil : cp.backend
        _ = try await self.state.loadModel(opts)
      }

      runner.startLoop(
        modelPath: cp.modelPath,
        intervalSeconds: cp.intervalSeconds,
        backendLabel: cp.backend,
        prompts: cp.prompts,
        startIndex: cp.nextIndex,
        runPrompt: { [state = self.state] prompt in
          try await state.runSingleBackgroundPrompt(prompt)
        },
        onJob: { [weak self] entry in
          self?.sendEvent("onBackgroundJob", entry.dictionary)
        }
      )
      return ["resumed": true, "checkpoint": cp.dictionary]
    }

    AsyncFunction("scheduleBackgroundTask") { (options: ScheduleBackgroundTaskOptions?) async throws in
      let runner = await self.state.backgroundRunner
      try runner.scheduleBGProcessingTask(
        requiresExternalPower: options?.requiresExternalPower ?? false
      )
    }

    AsyncFunction("startContinuedBackgroundTask") { (options: ContinuedBackgroundTaskOptions?) async throws -> [String: Any] in
      guard await self.state.engine != nil else {
        throw ModelNotLoadedException()
      }
      if #available(iOS 26.0, *) {
        let runner = await self.state.backgroundRunner
        let backendLabel = await self.state.loadedBackendLabel
        let taskID = try runner.startContinuedProcessingTask(
          title: options?.title ?? "LiteRT-LM Background Jobs",
          subtitle: options?.subtitle ?? "Processing text prompts on-device",
          prompts: options?.prompts ?? [],
          backendLabel: backendLabel,
          requestGPU: options?.requestGPU ?? true,
          runPrompt: { [state = self.state] prompt in
            try await state.runSingleBackgroundPrompt(prompt)
          },
          onJob: { [weak self] entry in
            self?.sendEvent("onBackgroundJob", entry.dictionary)
          }
        )
        return ["taskIdentifier": taskID, "supported": true]
      } else {
        return ["supported": false]
      }
    }

    // MARK: - Embedding Engine

    AsyncFunction("loadEmbeddingModel") { (options: LoadEmbeddingOptions) async throws -> [String: Any] in
      try await self.state.loadEmbeddingModel(options)
    }

    AsyncFunction("unloadEmbeddingModel") { () async in
      await self.state.unloadEmbeddingModel()
    }

    AsyncFunction("computeEmbedding") { (inputs: [EmbeddingInputRecord]) async throws -> [String: Any] in
      try await self.state.computeEmbedding(inputs)
    }
  }
}
