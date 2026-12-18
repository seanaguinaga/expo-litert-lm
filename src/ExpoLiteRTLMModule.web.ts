import { NativeModule, registerWebModule } from 'expo';

import type {
  DownloadedModelInfo,
  ExpoLiteRTLMModuleEvents,
  LiteRTCapabilities,
} from './ExpoLiteRTLM.types';

class ExpoLiteRTLMWebModule extends NativeModule<ExpoLiteRTLMModuleEvents> {
  getCapabilities(): LiteRTCapabilities {
    return {
      isSimulator: false,
      npuSupported: false,
      supportedBackends: [],
      npuUnavailableReason: 'expo-litert-lm is only supported on native iOS and Android builds.',
    };
  }
  async downloadModel(): Promise<never> {
    throw new Error('expo-litert-lm is only supported on native iOS and Android builds.');
  }
  async cancelDownload(): Promise<void> {}
  async deleteModel(): Promise<void> {}
  async listDownloadedModels(): Promise<DownloadedModelInfo[]> {
    return [];
  }
  async loadModel(): Promise<never> {
    throw new Error('expo-litert-lm is only supported on native iOS and Android builds.');
  }
  async unloadModel(): Promise<void> {}
  async resetConversation(): Promise<void> {}
  async cancelGeneration(): Promise<void> {}
  async sendMessage(): Promise<never> {
    throw new Error('expo-litert-lm is only supported on native iOS and Android builds.');
  }
  async loadEmbeddingModel(): Promise<never> {
    throw new Error('expo-litert-lm is only supported on native iOS and Android builds.');
  }
  async unloadEmbeddingModel(): Promise<void> {}
  async computeEmbedding(): Promise<never> {
    throw new Error('expo-litert-lm is only supported on native iOS and Android builds.');
  }
}

export default registerWebModule(ExpoLiteRTLMWebModule, 'ExpoLiteRTLM');
