import { useCallback, useState } from "react";
import {
  ActivityIndicator,
  Pressable,
  SafeAreaView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from "react-native";
import { StatusBar } from "expo-status-bar";
import {
  DEFAULT_GATEWAY,
  fetchHealth,
  gatewayBaseUrl,
  type HealthResponse,
} from "@polyroute/core";

const initialBase = gatewayBaseUrl(DEFAULT_GATEWAY.host, DEFAULT_GATEWAY.port);

export default function App() {
  const [baseUrl, setBaseUrl] = useState(initialBase);
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const ping = useCallback(async () => {
    setBusy(true);
    setError(null);
    try {
      const result = await fetchHealth(baseUrl.trim());
      setHealth(result);
    } catch (e) {
      setHealth(null);
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  }, [baseUrl]);

  return (
    <SafeAreaView style={styles.root}>
      <StatusBar style="light" />
      <View style={styles.header}>
        <Text style={styles.eyebrow}>POLYROUTE</Text>
        <Text style={styles.title}>连桌面网关</Text>
        <Text style={styles.muted}>Step 5 占位 · 输入桌面 /health 地址并探测</Text>
      </View>

      <View style={styles.card}>
        <Text style={styles.label}>Gateway base URL</Text>
        <TextInput
          value={baseUrl}
          onChangeText={setBaseUrl}
          autoCapitalize="none"
          autoCorrect={false}
          placeholder="http://192.168.x.x:8787"
          placeholderTextColor="#6b7385"
          style={styles.input}
        />
        <Pressable
          style={[styles.button, busy && styles.buttonDisabled]}
          onPress={() => void ping()}
          disabled={busy}
        >
          {busy ? (
            <ActivityIndicator color="#e8ecf4" />
          ) : (
            <Text style={styles.buttonText}>探测 /health</Text>
          )}
        </Pressable>

        <View style={styles.status}>
          <Text style={styles.label}>状态</Text>
          {health ? (
            <Text style={styles.ok}>
              ok · v{health.version} · uptime {health.uptimeMs}ms
            </Text>
          ) : (
            <Text style={styles.bad}>{error ?? "尚未探测"}</Text>
          )}
        </View>

        <Text style={styles.hint}>
          模拟器访问本机桌面请用 10.0.2.2:8787（Android Emulator）或局域网 IP。Token
          将存 SecureStore（后续切片）。
        </Text>
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  root: {
    flex: 1,
    backgroundColor: "#0f1218",
    paddingHorizontal: 20,
  },
  header: {
    marginTop: 24,
    marginBottom: 20,
  },
  eyebrow: {
    color: "#8b93a7",
    letterSpacing: 1.2,
    fontSize: 12,
  },
  title: {
    color: "#e8ecf4",
    fontSize: 28,
    fontWeight: "600",
    marginTop: 4,
  },
  muted: {
    color: "#8b93a7",
    marginTop: 6,
    fontSize: 14,
  },
  card: {
    backgroundColor: "#161b27",
    borderColor: "#2a3142",
    borderWidth: 1,
    borderRadius: 12,
    padding: 16,
    gap: 12,
  },
  label: {
    color: "#8b93a7",
    fontSize: 13,
  },
  input: {
    borderWidth: 1,
    borderColor: "#2a3142",
    borderRadius: 8,
    paddingHorizontal: 12,
    paddingVertical: 10,
    color: "#e8ecf4",
    backgroundColor: "#0f1218",
  },
  button: {
    backgroundColor: "#243049",
    borderRadius: 8,
    alignItems: "center",
    paddingVertical: 12,
  },
  buttonDisabled: {
    opacity: 0.7,
  },
  buttonText: {
    color: "#e8ecf4",
    fontWeight: "600",
  },
  status: {
    gap: 4,
  },
  ok: {
    color: "#5dcea6",
  },
  bad: {
    color: "#f07178",
  },
  hint: {
    color: "#8b93a7",
    fontSize: 13,
    lineHeight: 18,
  },
});
