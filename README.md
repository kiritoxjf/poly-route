# PolyRoute

> poly = 多供应商；route = 核心能力。

把多家模型供应商（含自定义 API）统一进一个工作台：用**路由组**决定怎么调模型，用**对话**直接选模型或组，用 **Skill** 与**插件**扩展能力——安卓与桌面共用同一套配置。

## 状态

**Step 5 monorepo 骨架已落地**（2026-12-04）。Step 1–4 文档已确认。本机暂无 Rust：桌面网关先用 Node stub（`:8787`）；装好 Rust 后再编 Tauri。

## 技术选型

| 端 | 方案 | MVP 职责 |
|---|---|---|
| 桌面 | Tauri 2 + React (TS) | 权威全功能：Provider / 路由组 / 对话 / Skill / MCP / OpenAI 兼容网关 |
| 安卓 | React Native（Expo） | 纯客户端：对话、选组、Skill 浏览、远程 MCP / 桌面工具桥 |
| 共享 | `packages/core`（TS + Zod） | 类型、schema、API client、配置导入导出 |

## 仓库结构

```
apps/desktop/     # Vite + React；src-tauri/ 骨架；scripts/gateway-stub.mjs
apps/android/     # Expo RN；连桌面 /health 占位
packages/core/    # 共享常量、Health client（Step 6 扩 schema）
docs/             # 设计文档与简规
```

## 本地开发

前置：Node ≥ 20、pnpm 9.15（`corepack enable`）。Tauri 原生窗口需另装 Rust；当前可用浏览器 + 网关 stub。

```bash
pnpm install
pnpm --filter @polyroute/core build

# 终端 1：网关 stub（127.0.0.1:8787）
pnpm --filter @polyroute/desktop dev:gateway

# 终端 2：桌面前端（http://localhost:1420）
pnpm dev:desktop

# 安卓（另开终端）
pnpm dev:android
```

探测健康检查：

```bash
curl -s http://127.0.0.1:8787/health
# {"ok":true,"version":"0.0.0-stub","uptimeMs":…}
```

## 文档

- [产品设计方案](docs/product-design-v1.md)
- [数据模型 v0.3](docs/data-model-v0.3.md) — 已确认
- [同步 MVP](docs/sync-mvp.md)
- [线框 v0.3](docs/wireframes-v0.3.md)
- [路由运行时](docs/routing-runtime.md) — 已确认
- [Magpie 参考](docs/magpie-reference.md)
- [交接与下一步](docs/HANDOFF.md)
