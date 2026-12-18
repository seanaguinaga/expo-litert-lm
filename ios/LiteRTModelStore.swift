import Foundation

internal struct DownloadedModelInfo: Sendable {
  let filename: String
  let path: String
  let sizeBytes: Int64

  var dictionary: [String: Any] {
    [
      "filename": filename,
      "path": path,
      "sizeBytes": sizeBytes,
    ]
  }
}

internal struct DownloadProgressPayload: Sendable {
  let filename: String
  let bytesWritten: Int64
  let totalBytes: Int64
  let progress: Double
  let bytesPerSecond: Double

  var dictionary: [String: Any] {
    [
      "filename": filename,
      "bytesWritten": bytesWritten,
      "totalBytes": totalBytes,
      "progress": progress,
      "bytesPerSecond": bytesPerSecond,
    ]
  }
}

private final class ModelDownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  private let lock = NSLock()
  private let filename: String
  private let destinationURL: URL
  private let onProgress: @Sendable (DownloadProgressPayload) -> Void
  private var continuation: CheckedContinuation<DownloadedModelInfo, Error>?
  private var startTime = Date()
  private var lastReportTime = Date.distantPast

  init(
    filename: String,
    destinationURL: URL,
    onProgress: @escaping @Sendable (DownloadProgressPayload) -> Void
  ) {
    self.filename = filename
    self.destinationURL = destinationURL
    self.onProgress = onProgress
    super.init()
  }

  func setContinuation(_ continuation: CheckedContinuation<DownloadedModelInfo, Error>) {
    lock.lock()
    self.continuation = continuation
    self.startTime = Date()
    lock.unlock()
  }

  private func finish(_ result: Result<DownloadedModelInfo, Error>) {
    lock.lock()
    let cont = continuation
    continuation = nil
    lock.unlock()
    cont?.resume(with: result)
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    let now = Date()
    lock.lock()
    let shouldEmit =
      now.timeIntervalSince(lastReportTime) >= 0.2
      || (totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite)
    if shouldEmit {
      lastReportTime = now
    }
    let elapsed = max(0.05, now.timeIntervalSince(startTime))
    lock.unlock()

    guard shouldEmit else { return }
    let fraction =
      totalBytesExpectedToWrite > 0
      ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
      : 0.0
    let speed = Double(totalBytesWritten) / elapsed
    onProgress(
      DownloadProgressPayload(
        filename: filename,
        bytesWritten: totalBytesWritten,
        totalBytes: totalBytesExpectedToWrite,
        progress: fraction,
        bytesPerSecond: speed
      )
    )
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
      finish(.failure(DownloadFailedException("HTTP \(http.statusCode) for \(filename)")))
      return
    }

    do {
      let fm = FileManager.default
      let parent = destinationURL.deletingLastPathComponent()
      try fm.createDirectory(at: parent, withIntermediateDirectories: true)

      if fm.fileExists(atPath: destinationURL.path) {
        try fm.removeItem(at: destinationURL)
      }
      try fm.moveItem(at: location, to: destinationURL)

      // Exclude large model weights from iCloud backup per Apple App Store guidelines.
      var resourceValues = URLResourceValues()
      resourceValues.isExcludedFromBackup = true
      var mutableURL = destinationURL
      try? mutableURL.setResourceValues(resourceValues)

      let attrs = try fm.attributesOfItem(atPath: destinationURL.path)
      let size = (attrs[.size] as? Int64) ?? 0
      finish(
        .success(
          DownloadedModelInfo(
            filename: filename,
            path: destinationURL.path,
            sizeBytes: size
          )
        )
      )
    } catch {
      finish(.failure(DownloadFailedException(error.localizedDescription)))
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error {
      finish(.failure(DownloadFailedException(error.localizedDescription)))
    }
  }
}

/// Manages local `.litertlm` model storage, iCloud backup exclusion, and native `URLSession` downloads.
internal final class LiteRTModelStore: @unchecked Sendable {
  private let lock = NSLock()
  private var activeSessions: [String: (task: URLSessionDownloadTask, session: URLSession)] = [:]

  var modelsDirectoryURL: URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("LiteRTLM/models", isDirectory: true)
  }

  var cacheDirectoryURL: URL {
    let base =
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("LiteRTLM", isDirectory: true)
  }

  func ensureDirectories() throws {
    let fm = FileManager.default
    try fm.createDirectory(at: modelsDirectoryURL, withIntermediateDirectories: true)
    try fm.createDirectory(at: cacheDirectoryURL, withIntermediateDirectories: true)

    var vals = URLResourceValues()
    vals.isExcludedFromBackup = true
    var dir = modelsDirectoryURL
    try? dir.setResourceValues(vals)
  }

  func sanitizeFilename(_ raw: String) -> String {
    let base = URL(fileURLWithPath: raw).lastPathComponent
    return base.isEmpty ? "model.litertlm" : base
  }

  func modelURL(forFilename filename: String) -> URL {
    modelsDirectoryURL.appendingPathComponent(sanitizeFilename(filename))
  }

  /// Accepts either an absolute path (with or without `file://`) or a managed filename.
  func resolveModelPath(_ pathOrFilename: String) throws -> String {
    let cleaned: String
    if pathOrFilename.hasPrefix("file://"), let url = URL(string: pathOrFilename) {
      cleaned = url.path
    } else if pathOrFilename.hasPrefix("/") {
      cleaned = pathOrFilename
    } else {
      cleaned = modelURL(forFilename: pathOrFilename).path
    }

    guard FileManager.default.fileExists(atPath: cleaned) else {
      throw ModelFileNotFoundException(cleaned)
    }
    return cleaned
  }

  func listDownloadedModels() -> [DownloadedModelInfo] {
    let fm = FileManager.default
    guard
      let urls = try? fm.contentsOfDirectory(
        at: modelsDirectoryURL,
        includingPropertiesForKeys: [.fileSizeKey],
        options: [.skipsHiddenFiles]
      )
    else {
      return []
    }

    return urls.compactMap { url in
      guard url.pathExtension.lowercased() == "litertlm" else { return nil }
      let vals = try? url.resourceValues(forKeys: [.fileSizeKey])
      let size = Int64(vals?.fileSize ?? 0)
      guard size > 0 else { return nil }
      return DownloadedModelInfo(filename: url.lastPathComponent, path: url.path, sizeBytes: size)
    }
    .sorted { $0.filename < $1.filename }
  }

  func deleteModel(filename: String) throws {
    cancelDownload(filename: filename)
    let url = modelURL(forFilename: filename)
    if FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
  }

  func cancelDownload(filename: String) {
    let safe = sanitizeFilename(filename)
    lock.lock()
    let entry = activeSessions.removeValue(forKey: safe)
    lock.unlock()

    entry?.task.cancel()
    entry?.session.invalidateAndCancel()
  }

  func cancelAllDownloads() {
    lock.lock()
    let entries = activeSessions
    activeSessions.removeAll()
    lock.unlock()

    for (_, entry) in entries {
      entry.task.cancel()
      entry.session.invalidateAndCancel()
    }
  }

  func downloadModel(
    from urlString: String,
    filename: String,
    onProgress: @escaping @Sendable (DownloadProgressPayload) -> Void
  ) async throws -> DownloadedModelInfo {
    guard let remoteURL = URL(string: urlString), remoteURL.scheme == "https" || remoteURL.scheme == "http" else {
      throw InvalidModelURLException(urlString)
    }

    try ensureDirectories()
    let safeName = sanitizeFilename(filename)
    let destURL = modelURL(forFilename: safeName)

    // Cancel any previous download for the same filename
    cancelDownload(filename: safeName)

    let delegate = ModelDownloadSessionDelegate(
      filename: safeName,
      destinationURL: destURL,
      onProgress: onProgress
    )
    let config = URLSessionConfiguration.default
    config.timeoutIntervalForRequest = 60
    config.timeoutIntervalForResource = 60 * 60 * 2
    let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    let task = session.downloadTask(with: remoteURL)

    lock.lock()
    activeSessions[safeName] = (task, session)
    lock.unlock()

    defer {
      lock.lock()
      activeSessions.removeValue(forKey: safeName)
      lock.unlock()
      session.finishTasksAndInvalidate()
    }

    return try await withCheckedThrowingContinuation { continuation in
      delegate.setContinuation(continuation)
      task.resume()
    }
  }
}
