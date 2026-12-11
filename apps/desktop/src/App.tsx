import {
  gatewayBaseUrl,
  type HealthResponse,
  type Model,
  type Provider,
  type RoutingGroup,
} from "@polyroute/core";
import { type FormEvent, useCallback, useEffect, useState } from "react";
import { Icon, type Theme, Titlebar } from "./desktop-chrome.js";
import {
  endpointHost,
  PRESETS,
  ProviderDialog,
  type ProviderDraft,
  ProviderIcon,
} from "./provider-dialog.js";

const NAV = [
  { id: "chat", label: "对话" },
  { id: "providers", label: "模型供应商" },
  { id: "groups", label: "路由组" },
  { id: "extensions", label: "扩展" },
  { id: "gateway", label: "网关" },
] as const;

type NavId = (typeof NAV)[number]["id"];
type CatalogEntry = { id: string; owned_by?: string; polyroute?: { kind: string } };
type Feedback = { kind: "error" | "success"; text: string };
type DiscoveredModel = { wireId: string; existing: boolean };

const GATEWAY_URL = gatewayBaseUrl();
const GATEWAY_ENDPOINT = new URL(GATEWAY_URL).host;
const THEME_KEY = "polyroute.theme";

type Probe = { state: "pending" | "success" | "error"; text: string };

function formatUptime(ms: number) {
  const seconds = Math.floor(ms / 1000);
  return [Math.floor(seconds / 3600), Math.floor((seconds % 3600) / 60), seconds % 60]
    .map((part) => String(part).padStart(2, "0"))
    .join(":");
}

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
  const [theme, setTheme] = useState<Theme>(() =>
    localStorage.getItem(THEME_KEY) === "light" ? "light" : "dark",
  );
  const [search, setSearch] = useState("");
  const [addPreset, setAddPreset] = useState<string | null>(null);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [groupId, setGroupId] = useState("");
  const [probes, setProbes] = useState<Record<string, Probe | undefined>>({});
  const [addingModel, setAddingModel] = useState(false);
  const [discovering, setDiscovering] = useState(false);
  const [discoveredModels, setDiscoveredModels] = useState<DiscoveredModel[] | null>(null);
  const [selectedWireIds, setSelectedWireIds] = useState<string[]>([]);
  const [addingGroup, setAddingGroup] = useState(false);

  const page = NAV.find((item) => item.id === nav);
  const provider = providers.find((item) => item.id === editingId);
  const providerModels = models.filter((model) => model.providerId === provider?.id);
  const currentProviderId =
    providers.find((item) => item.id === selectedId)?.id ?? providers[0]?.id;
  const group = groups.find((item) => item.id === groupId) ?? groups[0];
  const controlsBusy = busy || loading;
  const query = search.trim().toLowerCase();
  const visibleProviders = providers.filter((item) =>
    `${item.name} ${item.baseUrl}`.toLowerCase().includes(query),
  );

  function toggleTheme() {
    const next = theme === "dark" ? "light" : "dark";
    setTheme(next);
    localStorage.setItem(THEME_KEY, next);
  }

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

  function closeEditor() {
    setEditingId(null);
    setAddingModel(false);
    resetDiscovery();
    setFeedback(null);
  }

  async function saveProvider(draft: ProviderDraft, discover: boolean) {
    const created = await api<Provider>("/v1/config/providers", {
      method: "POST",
      body: JSON.stringify(draft),
    });
    setProviders((items) => [...items, created]);
    setSelectedId(created.id);
    setAddPreset(null);
    setLoaded(true);
    setFeedback({ kind: "success", text: "供应商已添加" });
    if (discover) {
      setEditingId(created.id);
      await discoverModels(created.id);
    }
  }

  async function editProvider(item: Provider, draft: ProviderDraft) {
    const updated = await api<Provider>(`/v1/config/providers/${encodeURIComponent(item.id)}`, {
      method: "PATCH",
      body: JSON.stringify({ name: draft.name, baseUrl: draft.baseUrl }),
    });
    setProviders((items) => items.map((entry) => (entry.id === updated.id ? updated : entry)));
    setProbes((prev) => ({ ...prev, [item.id]: undefined }));
    resetDiscovery();
    setFeedback({ kind: "success", text: "配置已保存" });
  }

  function setProviderEnabled(item: Provider, enabled: boolean) {
    void updateConfig(
      async () => {
        await api(`/v1/config/providers/${encodeURIComponent(item.id)}`, {
          method: "PATCH",
          body: JSON.stringify({ enabled }),
        });
      },
      enabled ? "供应商已启用" : "供应商已停用",
    );
  }

  async function testProvider(item: Provider) {
    const started = performance.now();
    setProbes((prev) => ({ ...prev, [item.id]: { state: "pending", text: "测试中…" } }));
    try {
      await api(`/v1/config/providers/${encodeURIComponent(item.id)}/discover`, { method: "POST" });
      setProbes((prev) => ({
        ...prev,
        [item.id]: {
          state: "success",
          text: `已连接 · ${Math.round(performance.now() - started)} ms`,
        },
      }));
    } catch (error) {
      const message = errorMessage(error);
      const text = /returned 40[13]$/.test(message)
        ? "密钥无效或无权限"
        : message.includes("POLYROUTE_KEY")
          ? "未配置密钥"
          : "连接失败";
      setProbes((prev) => ({ ...prev, [item.id]: { state: "error", text } }));
    }
  }

  async function discoverModels(providerId: string) {
    if (discovering) return;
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
    <div className="shell" data-theme={theme} data-page={nav}>
      <Titlebar theme={theme} onToggle={toggleTheme} />
      <aside className="sidebar">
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
              <Icon name={item.id} theme={theme} />
              {item.label}
            </button>
          ))}
        </nav>
        <button
          className="sidebar-status"
          type="button"
          onClick={() => {
            setNav("gateway");
            setFeedback(null);
          }}
        >
          <span className={`status-dot${health?.ok ? " online" : ""}`} />
          {checking
            ? "检查网关…"
            : health?.ok
              ? `网关已连接 · :${new URL(GATEWAY_URL).port}`
              : "网关未连接"}
        </button>
      </aside>
      <main className="workspace">
        <header className="page-header">
          {nav === "providers" ? (
            <div className="breadcrumbs">
              <span>模型</span>
              <span aria-hidden="true">/</span>
              <h1>供应商</h1>
            </div>
          ) : (
            <div className="row-actions">
              <h1>{page?.label}</h1>
              {nav === "gateway" && (
                <span className={`badge gateway-status${health?.ok ? " online" : ""}`}>
                  <span className={`status-dot${health?.ok ? " online" : ""}`} />
                  {checking ? "检查中…" : health?.ok ? `运行中 · ${GATEWAY_ENDPOINT}` : "未连接"}
                </span>
              )}
            </div>
          )}
          <div className="row-actions header-actions">
            {nav === "providers" && (
              <label className="header-search">
                <Icon name="search" theme={theme} />
                <input
                  type="search"
                  aria-label="查找已添加供应商"
                  placeholder="查找已添加供应商…"
                  value={search}
                  onChange={(event) => setSearch(event.target.value)}
                />
              </label>
            )}
            {(nav === "providers" || nav === "groups" || nav === "gateway") && (
              <button
                type="button"
                disabled={controlsBusy || checking}
                onClick={() => {
                  void checkHealth();
                  void refresh();
                }}
              >
                <Icon name="refresh" theme={theme} />
                刷新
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
          {feedback && !provider && (
            <p
              className={`feedback ${feedback.kind}`}
              role={feedback.kind === "error" ? "alert" : "status"}
            >
              {feedback.text}
            </p>
          )}
          {nav === "providers" && (
            <>
              <section className="provider-directory" aria-labelledby="provider-list-title">
                <div className="section-caption">
                  <h2 id="provider-list-title">
                    已添加的供应商（{providers.filter((item) => item.enabled).length} 启用）
                  </h2>
                  {providers.length > 0 && <span>点击「编辑」在弹窗中修改配置</span>}
                </div>
                {visibleProviders.length > 0 ? (
                  <ul className="provider-rows">
                    {visibleProviders.map((item) => {
                      const selected = currentProviderId === item.id;
                      const assignedModels = models.filter(
                        (model) => model.providerId === item.id && model.enabled,
                      );
                      const summary = `${endpointHost(item.baseUrl)} · ${assignedModels.length} 个模型${assignedModels.length ? ` (${assignedModels.map((model) => model.wireId).join(", ")})` : ""}`;
                      const probe = probes[item.id];
                      return (
                        <li key={item.id} className="provider-row" data-selected={selected}>
                          <ProviderIcon name={item.name} theme={theme} />
                          <div className="provider-summary">
                            <div className="provider-title">
                              <strong>{item.name}</strong>
                              {selected && <span className="badge selected">当前选中</span>}
                              <span className="badge">
                                {item.protocol === "openai-chat" ? "OpenAI 兼容" : item.protocol}
                              </span>
                            </div>
                            <code title={summary}>{summary}</code>
                          </div>
                          <div className="provider-actions">
                            <span
                              className="probe-status"
                              data-state={item.enabled ? probe?.state : undefined}
                              role="status"
                            >
                              <span
                                className={`status-dot${item.enabled && probe?.state === "success" ? " online" : ""}`}
                              />
                              {item.enabled ? (probe?.text ?? "未测试") : "已停用"}
                            </span>
                            <button
                              type="button"
                              className={selected ? "outline-accent" : undefined}
                              disabled={controlsBusy || probe?.state === "pending"}
                              aria-label={`测试连接 ${item.name}`}
                              onClick={() => void testProvider(item)}
                            >
                              测试连接
                            </button>
                            <button
                              type="button"
                              disabled={controlsBusy || probe?.state === "pending"}
                              aria-label={`编辑 ${item.name}`}
                              onClick={() => {
                                setSelectedId(item.id);
                                setFeedback(null);
                                setEditingId(item.id);
                              }}
                            >
                              编辑
                            </button>
                            <input
                              type="checkbox"
                              aria-label={`启用 ${item.name}`}
                              checked={item.enabled}
                              disabled={controlsBusy}
                              onChange={(event) => setProviderEnabled(item, event.target.checked)}
                            />
                          </div>
                        </li>
                      );
                    })}
                  </ul>
                ) : (
                  <section className="empty-state">
                    <h2>
                      {loading
                        ? "正在读取供应商…"
                        : !loaded
                          ? "无法读取供应商"
                          : providers.length
                            ? "没有匹配的供应商"
                            : "添加第一个供应商"}
                    </h2>
                    {!loading && (
                      <p className="muted">
                        {!loaded
                          ? "启动本地网关后，点击刷新重试。"
                          : providers.length
                            ? "试试其他名称或接口地址。"
                            : "从下方选择预设，或添加自己的 OpenAI 兼容端点。"}
                      </p>
                    )}
                  </section>
                )}
              </section>
              <section className="quick-add" aria-labelledby="quick-add-title">
                <div className="section-caption">
                  <h2 id="quick-add-title">快速添加供应商</h2>
                </div>
                <button
                  type="button"
                  className="quick-custom"
                  disabled={controlsBusy}
                  onClick={() => setAddPreset("custom")}
                >
                  <Icon name="custom" theme={theme} />
                  添加自定义供应商
                </button>
                <div className="quick-presets">
                  {PRESETS.filter((item) => item.url).map((item) => (
                    <button
                      key={item.id}
                      type="button"
                      disabled={controlsBusy}
                      onClick={() => setAddPreset(item.id)}
                    >
                      <ProviderIcon name={item.name} theme={theme} />
                      <span>
                        <strong>{item.name}</strong>
                        <small>{endpointHost(item.url)}</small>
                      </span>
                    </button>
                  ))}
                </div>
              </section>
            </>
          )}
          {nav === "groups" && (
            <div className="group-layout">
              <section className="group-index" aria-label="路由组列表">
                <h2 className="section-caption">路由组列表（{groups.length}）</h2>
                {groups.length > 0 && (
                  <ul className="group-list">
                    {groups.map((item) => (
                      <li key={item.id}>
                        <button
                          className="group-entry"
                          type="button"
                          aria-pressed={!addingGroup && group?.id === item.id}
                          onClick={() => {
                            setGroupId(item.id);
                            setAddingGroup(false);
                            setFeedback(null);
                          }}
                        >
                          <span>
                            <strong>{item.name}</strong>
                            <br />
                            <code>group/{item.slug}</code>
                          </span>
                          <span className="badge">{item.members.length} 个成员</span>
                        </button>
                      </li>
                    ))}
                  </ul>
                )}
              </section>
              <section className="surface group-detail" aria-label="路由规则详情">
                {addingGroup ? (
                  <>
                    <h2>添加路由组</h2>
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
                  </>
                ) : group ? (
                  <>
                    <div className="section-heading">
                      <div>
                        <h2>{group.name}</h2>
                        <code>group/{group.slug}</code>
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
                    </div>
                    <dl className="meta">
                      <div>
                        <dt>路由策略</dt>
                        <dd>
                          {group.strategy === "order"
                            ? "按顺序"
                            : group.strategy === "rotate"
                              ? "轮询"
                              : group.strategy}
                        </dd>
                      </div>
                    </dl>
                    <h3>成员模型</h3>
                    <ol className="data-list">
                      {group.members.map((member) => {
                        const ref = member.ref;
                        const target =
                          ref.type === "model"
                            ? (models.find((model) => model.id === ref.modelId)?.wireId ??
                              ref.modelId)
                            : (groups.find((item) => item.id === ref.groupId)?.name ?? ref.groupId);
                        return (
                          <li key={member.id}>
                            <code>{target}</code>
                            <span className="badge">{member.enabled ? "启用" : "停用"}</span>
                          </li>
                        );
                      })}
                    </ol>
                  </>
                ) : (
                  <>
                    <h2>路由规则详情</h2>
                    <p className="muted">
                      {loading
                        ? "正在读取路由组…"
                        : !loaded
                          ? "启动本地网关后刷新。"
                          : models.length
                            ? "添加路由组来管理模型的调用顺序。"
                            : "请先到模型供应商页添加模型。"}
                    </p>
                  </>
                )}
              </section>
            </div>
          )}
          {nav === "gateway" && (
            <>
              <section className="gateway-metrics" aria-label="网关概览">
                <div className="surface metric">
                  <small>监听端点</small>
                  <code>{GATEWAY_ENDPOINT}</code>
                </div>
                <div className="surface metric">
                  <small>运行时长</small>
                  <strong>{health?.ok ? formatUptime(health.uptimeMs) : "—"}</strong>
                </div>
                <div className="surface metric">
                  <small>可用模型</small>
                  <strong>{loaded ? catalog.length : "—"}</strong>
                </div>
                <div className="surface metric">
                  <small>启用的供应商</small>
                  <strong>{loaded ? providers.filter((item) => item.enabled).length : "—"}</strong>
                </div>
              </section>
              <div className="gateway-layout">
                <section className="surface">
                  <h2>网关服务配置</h2>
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
                  <div className="section-heading">
                    <h2>可用模型</h2>
                    <code>/v1/models</code>
                  </div>
                  {catalog.length > 0 ? (
                    <ul className="data-list">
                      {catalog.map((entry) => (
                        <li key={entry.id}>
                          <code>{entry.id}</code>
                          <span className="muted">
                            {entry.polyroute?.kind === "group" ? "路由组" : "模型"}
                          </span>
                        </li>
                      ))}
                    </ul>
                  ) : (
                    <p className="muted">{loading ? "正在读取模型…" : "暂无可用模型。"}</p>
                  )}
                </section>
              </div>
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
      {addPreset !== null && (
        <ProviderDialog
          key="add-provider"
          initialPreset={addPreset}
          theme={theme}
          busy={controlsBusy}
          onClose={() => setAddPreset(null)}
          onSave={saveProvider}
        />
      )}
      {provider && (
        <ProviderDialog
          key={provider.id}
          provider={provider}
          theme={theme}
          busy={controlsBusy || discovering}
          onClose={closeEditor}
          onSave={(draft) => editProvider(provider, draft)}
        >
          <section className="provider-edit" aria-label="供应商模型">
            {feedback && (
              <p
                className={`feedback ${feedback.kind}`}
                role={feedback.kind === "error" ? "alert" : "status"}
              >
                {feedback.text}
              </p>
            )}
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
              <form className="inline-form" onSubmit={(event) => addModel(event, provider.id)}>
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
            <div className="row-actions provider-delete">
              <button
                type="button"
                className="danger"
                disabled={controlsBusy || discovering}
                onClick={() => removeEntity("providers", provider.id, provider.name)}
              >
                删除供应商
              </button>
            </div>
          </section>
        </ProviderDialog>
      )}
    </div>
  );
}
