import { NativeModule, requireNativeModule } from 'expo';

import type {
  DownloadedModelInfo,
  EmbeddingInput,
  EmbeddingResult,
  ExpoLiteRTLMModuleEvents,
  LiteRTCapabilities,
  LoadEmbeddingOptions,
  LoadModelOptions,
  LoadModelResult,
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

  loadEmbeddingModel(options: LoadEmbeddingOptions): Promise<LoadModelResult>;
  unloadEmbeddingModel(): Promise<void>;
  computeEmbedding(inputs: EmbeddingInput[]): Promise<EmbeddingResult>;
}

export default requireNativeModule<ExpoLiteRTLMModule>('ExpoLiteRTLM');
