import { newKeyId } from "@polyroute/core";
import { type FormEvent, useEffect, useRef, useState } from "react";

const PRESETS = [
  { id: "openai", name: "OpenAI", url: "https://api.openai.com/v1" },
  { id: "deepseek", name: "DeepSeek", url: "https://api.deepseek.com/v1" },
  { id: "kimi", name: "Kimi", url: "https://api.moonshot.cn/v1" },
  { id: "openrouter", name: "OpenRouter", url: "https://openrouter.ai/api/v1" },
  { id: "custom", name: "自定义", url: "" },
];

export type ProviderDraft = {
  name: string;
  baseUrl: string;
  protocol: "openai-chat";
  apiKeys: Array<{ id: string; label: string; secretRef: string; enabled: boolean }>;
};

export function ProviderDialog({
  onClose,
  onSave,
}: {
  onClose: () => void;
  onSave: (draft: ProviderDraft) => Promise<void>;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [preset, setPreset] = useState<(typeof PRESETS)[number] | null>(null);
  const [name, setName] = useState("");
  const [baseUrl, setBaseUrl] = useState("");
  const [keyId] = useState(newKeyId);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    if (dialog.current && !dialog.current.open) dialog.current.showModal();
  }, []);

  function selectPreset(next: (typeof PRESETS)[number]) {
    setPreset(next);
    setName(next.url ? next.name : "");
    setBaseUrl(next.url);
    setError("");
  }

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const url = baseUrl.trim();
    const parsed = URL.canParse(url) ? new URL(url) : null;
    if (!name.trim() || !parsed || !["http:", "https:"].includes(parsed.protocol)) {
      setError("请输入供应商名称和以 http:// 或 https:// 开头的 API 地址。");
      return;
    }
    if (parsed.username || parsed.password) {
      setError("请从 API 地址中移除用户名和密码，并通过环境变量配置凭证。");
      return;
    }
    setSaving(true);
    setError("");
    try {
      await onSave({
        name: name.trim(),
        baseUrl: url,
        protocol: "openai-chat",
        apiKeys: [
          { id: keyId, label: "default", secretRef: `vault://keys/${keyId}`, enabled: true },
        ],
      });
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
      setSaving(false);
    }
  }

  return (
    <dialog
      ref={dialog}
      className="provider-dialog"
      aria-labelledby="provider-dialog-title"
      onClose={onClose}
      onCancel={(event) => {
        if (saving) event.preventDefault();
      }}
    >
      <div className="dialog-body">
        <header className="dialog-header">
          <h2 id="provider-dialog-title">添加供应商</h2>
          <button
            type="button"
            aria-label="关闭"
            onClick={() => dialog.current?.close()}
            disabled={saving}
          >
            ×
          </button>
        </header>
        {preset ? (
          <form className="dialog-form" onSubmit={(event) => void save(event)}>
            <div className="selection">
              <span>
                <strong>{preset.name}</strong> <small>OpenAI Chat 兼容</small>
              </span>
              <button type="button" onClick={() => setPreset(null)} disabled={saving}>
                更换预设
              </button>
            </div>
            <label>
              供应商名称
              <input
                value={name}
                onChange={(event) => setName(event.target.value)}
                required
                disabled={saving}
              />
            </label>
            <label>
              API 地址
              <input
                type="url"
                value={baseUrl}
                onChange={(event) => setBaseUrl(event.target.value)}
                placeholder="https://api.example.com/v1"
                required
                disabled={saving}
              />
            </label>
            <div className="credential-note">
              <strong>API Key 环境变量</strong>
              <code>POLYROUTE_KEY_{keyId}</code>
              <small>在启动网关的环境中设置此变量。保存后可手动添加供应商支持的模型。</small>
            </div>
            {error && (
              <p className="feedback error" role="alert">
                {error}
              </p>
            )}
            <footer className="dialog-actions">
              <button type="button" onClick={() => dialog.current?.close()} disabled={saving}>
                取消
              </button>
              <button type="submit" className="primary" disabled={saving}>
                {saving ? "保存中…" : "保存供应商"}
              </button>
            </footer>
          </form>
        ) : (
          <>
            <p className="muted">选择供应商预设，或添加自己的 OpenAI 兼容端点。</p>
            <ul className="preset-list">
              {PRESETS.map((item) => (
                <li key={item.id}>
                  <button type="button" onClick={() => selectPreset(item)}>
                    <span className="monogram" aria-hidden="true">
                      {item.url ? item.name.slice(0, 2) : "+"}
                    </span>
                    <span>
                      <strong>{item.name}</strong>
                      <small>{item.url ? new URL(item.url).host : "手动填写地址"}</small>
                    </span>
                    <span className="chevron" aria-hidden="true">
                      ›
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}
      </div>
    </dialog>
  );
}
