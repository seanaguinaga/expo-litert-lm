import ExpoModulesCore

internal final class ModelNotLoadedException: Exception {
  override var reason: String {
    "No LLM model is currently loaded. Call loadModel() first."
  }
}

internal final class EmbeddingModelNotLoadedException: Exception {
  override var reason: String {
    "No embedding model is currently loaded. Call loadEmbeddingModel() first."
  }
}

internal final class ModelFileNotFoundException: GenericException<String> {
  override var reason: String {
    "Model file not found at path: \(param)"
  }
}

internal final class InvalidModelURLException: GenericException<String> {
  override var reason: String {
    "Invalid model download URL: \(param)"
  }
}

internal final class DownloadFailedException: GenericException<String> {
  override var reason: String {
    "Model download failed: \(param)"
  }
}

internal final class NpuUnavailableException: GenericException<String> {
  override var reason: String {
    param
  }
}
