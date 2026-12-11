import { newKeyId, type Provider } from "@polyroute/core";
import { type FormEvent, type ReactNode, useEffect, useRef, useState } from "react";
import { Icon, type Theme } from "./desktop-chrome.js";

export const PRESETS = [
  { id: "groq", name: "Groq", url: "https://api.groq.com/openai/v1", icon: "groq" },
  { id: "openai", name: "OpenAI", url: "https://api.openai.com/v1", icon: "openai" },
  { id: "deepseek", name: "DeepSeek", url: "https://api.deepseek.com/v1" },
  { id: "kimi", name: "Kimi", url: "https://api.moonshot.cn/v1", icon: "kimi" },
  { id: "openrouter", name: "OpenRouter", url: "https://openrouter.ai/api/v1" },
  { id: "custom", name: "自定义", url: "", icon: "custom" },
];

export type ProviderDraft = {
  name: string;
  baseUrl: string;
  protocol: "openai-chat";
  apiKeys: Array<{ id: string; label: string; secretRef: string; enabled: boolean }>;
};

export type ProviderFields = Pick<ProviderDraft, "name" | "baseUrl">;

export function endpointHost(url: string) {
  return URL.canParse(url) ? new URL(url).host : url;
}

export function ProviderIcon({ name, theme }: { name: string; theme: Theme }) {
  const icon = PRESETS.find((preset) => preset.name.toLowerCase() === name.toLowerCase())?.icon;
  return icon ? (
    <Icon name={icon} theme={theme} className="provider-icon" />
  ) : (
    <span className="monogram" aria-hidden="true">
      {name.slice(0, 2)}
    </span>
  );
}

export function ProviderModal({
  title,
  description,
  theme,
  busy,
  onClose,
  children,
}: {
  title: string;
  description: string;
  theme: Theme;
  busy: boolean;
  onClose: () => void;
  children: ReactNode;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const opener = useRef<HTMLElement | null>(null);

  useEffect(() => {
    const element = dialog.current;
    if (element && !element.open) {
      opener.current =
        document.activeElement instanceof HTMLElement ? document.activeElement : null;
      element.showModal();
    }
  }, []);

  function close() {
    onClose();
    requestAnimationFrame(() => opener.current?.focus());
  }

  return (
    <dialog
      ref={dialog}
      className="provider-dialog"
      aria-labelledby="provider-dialog-title"
      onClose={close}
      onCancel={(event) => {
        if (busy) event.preventDefault();
      }}
    >
      <header className="dialog-header">
        <div>
          <Icon name="custom" theme={theme} className="dialog-icon" />
          <div>
            <h2 id="provider-dialog-title">{title}</h2>
            <p className="muted">{description}</p>
          </div>
        </div>
        <button
          type="button"
          aria-label="关闭"
          onClick={() => dialog.current?.close()}
          disabled={busy}
        >
          <Icon name="close" theme={theme} />
        </button>
      </header>
      {children}
    </dialog>
  );
}

export function ProviderDialog({
  initialPreset,
  provider,
  theme,
  busy,
  onClose,
  onSave,
  children,
}: {
  initialPreset?: string;
  provider?: Provider;
  theme: Theme;
  busy: boolean;
  onClose: () => void;
  onSave: (draft: ProviderDraft, discover: boolean) => Promise<void>;
  children?: ReactNode;
}) {
  const initial = PRESETS.find((item) => item.id === initialPreset);
  const [presetId, setPresetId] = useState(initial?.id ?? "custom");
  const [name, setName] = useState(provider?.name ?? (initial?.url ? initial.name : ""));
  const [baseUrl, setBaseUrl] = useState(provider?.baseUrl ?? initial?.url ?? "");
  const [keyId] = useState(newKeyId);
  const [autoDiscover, setAutoDiscover] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const locked = busy || saving;

  function selectPreset(next: (typeof PRESETS)[number]) {
    setPresetId(next.id);
    setName(next.url ? next.name : "");
    setBaseUrl(next.url);
    setError("");
  }

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const url = baseUrl.trim();
    const parsed = URL.canParse(url) ? new URL(url) : null;
    if (!name.trim() || !parsed || !["http:", "https:"].includes(parsed.protocol)) {
      setError("请输入供应商名称和以 http:// 或 https:// 开头的接口地址。");
      return;
    }
    if (parsed.username || parsed.password) {
      setError("请从接口地址中移除用户名和密码，并通过环境变量配置凭证。");
      return;
    }
    setSaving(true);
    setError("");
    try {
      await onSave(
        {
          name: name.trim(),
          baseUrl: url,
          protocol: "openai-chat",
          apiKeys: [
            { id: keyId, label: "default", secretRef: `vault://keys/${keyId}`, enabled: true },
          ],
        },
        autoDiscover,
      );
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <ProviderModal
      title={provider ? "编辑模型供应商" : "添加模型供应商"}
      description={provider ? provider.name : "配置新的模型服务接入本地网关"}
      theme={theme}
      busy={locked}
      onClose={onClose}
    >
      <form onSubmit={(event) => void save(event)}>
        <div className="dialog-content">
          {!provider && (
            <fieldset className="preset-picker">
              <legend className="muted">快速预设模板</legend>
              <div className="preset-tabs">
                {PRESETS.map((item) => (
                  <button
                    type="button"
                    key={item.id}
                    aria-pressed={presetId === item.id}
                    disabled={locked}
                    onClick={() => selectPreset(item)}
                  >
                    {item.name}
                  </button>
                ))}
              </div>
            </fieldset>
          )}
          <div className="provider-fields">
            <label>
              供应商名称
              <input
                value={name}
                onChange={(event) => setName(event.target.value)}
                required
                disabled={locked}
              />
            </label>
            <label>
              协议类型
              <select value={provider?.protocol ?? "openai-chat"} disabled>
                <option value={provider?.protocol ?? "openai-chat"}>
                  {!provider || provider.protocol === "openai-chat"
                    ? "OpenAI 兼容"
                    : provider.protocol}
                </option>
              </select>
            </label>
          </div>
          <label>
            接口地址 (Base URL)
            <input
              className="mono"
              type="url"
              value={baseUrl}
              onChange={(event) => setBaseUrl(event.target.value)}
              placeholder="https://api.example.com/v1"
              required
              disabled={locked}
            />
          </label>
          <div className="credential-note">
            <span>API Key 环境变量</span>
            {provider ? (
              provider.apiKeys.map((key) => <code key={key.id}>POLYROUTE_KEY_{key.id}</code>)
            ) : (
              <code>POLYROUTE_KEY_{keyId}</code>
            )}
            <small>请在启动网关的环境中设置凭证。</small>
          </div>
          {!provider && (
            <p className="connection-panel muted">
              <span className="status-dot" />
              保存后可在供应商列表中测试连接。
            </p>
          )}
          {error && (
            <p className="feedback error" role="alert">
              {error}
            </p>
          )}
        </div>
        <footer className="dialog-actions">
          {!provider && (
            <label className="checkbox-label">
              <input
                type="checkbox"
                checked={autoDiscover}
                onChange={(event) => setAutoDiscover(event.target.checked)}
                disabled={locked}
              />
              添加后查找可用模型
            </label>
          )}
          <button type="button" onClick={onClose} disabled={locked}>
            {provider ? "完成" : "取消"}
          </button>
          <button type="submit" className="primary" disabled={locked}>
            {saving ? "保存中…" : provider ? "保存配置" : "保存并添加"}
          </button>
        </footer>
      </form>
      {children}
    </ProviderModal>
  );
}
