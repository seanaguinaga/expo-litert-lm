# expo-litert-lm

An **Expo Module** for running [Google AI Edge LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) models (Gemma 4 E2B, EmbeddingGemma 2, and other `.litertlm` bundles) directly on-device in React Native & Expo apps—built **Swift Package Manager first** with **no CocoaPods**.

- **Targets Expo SDK 59+** (`ios.useCocoaPods: false` / native SwiftPM autolinking via `spm.config.json`)
- **Zero CocoaPods:** Links Google's official [`LiteRTLM`](https://github.com/google-ai-edge/LiteRT-LM) Swift package (`>= 0.21.0`) directly via Swift Package Manager
- **Warm persistent engine:** Keeps `Engine` + `Conversation` loaded in memory with real token-by-token streaming (`onToken`)
- **Multimodal:** Supports text, image (`imageFile`), and audio (`audioFile`) inputs plus `EmbeddingEngine` for 768-dim multimodal embeddings
- **Config Plugin included:** Automatically adds `com.apple.developer.kernel.increased-memory-limit` on iOS

## Installation

> Requires an **Expo Development Build** (`npx expo prebuild` / EAS Build). Not supported in Expo Go.

```bash
npm install expo-litert-lm
```

Add the Config Plugin and ensure SwiftPM is enabled in `app.json` / `app.config.ts`:

```json
{
  "expo": {
    "ios": {
      "useCocoaPods": false
    },
    "plugins": [
      [
        "expo-litert-lm",
        {
          "increasedMemoryLimit": true
        }
      ]
    ]
  }
}
```

Then rebuild your native project:

```bash
npx expo prebuild --clean
npx expo run:ios
```

## Quick Start

Download a `.litertlm` model to device storage (e.g. with `expo-file-system`), then load and stream:

```ts
import * as LiteRTLM from 'expo-litert-lm';

// 1. Load a downloaded .litertlm model once
await LiteRTLM.loadModel({
  modelPath: '/path/to/gemma-4-E2B-it.litertlm',
  backend: 'gpu',
  visionBackend: 'gpu',
  audioBackend: 'cpu',
});

// 2. Listen for streamed tokens
const sub = LiteRTLM.addTokenListener((event) => {
  if (!event.isFinal) {
    process.stdout.write(event.text);
  }
});

// 3. Send text (or multimodal image/audio attachments)
const result = await LiteRTLM.sendMessage('What is in this photo?', {
  attachments: [{ type: 'image', path: '/path/to/photo.png' }],
});

console.log(result.text, `${result.durationMs}ms`);
sub.remove();
```

### Multimodal Embeddings (EmbeddingGemma 2)

```ts
import * as LiteRTLM from 'expo-litert-lm';

await LiteRTLM.loadEmbeddingModel({
  modelPath: '/path/to/embeddinggemma-2-740m_coreai.litertlm',
});

const a = await LiteRTLM.computeEmbedding('A cat sleeping on a sofa');
const b = await LiteRTLM.computeEmbedding({ type: 'image', path: '/path/to/cat.png' });

console.log('Cosine similarity:', LiteRTLM.cosineSimilarity(a.embedding, b.embedding));
```

## API Reference

| Function | Description |
| --- | --- |
| `loadModel(options)` | Initializes a persistent `Engine` + `Conversation` for a local `.litertlm` file. |
| `unloadModel()` | Releases the loaded `Engine` and `Conversation`. |
| `resetConversation()` | Resets conversation history without reloading the model. |
| `sendMessage(prompt, options?)` | Sends text + optional image/audio attachments; streams tokens via `onToken`. |
| `cancelGeneration()` | Cancels an in-flight streaming generation. |
| `addTokenListener(listener)` | Subscribes to `onToken` streaming events. |
| `loadEmbeddingModel(options)` | Initializes `EmbeddingEngine` for a local embedding `.litertlm` model. |
| `unloadEmbeddingModel()` | Releases the loaded `EmbeddingEngine`. |
| `computeEmbedding(input)` | Computes a vector embedding for text, image, or audio input. |
| `cosineSimilarity(a, b)` | Computes cosine similarity between two embedding vectors. |

## Roadmap

- [x] Expo SDK 59 SwiftPM module (`spm.config.json`, zero CocoaPods)
- [x] iOS Swift bindings for `LiteRTLM` (`Engine`, `Conversation`, `EmbeddingEngine`)
- [x] Expo Config Plugin for `increased-memory-limit` entitlement
- [ ] Apple Core AI `.npu` backend enum pass-through once exposed in `LiteRTLM` Swift package
- [ ] Android Kotlin bindings (`com.google.ai.edge.litertlm`)

## License

MIT
