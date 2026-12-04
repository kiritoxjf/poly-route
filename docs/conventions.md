# PolyRoute 项目规范（草案 v0.1）

> 状态：**已确认**（2026-12-04）。  
> 语言策略：**中英混用** — 设计文档中文；代码标识符 / 注释 / commit 英文。  
> 已拍板：行宽 100 / 缩进 2；英文 Conventional Commits；Biome 落地后对现有代码跑 format；根目录 `AGENTS.md` 指向本文。

---

## 1. 文档与沟通

| 载体 | 语言 |
|---|---|
| `docs/*.md`、HANDOFF、产品设计 | 中文（专有名词可保留英文：Provider、failover、ULID） |
| 代码注释、JSDoc、类型名、文件名 | 英文 |
| commit message | 英文，Conventional Commits |
| PR / Issue 标题与正文 | 中文可；涉及 API 变更时附英文要点 |

### 文档书写

- 一文件一主题；标题层级不超过 3 级（`#` / `##` / `###`）。
- 已拍板决策写进对应简规，并在 `HANDOFF.md` 摘要；**勿在聊天里重新争论**。
- 版本号与 schema：文档用 `v0.3` 等；运行时常量 `SCHEMA_VERSION = "0.3"`。
- 引用代码路径用反引号：`` `packages/core/src/schema.ts` ``。
- 表格优先于长段落；伪代码用 fenced code block。

### 文档目录约定

```
docs/
  product-design-v1.md    # 产品与交接总纲
  data-model-v0.3.md      # 数据模型
  sync-mvp.md             # 同步 MVP
  routing-runtime.md      # 路由运行时
  wireframes-v0.3.md      # 线框
  magpie-reference.md     # 外部借鉴（不改 MVP）
  conventions.md          # 本规范
  HANDOFF.md              # 新会话入口
```

新增简规：`docs/<topic>-vX.Y.md`，并在 HANDOFF「下一步」链过去。

---

## 2. 仓库与包结构

```
apps/desktop/     # Tauri 2 + React（权威端 + 网关）
apps/android/     # Expo RN（纯客户端）
packages/core/    # 共享 TS：schema / validate / store / 常量
```

- 包名：`@polyroute/<name>`（如 `@polyroute/core`）。
- **禁止**在 `packages/core` 直接依赖 `node:fs` / React / RN；IO 通过注入的 `FileAdapter`。
- 桌面专有（atomic rename、Tauri）放 `apps/desktop`；安卓专有放 `apps/android`。
- 根脚本走 pnpm filter；`packageManager` 锁定 `pnpm@9.15.0`；Node `>=20`。

---

## 3. TypeScript 代码规范

### 基本

- **Strict** mode；不写 `any`（确需时用 `unknown` + 收窄）。
- ESM：源码 `import`/`export`；相对导入带 `.js` 后缀（对齐 `tsc` Node/bundler 输出）。
- 优先 `const`；函数导出用命名导出；默认导出仅用于 React 页面组件（若框架要求）。
- 公开类型与 Zod schema **同名导出**（如 `export const Provider` + `export type Provider`）。

### 命名

| 种类 | 风格 | 例 |
|---|---|---|
| 文件 | `kebab-case` 或单职责名词 | `schema.ts`, `routing-state.ts` |
| 变量 / 函数 | `camelCase` | `fetchHealth`, `memberCooldown` |
| 类型 / 类 | `PascalCase` | `ConfigStore`, `RoutingGroup` |
| 常量 | `SCREAMING_SNAKE` 或导出 schema 名 | `SCHEMA_VERSION`, `DEFAULT_GATEWAY` |
| ID 前缀 | 文档规定的短前缀 | `prv_`, `mdl_`, `grp_` |
| Zod 枚举值 | `snake_case` 字符串 | `"rate_limit"`, `"openai-chat"` |

### 错误与结果

- 校验失败返回结构化 `ValidationIssue[]`（`code` + `path` + `message`），不扔字符串。
- 用户可见文案可中文（UI 层）；**日志 / error code 英文**（如 `E_GROUP_CYCLE`）。
- 不在日志、导出包、配置 JSON 中写明文密钥；导出前跑 `scanSecrets`。

### 注释

- 解释 **为什么**，不复述代码在干什么。
- 与简规不一致的刻意选择必须注释并链到文档（例：`rotateCursor` memory-only — `routing-runtime`）。

---

## 4. React / UI（桌面与安卓）

- 组件文件 `PascalCase.tsx`；hooks `useXxx.ts`。
- 桌面与安卓 **不强制同一套 UI 组件**；共享逻辑进 `packages/core`。
- 样式：优先 CSS Modules / 平台惯例；避免无约定的全局 CSS 污染。
- 无障碍：交互控件可聚焦；图标按钮有 `aria-label`（桌面 Web）。

---

## 5. Git / Commit

Conventional Commits（英文）：

```
feat(core): add ConfigStore export/import
fix(android): point main to index.js
docs: add conventions draft
chore: add biome config
```

- `type`：`feat` | `fix` | `docs` | `style` | `refactor` | `perf` | `test` | `build` | `ci` | `chore` | `revert`
- `scope` 可选：`core` | `desktop` | `android` | `docs` | `gateway`
- 一条 commit 一件事；不提交密钥、`.env`、本机绝对路径。
- **强制校验**：`commitlint.config.mjs` + `.husky/commit-msg`；`pnpm install` 后 `prepare` 启用 Husky。
- 本地手测（bash）：`printf "feat(core): add ConfigStore\n" | pnpm exec commitlint`；PowerShell：`"feat(core): add ConfigStore`n" | pnpm exec commitlint`
- **不要**用 `git commit --no-verify` 绕过；失败则改 message 重提。
- 暂不强制 PR 模板；合并前至少 `pnpm typecheck` + 相关 package `build`。

---

## 6. 格式化与 Lint（Biome）

- 统一用 **Biome** 做 format + lint（不并行 Prettier/ESLint）。
- 缩进 **2 spaces**；行宽 **100**；LF；文件末尾换行；双引号；始终分号（见根 `biome.json`）。
- `pnpm format` / `pnpm lint` / `pnpm check`；CI（若有）与本地同一配置。
- 生成物不手改：`dist/`、锁文件格式由工具管理。

---

## 7. 安全与同步

- 密钥只进 Vault / SecureStore；配置里仅 `vault://` 引用。
- SyncPackage：`schemaVersion: "0.3"`；默认不含 secrets；序列化前 secret scan。
- 网关日志按天 JSONL，**禁止**记录 Authorization / API key。

---

## 8. AI / 协作约束（给后续会话）

1. 改代码前先读 `HANDOFF.md` + 相关简规；已拍板项不重开争论。
2. **最小改动**：只改任务相关文件；不顺手格式化无关文件（Biome 落地前尤其注意）。
3. `packages/core` 保持 RN 可用；Node 专有 IO 放桌面适配器。
4. 冲突以 **routing-runtime / 已确认决策** 为准（例：`rotateCursor` 不落盘）。
5. 不确定就问；有更简单做法先说再做。

---

## 9. 已确认项（2026-12-04）

1. 行宽 **100** / 缩进 **2 spaces**
2. Commit：**英文** Conventional Commits
3. Biome 安装后对现有代码跑一次 `format`（允许纯格式 diff）
4. 根目录短版 `AGENTS.md` 指向本文

工具落地：`biome.json` + 根脚本 `format` / `lint`；然后继续 Step 6 切片 2。
