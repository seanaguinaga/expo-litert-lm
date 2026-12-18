import { StatusBar } from 'expo-status-bar';
import React, { useCallback, useEffect, useState } from 'react';
import {
  ActivityIndicator,
  AppState,
  Pressable,
  SafeAreaView,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import * as LiteRTLM from 'expo-litert-lm';

type ModelItem = {
  id: string;
  name: string;
  subtitle: string;
  filename: string;
  url: string;
  sizeLabel: string;
  kind: 'llm' | 'embedding';
  backend: LiteRTLM.LiteRTBackend;
};

const MODELS: ModelItem[] = [
  {
    id: 'gemma4-gpu',
    name: 'Gemma 4 E2B (Metal GPU)',
    subtitle: 'Text, image, audio · Metal GPU backend',
    filename: 'gemma-4-E2B-it-gpu.litertlm',
    url: LiteRTLM.LITERT_MODELS.gemma4E2B_gpu,
    sizeLabel: '2.28 GB',
    kind: 'llm',
    backend: 'gpu',
  },
  {
    id: 'gemma4-ane-4k',
    name: 'Gemma 4 E2B (4K · ANE)',
    subtitle: 'Core AI format · 4K context',
    filename: 'gemma-4-E2B-it_coreai_4k.litertlm',
    url: LiteRTLM.LITERT_MODELS.gemma4E2B_ane_4k,
    sizeLabel: '3.05 GB',
    kind: 'llm',
    backend: 'npu',
  },
  {
    id: 'gemma4-ane-32k',
    name: 'Gemma 4 E2B (4K–32K · ANE)',
    subtitle: 'Core AI format · up to 32K context',
    filename: 'gemma-4-E2B-it_coreai_4k_32k.litertlm',
    url: LiteRTLM.LITERT_MODELS.gemma4E2B_ane_32k,
    sizeLabel: '3.05 GB',
    kind: 'llm',
    backend: 'npu',
  },
  {
    id: 'embeddinggemma2',
    name: 'EmbeddingGemma 2 (740M)',
    subtitle: '768-dim multimodal embeddings · ANE',
    filename: 'embeddinggemma-2-740m_coreai.litertlm',
    url: LiteRTLM.LITERT_MODELS.embeddingGemma2,
    sizeLabel: '490 MB',
    kind: 'embedding',
    backend: 'npu',
  },
];

function formatMB(bytes: number) {
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export default function App() {
  const [capabilities] = useState<LiteRTLM.LiteRTCapabilities>(() => LiteRTLM.getCapabilities());
  const [downloaded, setDownloaded] = useState<Record<string, LiteRTLM.DownloadedModelInfo>>({});
  const [progressMap, setProgressMap] = useState<Record<string, LiteRTLM.DownloadProgressEvent>>({});

  const [loadedLLMId, setLoadedLLMId] = useState<string | null>(null);
  const [loadedEmbId, setLoadedEmbId] = useState<string | null>(null);
  const [busyModelId, setBusyModelId] = useState<string | null>(null);

  const [prompt, setPrompt] = useState('What is the capital of France?');
  const [output, setOutput] = useState('');
  const [status, setStatus] = useState(() =>
    capabilities.npuSupported
      ? 'Ready (CPU, Metal GPU & Apple ANE available).'
      : 'Simulator detected: use Gemma 4 E2B (Metal GPU) here. ANE models require a physical iOS 27+ device.'
  );
  const [generating, setGenerating] = useState(false);

  const [embA, setEmbA] = useState('A cat is sleeping on the sofa.');
  const [embB, setEmbB] = useState('A kitten is napping on the couch.');
  const [similarity, setSimilarity] = useState<string | null>(null);

  const [bgRunning, setBgRunning] = useState(false);
  const [bgEntries, setBgEntries] = useState<LiteRTLM.BackgroundJobEntry[]>([]);
  const [bgNotice, setBgNotice] = useState<string | null>(null);

  const refreshBgLog = useCallback(async () => {
    const log = await LiteRTLM.getBackgroundLoopLog();
    setBgEntries(log);
  }, []);

  const refreshDownloaded = useCallback(async () => {
    const list = await LiteRTLM.listDownloadedModels();
    const map: Record<string, LiteRTLM.DownloadedModelInfo> = {};
    for (const item of list) {
      map[item.filename] = item;
    }
    setDownloaded(map);
  }, []);

  useEffect(() => {
    refreshDownloaded();
    refreshBgLog();
    // Auto-resume from disk checkpoint if iOS killed the app while a background loop was active
    LiteRTLM.resumeBackgroundLoopIfNeeded()
      .then((res) => {
        if (res.resumed && res.checkpoint) {
          setBgRunning(true);
          const matched = MODELS.find((m) => res.checkpoint?.modelPath.endsWith(m.filename));
          if (matched) setLoadedLLMId(matched.id);
          setStatus(
            `Auto-resumed background loop from checkpoint (job #${res.checkpoint.nextIndex + 1}).`
          );
        }
      })
      .catch(() => {});
    const tokenSub = LiteRTLM.addTokenListener((event) => {
      if (!event.isFinal && event.text) {
        setOutput((prev) => prev + event.text);
      }
    });
    const progSub = LiteRTLM.addDownloadProgressListener((event) => {
      setProgressMap((prev) => ({ ...prev, [event.filename]: event }));
    });
    const bgSub = LiteRTLM.addBackgroundJobListener((entry) => {
      setBgEntries((prev) => [entry, ...prev].slice(0, 50));
    });
    const appStateSub = AppState.addEventListener('change', (nextState) => {
      if (nextState === 'active') {
        refreshBgLog();
      }
    });
    return () => {
      tokenSub.remove();
      progSub.remove();
      bgSub.remove();
      appStateSub.remove();
    };
  }, [refreshDownloaded, refreshBgLog]);

  const handleStartBgLoop = async () => {
    try {
      await LiteRTLM.startBackgroundLoop({ intervalSeconds: 1.5 });
      setBgRunning(true);
      const msg = 'Background loop running — swipe Home to test background execution!';
      setBgNotice(msg);
      setStatus(msg);
    } catch (e: unknown) {
      const msg = `BG start error: ${e instanceof Error ? e.message : String(e)}`;
      setBgNotice(msg);
      setStatus(msg);
    }
  };

  const handleStopBgLoop = async () => {
    await LiteRTLM.stopBackgroundLoop();
    setBgRunning(false);
    setBgNotice('Background loop stopped (checkpoint marked inactive).');
    setStatus('Background loop stopped.');
  };

  const handleScheduleBGTask = async () => {
    try {
      await LiteRTLM.scheduleBackgroundTask({ requiresExternalPower: false });
      setBgNotice('Scheduled iOS BGProcessingTask (com.litertlm.bg-text-loop).');
    } catch (e: unknown) {
      setBgNotice(`BGTask error: ${e instanceof Error ? e.message : String(e)}`);
    }
  };

  const handleStartContinuedTask = async () => {
    setBgNotice('Submitting iOS 26+ BGContinuedProcessingTask...');
    try {
      const res = await LiteRTLM.startContinuedBackgroundTask({
        title: 'LiteRT-LM On-Device Jobs',
        subtitle: 'Running Gemma 4 text jobs in background',
        requestGPU: true,
      });
      if (res.supported) {
        setBgNotice(`Submitted BGContinuedProcessingTask (${res.taskIdentifier}). Swipe Home to see Live Activity (physical device).`);
      } else {
        setBgNotice('BGContinuedProcessingTask requires iOS 26+.');
      }
    } catch (e: unknown) {
      setBgNotice(`Continued task error: ${e instanceof Error ? e.message : String(e)}`);
    }
  };

  const handleClearBgLog = async () => {
    await LiteRTLM.clearBackgroundLoopLog();
    setBgEntries([]);
  };

  const handleDownload = async (model: ModelItem) => {
    if (progressMap[model.filename]) return;
    setProgressMap((prev) => ({
      ...prev,
      [model.filename]: {
        filename: model.filename,
        bytesWritten: 0,
        totalBytes: 0,
        progress: 0,
        bytesPerSecond: 0,
      },
    }));
    setStatus(`Downloading ${model.name}...`);

    try {
      const info = await LiteRTLM.downloadModel(model.url, model.filename);
      setStatus(`Downloaded ${info.filename} (${formatMB(info.sizeBytes)})`);
    } catch (e: unknown) {
      setStatus(`Download stopped: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setProgressMap((prev) => {
        const copy = { ...prev };
        delete copy[model.filename];
        return copy;
      });
      await refreshDownloaded();
    }
  };

  const handleCancelDownload = async (model: ModelItem) => {
    await LiteRTLM.cancelDownload(model.filename);
    setStatus(`Canceled ${model.name}`);
  };

  const handleDelete = async (model: ModelItem) => {
    await LiteRTLM.deleteModel(model.filename);
    if (loadedLLMId === model.id) setLoadedLLMId(null);
    if (loadedEmbId === model.id) setLoadedEmbId(null);
    await refreshDownloaded();
    setStatus(`Deleted ${model.name}`);
  };

  const handleLoad = async (model: ModelItem) => {
    setBusyModelId(model.id);
    setStatus(`Loading ${model.name}...`);
    try {
      if (model.kind === 'llm') {
        const res = await LiteRTLM.loadModel({
          modelPath: model.filename,
          backend: model.backend,
          visionBackend: 'gpu',
          audioBackend: 'cpu',
        });
        setLoadedLLMId(model.id);
        setStatus(`Loaded ${model.name} in ${res.loadTimeMs}ms`);
      } else {
        const res = await LiteRTLM.loadEmbeddingModel({
          modelPath: model.filename,
          backend: model.backend,
        });
        setLoadedEmbId(model.id);
        setStatus(`Loaded ${model.name} in ${res.loadTimeMs}ms`);
      }
    } catch (e: unknown) {
      setStatus(`Load error: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setBusyModelId(null);
    }
  };

  const handleSend = async () => {
    setOutput('');
    setGenerating(true);
    setStatus('Generating...');
    try {
      const res = await LiteRTLM.sendMessage(prompt);
      setStatus(`Done in ${res.durationMs}ms (${res.finishReason})`);
    } catch (e: unknown) {
      setStatus(`Error: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setGenerating(false);
    }
  };

  const handleCompareEmbeddings = async () => {
    setGenerating(true);
    setStatus('Computing embeddings...');
    try {
      const a = await LiteRTLM.computeEmbedding(embA);
      const b = await LiteRTLM.computeEmbedding(embB);
      const sim = LiteRTLM.cosineSimilarity(a.embedding, b.embedding);
      setSimilarity(
        `Cosine similarity: ${sim.toFixed(4)} (${a.dimensions}-dim · ${a.durationMs + b.durationMs}ms)`
      );
      setStatus('Embeddings computed.');
    } catch (e: unknown) {
      setStatus(`Embedding error: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setGenerating(false);
    }
  };

  return (
    <SafeAreaView style={styles.container}>
      <StatusBar style="dark" />
      <ScrollView contentContainerStyle={styles.content}>
        <Text style={styles.title}>Expo 59 + LiteRT-LM</Text>
        <Text style={styles.subtitle}>Native SwiftPM Module · Native URLSession Store</Text>

        <View style={styles.statusBanner}>
          {(generating || busyModelId !== null) && <ActivityIndicator size="small" />}
          <Text style={styles.statusText}>{status}</Text>
        </View>

        <Text style={styles.sectionTitle}>Models</Text>
        {MODELS.map((m) => {
          const isDown = Boolean(downloaded[m.filename]);
          const prog = progressMap[m.filename];
          const isLoaded = loadedLLMId === m.id || loadedEmbId === m.id;
          const isBusy = busyModelId === m.id;
          const isUnsupportedHere = m.backend === 'npu' && !capabilities.npuSupported;

          return (
            <View key={m.id} style={[styles.card, isUnsupportedHere && styles.cardMuted]}>
              <View style={styles.cardHeader}>
                <View style={{ flex: 1 }}>
                  <Text style={styles.cardTitle}>{m.name}</Text>
                  <Text style={styles.cardSubtitle}>
                    {m.subtitle} · {m.sizeLabel}
                  </Text>
                </View>
                {isLoaded ? (
                  <View style={styles.loadedBadge}>
                    <Text style={styles.loadedBadgeText}>Loaded</Text>
                  </View>
                ) : isUnsupportedHere ? (
                  <View style={styles.deviceOnlyBadge}>
                    <Text style={styles.deviceOnlyBadgeText}>Device Only</Text>
                  </View>
                ) : null}
              </View>

              {prog && (
                <View style={styles.progressWrap}>
                  <View style={styles.progressTrack}>
                    <View
                      style={[
                        styles.progressFill,
                        { width: `${Math.round(prog.progress * 100)}%` },
                      ]}
                    />
                  </View>
                  <Text style={styles.progressText}>
                    {formatMB(prog.bytesWritten)} / {formatMB(prog.totalBytes)} (
                    {Math.round(prog.progress * 100)}%) · {formatMB(prog.bytesPerSecond)}/s
                  </Text>
                </View>
              )}

              <View style={styles.cardActions}>
                {prog ? (
                  <Pressable
                    style={[styles.btn, styles.btnDanger]}
                    onPress={() => handleCancelDownload(m)}
                  >
                    <Text style={styles.btnTextWhite}>Cancel</Text>
                  </Pressable>
                ) : isDown ? (
                  <>
                    <Pressable
                      style={[styles.btn, styles.btnPrimary, isBusy && styles.btnDisabled]}
                      onPress={() => handleLoad(m)}
                      disabled={isBusy}
                    >
                      <Text style={styles.btnTextWhite}>
                        {isBusy ? 'Loading...' : isLoaded ? 'Reload' : 'Load'}
                      </Text>
                    </Pressable>
                    <Pressable
                      style={[styles.btn, styles.btnSecondary]}
                      onPress={() => handleDelete(m)}
                    >
                      <Text style={styles.btnTextDark}>Delete</Text>
                    </Pressable>
                  </>
                ) : (
                  <Pressable
                    style={[styles.btn, styles.btnPrimary]}
                    onPress={() => handleDownload(m)}
                  >
                    <Text style={styles.btnTextWhite}>Download ({m.sizeLabel})</Text>
                  </Pressable>
                )}
              </View>
            </View>
          );
        })}

        <Text style={styles.sectionTitle}>Chat Playground</Text>
        <TextInput
          style={styles.input}
          placeholder="Ask something..."
          value={prompt}
          onChangeText={setPrompt}
        />
        <Pressable
          style={[
            styles.btn,
            styles.btnPrimary,
            (!loadedLLMId || generating) && styles.btnDisabled,
          ]}
          onPress={handleSend}
          disabled={!loadedLLMId || generating}
        >
          <Text style={styles.btnTextWhite}>
            {loadedLLMId ? 'Send Prompt' : 'Load an LLM Model First'}
          </Text>
        </Pressable>
        <View style={styles.outputBox}>
          <Text style={styles.output}>{output || 'Streamed response will appear here...'}</Text>
        </View>

        <Text style={styles.sectionTitle}>iOS Background Loop Test</Text>
        <View style={styles.card}>
          <Text style={styles.cardSubtitle}>
            Start the loop, then swipe Home to background the app. Jobs are persisted to disk with
            their iOS AppState so you can verify what ran while backgrounded.
          </Text>
          <View style={[styles.cardActions, { flexWrap: 'wrap' }]}>
            {bgRunning ? (
              <Pressable style={[styles.btn, styles.btnDanger]} onPress={handleStopBgLoop}>
                <Text style={styles.btnTextWhite}>Stop Loop</Text>
              </Pressable>
            ) : (
              <Pressable
                style={[styles.btn, styles.btnPrimary, !loadedLLMId && styles.btnDisabled]}
                onPress={handleStartBgLoop}
                disabled={!loadedLLMId}
              >
                <Text style={styles.btnTextWhite}>
                  {loadedLLMId ? 'Start BG Loop' : 'Load LLM First'}
                </Text>
              </Pressable>
            )}
            <Pressable
              style={[styles.btn, styles.btnPurple, !loadedLLMId && styles.btnDisabled]}
              onPress={handleStartContinuedTask}
              disabled={!loadedLLMId}
            >
              <Text style={styles.btnTextWhite}>Continued Task (iOS 26+)</Text>
            </Pressable>
            <Pressable style={[styles.btn, styles.btnSecondary]} onPress={handleScheduleBGTask}>
              <Text style={styles.btnTextDark}>BGTask</Text>
            </Pressable>
            <Pressable style={[styles.btn, styles.btnSecondary]} onPress={handleClearBgLog}>
              <Text style={styles.btnTextDark}>Clear</Text>
            </Pressable>
          </View>

          {bgNotice && (
            <View style={styles.bgNoticeBanner}>
              <Text style={styles.bgNoticeText}>{bgNotice}</Text>
            </View>
          )}

          <Text style={styles.cardSubtitle}>
            Total: {bgEntries.length} · Foreground:{' '}
            {bgEntries.filter((e) => e.appState === 'foreground').length} · Background:{' '}
            {bgEntries.filter((e) => e.appState === 'background').length}
          </Text>

          {bgEntries.slice(0, 12).map((entry) => (
            <View
              key={`${entry.jobNumber}-${entry.timestampMs}`}
              style={[
                styles.bgItem,
                entry.appState === 'background' && styles.bgItemBackground,
                entry.error ? styles.bgItemError : null,
              ]}
            >
              <Text style={styles.bgItemMeta}>
                #{entry.jobNumber} · {entry.appState.toUpperCase()} · {entry.backend} ·{' '}
                {entry.durationMs}ms
              </Text>
              <Text style={styles.bgItemBody} numberOfLines={3}>
                {entry.error ? `ERROR: ${entry.error}` : entry.output}
              </Text>
            </View>
          ))}
        </View>

        <Text style={styles.sectionTitle}>Embeddings Tester</Text>
        <TextInput style={styles.input} value={embA} onChangeText={setEmbA} />
        <TextInput style={styles.input} value={embB} onChangeText={setEmbB} />
        <Pressable
          style={[
            styles.btn,
            styles.btnPrimary,
            (!loadedEmbId || generating) && styles.btnDisabled,
          ]}
          onPress={handleCompareEmbeddings}
          disabled={!loadedEmbId || generating}
        >
          <Text style={styles.btnTextWhite}>
            {loadedEmbId ? 'Compute Cosine Similarity' : 'Load EmbeddingGemma 2 First'}
          </Text>
        </Pressable>
        {similarity && <Text style={styles.similarityText}>{similarity}</Text>}
      </ScrollView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#f8f9fb' },
  content: { padding: 18, gap: 12, paddingBottom: 48 },
  title: { fontSize: 24, fontWeight: '700', color: '#111' },
  subtitle: { fontSize: 13, color: '#666', marginTop: -6 },
  sectionTitle: { fontSize: 16, fontWeight: '700', color: '#222', marginTop: 8 },
  statusBanner: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 8,
    backgroundColor: '#eef2ff',
    padding: 10,
    borderRadius: 10,
  },
  statusText: { fontSize: 13, color: '#3730a3', flex: 1 },
  card: {
    backgroundColor: '#fff',
    borderRadius: 12,
    padding: 14,
    gap: 10,
    borderWidth: 1,
    borderColor: '#e5e7eb',
  },
  cardMuted: {
    opacity: 0.72,
  },
  cardHeader: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  cardTitle: { fontSize: 15, fontWeight: '600', color: '#111' },
  cardSubtitle: { fontSize: 12, color: '#6b7280', marginTop: 2 },
  loadedBadge: {
    backgroundColor: '#dcfce7',
    paddingHorizontal: 8,
    paddingVertical: 3,
    borderRadius: 999,
  },
  loadedBadgeText: { fontSize: 11, fontWeight: '600', color: '#166534' },
  deviceOnlyBadge: {
    backgroundColor: '#fef3c7',
    paddingHorizontal: 8,
    paddingVertical: 3,
    borderRadius: 999,
  },
  deviceOnlyBadgeText: { fontSize: 11, fontWeight: '600', color: '#92400e' },
  progressWrap: { gap: 4 },
  progressTrack: {
    height: 6,
    borderRadius: 3,
    backgroundColor: '#e5e7eb',
    overflow: 'hidden',
  },
  progressFill: { height: '100%', backgroundColor: '#2563eb' },
  progressText: { fontSize: 11, color: '#6b7280' },
  cardActions: { flexDirection: 'row', gap: 8 },
  btn: {
    paddingVertical: 9,
    paddingHorizontal: 14,
    borderRadius: 8,
    alignItems: 'center',
    justifyContent: 'center',
  },
  btnPrimary: { backgroundColor: '#2563eb' },
  btnPurple: { backgroundColor: '#7c3aed' },
  btnSecondary: { backgroundColor: '#e5e7eb' },
  btnDanger: { backgroundColor: '#dc2626' },
  btnDisabled: { opacity: 0.45 },
  bgNoticeBanner: {
    backgroundColor: '#f5f3ff',
    borderWidth: 1,
    borderColor: '#ddd6fe',
    borderRadius: 8,
    padding: 8,
  },
  bgNoticeText: { fontSize: 12, color: '#5b21b6' },
  btnTextWhite: { color: '#fff', fontWeight: '600', fontSize: 13 },
  btnTextDark: { color: '#111', fontWeight: '600', fontSize: 13 },
  input: {
    backgroundColor: '#fff',
    borderWidth: 1,
    borderColor: '#d1d5db',
    borderRadius: 8,
    padding: 11,
    fontSize: 14,
  },
  outputBox: {
    minHeight: 100,
    padding: 12,
    borderRadius: 10,
    backgroundColor: '#fff',
    borderWidth: 1,
    borderColor: '#e5e7eb',
  },
  output: { fontSize: 14, lineHeight: 20, color: '#111' },
  similarityText: {
    fontSize: 14,
    fontWeight: '600',
    color: '#166534',
    backgroundColor: '#dcfce7',
    padding: 10,
    borderRadius: 8,
  },
  bgItem: {
    padding: 9,
    borderRadius: 8,
    backgroundColor: '#f3f4f6',
    gap: 3,
  },
  bgItemBackground: {
    backgroundColor: '#ede9fe',
    borderWidth: 1,
    borderColor: '#a78bfa',
  },
  bgItemError: {
    backgroundColor: '#fee2e2',
    borderWidth: 1,
    borderColor: '#f87171',
  },
  bgItemMeta: {
    fontSize: 11,
    fontWeight: '700',
    color: '#374151',
  },
  bgItemBody: {
    fontSize: 12,
    color: '#111827',
  },
});
