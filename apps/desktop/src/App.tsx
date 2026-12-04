import { DEFAULT_GATEWAY, gatewayBaseUrl, type HealthResponse } from "@polyroute/core";
import { useCallback, useEffect, useState } from "react";

const healthUrl = `${gatewayBaseUrl()}/health`;

export function App() {
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [checking, setChecking] = useState(false);

  const check = useCallback(async () => {
    setChecking(true);
    setError(null);
    try {
      const res = await fetch(healthUrl);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      setHealth((await res.json()) as HealthResponse);
    } catch (e) {
      setHealth(null);
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setChecking(false);
    }
  }, []);

  useEffect(() => {
    void check();
  }, [check]);

  return (
    <div className="shell">
      <header className="top">
        <div>
          <p className="eyebrow">PolyRoute</p>
          <h1>桌面工作台</h1>
          <p className="muted">Step 5 骨架 · 网关健康检查占位</p>
        </div>
        <button type="button" onClick={() => void check()} disabled={checking}>
          {checking ? "检查中…" : "重新检查"}
        </button>
      </header>

      <section className="card">
        <h2>Gateway</h2>
        <dl>
          <div>
            <dt>地址</dt>
            <dd>
              <code>
                {DEFAULT_GATEWAY.host}:{DEFAULT_GATEWAY.port}
              </code>
            </dd>
          </div>
          <div>
            <dt>Health</dt>
            <dd>
              <code>{healthUrl}</code>
            </dd>
          </div>
          <div>
            <dt>状态</dt>
            <dd>
              {health ? (
                <span className="ok">
                  ok · v{health.version} · uptime {health.uptimeMs}ms
                </span>
              ) : (
                <span className="bad">{error ?? "未连接"}</span>
              )}
            </dd>
          </div>
        </dl>
        <p className="hint">
          开发期可先跑 <code>pnpm --filter @polyroute/desktop dev:gateway</code>（Node stub）。装好
          Rust 后改由 Tauri 进程托管同一端口。
        </p>
      </section>

      <nav className="nav">
        <span className="active">对话</span>
        <span>工作台</span>
        <span>扩展</span>
        <span>设置</span>
      </nav>
    </div>
  );
}
