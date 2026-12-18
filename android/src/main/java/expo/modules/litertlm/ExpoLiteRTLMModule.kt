package expo.modules.litertlm

import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition

class ExpoLiteRTLMModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("ExpoLiteRTLM")

    Events("onToken")

    AsyncFunction("loadModel") { _: Map<String, Any?> ->
      throw UnsupportedOperationException(
        "Android LiteRT-LM bindings are planned. Add com.google.ai.edge.litertlm to android/build.gradle."
      )
    }

    AsyncFunction("unloadModel") { }

    AsyncFunction("resetConversation") { }

    AsyncFunction("cancelGeneration") { }

    AsyncFunction("sendMessage") { _: String, _: Map<String, Any?>? ->
      throw UnsupportedOperationException(
        "Android LiteRT-LM bindings are planned. Add com.google.ai.edge.litertlm to android/build.gradle."
      )
    }

    AsyncFunction("loadEmbeddingModel") { _: Map<String, Any?> ->
      throw UnsupportedOperationException(
        "Android LiteRT-LM bindings are planned. Add com.google.ai.edge.litertlm to android/build.gradle."
      )
    }

    AsyncFunction("unloadEmbeddingModel") { }

    AsyncFunction("computeEmbedding") { _: List<Map<String, Any?>> ->
      throw UnsupportedOperationException(
        "Android LiteRT-LM bindings are planned. Add com.google.ai.edge.litertlm to android/build.gradle."
      )
    }
  }
}
