import { NativeModule, requireNativeModule } from 'expo';

import type {
  EmbeddingInput,
  EmbeddingResult,
  ExpoLiteRTLMModuleEvents,
  LoadEmbeddingOptions,
  LoadModelOptions,
  LoadModelResult,
  SendMessageOptions,
  SendMessageResult,
} from './ExpoLiteRTLM.types';

declare class ExpoLiteRTLMModule extends NativeModule<ExpoLiteRTLMModuleEvents> {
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
