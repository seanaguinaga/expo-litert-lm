import { NativeModule, requireNativeModule } from 'expo';

import type {
  BackgroundCheckpoint,
  BackgroundJobEntry,
  BackgroundLoopOptions,
  ContinuedBackgroundTaskOptions,
  ContinuedBackgroundTaskResult,
  DownloadedModelInfo,
  EmbeddingInput,
  EmbeddingResult,
  ExpoLiteRTLMModuleEvents,
  LiteRTCapabilities,
  LoadEmbeddingOptions,
  LoadModelOptions,
  LoadModelResult,
  ResumeBackgroundResult,
  ScheduleBackgroundTaskOptions,
  SendMessageOptions,
  SendMessageResult,
} from './ExpoLiteRTLM.types';

declare class ExpoLiteRTLMModule extends NativeModule<ExpoLiteRTLMModuleEvents> {
  getCapabilities(): LiteRTCapabilities;
  downloadModel(url: string, filename: string): Promise<DownloadedModelInfo>;
  cancelDownload(filename: string): Promise<void>;
  deleteModel(filename: string): Promise<void>;
  listDownloadedModels(): Promise<DownloadedModelInfo[]>;

  loadModel(options: LoadModelOptions): Promise<LoadModelResult>;
  unloadModel(): Promise<void>;
  resetConversation(): Promise<void>;
  cancelGeneration(): Promise<void>;
  sendMessage(prompt: string, options?: SendMessageOptions): Promise<SendMessageResult>;

  startBackgroundLoop(options?: BackgroundLoopOptions): Promise<void>;
  stopBackgroundLoop(): Promise<void>;
  getBackgroundLoopLog(): Promise<BackgroundJobEntry[]>;
  clearBackgroundLoopLog(): Promise<void>;
  getBackgroundCheckpoint(): Promise<BackgroundCheckpoint | null>;
  resumeBackgroundLoopIfNeeded(): Promise<ResumeBackgroundResult>;
  scheduleBackgroundTask(options?: ScheduleBackgroundTaskOptions): Promise<void>;
  startContinuedBackgroundTask(
    options?: ContinuedBackgroundTaskOptions
  ): Promise<ContinuedBackgroundTaskResult>;

  loadEmbeddingModel(options: LoadEmbeddingOptions): Promise<LoadModelResult>;
  unloadEmbeddingModel(): Promise<void>;
  computeEmbedding(inputs: EmbeddingInput[]): Promise<EmbeddingResult>;
}

export default requireNativeModule<ExpoLiteRTLMModule>('ExpoLiteRTLM');
