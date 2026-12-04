# PolyRoute × Magpie 功能参考

> 状态：**参考稿（2026-12-04）**，不改变已确认的 MVP 范围。  
> 来源：本机 Magpie `0.1.5550` 的配置 / 数据面（`~/.config/magpie`）与 Library 能力；只读取结构、字段名与计数，未读取密钥值。  
> 用途：给 Step 4（路由运行时）与 Step 5（骨架）提供“哪些值得借、哪些别抄”的决策依据。

## 0. 结论先行

**最值得借的 6 件事：**

1. **Provider 预设 / 目录 + 多协议端点 + 凭证类型抽象**：Magpie 的 Provider 不是“一个 baseUrl + 一串 API Key”，而是 `preset / catalog / chat / responses / anthropic / models / website / keysUrl`，还支持 Copilot、Cursor、Qoder、Grok、WorkBuddy 这类 OAuth / 插件凭证。
2. **能力槽（capability slots）**：Magpie 用 `vision / searcher / imageGen / drawer / video` 分别指定模型，`auto-picks.json` 记录自动选择。PolyRoute 现在只有 chat 路由组，应该把“视觉 / 标题 / 搜索 / 生图”变成一等公民。
3. **客户端一键接入**：Magpie 的 `applied.json` 把网关模型应用到 Codex、OpenCode、VS Code、Dsh；`client-shapes.json` 处理不同客户端的请求形状。PolyRoute 的桌面网关要真正被用起来，这是最短路径。
4. **网关请求可观测**：Magpie 的 `usage.jsonl` 记录 `route_id / agent / provider / model / in / out / cache_read / cache_write / ms / ttft_ms / status / session / ep`，`gateway-conversations/` 按天存会话。PolyRoute 的“attempt 透明”应从聊天页延伸到网关页。
5. **配额 / 余额感知**：Magpie 的 `quotas.json` 有 plan、windows、used、resetsAt、unlimited；`quota-history`、`balance-probes`、`limit-notices` 做趋势与提醒。多供应商路由的核心痛点之一就是“哪个号还有额度”。
6. **Library 统一入口 + 自动备份**：Magpie 把 `instructions / mcp / skills / plugins / artifacts` 收进一个 Library，并按 agent 启用；`auto-backups/` 每天留一份配置快照。PolyRoute 的扩展页可以借这个信息架构，备份则是低成本高收益。

**现在不要照搬的：**

- 插件运行时 / 插件市场（provider、auth、tool、UI 全可插）——安全和维护成本过高，MVP 用声明式 MCP + Skill 足够。
- Artifacts 平台（页面、数据库、评论、TTS、资源）——不是路由核心，属于另一个产品面。
- 完整 Memory + Distill/Dream——需要 embedding、归并、隐私策略，先做轻量“助手备注”即可。
- 全量同步登录态 / 记忆 / agents——MVP 只同步配置，密钥与登录态不出本机。
- OAuth 提供商全家桶、一次支持所有协议——先 API Key + OpenAI Chat，schema 留扩展位。
- `pace-drain` 这类语义不明确的策略名——不要抄名字，先定义清楚“配额感知”的行为。

---

## 1. Magpie 能力地图（证据 → 可借鉴点）

| 域 | Magpie 证据 | 对 PolyRoute 的可借鉴点 |
|---|---|---|
| Provider / 凭证 | `providers.json`：15 个 Provider、5 个组；字段含 `preset / catalog / chat / responses / anthropic / models / pickedFrom / off / website / keysUrl`；插件提供商含 Copilot、Cursor、Qoder、Grok、WorkBuddy | Provider 预设目录；一个 Provider 可有多协议端点；凭证类型不止 API Key（OAuth / CLI / 插件） |
| 路由 | 组成员是 `provider/model` 字符串；组有 `routing / routedAt / off / context`；`affinity.json` 有 225 条 `model|session` 记录；`auto-picks.json` 按能力选模型 | 会话粘滞（sticky）；能力槽；按配额 / 健康度过滤成员 |
| 网关 | `gateway.json` 记录 addr / pid / serves；`gateway-conversations/YYYY-MM-DD/<hash>` 按天存会话；`client-shapes.json` 有 codex 形状；`applied.json` 把模型应用到 codex / opencode / vscode / dsh | 客户端预设与一键应用；网关请求日志；按客户端做请求 / 响应适配 |
| 用量 | `usage.jsonl`（18 MB）：`route_id, t, agent, provider, host, providerKeyId, providerKeyName, model, req, served, in, out, cache_read, cache_write, effort, tier_served, ms, ttft_ms, first_text_ms, sent_ms, own_ms, flow_ms, status, rid, response_id, ep, stop, session, native_session` | 请求级用量与延迟字段；缓存命中；按 agent / session / endpoint 聚合 |
| 配额 | `quotas.json`：`at / quota / spans`，quota 含 `provider / name / icon / plan / accessSku / user / windows[]`，window 含 `name / used / resetsAt / display / unlimited`；`quota-history.json` 178 KB；`balance-probes.json` 探测 `/v1/usage`；`limit-notices.json` | Provider 配额卡片；低额度提醒；耗尽时跳过；配额趋势（v1.1） |
| Library | `library.json`：`instructions / mcp / skills / applied / icons / mcpHub / skillRouter / pluginsOffered / artifactsOffered / artifactsWithdrawn`；10 个 MCP、43 个 Skill；Skill 有 `agents / home`，MCP 有 `agents` | 统一“库”入口；按助手 / agent 启用；MCP Hub；已安装 / 可安装 / 有更新 |
| Skill 路由 | `skill-router/<hash>/SKILL.md` + `.skills`；按会话生成技能包 | 先做手动启用 + 斜杠命令；v1.1 再做按请求选技能 |
| Memory | `memory/*.md` + `index.json`；`memory-stats.json` 记录 created / searches；`memory-semantic.json`；`distill.json` 有 `on / model / dream / dreamSince / reads` | 轻量“助手记忆 / 项目备注”可做；语义检索与 dream 延后 |
| 同步 | `sync.json` 域：`url / user / password / passphrase / keys / agents / profiles / library / skills / memory / signIns / providerSettingsHere`；`sync-state.json` 按域存 hash、远端 ETag、`off`、`libraryLeft`、`proxies` | 同步按域拆分、按域 hash / 选择性开关；密钥 / 登录态默认排除 |
| 备份 | `auto-backups/` 每日 JSON 快照；`backups/`；`stash.json` | 每日自动备份 + 导入 / 迁移前备份 + 恢复入口 |
| 隐私 | `settings.json`：`redact / redactModelName / redactModelAuto`；`masking/YYYY-MM-DD.jsonl` 记录 looked / masked / rules 计数 | 运行时可选的模型名 / 敏感信息脱敏；日志脱敏 |
| 桌面 | `tray: "panel"`、`trayUsageEvery`、`updateChannel`、`updateMirror`、`chinaMirror`、`otel` | 托盘显示当前组 / 今日用量；更新通道与镜像；可选 OTel |
| 插件 | `plugin-providers.json` 1 MB；`plugin-auth / plugin-tools / plugin-updates / plugin-checkins / plugin-calls`；`pluginsOffered` | 插件可贡献 provider / auth / tool 是长期方向；MVP 不做运行时 |
| Artifacts | `artifactsOffered / artifactsWithdrawn`；`magpie-artifacts` 提供页面、版本、评论、db、assets、TTS 等 | 聊天内轻量 HTML / SVG / Markdown 预览可做；完整平台不做 |

---

## 2. 借鉴优先级

### P0 — Step 4 / Step 5 前应定下来

1. **Provider 预设与目录**
   - 内置常见 Provider 预设：名称、图标、协议端点、默认模型、官网 / 取 Key 链接。
   - 新建 Provider 时先选预设，再填 Key；减少“baseUrl 填什么、要不要带 /v1”的踩坑。
   - 对应 Magpie 的 `preset / catalog / website / keysUrl / icon / models / pickedFrom`。

2. **凭证类型抽象**
   - 现在数据模型是 `Provider.apiKeys: ApiKey[]`，只覆盖 API Key。
   - 建议 v0.4 增加 `credentials: Credential[]`，支持 `api_key / oauth / cli_session / plugin`；`apiKeys` 作为兼容字段，加载时归一化。
   - 这样以后接 Copilot、Cursor、Qoder、Grok 这类 OAuth / CLI 凭证不用再改 Provider 主体。

3. **多协议端点**
   - 现在 `Provider.protocol` + `baseUrl` 是单协议。
   - 建议增加 `endpoints?: Partial<Record<ProviderProtocol, string>>`，例如同时有 `chat / responses / anthropic`；`baseUrl` 保留为 `chat` 的快捷方式。
   - MVP 仍只实现 `openai-chat`，但 schema 不再堵死 Responses / Anthropic。

4. **能力槽**
   - 新增 `CapabilitySlot`：`chat / vision / image_gen / web_search / title / embedding`。
   - 每个槽指向一个 `Model` 或 `RoutingGroup`；视觉、标题生成最先做，搜索 / 生图 v1.1。
   - 对应 Magpie 的 `vision / searcher / imageGen / drawer / video` 与 `auto-picks.json`。

5. **客户端一键接入**
   - 新增 `ClientConnection`：`codex / opencode / vscode / cline / continue / custom`，保存 baseUrl、tokenRef、model、最近连通时间。
   - 设置页做“接入客户端”卡片：选客户端 → 填 / 自动写 baseUrl + token + 模型 → 测试 → 应用。
   - 对应 Magpie 的 `applied.json` 与 `client-shapes.json`。

6. **网关请求日志**
   - 每次网关请求记录：客户端、session、route / group、实际 model、attempts、状态、耗时、TTFT、输入 / 输出 token、cache 读写、错误分类、endpoint。
   - 网关页做实时表 + 详情抽屉；聊天页的 attempt 明细复用同一套记录。
   - 对应 Magpie 的 `usage.jsonl` 与 `gateway-conversations/`。

7. **配额 / 余额快照**
   - Provider 增加运行时 `quota`（plan、windows、used、resetsAt、unlimited）与 `lastProbe`；不写进配置包。
   - Provider 列表显示剩余额度 / 重置时间；低于阈值提醒；耗尽时路由跳过。
   - 对应 Magpie 的 `quotas.json / quota-history / balance-probes / limit-notices`。

8. **自动备份 / 恢复**
   - 每日一份配置快照；导入、迁移、批量删除前强制备份；保留最近 N 份。
   - 设置页提供“备份与恢复”，显示时间、大小、涉及实体。
   - 对应 Magpie 的 `auto-backups/`。

### P1 — v1.1

9. **Sticky 会话粘滞**：同一 session 优先同一 Provider / Model，保护 prompt cache；失败再切换。Magpie 的 `affinity.json` 证明这是真实需求。
10. **Quota-aware 路由**：`usage` 策略之外，增加“按剩余额度 / 重置时间”排序；不要抄 `pace-drain` 这个名字，先定义行为。
11. **MCP Hub**：策展的 MCP 服务器列表，一键安装、transport 模板、按助手启用。
12. **Skill Router**：按请求 / 会话选择相关 Skill，而不是把 43 个全塞进上下文。
13. **Library 市场**：已安装 / 可安装 / 有更新，显示来源与信任级别。
14. **按域同步**：`providers / models / groups / assistants / skills / plugins` 分域 hash、选择性开关；为未来增量同步留路。
15. **托盘用量**：当前路由组、今日 token / 花费、暂停路由。
16. **隐私 / 脱敏**：模型名替换、日志脱敏、导出扫描统一成一套规则。

### P2 — 观察，不进近期路线图

- Memory + Distill / Dream
- Artifacts 平台
- 插件运行时 / 插件市场
- OAuth 提供商全家桶
- 免费模型 / 商业试用
- 全协议（Responses / Anthropic / Gemini）同时支持

---

## 3. 数据模型增量（v0.4 草案）

> 下面是**建议**，不是已确认变更。原则：兼容 v0.3，能加字段就不改语义。

```ts
type CredentialKind = "api_key" | "oauth" | "cli_session" | "plugin";

interface Credential {
  id: string;                 // cred_
  kind: CredentialKind;
  label?: string;
  secretRef?: string;         // api_key / oauth refresh token
  pluginId?: string;          // kind = plugin
  scopes?: string[];
  expiresAt?: string;
  enabled: boolean;
}

interface Provider {
  // v0.3 字段保留 …
  credentials?: Credential[]; // 新增；apiKeys 作为 legacy，加载时归一化
  endpoints?: Partial<Record<ProviderProtocol, string>>; // chat / responses / anthropic
  catalog?: {
    presetId?: string;
    website?: string;
    keysUrl?: string;
    icon?: string;
  };
}

type Capability = "chat" | "vision" | "image_gen" | "web_search" | "title" | "embedding";

interface CapabilitySlot {
  capability: Capability;
  target:
    | { kind: "model"; modelId: string }
    | { kind: "group"; groupId: string };
  fallback?: string[];
  updatedAt: string;
}

interface ClientConnection {
  id: string;                 // cli_
  client: "codex" | "opencode" | "vscode" | "cline" | "continue" | "custom";
  baseUrl: string;
  tokenRef: string;           // vault://gateway/<id>
  model: string;              // 如 group/company-first
  appliedAt?: string;
  lastOkAt?: string;
}
```

**网关日志**：优先扩展 `ModelRun` / `Attempt`，加 `source: "app" | "gateway"` 与 `clientId?`；另建按天索引文件，避免每次查询扫全量。字段参考 Magpie 的 `usage.jsonl`，但不要一次做全。

**路由策略**：`RoutingStrategy` 增加 `"sticky" | "quota"`；`sticky` 的 key = `sessionId + groupId`，配置变更 / 成员禁用时失效；`quota` 读取 Provider 运行时配额，不写配置。

**同步包**：MVP 保持扁平 `payload`；v0.4 可加可选 `domains` 元数据（每域 version / hash），为增量同步留路，不改变当前文件格式。

---

## 4. UX 增量

- **设置 → 能力槽**：chat / vision / title / search / image 五行；每行选模型或组；显示“当前解析到谁”；一键测试。
- **设置 → 客户端接入**：Codex、OpenCode、VS Code、Cline、Continue 卡片；显示 baseUrl、token 状态、最近请求；“应用”后写客户端配置。
- **网关 → 实时**：时间、客户端、组、实际模型、attempt 数、状态、耗时、token；点开看每次 attempt 与错误分类。
- **Provider 编辑**：预设选择器；凭证 tab（API Key / OAuth / CLI）；端点（chat / responses / anthropic）；配额卡片（plan、窗口、重置时间）；余额探测。
- **扩展 → Library**：已安装 / 可安装 / 有更新；来源与信任级别；按助手启用；MCP Hub 入口。
- **托盘**：当前组、今日 token / 花费、暂停路由、打开主窗口。

---

## 5. 对 Step 4 的直接输入

`docs/routing-runtime.md` 建议补四节：

1. **能力槽解析**：请求带 `capability` → 槽目标 → 组 / 模型 → 成员过滤（enabled、能力、配额、健康）→ attempt。
2. **Sticky 钩子**：先定义 key 与失效条件，MVP 可以不启用，但运行时接口留好。
3. **配额过滤**：Provider 运行时配额快照；耗尽 / 低于阈值的行为；与 failover 的顺序。
4. **网关记录**：请求开始 / 每次 attempt / 结束各写什么；客户端 shape 在哪一层适配。

---

## 6. 验收 / 指标

- 新建 Provider：选预设后 ≤ 2 分钟可用。
- 客户端接入：一键应用成功率 ≥ 90%，失败有明确原因。
- 网关请求：发起后 1 秒内出现在实时表；attempt 链完整。
- 配额：耗尽前有提醒；429 不静默。
- 备份：恢复演练通过；导入失败可回滚。
- 路由：能力槽选错 / 成员不支持该能力时，保存前就能发现。

---

## 7. 一句话

Magpie 最值得 PolyRoute 借的不是“更多功能”，而是**把多供应商的复杂度收进几个清晰的对象**：Provider 预设与凭证、能力槽、客户端连接、请求记录、配额快照。这五样做好，PolyRoute 的“路由”才真正可用、可解释、可运营。
