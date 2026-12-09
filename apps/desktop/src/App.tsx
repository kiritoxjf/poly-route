import { DEFAULT_GATEWAY, gatewayBaseUrl, type HealthResponse } from "@polyroute/core";
import { useCallback, useEffect, useMemo, useState } from "react";

type NavId = "chat" | "workbench" | "extensions" | "settings";

type ProviderRow = {
  id: string;
  name: string;
  protocol: string;
  baseUrl: string;
  enabled: boolean;
};

type ModelRow = {
  id: string;
  providerId: string;
  name: string;
  wireId: string;
  enabled: boolean;
};

type GroupRow = {
  id: string;
  name: string;
  slug: string;
  strategy: string;
  enabled: boolean;
  members: Array<{ id: string; ref: { type: string; modelId?: string } }>;
};

type OpenAIModelList = {
  object: string;
  data: Array<{ id: string; owned_by?: string; polyroute?: { kind: string } }>;
};

const NAV: Array<{ id: NavId; label: string }> = [
  { id: "chat", label: "对话" },
  { id: "workbench", label: "工作台" },
  { id: "extensions", label: "扩展" },
  { id: "settings", label: "设置" },
];

async function api<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await fetch(`${gatewayBaseUrl()}${path}`, {
    ...init,
    headers: {
      "content-type": "application/json",
      ...(init?.headers ?? {}),
    },
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const msg =
      typeof body === "object" && body && "message" in body
        ? String((body as { message?: string }).message)
        : typeof body === "object" && body && "error" in body
          ? String((body as { error?: string }).error)
          : `HTTP ${res.status}`;
    throw new Error(msg);
  }
  return body as T;
}

export function App() {
  const [nav, setNav] = useState<NavId>("settings");
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [checking, setChecking] = useState(false);

  const [providers, setProviders] = useState<ProviderRow[]>([]);
  const [models, setModels] = useState<ModelRow[]>([]);
  const [groups, setGroups] = useState<GroupRow[]>([]);
  const [modelCatalog, setModelCatalog] = useState<OpenAIModelList | null>(null);
  const [cfgBusy, setCfgBusy] = useState(false);
  const [cfgMsg, setCfgMsg] = useState<string | null>(null);

  const [providerName, setProviderName] = useState("Local OpenAI");
  const [providerBaseUrl, setProviderBaseUrl] = useState("https://api.openai.com/v1");
  const [modelName, setModelName] = useState("gpt-4o-mini");
  const [modelWireId, setModelWireId] = useState("gpt-4o-mini");
  const [modelProviderId, setModelProviderId] = useState("");
  const [groupName, setGroupName] = useState("Default Order");
  const [groupSlug, setGroupSlug] = useState("default-order");
  const [groupStrategy, setGroupStrategy] = useState<"order" | "rotate">("order");
  const [groupModelId, setGroupModelId] = useState("");

  const healthUrl = useMemo(() => `${gatewayBaseUrl()}/health`, []);

  const check = useCallback(async () => {
    setChecking(true);
    setError(null);
    try {
      const res = await fetch(healthUrl);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = (await res.json()) as HealthResponse;
      setHealth(data);
    } catch (err) {
      setHealth(null);
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setChecking(false);
    }
  }, [healthUrl]);

  const refreshConfig = useCallback(async () => {
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      const [p, m, g, catalog] = await Promise.all([
        api<{ items: ProviderRow[] }>("/v1/config/providers"),
        api<{ items: ModelRow[] }>("/v1/config/models"),
        api<{ items: GroupRow[] }>("/v1/config/groups"),
        api<OpenAIModelList>("/v1/models"),
      ]);
      setProviders(p.items);
      setModels(m.items);
      setGroups(g.items);
      setModelCatalog(catalog);
      if (!modelProviderId && p.items[0]) setModelProviderId(p.items[0].id);
      if (!groupModelId && m.items[0]) setGroupModelId(m.items[0].id);
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
    } finally {
      setCfgBusy(false);
    }
  }, [groupModelId, modelProviderId]);

  useEffect(() => {
    void check();
  }, [check]);

  useEffect(() => {
    if (nav === "settings") void refreshConfig();
  }, [nav, refreshConfig]);

  async function createProvider() {
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      await api("/v1/config/providers", {
        method: "POST",
        body: JSON.stringify({
          name: providerName,
          protocol: "openai-chat",
          baseUrl: providerBaseUrl,
          secretRef: "vault://keys/ui-default",
        }),
      });
      setCfgMsg("Provider created");
      await refreshConfig();
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
      setCfgBusy(false);
    }
  }

  async function createModel() {
    if (!modelProviderId) {
      setCfgMsg("Select a provider first");
      return;
    }
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      await api("/v1/config/models", {
        method: "POST",
        body: JSON.stringify({
          providerId: modelProviderId,
          name: modelName,
          wireId: modelWireId,
        }),
      });
      setCfgMsg("Model created");
      await refreshConfig();
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
      setCfgBusy(false);
    }
  }

  async function createGroup() {
    if (!groupModelId) {
      setCfgMsg("Select a model for the group");
      return;
    }
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      await api("/v1/config/groups", {
        method: "POST",
        body: JSON.stringify({
          name: groupName,
          slug: groupSlug,
          strategy: groupStrategy,
          modelId: groupModelId,
        }),
      });
      setCfgMsg("Group created");
      await refreshConfig();
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
      setCfgBusy(false);
    }
  }

  async function patchGroupStrategy(id: string, strategy: "order" | "rotate") {
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      await api(`/v1/config/groups/${encodeURIComponent(id)}`, {
        method: "PATCH",
        body: JSON.stringify({ strategy }),
      });
      setCfgMsg(`Group → ${strategy}`);
      await refreshConfig();
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
      setCfgBusy(false);
    }
  }

  async function removeGroup(id: string) {
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      await api(`/v1/config/groups/${encodeURIComponent(id)}`, { method: "DELETE" });
      setCfgMsg("Group deleted");
      await refreshConfig();
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
      setCfgBusy(false);
    }
  }

  async function removeProvider(id: string) {
    setCfgBusy(true);
    setCfgMsg(null);
    try {
      await api(`/v1/config/providers/${encodeURIComponent(id)}`, { method: "DELETE" });
      setCfgMsg("Provider deleted");
      await refreshConfig();
    } catch (err) {
      setCfgMsg(err instanceof Error ? err.message : String(err));
      setCfgBusy(false);
    }
  }

  return (
    <div className="shell">
      <header className="header">
        <div>
          <p className="eyebrow">PolyRoute · Desktop</p>
          <h1>桌面工作台</h1>
          <p className="subtitle">Step 6 切片 3 · 网关配置 + Settings CRUD</p>
        </div>
        <button type="button" onClick={() => void check()} disabled={checking}>
          {checking ? "检查中…" : "重新检查"}
        </button>
      </header>

      {nav === "settings" ? (
        <>
          <section className="card">
            <h2>Gateway</h2>
            <dl className="meta">
              <div>
                <dt>地址</dt>
                <dd>
                  {DEFAULT_GATEWAY.host}:{DEFAULT_GATEWAY.port}
                </dd>
              </div>
              <div>
                <dt>Health</dt>
                <dd className="mono">{healthUrl}</dd>
              </div>
              <div>
                <dt>状态</dt>
                <dd>
                  {health?.ok ? (
                    <span className="ok">
                      ok · v{health.version} · {health.uptimeMs}ms
                    </span>
                  ) : error ? (
                    <span className="bad">{error}</span>
                  ) : (
                    <span>未检查</span>
                  )}
                </dd>
              </div>
            </dl>
            <p className="hint">
              先跑 <code>pnpm --filter @polyroute/desktop dev:gateway</code>，再
              <code>pnpm --filter @polyroute/desktop dev</code>
            </p>
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Providers / Models / Groups</h2>
              <button type="button" onClick={() => void refreshConfig()} disabled={cfgBusy}>
                {cfgBusy ? "刷新中…" : "刷新"}
              </button>
            </div>
            {cfgMsg ? (
              <p
                className={
                  cfgMsg.includes("HTTP") || cfgMsg.includes("blocked") || cfgMsg.includes("fail")
                    ? "bad"
                    : "ok"
                }
              >
                {cfgMsg}
              </p>
            ) : null}

            <div className="form-grid">
              <label>
                Provider name
                <input value={providerName} onChange={(e) => setProviderName(e.target.value)} />
              </label>
              <label>
                Base URL
                <input
                  value={providerBaseUrl}
                  onChange={(e) => setProviderBaseUrl(e.target.value)}
                />
              </label>
              <button type="button" onClick={() => void createProvider()} disabled={cfgBusy}>
                新增 Provider
              </button>
            </div>

            <div className="form-grid">
              <label>
                Provider
                <select
                  value={modelProviderId}
                  onChange={(e) => setModelProviderId(e.target.value)}
                >
                  <option value="">选择…</option>
                  {providers.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Model name
                <input value={modelName} onChange={(e) => setModelName(e.target.value)} />
              </label>
              <label>
                Wire id
                <input value={modelWireId} onChange={(e) => setModelWireId(e.target.value)} />
              </label>
              <button type="button" onClick={() => void createModel()} disabled={cfgBusy}>
                新增 Model
              </button>
            </div>

            <div className="form-grid">
              <label>
                Group name
                <input value={groupName} onChange={(e) => setGroupName(e.target.value)} />
              </label>
              <label>
                Slug
                <input value={groupSlug} onChange={(e) => setGroupSlug(e.target.value)} />
              </label>
              <label>
                Strategy
                <select
                  value={groupStrategy}
                  onChange={(e) => setGroupStrategy(e.target.value as "order" | "rotate")}
                >
                  <option value="order">order</option>
                  <option value="rotate">rotate</option>
                </select>
              </label>
              <label>
                Member model
                <select value={groupModelId} onChange={(e) => setGroupModelId(e.target.value)}>
                  <option value="">选择…</option>
                  {models.map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.name} ({m.wireId})
                    </option>
                  ))}
                </select>
              </label>
              <button type="button" onClick={() => void createGroup()} disabled={cfgBusy}>
                新增 Group
              </button>
            </div>

            <h3>Providers</h3>
            <ul className="list">
              {providers.length === 0 ? <li className="muted">暂无</li> : null}
              {providers.map((p) => (
                <li key={p.id}>
                  <div>
                    <strong>{p.name}</strong>
                    <span className="mono muted"> {p.protocol}</span>
                    <div className="mono muted">{p.baseUrl}</div>
                  </div>
                  <button
                    type="button"
                    className="danger"
                    onClick={() => void removeProvider(p.id)}
                    disabled={cfgBusy}
                  >
                    删除
                  </button>
                </li>
              ))}
            </ul>

            <h3>Models</h3>
            <ul className="list">
              {models.length === 0 ? <li className="muted">暂无</li> : null}
              {models.map((m) => (
                <li key={m.id}>
                  <div>
                    <strong>{m.name}</strong>
                    <span className="mono muted"> {m.wireId}</span>
                  </div>
                  <span className="muted">{m.enabled ? "on" : "off"}</span>
                </li>
              ))}
            </ul>

            <h3>Groups</h3>
            <ul className="list">
              {groups.length === 0 ? <li className="muted">暂无</li> : null}
              {groups.map((g) => (
                <li key={g.id}>
                  <div>
                    <strong>{g.name}</strong>
                    <span className="mono muted"> group/{g.slug}</span>
                    <div className="muted">strategy={g.strategy}</div>
                  </div>
                  <div className="row-actions">
                    <button
                      type="button"
                      onClick={() =>
                        void patchGroupStrategy(g.id, g.strategy === "order" ? "rotate" : "order")
                      }
                      disabled={cfgBusy}
                    >
                      切换策略
                    </button>
                    <button
                      type="button"
                      className="danger"
                      onClick={() => void removeGroup(g.id)}
                      disabled={cfgBusy}
                    >
                      删除
                    </button>
                  </div>
                </li>
              ))}
            </ul>

            <h3>/v1/models</h3>
            <ul className="list">
              {!modelCatalog?.data?.length ? <li className="muted">空</li> : null}
              {modelCatalog?.data?.map((m) => (
                <li key={m.id}>
                  <code>{m.id}</code>
                  <span className="muted"> {m.polyroute?.kind ?? m.owned_by}</span>
                </li>
              ))}
            </ul>
          </section>
        </>
      ) : (
        <section className="card">
          <h2>{NAV.find((n) => n.id === nav)?.label}</h2>
          <p className="muted">占位：切片 3 先落地设置页 CRUD，其它导航稍后。</p>
        </section>
      )}

      <nav className="nav" aria-label="主导航">
        {NAV.map((item) => (
          <button
            key={item.id}
            type="button"
            className={nav === item.id ? "active" : undefined}
            onClick={() => setNav(item.id)}
          >
            {item.label}
          </button>
        ))}
      </nav>
    </div>
  );
}
