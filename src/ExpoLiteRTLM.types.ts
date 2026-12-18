export type LiteRTBackend = 'cpu' | 'gpu' | 'npu';

export type LoadModelOptions = {
  /** Absolute local file path to a `.litertlm` model file (e.g. from `expo-file-system`). */
  modelPath: string;
  /** Primary text decoder backend. Defaults to the model's compiled default. */
  backend?: LiteRTBackend;
  /** Vision encoder backend (e.g. `'gpu'`). */
  visionBackend?: LiteRTBackend;
  /** Audio encoder backend (e.g. `'cpu'`). */
  audioBackend?: LiteRTBackend;
  /** Maximum KV-cache token capacity (e.g. `4096` or `32768`). */
  maxNumTokens?: number;
  /** Optional writable cache directory for compiled graphs. */
  cacheDir?: string;
};

export type LoadModelResult = {
  modelPath: string;
  loadTimeMs: number;
};

export type MessageAttachment = {
  type: 'image' | 'audio';
  /** Absolute local file path to the image or audio file. */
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

export type ExpoLiteRTLMModuleEvents = {
  onToken: (event: TokenEventPayload) => void;
};
