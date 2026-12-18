import { ConfigPlugin, withEntitlementsPlist } from '@expo/config-plugins';

export type ExpoLiteRTLMPluginProps = {
  /**
   * Adds `com.apple.developer.kernel.increased-memory-limit` on iOS.
   * Strongly recommended for loading 2B+ `.litertlm` models (like Gemma 4 E2B).
   * @default true
   */
  increasedMemoryLimit?: boolean;
};

const withLiteRTLM: ConfigPlugin<ExpoLiteRTLMPluginProps | void> = (
  config,
  props
) => {
  const increasedMemoryLimit = props?.increasedMemoryLimit ?? true;

  if (increasedMemoryLimit) {
    config = withEntitlementsPlist(config, (mod) => {
      mod.modResults['com.apple.developer.kernel.increased-memory-limit'] = true;
      return mod;
    });
  }

  return config;
};

export default withLiteRTLM;
