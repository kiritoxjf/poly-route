# PolyRoute — 新会话交接

**项目名：** PolyRoute（poly = 多供应商；route = 核心能力；2026-12-04 已拍板）  
**主文档（必读）：** [`product-design-v1.md`](./product-design-v1.md)（标题 v0.2：功能点 + 技术选型 + 交接计划）

## 当前进度（2026-12-09）

- [x] 项目计划迁入本仓库 `D:\Project\polyroute\docs\`
- [x] 项目名敲定 **PolyRoute**
- [x] Step 1：`docs/data-model-v0.3.md` 已产出，2026-12-04 已确认
- [x] Step 2：`docs/sync-mvp.md` 完成（方案 A：脱敏配置包）
- [x] Step 3：`docs/wireframes-v0.3.md` 完成（三张主界面线框）
- [x] Step 4：`docs/routing-runtime.md` 完成；三项简化已随「开工」确认
- [x] Step 5：monorepo 骨架完成（`apps/desktop`、`apps/android`、`packages/core`；网关 Node stub `:8787`；Tauri Windows 原生环境已验证）
- [x] Step 6 切片 1：`packages/core` Zod schema + 本地 JSON `ConfigStore`（`ids`/`schema`/`validate`/`store`；typecheck+build 通过）
- [x] 项目规范：`docs/conventions.md`（已确认）+ 根目录 `AGENTS.md` + Biome（format/lint）
- [x] Commitlint + Husky（`commitlint.config.mjs` + `.husky/commit-msg`；EN Conventional Commits）
- [x] Step 6 切片 2：桌面 Node `FileAdapter` + Provider/Group CRUD 冒烟（`smoke:config` 通过）
- [x] Step 6 切片 3：网关 stub ConfigStore CRUD + `/v1/models` + Settings UI（`smoke:gateway` 通过）
- [x] Step 7：路由运行时 + 网关 `/v1/chat/completions` 非流式代理（`smoke:routing` / `smoke:chat` 通过）

## 已拍板（勿重新争论）

- 项目名：**PolyRoute**
- 形态：安卓 + 桌面
- 桌面：**Tauri 2 + React (TS)**
- 安卓：**React Native（建议 Expo）**
- MVP：**桌面 = 权威全功能（含 OpenAI 兼容网关）；安卓 = 纯客户端**（远程 MCP / 桌面工具桥）
- 复用：共用 `packages/core` TS 类型与 API client，**不强制一套 UI**
- 同步 MVP：方案 A 脱敏配置包（`docs/sync-mvp.md`）

## 数据模型已确认（2026-12-04）

- 路由组嵌套最多 **3 层**
- 删除 Provider 默认阻断，确认后级联
- 冷却时间持久化；轮询游标仅内存，重启归零
- 同步 MVP 只同步配置，不含聊天历史 / Skill 文件 / 插件二进制
- `smart` / `usage` 额度字段推迟到 v1.1

## 路由运行时已确认（2026-12-04，随「开工」）

- 嵌套组：**只展开叶子成员**，子组 strategy 不参与父组调度
- 流式：**已写出正文后不再 failover**
- 网关模型 id：组用 `group/<slug>`；模型优先 `wireId`，冲突则 `provider/<id>/<wireId>`
- MVP 策略：`order` / `rotate`；`smart` / `usage` 降级为 `order`；`sticky` 只留钩子

## Step 5 落地说明

| 路径 | 说明 |
|---|---|
| `packages/core` | Zod schema + `ConfigStore` + `DEFAULT_GATEWAY`/`fetchHealth`；`rotateCursor` 仅内存 |
| `apps/desktop` | Vite + React；`gateway-stub.mjs` → `:8787/health`；`src/fs/nodeFileAdapter.ts`；`smoke:config`；`src-tauri/` 骨架 |
| `apps/android` | Expo 空白 App + 网关 URL /health 探测屏 |
| 本机环境 | Node 26 + pnpm 9.15；Rust stable MSVC、Visual Studio C++ Build Tools、Windows SDK、WebView2 Runtime 已就绪 |

## 五大功能域

Provider（含自定义）→ Routing Group（order/rotate/smart…）→ Chat（可选模型或组）→ Skill（SKILL.md）→ 插件库（MCP + App Plugin）

## 下一步

1. Tauri shell 已完成 Windows 原生启动验证；后续接入托盘和真实网关生命周期
2. 暂缓真实 MCP / 市场上架 / 账号系统

### Windows Tauri 验收备注（2026-12-09）

- `cargo check` 和 `pnpm --filter @polyroute/desktop tauri build --no-bundle` 已通过，生产版可执行文件位于 `apps/desktop/src-tauri/target/release/polyroute.exe`。
- `pnpm --filter @polyroute/desktop tauri dev` 已打开原生窗口，并从 `localhost:1420` 返回 Vite 页面。网关仍需单独启动。
- 生产版窗口已复测打开（标题 `PolyRoute`）。
- MSI 已生成：`apps/desktop/src-tauri/target/release/bundle/msi/PolyRoute_0.0.0_x64_en-US.msi`。`tauri.conf.json` 需显式包含 `icons/icon.ico`；WiX 3.14.1 通过代理下载并缓存到 `%LOCALAPPDATA%\tauri\WixTools-3.14.1`。

### Step 6 切片 3 验收备注（2026-12-09）

- 新增：`apps/desktop/scripts/node-file-adapter.mjs`（纯 ESM twin，供 stub/smoke）
- 重写：`apps/desktop/scripts/gateway-stub.mjs` — `ConfigStore` @ `data/desktop/`；`GET /health`（含 `schemaVersion`/`dataDir`）；`GET /v1/models`（`group/<slug>`；冲突→`provider/<id>/<wireId>`）；`/v1/config/{providers,models,groups}` CRUD；Provider DELETE 有 model 时 409；Model DELETE 在 group 内时 409
- Settings UI：`apps/desktop/src/App.tsx` + `styles.css`（Providers/Models/Groups CRUD；默认导航 Settings）
- 类型：`apps/desktop/src/vite-env.d.ts`；`pnpm --filter @polyroute/desktop typecheck` 通过
- 冒烟：`apps/desktop/scripts/smoke-gateway.mjs` + `smoke:gateway`；支持 `POLYROUTE_GATEWAY_PORT`（本机 `:8787` 若被占用可改端口）
- 覆盖：health → create provider/model/group → delete-provider-blocked(409) → patch group→rotate → list-models → delete-group/model/provider
- 冒烟通过：`ok:true`，`schemaVersion:"0.3"`，10 steps

### Step 7 验收备注（2026-12-09）

- 新增：`packages/core/src/routing.ts`，支持目标解析、叶子成员展开（嵌套最多 3 层）、能力与冷却过滤、`order`/`rotate` 调度、错误分类、成员与 Key failover，以及持久化 member/key cooldown
- 网关：`POST /v1/chat/completions` 支持 Bearer 鉴权、`openai-chat` 非流式转发、组/模型路由、429 failover、超时与取消处理；响应包含 `X-PolyRoute-Model`、`X-PolyRoute-Provider`、`X-PolyRoute-Attempts`
- 冒烟：`packages/core/scripts/smoke-routing.mjs` + `apps/desktop/scripts/smoke-chat.mjs`；覆盖路由 failover、嵌套组、环与深度限制、Key cooldown、鉴权、流式拒绝、未知模型、provider-qualified model id 与协议错误
- 验证：`pnpm check`、core build/typecheck、desktop typecheck、`smoke:routing`、`smoke:chat`、`smoke:gateway`（隔离端口 `8791`）和 `smoke:config` 通过
- 约束：Step 7 先交付非流式代理；流式响应与写出正文后的 failover 留待后续步骤

### Step 6 切片 2 验收备注（2026-12-04）

- 新增：`apps/desktop/src/fs/nodeFileAdapter.ts`（atomic temp+rename；路径不得逃逸 root）
- 冒烟：`apps/desktop/scripts/smoke-config.mjs` + `pnpm --filter @polyroute/desktop smoke:config`
- 覆盖：create → reload → update（provider 改名 / group→rotate）→ delete-group → exportPackage
- 冒烟通过：`ok:true`，`schemaVersion:"0.3"`
- Commitlint+Husky：`commitlint.config.mjs` + `.husky/commit-msg`；主题英文；禁止 `--no-verify`

### Step 6 切片 1 验收备注（2026-12-04）

- 新增：`ids.ts`、`schema.ts`、`validate.ts`、`store.ts`；`index.ts` 再导出
- `RoutingStatePersisted` 只含 `memberCooldown`/`keyCooldown`/`sticky`（与 routing-runtime 一致；`rotateCursor` 不落盘）
- `validateConfig`：I1–I5/I9 + 嵌套深度≤3/环检测；`scanSecrets` 高置信拦截
- `ConfigStore`：`FileAdapter` 注入 + `memoryAdapter`；`exportPackage`/`importPackage`
- `pnpm --filter @polyroute/core typecheck` / `build` 已通过；`dist/` 已生成

### Step 5 验收备注（2026-12-04）

- `pnpm install` + `@polyroute/core` build 已通过；`dist/` 已生成
- Android `main` 已改为 `index.js`（无 expo-router）
- 网关 stub 进程在 `:8787` LISTENING（node）；本会话 shell 对 `127.0.0.1` HTTP 探测被策略拦成 403，请本机终端自行 `curl http://127.0.0.1:8787/health` 确认

## 开场提示词（可直接粘贴）

```
继续 PolyRoute 项目：已读 docs/ 下全部简规（含 routing-runtime、magpie-reference、conventions）。
Step 1–7 已完成（Zod+ConfigStore；FileAdapter；gateway stub CRUD + /v1/models；Settings UI；路由运行时；非流式 chat proxy；smoke:config / smoke:gateway / smoke:routing / smoke:chat）。
Tauri Windows 原生环境已验证，下一步接入托盘和真实网关生命周期，暂缓真实 MCP / 市场上架 / 账号系统。
```

## 工作区

- 仓库根：`D:\Project\polyroute`
- 设计文档目录：`D:\Project\polyroute\docs\`
- 参考：`docs/magpie-reference.md`（Magpie 借鉴，不改 MVP）
