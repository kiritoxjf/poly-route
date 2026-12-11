import {
  gatewayBaseUrl,
  type HealthResponse,
  type Model,
  type Provider,
  type RoutingGroup,
} from "@polyroute/core";
import { type FormEvent, useCallback, useEffect, useState } from "react";
import { ProviderDialog, type ProviderDraft } from "./provider-dialog.js";

const NAV = [
  { id: "chat", label: "对话", icon: "M4 4h16v12H9l-5 4z M8 8h8 M8 12h5" },
  { id: "providers", label: "模型供应商", icon: "M4 5h16v6H4z M4 13h16v6H4z M7 8h1 M7 16h1" },
  {
    id: "groups",
    label: "路由组",
    icon: "M12 9v4 M6 16v-3h12v3 M9 4h6v5H9z M3 16h6v4H3z M15 16h6v4h-6z",
  },
  {
    id: "extensions",
    label: "扩展",
    icon: "M4 4h6v6H4z M14 4h6v6h-6z M4 14h6v6H4z M17 14v6 M14 17h6",
  },
  { id: "gateway", label: "网关", icon: "M4 4h16v16H4z M8 9l3 3-3 3 M13 15h3" },
] as const;

type NavId = (typeof NAV)[number]["id"];
type CatalogEntry = { id: string; owned_by?: string; polyroute?: { kind: string } };
type Feedback = { kind: "error" | "success"; text: string };
type DiscoveredModel = { wireId: string; existing: boolean };

const GATEWAY_URL = gatewayBaseUrl();

async function api<T>(path: string, init?: RequestInit): Promise<T> {
  const response = await fetch(`${GATEWAY_URL}${path}`, {
    ...init,
    headers: init?.body ? { "content-type": "application/json" } : undefined,
  });
  if (!response.ok) {
    const body = (await response.json().catch(() => null)) as {
      issues?: Array<{ message?: string }>;
      message?: string;
      error?: string;
    } | null;
    throw new Error(
      body?.issues?.[0]?.message ?? body?.message ?? body?.error ?? `HTTP ${response.status}`,
    );
  }
  return (await response.json()) as T;
}

function errorMessage(error: unknown) {
  return error instanceof Error ? error.message : String(error);
}

export function App() {
  const [nav, setNav] = useState<NavId>("providers");
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [healthError, setHealthError] = useState("");
  const [checking, setChecking] = useState(true);
  const [providers, setProviders] = useState<Provider[]>([]);
  const [models, setModels] = useState<Model[]>([]);
  const [groups, setGroups] = useState<RoutingGroup[]>([]);
  const [catalog, setCatalog] = useState<CatalogEntry[]>([]);
  const [selectedId, setSelectedId] = useState("");
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [loaded, setLoaded] = useState(false);
  const [feedback, setFeedback] = useState<Feedback | null>(null);
  const [providerDialogOpen, setProviderDialogOpen] = useState(false);
  const [addingModel, setAddingModel] = useState(false);
  const [discovering, setDiscovering] = useState(false);
  const [discoveredModels, setDiscoveredModels] = useState<DiscoveredModel[] | null>(null);
  const [selectedWireIds, setSelectedWireIds] = useState<string[]>([]);
  const [addingGroup, setAddingGroup] = useState(false);

  const page = NAV.find((item) => item.id === nav);
  const provider = providers.find((item) => item.id === selectedId) ?? providers[0];
  const providerModels = models.filter((model) => model.providerId === provider?.id);
  const controlsBusy = busy || loading;

  const checkHealth = useCallback(async () => {
    setChecking(true);
    try {
      setHealth(await api<HealthResponse>("/health"));
      setHealthError("");
    } catch (error) {
      setHealth(null);
      setHealthError(errorMessage(error));
    } finally {
      setChecking(false);
    }
  }, []);

  const loadConfig = useCallback(async () => {
    const [providerList, modelList, groupList, modelCatalog] = await Promise.all([
      api<{ items: Provider[] }>("/v1/config/providers"),
      api<{ items: Model[] }>("/v1/config/models"),
      api<{ items: RoutingGroup[] }>("/v1/config/groups"),
      api<{ data: CatalogEntry[] }>("/v1/models"),
    ]);
    setProviders(providerList.items);
    setModels(modelList.items);
    setGroups(groupList.items);
    setCatalog(modelCatalog.data);
    setLoaded(true);
  }, []);

  const refresh = useCallback(async () => {
    setLoading(true);
    setFeedback(null);
    try {
      await loadConfig();
    } catch (error) {
      setFeedback({ kind: "error", text: `无法读取网关配置。${errorMessage(error)}` });
    } finally {
      setLoading(false);
    }
  }, [loadConfig]);

  useEffect(() => {
    void checkHealth();
    void refresh();
  }, [checkHealth, refresh]);

  async function updateConfig(action: () => Promise<void>, success: string) {
    setBusy(true);
    setFeedback(null);
    try {
      await action();
      try {
        await loadConfig();
        setFeedback({ kind: "success", text: success });
      } catch {
        setFeedback({ kind: "error", text: `${success}，列表刷新失败，请重试刷新。` });
      }
    } catch (error) {
      setFeedback({ kind: "error", text: errorMessage(error) });
    } finally {
      setBusy(false);
    }
  }

  function resetDiscovery() {
    setDiscovering(false);
    setDiscoveredModels(null);
    setSelectedWireIds([]);
  }

  async function saveProvider(draft: ProviderDraft) {
    const created = await api<Provider>("/v1/config/providers", {
      method: "POST",
      body: JSON.stringify(draft),
    });
    setProviders((items) => [...items, created]);
    setSelectedId(created.id);
    setAddingModel(false);
    resetDiscovery();
    setProviderDialogOpen(false);
    setLoaded(true);
    setFeedback({ kind: "success", text: "供应商已添加" });
  }

  async function discoverModels(providerId: string) {
    if (controlsBusy || discovering) return;
    setDiscovering(true);
    setFeedback(null);
    setAddingModel(false);
    try {
      const result = await api<{ models: DiscoveredModel[] }>(
        `/v1/config/providers/${encodeURIComponent(providerId)}/discover`,
        { method: "POST" },
      );
      setDiscoveredModels(result.models);
      setSelectedWireIds(result.models.filter((item) => !item.existing).map((item) => item.wireId));
      if (!result.models.length) {
        setFeedback({ kind: "error", text: "上游未返回可用模型。" });
      }
    } catch (error) {
      setDiscoveredModels(null);
      setSelectedWireIds([]);
      setFeedback({ kind: "error", text: errorMessage(error) });
    } finally {
      setDiscovering(false);
    }
  }

  function toggleDiscoveredModel(wireId: string) {
    setSelectedWireIds((prev) =>
      prev.includes(wireId) ? prev.filter((item) => item !== wireId) : [...prev, wireId],
    );
  }

  function enableDiscoveredModels(providerId: string) {
    const picks = (discoveredModels ?? []).filter(
      (item) => !item.existing && selectedWireIds.includes(item.wireId),
    );
    if (!picks.length) {
      setFeedback({ kind: "error", text: "请先勾选要启用的模型。" });
      return;
    }
    void updateConfig(async () => {
      for (const item of picks) {
        await api("/v1/config/models", {
          method: "POST",
          body: JSON.stringify({
            providerId,
            wireId: item.wireId,
            name: item.wireId,
            source: "discovered",
          }),
        });
      }
      resetDiscovery();
    }, `已启用 ${picks.length} 个模型`);
  }

  function addModel(event: FormEvent<HTMLFormElement>, providerId: string) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const wireId = String(fields.get("wireId") ?? "").trim();
    const name = String(fields.get("name") ?? "").trim();
    if (!wireId) {
      setFeedback({ kind: "error", text: "请输入模型 ID。" });
      return;
    }
    void updateConfig(async () => {
      await api("/v1/config/models", {
        method: "POST",
        body: JSON.stringify({ providerId, wireId, name: name || wireId }),
      });
      setAddingModel(false);
    }, "模型已添加");
  }

  function addGroup(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const name = String(fields.get("name") ?? "").trim();
    if (!name) {
      setFeedback({ kind: "error", text: "请输入路由组名称。" });
      return;
    }
    void updateConfig(async () => {
      await api("/v1/config/groups", {
        method: "POST",
        body: JSON.stringify({
          name,
          slug: fields.get("slug"),
          strategy: fields.get("strategy"),
          modelId: fields.get("modelId"),
        }),
      });
      setAddingGroup(false);
    }, "路由组已添加");
  }

  function removeEntity(entity: "providers" | "groups", id: string, name: string) {
    if (!window.confirm(`删除「${name}」？`)) return;
    void updateConfig(async () => {
      await api(`/v1/config/${entity}/${encodeURIComponent(id)}`, { method: "DELETE" });
      if (entity === "providers") setAddingModel(false);
    }, "已删除");
  }

  function switchStrategy(group: RoutingGroup) {
    void updateConfig(async () => {
      await api(`/v1/config/groups/${encodeURIComponent(group.id)}`, {
        method: "PATCH",
        body: JSON.stringify({ strategy: group.strategy === "order" ? "rotate" : "order" }),
      });
    }, "路由策略已更新");
  }

  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <span className="brand-mark" aria-hidden="true">
            P
          </span>
          PolyRoute
        </div>
        <nav className="nav" aria-label="主导航">
          {NAV.map((item) => (
            <button
              key={item.id}
              type="button"
              aria-current={nav === item.id ? "page" : undefined}
              onClick={() => {
                setNav(item.id);
                setFeedback(null);
              }}
            >
              <svg
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.6"
                strokeLinecap="round"
                strokeLinejoin="round"
                aria-hidden="true"
              >
                <path d={item.icon} />
              </svg>
              {item.label}
            </button>
          ))}
        </nav>
        <button className="sidebar-status" type="button" onClick={() => setNav("gateway")}>
          <span className={health?.ok ? "status-dot online" : "status-dot"} />
          {checking ? "检查网关…" : health?.ok ? "网关在线" : "网关未连接"}
        </button>
      </aside>

      <main className="workspace">
        <header className="page-header">
          <h1>{page?.label}</h1>
          <div className="row-actions">
            {nav === "providers" || nav === "groups" || nav === "gateway" ? (
              <button
                type="button"
                disabled={controlsBusy || (nav === "gateway" && checking)}
                onClick={() => {
                  if (nav === "gateway") void checkHealth();
                  void refresh();
                }}
              >
                刷新
              </button>
            ) : null}
            {nav === "providers" && (
              <button
                type="button"
                className="primary"
                disabled={controlsBusy}
                onClick={() => setProviderDialogOpen(true)}
              >
                ＋ 添加供应商
              </button>
            )}
            {nav === "groups" && (
              <button
                type="button"
                className="primary"
                disabled={controlsBusy || !models.length || addingGroup}
                onClick={() => setAddingGroup(true)}
              >
                ＋ 添加路由组
              </button>
            )}
          </div>
        </header>

        <div className="page-body">
          {feedback && (nav === "providers" || nav === "groups" || nav === "gateway") && (
            <p
              className={`feedback ${feedback.kind}`}
              role={feedback.kind === "error" ? "alert" : "status"}
            >
              {feedback.text}
            </p>
          )}
          {nav === "providers" &&
            (provider ? (
              <div className="provider-layout">
                <section className="provider-index" aria-label="供应商列表">
                  <h2>
                    供应商 <span>{providers.length}</span>
                  </h2>
                  <ul className="provider-list">
                    {providers.map((item) => (
                      <li key={item.id}>
                        <button
                          type="button"
                          aria-pressed={provider.id === item.id}
                          onClick={() => {
                            setSelectedId(item.id);
                            setAddingModel(false);
                            resetDiscovery();
                          }}
                        >
                          <span className="monogram" aria-hidden="true">
                            {item.name.slice(0, 2)}
                          </span>
                          <span className="provider-name">
                            <strong>{item.name}</strong>
                            <small>
                              {models.filter((model) => model.providerId === item.id).length} 个模型
                            </small>
                          </span>
                        </button>
                      </li>
                    ))}
                  </ul>
                </section>
                <section className="surface provider-detail" aria-label="供应商详情">
                  <div className="section-heading">
                    <div>
                      <h2>{provider.name}</h2>
                      <p className="muted">
                        {provider.protocol} · {provider.enabled ? "已启用" : "已停用"}
                      </p>
                    </div>
                    <button
                      type="button"
                      className="danger"
                      disabled={controlsBusy}
                      onClick={() => removeEntity("providers", provider.id, provider.name)}
                    >
                      删除供应商
                    </button>
                  </div>
                  <dl className="meta">
                    <div>
                      <dt>API 地址</dt>
                      <dd>
                        <code>{provider.baseUrl}</code>
                      </dd>
                    </div>
                    {provider.apiKeys.length > 0 && (
                      <div>
                        <dt>API Key 环境变量</dt>
                        <dd>
                          {provider.apiKeys.map((key) => (
                            <code key={key.id}>POLYROUTE_KEY_{key.id}</code>
                          ))}
                        </dd>
                      </div>
                    )}
                  </dl>
                  <div className="section-heading model-heading">
                    <h3>
                      模型 <span className="muted">{providerModels.length}</span>
                    </h3>
                    <div className="row-actions">
                      <button
                        type="button"
                        disabled={controlsBusy || discovering}
                        onClick={() => void discoverModels(provider.id)}
                      >
                        {discovering ? "发现中…" : "发现模型"}
                      </button>
                      <button
                        type="button"
                        disabled={controlsBusy || addingModel || discovering}
                        onClick={() => {
                          resetDiscovery();
                          setAddingModel(true);
                        }}
                      >
                        ＋ 手动添加
                      </button>
                    </div>
                  </div>
                  {discoveredModels && (
                    <div className="discover-panel">
                      <div className="section-heading">
                        <div>
                          <h3>上游模型</h3>
                          <p className="muted">勾选后写入本地配置，已存在的模型不可重复添加。</p>
                        </div>
                        <div className="row-actions">
                          <button type="button" disabled={busy} onClick={resetDiscovery}>
                            关闭
                          </button>
                          <button
                            className="primary"
                            type="button"
                            disabled={controlsBusy || discovering}
                            onClick={() => enableDiscoveredModels(provider.id)}
                          >
                            启用所选
                          </button>
                        </div>
                      </div>
                      {discoveredModels.length === 0 ? (
                        <p className="muted">上游未返回模型。</p>
                      ) : (
                        <ul className="discover-list">
                          {discoveredModels.map((item) => (
                            <li key={item.wireId}>
                              <label>
                                <input
                                  type="checkbox"
                                  checked={item.existing || selectedWireIds.includes(item.wireId)}
                                  disabled={item.existing || controlsBusy}
                                  onChange={() => toggleDiscoveredModel(item.wireId)}
                                />
                                <code>{item.wireId}</code>
                                {item.existing ? <span className="muted">已启用</span> : null}
                              </label>
                            </li>
                          ))}
                        </ul>
                      )}
                    </div>
                  )}
                  {addingModel && (
                    <form
                      className="inline-form"
                      onSubmit={(event) => addModel(event, provider.id)}
                    >
                      <label>
                        模型 ID
                        <input name="wireId" placeholder="例如 gpt-4o-mini" required />
                      </label>
                      <label>
                        显示名称
                        <input name="name" placeholder="默认使用模型 ID" />
                      </label>
                      <div className="row-actions">
                        <button type="button" disabled={busy} onClick={() => setAddingModel(false)}>
                          取消
                        </button>
                        <button className="primary" type="submit" disabled={controlsBusy}>
                          保存模型
                        </button>
                      </div>
                    </form>
                  )}
                  {!providerModels.length && !addingModel && !discoveredModels && (
                    <p className="muted">
                      先发现上游模型并勾选启用，或手动添加模型 ID，即可在路由组里选择。
                    </p>
                  )}
                  {providerModels.length > 0 && (
                    <ul className="data-list">
                      {providerModels.map((model) => (
                        <li key={model.id}>
                          <div>
                            <strong>{model.name}</strong>
                            <br />
                            <code>{model.wireId}</code>
                          </div>
                          <span className="muted">
                            {model.source === "discovered" ? "已发现 · " : ""}
                            {model.enabled ? "已启用" : "已停用"}
                          </span>
                        </li>
                      ))}
                    </ul>
                  )}
                </section>
              </div>
            ) : (
              <section className="empty-state">
                <h2>
                  {loading ? "正在读取供应商…" : loaded ? "添加第一个供应商" : "无法读取供应商"}
                </h2>
                <p className="muted">
                  {loaded
                    ? "选择常用供应商预设，或配置自己的 OpenAI 兼容端点。"
                    : !loading
                      ? "启动本地网关后，点击刷新重试。"
                      : ""}
                </p>
                {loaded && !loading && (
                  <button
                    type="button"
                    className="primary"
                    onClick={() => setProviderDialogOpen(true)}
                  >
                    添加供应商
                  </button>
                )}
              </section>
            ))}

          {nav === "groups" && (
            <section className="surface" aria-label="路由组配置">
              {addingGroup && (
                <form className="inline-form" onSubmit={addGroup}>
                  <label>
                    路由组名称
                    <input name="name" required />
                  </label>
                  <label>
                    网关标识
                    <input name="slug" placeholder="例如 primary" />
                  </label>
                  <label>
                    策略
                    <select name="strategy">
                      <option value="order">按顺序（order）</option>
                      <option value="rotate">轮询（rotate）</option>
                    </select>
                  </label>
                  <label>
                    成员模型
                    <select name="modelId" required>
                      {models.map((model) => (
                        <option key={model.id} value={model.id}>
                          {model.name} ({model.wireId})
                        </option>
                      ))}
                    </select>
                  </label>
                  <div className="row-actions">
                    <button type="button" disabled={busy} onClick={() => setAddingGroup(false)}>
                      取消
                    </button>
                    <button type="submit" className="primary" disabled={controlsBusy}>
                      保存路由组
                    </button>
                  </div>
                </form>
              )}
              {!groups.length && !addingGroup && (
                <p className="muted">
                  {loading
                    ? "正在读取路由组…"
                    : !loaded
                      ? "启动本地网关后刷新。"
                      : models.length
                        ? "添加一个路由组来管理模型的调用顺序。"
                        : "请先到模型供应商页添加模型。"}
                </p>
              )}
              {groups.length > 0 && (
                <ul className="data-list">
                  {groups.map((group) => (
                    <li key={group.id}>
                      <div>
                        <strong>{group.name}</strong>
                        <br />
                        <code>group/{group.slug}</code>
                        <p className="muted">
                          {group.strategy} · {group.members.length} 个成员
                        </p>
                      </div>
                      <div className="row-actions">
                        <button
                          type="button"
                          disabled={controlsBusy}
                          onClick={() => switchStrategy(group)}
                        >
                          切换策略
                        </button>
                        <button
                          type="button"
                          className="danger"
                          disabled={controlsBusy}
                          onClick={() => removeEntity("groups", group.id, group.name)}
                        >
                          删除
                        </button>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          )}

          {nav === "gateway" && (
            <>
              <section className="surface">
                <h2>连接状态</h2>
                <dl className="meta">
                  <div>
                    <dt>网关地址</dt>
                    <dd>
                      <code>{GATEWAY_URL}</code>
                    </dd>
                  </div>
                  <div>
                    <dt>健康检查</dt>
                    <dd>
                      <code>{GATEWAY_URL}/health</code>
                    </dd>
                  </div>
                  <div>
                    <dt>状态</dt>
                    <dd>
                      {checking
                        ? "检查中…"
                        : health?.ok
                          ? `在线 · v${health.version}`
                          : healthError || "未就绪"}
                    </dd>
                  </div>
                </dl>
                {!checking && !health?.ok && (
                  <p className="muted">
                    启动网关后刷新：<code>pnpm --filter @polyroute/desktop dev:gateway</code>
                  </p>
                )}
              </section>
              <section className="surface">
                <h2>
                  可用模型 <code>/v1/models</code>
                </h2>
                {catalog.length ? (
                  <ul className="data-list">
                    {catalog.map((entry) => (
                      <li key={entry.id}>
                        <code>{entry.id}</code>
                        <span className="muted">{entry.polyroute?.kind ?? entry.owned_by}</span>
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p className="muted">{loading ? "正在读取模型…" : "暂无可用模型。"}</p>
                )}
              </section>
            </>
          )}

          {nav === "chat" && (
            <section className="empty-state">
              <h2>对话界面开发中</h2>
              <p className="muted">目前可通过网关调用非流式对话接口。</p>
              <button type="button" onClick={() => setNav("gateway")}>
                查看网关
              </button>
            </section>
          )}
          {nav === "extensions" && (
            <section className="empty-state">
              <h2>扩展管理开发中</h2>
              <p className="muted">Skill 和插件将在这里管理。</p>
            </section>
          )}
        </div>
      </main>
      {providerDialogOpen && (
        <ProviderDialog onClose={() => setProviderDialogOpen(false)} onSave={saveProvider} />
      )}
    </div>
  );
}
