import React, { useEffect, useState } from 'react';
import {
  ActivityIndicator,
  Button,
  SafeAreaView,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import * as LiteRTLM from 'expo-litert-lm';

export default function App() {
  const [modelPath, setModelPath] = useState('');
  const [prompt, setPrompt] = useState('What is the capital of France?');
  const [output, setOutput] = useState('');
  const [status, setStatus] = useState('Idle');
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    const sub = LiteRTLM.addTokenListener((event) => {
      if (!event.isFinal && event.text) {
        setOutput((prev) => prev + event.text);
      }
    });
    return () => sub.remove();
  }, []);

  const handleLoad = async () => {
    setLoading(true);
    setStatus('Loading model...');
    try {
      const res = await LiteRTLM.loadModel({
        modelPath,
        backend: 'gpu',
        visionBackend: 'gpu',
        audioBackend: 'cpu',
      });
      setStatus(`Loaded in ${res.loadTimeMs}ms`);
    } catch (e: unknown) {
      setStatus(`Load error: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setLoading(false);
    }
  };

  const handleSend = async () => {
    setOutput('');
    setLoading(true);
    try {
      const res = await LiteRTLM.sendMessage(prompt);
      setStatus(`Done in ${res.durationMs}ms (${res.finishReason})`);
    } catch (e: unknown) {
      setStatus(`Error: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setLoading(false);
    }
  };

  return (
    <SafeAreaView style={styles.container}>
      <ScrollView contentContainerStyle={styles.content}>
        <Text style={styles.title}>expo-litert-lm</Text>
        <Text style={styles.subtitle}>
          On-device LiteRT-LM via Swift Package Manager (Expo SDK 59+)
        </Text>

        <TextInput
          style={styles.input}
          placeholder="/path/to/model.litertlm"
          value={modelPath}
          onChangeText={setModelPath}
          autoCapitalize="none"
        />
        <Button title="Load Model" onPress={handleLoad} disabled={loading || !modelPath} />

        <TextInput
          style={styles.input}
          placeholder="Ask something..."
          value={prompt}
          onChangeText={setPrompt}
        />
        <Button title="Send Prompt" onPress={handleSend} disabled={loading || !prompt} />

        <View style={styles.statusRow}>
          {loading && <ActivityIndicator />}
          <Text style={styles.status}>{status}</Text>
        </View>

        <View style={styles.outputBox}>
          <Text style={styles.output}>{output || 'Response will stream here...'}</Text>
        </View>
      </ScrollView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#fff' },
  content: { padding: 20, gap: 12 },
  title: { fontSize: 24, fontWeight: '700' },
  subtitle: { fontSize: 14, color: '#666' },
  input: {
    borderWidth: 1,
    borderColor: '#ddd',
    borderRadius: 8,
    padding: 12,
    fontSize: 14,
  },
  statusRow: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  status: { fontSize: 13, color: '#555' },
  outputBox: {
    minHeight: 140,
    padding: 14,
    borderRadius: 10,
    backgroundColor: '#f5f5f7',
  },
  output: { fontSize: 15, lineHeight: 22 },
});
