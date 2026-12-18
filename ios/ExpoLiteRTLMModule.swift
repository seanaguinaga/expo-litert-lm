import ExpoModulesCore
import Foundation
import LiteRTLM

struct LoadModelOptions: Record {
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

private actor LiteRTState {
  var engine: Engine?
  var conversation: Conversation?
  var loadedModelPath: String?

  var embeddingEngine: EmbeddingEngine?
  var loadedEmbeddingPath: String?

  func loadModel(_ options: LoadModelOptions) async throws -> [String: Any] {
    unloadModel()

    let start = Date()
    let config = EngineConfig(
      modelPath: options.modelPath,
      backend: parseBackend(options.backend),
      visionBackend: parseBackend(options.visionBackend),
      audioBackend: parseBackend(options.audioBackend),
      maxNumTokens: options.maxNumTokens,
      cacheDir: options.cacheDir
    )

    let newEngine = Engine(engineConfig: config)
    try await newEngine.initialize()
    let newConversation = try await newEngine.createConversation()

    self.engine = newEngine
    self.conversation = newConversation
    self.loadedModelPath = options.modelPath

    let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
    return [
      "modelPath": options.modelPath,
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
      throw NSError(
        domain: "ExpoLiteRTLM",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "No model is currently loaded."]
      )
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
      throw NSError(
        domain: "ExpoLiteRTLM",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "No model is currently loaded. Call loadModel() first."]
      )
    }

    var parts: [Content] = []
    if let attachments = options?.attachments {
      for att in attachments {
        switch att.type.lowercased() {
        case "audio":
          parts.append(.audioFile(att.path))
        default:
          parts.append(.imageFile(att.path))
        }
      }
    }
    parts.append(.text(prompt))

    let message = Message(role: .user, contents: Contents(parts))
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

    let start = Date()
    let config = EmbeddingEngineConfig(
      modelPath: options.modelPath,
      backend: parseBackend(options.backend),
      visionBackend: parseBackend(options.visionBackend),
      audioBackend: parseBackend(options.audioBackend),
      cacheDir: options.cacheDir
    )

    let newEngine = EmbeddingEngine(config: config)
    try await newEngine.initialize()

    self.embeddingEngine = newEngine
    self.loadedEmbeddingPath = options.modelPath

    let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
    return [
      "modelPath": options.modelPath,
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
      throw NSError(
        domain: "ExpoLiteRTLM",
        code: 2,
        userInfo: [NSLocalizedDescriptionKey: "No embedding model loaded. Call loadEmbeddingModel() first."]
      )
    }

    var contents: [Content] = []
    for item in inputs {
      switch item.type.lowercased() {
      case "image":
        if let path = item.path { contents.append(.imageFile(path)) }
      case "audio":
        if let path = item.path { contents.append(.audioFile(path)) }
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

  private func parseBackend(_ name: String?) -> Backend? {
    guard let name = name?.lowercased() else { return nil }
    switch name {
    case "cpu":
      return .cpu()
    case "gpu":
      return .gpu
    case "npu":
      // LiteRTLM v0.21.0 Swift Backend currently exposes .cpu and .gpu;
      // returning nil lets the runtime pick the model's compiled default backend
      // until Apple Core AI .npu is exposed in the Swift enum.
      return nil
    default:
      return nil
    }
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

    Events("onToken")

    AsyncFunction("loadModel") { (options: LoadModelOptions) async throws -> [String: Any] in
      return try await self.state.loadModel(options)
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
      return try await self.state.sendMessage(prompt: prompt, options: options) { [weak self] payload in
        self?.sendEvent("onToken", payload)
      }
    }

    AsyncFunction("loadEmbeddingModel") { (options: LoadEmbeddingOptions) async throws -> [String: Any] in
      return try await self.state.loadEmbeddingModel(options)
    }

    AsyncFunction("unloadEmbeddingModel") { () async in
      await self.state.unloadEmbeddingModel()
    }

    AsyncFunction("computeEmbedding") { (inputs: [EmbeddingInputRecord]) async throws -> [String: Any] in
      return try await self.state.computeEmbedding(inputs)
    }
  }
}
