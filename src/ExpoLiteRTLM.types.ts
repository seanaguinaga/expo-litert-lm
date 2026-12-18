export type LiteRTBackend = 'cpu' | 'gpu' | 'npu';

export type LiteRTCapabilities = {
  isSimulator: boolean;
  npuSupported: boolean;
  supportedBackends: LiteRTBackend[];
  npuUnavailableReason?: string;
};

export type DownloadedModelInfo = {
  filename: string;
  path: string;
  sizeBytes: number;
};

export type DownloadProgressEvent = {
  filename: string;
  bytesWritten: number;
  totalBytes: number;
  /** Fraction from `0` to `1`. */
  progress: number;
  bytesPerSecond: number;
};

export type LoadModelOptions = {
  /** Managed filename (from `downloadModel`) OR an absolute local file path to a `.litertlm` file. */
  modelPath: string;
  /** Primary text decoder backend. Defaults to the model's compiled default. */
  backend?: LiteRTBackend;
  /** Vision encoder backend (e.g. `'gpu'`). */
  visionBackend?: LiteRTBackend;
  /** Audio encoder backend (e.g. `'cpu'`). */
  audioBackend?: LiteRTBackend;
  /** Maximum KV-cache token capacity (e.g. `4096` or `32768`). */
  maxNumTokens?: number;
  /** Optional writable cache directory for compiled graphs. Defaults to `Library/Caches/LiteRTLM`. */
  cacheDir?: string;
};

export type LoadModelResult = {
  modelPath: string;
  loadTimeMs: number;
};

export type MessageAttachment = {
  type: 'image' | 'audio';
  /** Absolute local file path (or `file://` URI) to the image or audio file. */
  path: string;
};

export type SendMessageOptions = {
  attachments?: MessageAttachment[];
  maxOutputTokens?: number;
};

export type TokenEventPayload = {
  text: string;
  isFinal: boolean;
  finishReason?: string;
};

export type SendMessageResult = {
  text: string;
  finishReason: string;
  durationMs: number;
};

export type LoadEmbeddingOptions = {
  /** Managed filename (from `downloadModel`) OR an absolute local file path. */
  modelPath: string;
  backend?: LiteRTBackend;
  visionBackend?: LiteRTBackend;
  audioBackend?: LiteRTBackend;
  cacheDir?: string;
};

export type EmbeddingInput =
  | { type: 'text'; text: string }
  | { type: 'image'; path: string }
  | { type: 'audio'; path: string };

export type EmbeddingResult = {
  embedding: number[];
  dimensions: number;
  durationMs: number;
};

export type BackgroundJobEntry = {
  jobNumber: number;
  appState: 'foreground' | 'inactive' | 'background' | 'unknown';
  backend: string;
  prompt: string;
  output: string;
  durationMs: number;
  error?: string;
  timestampMs: number;
};

export type BackgroundLoopOptions = {
  intervalSeconds?: number;
  prompts?: string[];
};

export type ScheduleBackgroundTaskOptions = {
  requiresExternalPower?: boolean;
};

export type BackgroundCheckpoint = {
  active: boolean;
  modelPath: string;
  backend: string;
  intervalSeconds: number;
  prompts: string[];
  nextIndex: number;
  completedCount: number;
  updatedAtMs: number;
};

export type ResumeBackgroundResult = {
  resumed: boolean;
  checkpoint?: BackgroundCheckpoint;
};

export type ContinuedBackgroundTaskOptions = {
  title?: string;
  subtitle?: string;
  prompts?: string[];
  /** Requests GPU access during iOS 26+ `BGContinuedProcessingTask` if supported. @default true */
  requestGPU?: boolean;
};

export type ContinuedBackgroundTaskResult = {
  supported: boolean;
  taskIdentifier?: string;
};

export type ExpoLiteRTLMModuleEvents = {
  onToken: (event: TokenEventPayload) => void;
  onDownloadProgress: (event: DownloadProgressEvent) => void;
  onBackgroundJob: (event: BackgroundJobEntry) => void;
};
