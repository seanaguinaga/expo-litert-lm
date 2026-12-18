import type { EventSubscription } from 'expo-modules-core';

import ExpoLiteRTLMModule from './ExpoLiteRTLMModule';
import type {
  BackgroundCheckpoint,
  BackgroundJobEntry,
  BackgroundLoopOptions,
  ContinuedBackgroundTaskOptions,
  ContinuedBackgroundTaskResult,
  DownloadedModelInfo,
  DownloadProgressEvent,
  EmbeddingInput,
  EmbeddingResult,
  LiteRTCapabilities,
  LoadEmbeddingOptions,
  LoadModelOptions,
  LoadModelResult,
  ResumeBackgroundResult,
  ScheduleBackgroundTaskOptions,
  SendMessageOptions,
  SendMessageResult,
  TokenEventPayload,
} from './ExpoLiteRTLM.types';

export * from './ExpoLiteRTLM.types';

/** Official Hugging Face URLs for LiteRT-LM models. */
export const LITERT_MODELS = {
  gemma4E2B_gpu:
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it-gpu.litertlm',
  gemma4E2B_ane_4k:
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it_coreai_4k.litertlm',
  gemma4E2B_ane_32k:
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it_coreai_4k_32k.litertlm',
  embeddingGemma2:
    'https://huggingface.co/litert-community/embeddinggemma-2-740m-litert-lm/resolve/main/embeddinggemma-2-740m_coreai.litertlm',
} as const;

/** @deprecated Use `LITERT_MODELS` instead. */
export const LITERT_ANE_MODELS = {
  gemma4E2B_4k: LITERT_MODELS.gemma4E2B_ane_4k,
  gemma4E2B_32k: LITERT_MODELS.gemma4E2B_ane_32k,
  embeddingGemma2: LITERT_MODELS.embeddingGemma2,
} as const;

/** Returns device capabilities including whether Apple Core AI (NPU/ANE) is available. */
export function getCapabilities(): LiteRTCapabilities {
  return ExpoLiteRTLMModule.getCapabilities();
}

export function downloadModel(
  url: string,
  filename: string
): Promise<DownloadedModelInfo> {
  return ExpoLiteRTLMModule.downloadModel(url, filename);
}

export function cancelDownload(filename: string): Promise<void> {
  return ExpoLiteRTLMModule.cancelDownload(filename);
}

export function deleteModel(filename: string): Promise<void> {
  return ExpoLiteRTLMModule.deleteModel(filename);
}

export function listDownloadedModels(): Promise<DownloadedModelInfo[]> {
  return ExpoLiteRTLMModule.listDownloadedModels();
}

export function addDownloadProgressListener(
  listener: (event: DownloadProgressEvent) => void
): EventSubscription {
  return ExpoLiteRTLMModule.addListener('onDownloadProgress', listener);
}

export function loadModel(options: LoadModelOptions): Promise<LoadModelResult> {
  return ExpoLiteRTLMModule.loadModel(options);
}

export function unloadModel(): Promise<void> {
  return ExpoLiteRTLMModule.unloadModel();
}

export function resetConversation(): Promise<void> {
  return ExpoLiteRTLMModule.resetConversation();
}

export function cancelGeneration(): Promise<void> {
  return ExpoLiteRTLMModule.cancelGeneration();
}

export function sendMessage(
  prompt: string,
  options?: SendMessageOptions
): Promise<SendMessageResult> {
  return ExpoLiteRTLMModule.sendMessage(prompt, options);
}

export function addTokenListener(
  listener: (event: TokenEventPayload) => void
): EventSubscription {
  return ExpoLiteRTLMModule.addListener('onToken', listener);
}

export function startBackgroundLoop(options?: BackgroundLoopOptions): Promise<void> {
  return ExpoLiteRTLMModule.startBackgroundLoop(options);
}

export function stopBackgroundLoop(): Promise<void> {
  return ExpoLiteRTLMModule.stopBackgroundLoop();
}

export function getBackgroundLoopLog(): Promise<BackgroundJobEntry[]> {
  return ExpoLiteRTLMModule.getBackgroundLoopLog();
}

export function clearBackgroundLoopLog(): Promise<void> {
  return ExpoLiteRTLMModule.clearBackgroundLoopLog();
}

export function getBackgroundCheckpoint(): Promise<BackgroundCheckpoint | null> {
  return ExpoLiteRTLMModule.getBackgroundCheckpoint();
}

/** Reloads the checkpointed model (if needed) and resumes the loop after an OS kill/reopen. */
export function resumeBackgroundLoopIfNeeded(): Promise<ResumeBackgroundResult> {
  return ExpoLiteRTLMModule.resumeBackgroundLoopIfNeeded();
}

export function scheduleBackgroundTask(
  options?: ScheduleBackgroundTaskOptions
): Promise<void> {
  return ExpoLiteRTLMModule.scheduleBackgroundTask(options);
}

/** iOS 26+: Starts a user-initiated `BGContinuedProcessingTask` with Live Activity progress. */
export function startContinuedBackgroundTask(
  options?: ContinuedBackgroundTaskOptions
): Promise<ContinuedBackgroundTaskResult> {
  return ExpoLiteRTLMModule.startContinuedBackgroundTask(options);
}

export function addBackgroundJobListener(
  listener: (event: BackgroundJobEntry) => void
): EventSubscription {
  return ExpoLiteRTLMModule.addListener('onBackgroundJob', listener);
}

export function loadEmbeddingModel(
  options: LoadEmbeddingOptions
): Promise<LoadModelResult> {
  return ExpoLiteRTLMModule.loadEmbeddingModel(options);
}

export function unloadEmbeddingModel(): Promise<void> {
  return ExpoLiteRTLMModule.unloadEmbeddingModel();
}

export function computeEmbedding(
  input: string | EmbeddingInput | EmbeddingInput[]
): Promise<EmbeddingResult> {
  const normalized: EmbeddingInput[] =
    typeof input === 'string'
      ? [{ type: 'text', text: input }]
      : Array.isArray(input)
        ? input
        : [input];
  return ExpoLiteRTLMModule.computeEmbedding(normalized);
}

/** Computes cosine similarity between two equal-length embedding vectors. */
export function cosineSimilarity(a: number[], b: number[]): number {
  if (a.length !== b.length || a.length === 0) {
    throw new Error('Embedding vectors must be non-empty and have the same length.');
  }
  let dot = 0;
  let normA = 0;
  let normB = 0;
  for (let i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  const denom = Math.sqrt(normA) * Math.sqrt(normB);
  return denom > 0 ? dot / denom : 0;
}

export default ExpoLiteRTLMModule;
