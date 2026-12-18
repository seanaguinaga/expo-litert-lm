import {
  ConfigPlugin,
  withEntitlementsPlist,
  withInfoPlist,
} from '@expo/config-plugins';

export type ExpoLiteRTLMPluginProps = {
  /**
   * Adds `com.apple.developer.kernel.increased-memory-limit` on iOS.
   * Strongly recommended for loading 2B+ `.litertlm` models (like Gemma 4 E2B).
   * @default true
   */
  increasedMemoryLimit?: boolean;
  /**
   * Adds `UIBackgroundModes: ["processing"]` and `BGTaskSchedulerPermittedIdentifiers`
   * on iOS so `BGProcessingTask` background text jobs can run.
   * @default true
   */
  enableBackgroundProcessing?: boolean;
};

const BG_TASK_ID = 'com.litertlm.bg-text-loop';

const withLiteRTLM: ConfigPlugin<ExpoLiteRTLMPluginProps | void> = (
  config,
  props
) => {
  const increasedMemoryLimit = props?.increasedMemoryLimit ?? true;
  const enableBackgroundProcessing = props?.enableBackgroundProcessing ?? true;

  if (increasedMemoryLimit) {
    config = withEntitlementsPlist(config, (mod) => {
      mod.modResults['com.apple.developer.kernel.increased-memory-limit'] = true;
      return mod;
    });
  }

  if (enableBackgroundProcessing) {
    config = withInfoPlist(config, (mod) => {
      const modes = new Set<string>(mod.modResults.UIBackgroundModes ?? []);
      modes.add('processing');
      mod.modResults.UIBackgroundModes = Array.from(modes);

      const ids = new Set<string>(
        (mod.modResults.BGTaskSchedulerPermittedIdentifiers as string[] | undefined) ?? []
      );
      ids.add(BG_TASK_ID);
      const bundleId = config.ios?.bundleIdentifier;
      if (bundleId) {
        ids.add(`${bundleId}.litertlm.continued.*`);
      }
      mod.modResults.BGTaskSchedulerPermittedIdentifiers = Array.from(ids);
      return mod;
    });
  }

  return config;
};

export default withLiteRTLM;
