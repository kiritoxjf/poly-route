# PolyRoute 数据模型 v0.3

> 状态：**Step 1 产出，2026-12-04 已确认**。Step 2/3 见 [`sync-mvp.md`](./sync-mvp.md) 与 [`wireframes-v0.3.md`](./wireframes-v0.3.md)。
> 目标：定义 MVP 的实体、字段、ID 规则、不变量与序列化边界；Zod 草图可直接落入 `packages/core`。
> 关联：[`product-design-v1.md`](./product-design-v1.md) §4、§5、§11。

---

## 1. 设计原则

1. **配置即数据**：Provider / Model / RoutingGroup / Assistant / Plugin 都是小 JSON 文档，可导入导出。
2. **引用稳定**：跨实体只存 ID；显示名只用于展示或消息快照，不作为外键。
3. **密钥与配置分离**：配置里只出现 `secretRef` / `vault://…`，明文 Key 只进系统保险库。
4. **运行时状态不落配置**：轮询游标、冷却时间、粘滞映射属于 `state/routing.json`，可重建。
5. **导出是投影，不是数据库 dump**：同步包默认不含密钥、不含聊天正文。
6. **向前兼容**：`schemaVersion` + 只增字段；解析时保留未知字段，避免旧端覆盖新端数据。

---

## 2. 通用约定

### 2.1 ID

统一使用 **前缀 + ULID**（26 位 Crockford Base32，按时间可排序），例如 `prv_01JB7Q9K2M4N8P1R3S5T7V9X0Z`。

| 实体 | 前缀 | 示例 |
|---|---|---|
| Provider | `prv_` | `prv_01JB…` |
| API Key | `key_` | `key_01JB…` |
| Model | `mdl_` | `mdl_01JB…` |
| RoutingGroup | `grp_` | `grp_01JB…` |
| GroupMember | `gmr_` | `gmr_01JB…` |
| Chat | `cht_` | `cht_01JB…` |
| Message | `msg_` | `msg_01JB…` |
| ToolCall | `tc_` | `tc_01JB…` |
| Skill | `skl_` | `skl_01JB…` |
| Plugin | `plg_` | `plg_01JB…` |
| Assistant | `ast_` | `ast_01JB…` |
| SyncDevice | `dev_` | `dev_01JB…` |

规则：

- ID 生成后**不可变、不可复用**；重命名只改 `name`，不改 ID。
- 附件使用内容寻址：`assetId = sha256:<hex>`，天然去重。
- 路由组另有一个 `slug`（`^[a-z0-9][a-z0-9-]{1,48}$`，组间唯一），用于网关暴露 `group/<slug>`。创建后可改，但网关客户端会失效，UI 必须提示。

### 2.2 时间、版本、金额

- 时间：ISO 8601 UTC 字符串，如 `2026-12-04T08:00:00Z`；展示时转本地时区。
- 版本：本地根配置与导出包都带 `schemaVersion: "0.3"`；破坏性变更必须提供 `migrate(from, to)`。
- 金额：单价统一为 **USD / 1M tokens**，浮点数；v1 不做汇率换算。

### 2.3 错误分类（路由 failover 的公共枚举）

```ts
type ErrorClass =
  | "auth"            // 401 / 403
  | "payment"         // 402 / 余额不足
  | "rate_limit"      // 429
  | "server"          // 5xx
  | "timeout"         // 客户端超时
  | "network"         // DNS / 连接失败
  | "content_filter"  // 内容过滤
  | "invalid_request" // 400，通常是配置/参数错误，默认不 failover
  | "canceled"        // 用户主动停止
  | "unknown";
```

---

## 3. 实体关系

```
Provider 1 ─── n Model
Provider 1 ─── n ApiKey（内嵌）
Model    1 ─── n GroupMember ─── n ─── 1 RoutingGroup
RoutingGroup 1 ─── n GroupMember（ref.type = "group" 时嵌套）
Chat     n ─── 1 TargetRef（Model | RoutingGroup）
Chat     1 ─── n Message
Message  1 ─── 0..1 ModelRun ─── 1..n Attempt
Assistant n ─── n Skill   （enabledSkillIds）
Assistant n ─── n Plugin  （enabledPluginIds）
Chat      n ─── n Skill   （sessionSkillIds，临时）
Chat      n ─── n Plugin  （sessionPluginIds，临时）
SyncDevice 独立；SyncPackage 是导出投影
```

---

## 4. 实体定义

### 4.1 Provider

```ts
type ProviderProtocol =
  | "openai-chat"          // v1 唯一实现
  | "openai-responses"     // 预留
  | "anthropic-messages"   // 预留
  | "gemini";              // 预留

interface Provider {
  id: string;                 // prv_
  name: string;
  protocol: ProviderProtocol;
  baseUrl: string;            // 规范化规则见下
  apiKeys: ApiKey[];          // 数组顺序 = Key 尝试顺序
  headers?: Record<string, string>;  // 值可为字面量或 vault://…
  query?: Record<string, string>;
  timeoutMs: number;          // 默认 60_000
  proxy?: { mode: "system" | "none" | "manual"; url?: string };
  enabled: boolean;
  lastProbe?: ProbeResult;
  createdAt: string;
  updatedAt: string;
}

interface ApiKey {
  id: string;                 // key_
  label?: string;             // 如「主号」「备用」
  secretRef: string;          // vault://provider/<providerId>/key/<keyId>
  enabled: boolean;
}

interface ProbeResult {
  at: string;
  ok: boolean;
  latencyMs?: number;
  wireId?: string;            // 探测时用的模型 wire ID
  errorClass?: ErrorClass;
  message?: string;           // 已脱敏
}
```

**Base URL 规范化（写清楚，避免各家路径踩坑）：**

1. 先去掉尾部 `/`。
2. 若以 `#` 结尾：去掉 `#`，后续直接拼 `/chat/completions`，**不再补 `/v1`**。
3. 否则：若 URL path 为空或 `/`，自动补 `/v1`；已有路径则原样使用。
4. 最终请求地址 = `baseUrl + "/chat/completions"`（OpenAI Chat 协议）。

**多 Key 行为：**

- 同一 Provider 内，按 `apiKeys` 数组顺序尝试启用的 Key。
- Key 级重试触发：`auth`、`payment`、`rate_limit`；失败 Key 进入冷却（默认 60s），换下一个。
- 所有 Key 都失败 → 该成员以对应 `ErrorClass` 失败，再交给路由组 failover。
- Key 的冷却时间属于运行时状态，不写进 Provider 配置。

---

### 4.2 Model

```ts
interface Model {
  id: string;                 // mdl_
  providerId: string;         // prv_
  name: string;               // 显示名，如「Claude Sonnet 4.5（官方）」
  wireId: string;             // 请求体里的 model 字段
  capabilities: {
    streaming: boolean;       // 默认 true
    tools: boolean;
    vision: boolean;
    reasoning: boolean;
    imageGen: boolean;
  };
  contextWindow?: number;
  pricing?: {
    inputPer1M: number;       // USD
    outputPer1M: number;      // USD
    currency: "USD";
  };
  source: "manual" | "discovered" | "preset";
  enabled: boolean;
  createdAt: string;
  updatedAt: string;
}
```

约束：`(providerId, wireId)` 唯一；同一逻辑模型可挂在多个 Provider 下，但它们是不同的 `Model` 记录，由路由组决定怎么选。

---

### 4.3 RoutingGroup 与 GroupMember

```ts
type RoutingStrategy = "order" | "rotate" | "smart" | "usage" | "sticky";

interface RoutingGroup {
  id: string;                 // grp_
  name: string;               // 如「日常」
  slug: string;               // 网关暴露为 group/<slug>
  strategy: RoutingStrategy;
  members: GroupMember[];     // 数组顺序 = order 策略的尝试顺序
  failover: {
    on: ErrorClass[];         // 默认见下
    maxAttempts?: number;     // 默认 = 启用成员数，上限 10
    cooldownMs: number;       // 失败成员冷却，默认 60_000
  };
  enabled: boolean;
  createdAt: string;
  updatedAt: string;
}

type MemberRef =
  | { type: "model"; modelId: string }   // mdl_
  | { type: "group"; groupId: string };  // grp_，允许嵌套

interface GroupMember {
  id: string;                 // gmr_
  ref: MemberRef;
  enabled: boolean;
  weight?: number;            // rotate / smart 用，1..100，默认 1
  timeoutMs?: number;         // 覆盖 Provider 默认超时
  requires?: ("vision" | "tools" | "reasoning")[]; // 请求不具备能力时跳过
}
```

**策略语义（v1 实现 order / rotate）：**

- `order`：按 `members` 数组顺序尝试；失败且命中 `failover.on` 则下一个。
- `rotate`：按 `weight` 加权轮询；游标存运行时状态。
- `smart`：按近期延迟 / 错误率选（v1 先留接口，v1.1 实现）。
- `usage`：按价格 / 额度选（v1.1；v0.3 只有 `pricing`，额度字段后续加）。
- `sticky`：同一 Chat 粘滞同一成员，失败才换（v1.1）。

**默认 failover 集合：**

```ts
["auth", "payment", "rate_limit", "server", "timeout", "network"]
```

`invalid_request`、`content_filter`、`canceled` 默认不触发 failover（可在 UI 里勾选）。

**运行时状态（不进配置）：**

```ts
// state/routing.json（可删除重建）
interface RoutingState {
  rotateCursor: Record<GroupId, number>;          // 加权轮询位置
  memberCooldown: Record<MemberId, string>;       // ISO 时间
  keyCooldown: Record<ApiKeyId, string>;
  sticky: Record<ChatId, { memberId: string; until: string }>;
}
```

---

### 4.4 Chat

```ts
type TargetRef =
  | { type: "model"; modelId: string }
  | { type: "group"; groupId: string };

interface ChatParams {
  temperature?: number;       // 0..2
  topP?: number;              // 0..1
  maxTokens?: number;
  stop?: string[];
}

interface Chat {
  id: string;                 // cht_
  title: string;
  assistantId?: string;       // ast_，可选
  target: TargetRef;          // 默认模型或路由组
  systemPrompt?: string;
  params: ChatParams;
  sessionSkillIds: string[];  // 仅本会话临时启用
  sessionPluginIds: string[]; // 仅本会话临时启用
  pinned: boolean;
  archived: boolean;
  createdAt: string;
  updatedAt: string;
  lastMessageAt?: string;
}
```

说明：

- 会话中途切换模型/组 → 更新 `target`；每条消息的 `modelRun.requested` 会记录当次实际请求目标，历史不丢。
- `assistantId` 为**活引用**：发送时读取助手当前配置，Chat 自身显式字段优先。助手删除后 Chat 仍可继续用自身字段，UI 标注「助手已删除」。
- `target` 指向的模型/组被删除 → 会话变为只读「目标已失效」，**不自动换**其他模型。

---

### 4.5 Message 与 ModelRun

```ts
type ContentPart =
  | { type: "text"; text: string }
  | { type: "image"; assetId: string; mime: string }
  | { type: "file"; assetId: string; name: string; mime: string; size: number };

interface Message {
  id: string;                 // msg_
  chatId: string;             // cht_
  role: "system" | "user" | "assistant" | "tool";
  content: ContentPart[];
  status: "complete" | "streaming" | "stopped" | "error";
  createdAt: string;
  editedAt?: string;
  modelRun?: ModelRun;        // 仅 assistant 消息
  toolCalls?: ToolCall[];
  usage?: Usage;
  error?: { code: string; message: string };
}

interface ModelRun {
  requested: { type: "model" | "group"; id: string; label: string }; // label 为快照
  attempts: Attempt[];
  finalModelId?: string;
  finalProviderId?: string;
}

interface Attempt {
  memberId?: string;          // gmr_，直接选模型时为空
  modelId: string;            // mdl_
  providerId: string;         // prv_
  keyId?: string;             // key_
  startedAt: string;
  latencyMs?: number;
  outcome: "success" | "error" | "skipped";
  errorClass?: ErrorClass;
  httpStatus?: number;
  message?: string;           // 脱敏后的错误摘要
}

interface ToolCall {
  id: string;                 // tc_
  name: string;
  argumentsJson: string;
  resultJson?: string;
  status: "pending" | "approved" | "running" | "success" | "error" | "rejected";
  startedAt?: string;
  finishedAt?: string;
  error?: string;
}

interface Usage {
  inputTokens?: number;
  outputTokens?: number;
  cachedInputTokens?: number;
}
```

规则：

- 消息**只追加**。编辑用户消息：更新内容 + `editedAt`，确认后截断其后的所有消息。
- 重新生成：替换原 assistant 消息内容并更新 `modelRun` / `usage` / `editedAt`，不新建消息（v1 简化）。
- 工具结果只读保留；插件卸载不清历史。

---

### 4.6 Skill

```ts
interface Skill {
  id: string;                 // skl_
  name: string;               // 来自 SKILL.md frontmatter
  description: string;
  version?: string;
  source: {
    type: "local" | "zip" | "git" | "market";
    location?: string;        // 原始路径 / URL
    ref?: string;             // git ref 或 commit
  };
  libraryPath: string;        // 托管副本，相对数据目录
  tags: string[];
  enabled: boolean;           // 全局默认开关
  checksum?: string;          // 内容哈希，用于更新检测
  installedAt: string;
  updatedAt: string;
}
```

启用范围不写在 Skill 上，而是关系字段：

- 全局：`Skill.enabled`
- 助手：`Assistant.enabledSkillIds`
- 会话临时：`Chat.sessionSkillIds`

更新策略：来自 Git 的 Skill 可检查更新；本地有修改（checksum 不一致）则**不覆盖**，提示冲突。

---

### 4.7 Plugin（MCP / App Plugin）

```ts
type PluginPermission =
  | "fs.read" | "fs.write" | "network" | "clipboard" | "process" | "notifications";

interface Plugin {
  id: string;                 // plg_
  kind: "mcp" | "app";
  name: string;
  source: { type: "manual" | "market" | "file"; location?: string };
  mcp?: {
    transport: "stdio" | "http" | "sse";
    command?: string;         // stdio
    args?: string[];
    env?: Record<string, string>;    // 值可为 vault://…
    cwd?: string;
    url?: string;             // http / sse
    headers?: Record<string, string>;
    auth?: { type: "none" | "bearer" | "oauth"; secretRef?: string };
  };
  app?: {
    entry: string;
    permissions: PluginPermission[];
  };
  tools?: { name: string; enabled: boolean }[]; // 工具级开关
  permissions: PluginPermission[];
  enabled: boolean;
  status?: { checkedAt?: string; ok?: boolean; message?: string };
  installedAt: string;
  updatedAt: string;
}
```

平台差异：

- `stdio` 仅桌面可用；同步到安卓时保留配置但标为「桌面专属」。
- `http` / `sse` 双端可用；安卓优先远程 MCP。
- 禁用的 tool 不进入模型工具列表。

---

### 4.8 Assistant

```ts
interface Assistant {
  id: string;                 // ast_
  name: string;
  avatar?: string;
  systemPrompt: string;
  defaultTarget: TargetRef;
  params?: ChatParams;
  enabledSkillIds: string[];
  enabledPluginIds: string[];
  createdAt: string;
  updatedAt: string;
}
```

助手是「预设组合」，不拥有独立存储的会话；用它开聊时把配置带入 Chat（Chat 显式字段优先）。

---

### 4.9 SyncDevice 与 SyncPackage

```ts
interface SyncDevice {
  id: string;                 // dev_
  name: string;
  platform: "desktop" | "android";
  publicKey: string;          // base64，配对身份公钥
  pairedAt: string;
  lastSeenAt?: string;
  syncMode: "push" | "pull" | "bidirectional";
  excludeSecrets: boolean;    // 默认 true
}

interface SyncPackage {
  schemaVersion: "0.3";
  exportedAt: string;
  sourceDeviceId?: string;
  payload: {
    providers: Provider[];    // 只含 secretRef，不含 Key 明文
    models: Model[];
    groups: RoutingGroup[];
    assistants: Assistant[];
    skills: Skill[];          // v1 仅元数据，文件可选打包
    plugins: Plugin[];        // 敏感 env/headers 已脱敏
  };
  secrets?: { vault: string }; // 可选：端到端加密后的密文
}
```

- 设备私钥/配对票据只存保险库，不进配置。
- `SyncPackage` 默认**不含** `chats` / `messages`；是否包含会话由 Step 2 拍板。
- 导入时 `Skill.libraryPath` 按目标数据目录重写；`source.location` 若为本机绝对路径则剥离，只保留来源类型。
- 导入流程：解析 → 校验 → 展示差异/缺失 Key → 用户确认 → 应用。

---

## 5. 不变量与删除策略

### 5.1 不变量

| # | 不变量 |
|---|---|
| I1 | ID 唯一、不可变，前缀与实体匹配 |
| I2 | `Model.providerId` 必须存在；`(providerId, wireId)` 唯一 |
| I3 | `GroupMember.ref` 指向的 Model / Group 必须存在 |
| I4 | 路由组嵌套无环，深度 ≤ 3 |
| I5 | 路由组至少 1 个启用成员才可被选择；否则 UI 标为不可用 |
| I6 | `Chat.target` 必须存在；失效时只读，不静默回退 |
| I7 | 消息只追加；编辑/截断必须走显式流程 |
| I8 | 配置、导出包、日志中不得出现明文密钥 |
| I9 | `slug` 组间唯一；网关已暴露后改名需提示 |
| I10 | 导出前必须通过密钥扫描；命中则阻断或要求显式确认 |

### 5.2 删除策略

| 删除对象 | 默认行为 | 被引用时 |
|---|---|---|
| Provider | 删除其下所有 Model | 有 Model 被组/会话引用 → **阻断**，列出引用；确认后强制级联，相关组移除成员、会话标失效 |
| Model | 删除 | 从组中移除对应成员；会话目标失效并标注 |
| RoutingGroup | 删除 | 被其他组嵌套 → 阻断；被会话引用 → 会话标失效 |
| Skill | 删除托管副本 | 从助手/会话绑定移除；历史消息不受影响 |
| Plugin | 删除配置 | 从助手/会话绑定移除；历史工具结果只读保留 |
| Chat | 删除会话与消息 | 无跨实体引用 |
| Message | v1 不单独删除 | 仅通过编辑/截断流程 |

所有「强制删除」都必须先展示引用清单与影响范围。

---

## 6. 路由组防环

写入时校验（新增/修改成员、导入包时都跑）：

```ts
function assertGroupRef(
  parentGroupId: string,
  childGroupId: string,
  depth: number,
  path: Set<string>,
): void {
  if (depth > 3) throw new Error("E_GROUP_DEPTH");       // 最多 3 层
  if (childGroupId === parentGroupId) throw new Error("E_GROUP_CYCLE");
  if (path.has(childGroupId)) throw new Error("E_GROUP_CYCLE");

  path.add(childGroupId);
  for (const m of groups[childGroupId].members) {
    if (m.ref.type === "group") {
      assertGroupRef(parentGroupId, m.ref.groupId, depth + 1, path);
    }
  }
  path.delete(childGroupId);
}
```

补充规则：

- 用**递归路径集合**（`path`）而不是全局 visited，允许菱形共享（A→B、A→C、B→D、C→D 合法）。
- 自引用直接拒绝。
- 嵌套组被禁用 → 视为不可用成员跳过，不算错误。
- 运行时再加一层 visited 防护；遇到重复组记录 `skipped` attempt，避免脏数据导致死循环。

---

## 7. 密钥与同步边界

| 数据 | 本地配置 | 同步包默认 | 备注 |
|---|---|---|---|
| API Key | `secretRef` | 仅 `secretRef` | 导入端需重新补填 Key |
| OAuth Token | 保险库 | 不含 | 桌面重新授权 |
| MCP env / headers | 配置（可含 `vault://`） | 脱敏 | 导出扫描疑似密钥 |
| 聊天正文 / 附件 | 本地 | 不含（v1） | 是否可选包含由 Step 2 定 |
| Skill 文件 | 托管目录 | v1 仅元数据 | 可后续加打包 |
| 日志 | 本地 | 不含 | 永不记录 Authorization / Key |

补充：

- 日志默认只记元数据（URL、状态码、耗时、错误类）；请求/响应正文默认不落盘。
- 导出前扫描常见密钥模式（`sk-`、`sk-ant-`、`AIza`、`Bearer `、长随机串）并阻断；启发式不能保证 100%，UI 需提示用户复核。
- 可选加密保险库：用户主密码 → Argon2id 派生 → XChaCha20-Poly1305；v1 可先只做「不含密钥的配置包」。

---

## 8. 存储布局（桌面 MVP）

```
<dataDir>/
  config.json            # schemaVersion + 应用级元数据
  providers.json
  models.json
  groups.json
  assistants.json
  plugins.json
  skills/<skillId>/      # 托管 Skill 副本
  chats/<chatId>.json    # Chat 元数据 + messages 数组（MVP 简化）
  state/routing.json     # 冷却 / 轮询游标 / 粘滞，可删除重建
  logs/
  vault.bin              # 可选：本地加密保险库；或完全交给 OS keychain
```

写入约定：

- JSON 文件原子写（临时文件 + rename），避免半写损坏。
- 每个文件带 `schemaVersion`；启动时按需迁移。
- MVP 用 JSON；聊天量变大后再评估 SQLite，不改变上层实体。

---

## 9. Zod 草图（`packages/core/src/schema.ts` 预演）

> 草图用于对齐字段与校验边界；实际实现时可拆分文件、补充 `.passthrough()` 与迁移函数。

```ts
import { z } from "zod";

const ULID = "[0-9A-HJKMNP-TV-Z]{26}";
const id = <P extends string>(prefix: P) =>
  z.string().regex(new RegExp(`^${prefix}_${ULID}$`)).brand<P>();

export const ProviderId = id("prv");
export const ModelId = id("mdl");
export const GroupId = id("grp");
export const MemberId = id("gmr");
export const ChatId = id("cht");
export const MessageId = id("msg");
export const SkillId = id("skl");
export const PluginId = id("plg");
export const AssistantId = id("ast");
export const DeviceId = id("dev");

const IsoDate = z.string().datetime();
const VaultRef = z.string().regex(/^vault:\/\//);

export const ErrorClass = z.enum([
  "auth", "payment", "rate_limit", "server", "timeout",
  "network", "content_filter", "invalid_request", "canceled", "unknown",
]);

export const ApiKey = z.object({
  id: id("key"),
  label: z.string().optional(),
  secretRef: VaultRef,
  enabled: z.boolean().default(true),
});

export const Provider = z.object({
  id: ProviderId,
  name: z.string().min(1),
  protocol: z.enum(["openai-chat", "openai-responses", "anthropic-messages", "gemini"]),
  baseUrl: z.string().url(),
  apiKeys: z.array(ApiKey).default([]),
  headers: z.record(z.string()).optional(),
  query: z.record(z.string()).optional(),
  timeoutMs: z.number().int().positive().default(60_000),
  proxy: z.object({
    mode: z.enum(["system", "none", "manual"]),
    url: z.string().url().optional(),
  }).optional(),
  enabled: z.boolean().default(true),
  lastProbe: z.object({
    at: IsoDate,
    ok: z.boolean(),
    latencyMs: z.number().int().nonnegative().optional(),
    wireId: z.string().optional(),
    errorClass: ErrorClass.optional(),
    message: z.string().optional(),
  }).optional(),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});

export const Model = z.object({
  id: ModelId,
  providerId: ProviderId,
  name: z.string().min(1),
  wireId: z.string().min(1),
  capabilities: z.object({
    streaming: z.boolean().default(true),
    tools: z.boolean().default(false),
    vision: z.boolean().default(false),
    reasoning: z.boolean().default(false),
    imageGen: z.boolean().default(false),
  }),
  contextWindow: z.number().int().positive().optional(),
  pricing: z.object({
    inputPer1M: z.number().nonnegative(),
    outputPer1M: z.number().nonnegative(),
    currency: z.literal("USD").default("USD"),
  }).optional(),
  source: z.enum(["manual", "discovered", "preset"]),
  enabled: z.boolean().default(true),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});

export const MemberRef = z.discriminatedUnion("type", [
  z.object({ type: z.literal("model"), modelId: ModelId }),
  z.object({ type: z.literal("group"), groupId: GroupId }),
]);

export const GroupMember = z.object({
  id: MemberId,
  ref: MemberRef,
  enabled: z.boolean().default(true),
  weight: z.number().int().min(1).max(100).default(1),
  timeoutMs: z.number().int().positive().optional(),
  requires: z.array(z.enum(["vision", "tools", "reasoning"])).optional(),
});

export const RoutingGroup = z.object({
  id: GroupId,
  name: z.string().min(1),
  slug: z.string().regex(/^[a-z0-9][a-z0-9-]{1,48}$/),
  strategy: z.enum(["order", "rotate", "smart", "usage", "sticky"]),
  members: z.array(GroupMember).min(1),
  failover: z.object({
    on: z.array(ErrorClass).default([
      "auth", "payment", "rate_limit", "server", "timeout", "network",
    ]),
    maxAttempts: z.number().int().min(1).max(10).optional(),
    cooldownMs: z.number().int().nonnegative().default(60_000),
  }),
  enabled: z.boolean().default(true),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});

export const TargetRef = z.discriminatedUnion("type", [
  z.object({ type: z.literal("model"), modelId: ModelId }),
  z.object({ type: z.literal("group"), groupId: GroupId }),
]);

export const ChatParams = z.object({
  temperature: z.number().min(0).max(2).optional(),
  topP: z.number().min(0).max(1).optional(),
  maxTokens: z.number().int().positive().optional(),
  stop: z.array(z.string()).optional(),
});

export const Chat = z.object({
  id: ChatId,
  title: z.string(),
  assistantId: AssistantId.optional(),
  target: TargetRef,
  systemPrompt: z.string().optional(),
  params: ChatParams.default({}),
  sessionSkillIds: z.array(SkillId).default([]),
  sessionPluginIds: z.array(PluginId).default([]),
  pinned: z.boolean().default(false),
  archived: z.boolean().default(false),
  createdAt: IsoDate,
  updatedAt: IsoDate,
  lastMessageAt: IsoDate.optional(),
});

const ContentPart = z.discriminatedUnion("type", [
  z.object({ type: z.literal("text"), text: z.string() }),
  z.object({ type: z.literal("image"), assetId: z.string(), mime: z.string() }),
  z.object({
    type: z.literal("file"),
    assetId: z.string(),
    name: z.string(),
    mime: z.string(),
    size: z.number().int().nonnegative(),
  }),
]);

const Attempt = z.object({
  memberId: MemberId.optional(),
  modelId: ModelId,
  providerId: ProviderId,
  keyId: id("key").optional(),
  startedAt: IsoDate,
  latencyMs: z.number().int().nonnegative().optional(),
  outcome: z.enum(["success", "error", "skipped"]),
  errorClass: ErrorClass.optional(),
  httpStatus: z.number().int().optional(),
  message: z.string().optional(),
});

const ToolCall = z.object({
  id: id("tc"),
  name: z.string(),
  argumentsJson: z.string(),
  resultJson: z.string().optional(),
  status: z.enum(["pending", "approved", "running", "success", "error", "rejected"]),
  startedAt: IsoDate.optional(),
  finishedAt: IsoDate.optional(),
  error: z.string().optional(),
});

export const Message = z.object({
  id: MessageId,
  chatId: ChatId,
  role: z.enum(["system", "user", "assistant", "tool"]),
  content: z.array(ContentPart),
  status: z.enum(["complete", "streaming", "stopped", "error"]),
  createdAt: IsoDate,
  editedAt: IsoDate.optional(),
  modelRun: z.object({
    requested: z.object({
      type: z.enum(["model", "group"]),
      id: z.string(),
      label: z.string(),
    }),
    attempts: z.array(Attempt),
    finalModelId: ModelId.optional(),
    finalProviderId: ProviderId.optional(),
  }).optional(),
  toolCalls: z.array(ToolCall).optional(),
  usage: z.object({
    inputTokens: z.number().int().nonnegative().optional(),
    outputTokens: z.number().int().nonnegative().optional(),
    cachedInputTokens: z.number().int().nonnegative().optional(),
  }).optional(),
  error: z.object({ code: z.string(), message: z.string() }).optional(),
});

export const Skill = z.object({
  id: SkillId,
  name: z.string().min(1),
  description: z.string(),
  version: z.string().optional(),
  source: z.object({
    type: z.enum(["local", "zip", "git", "market"]),
    location: z.string().optional(),
    ref: z.string().optional(),
  }),
  libraryPath: z.string(),
  tags: z.array(z.string()).default([]),
  enabled: z.boolean().default(true),
  checksum: z.string().optional(),
  installedAt: IsoDate,
  updatedAt: IsoDate,
});

const PluginPermission = z.enum([
  "fs.read", "fs.write", "network", "clipboard", "process", "notifications",
]);

export const Plugin = z.object({
  id: PluginId,
  kind: z.enum(["mcp", "app"]),
  name: z.string().min(1),
  source: z.object({
    type: z.enum(["manual", "market", "file"]),
    location: z.string().optional(),
  }),
  mcp: z.object({
    transport: z.enum(["stdio", "http", "sse"]),
    command: z.string().optional(),
    args: z.array(z.string()).optional(),
    env: z.record(z.string()).optional(),
    cwd: z.string().optional(),
    url: z.string().url().optional(),
    headers: z.record(z.string()).optional(),
    auth: z.object({
      type: z.enum(["none", "bearer", "oauth"]),
      secretRef: VaultRef.optional(),
    }).optional(),
  }).optional(),
  app: z.object({
    entry: z.string(),
    permissions: z.array(PluginPermission),
  }).optional(),
  tools: z.array(z.object({
    name: z.string(),
    enabled: z.boolean(),
  })).optional(),
  permissions: z.array(PluginPermission).default([]),
  enabled: z.boolean().default(true),
  status: z.object({
    checkedAt: IsoDate.optional(),
    ok: z.boolean().optional(),
    message: z.string().optional(),
  }).optional(),
  installedAt: IsoDate,
  updatedAt: IsoDate,
});

export const Assistant = z.object({
  id: AssistantId,
  name: z.string().min(1),
  avatar: z.string().optional(),
  systemPrompt: z.string(),
  defaultTarget: TargetRef,
  params: ChatParams.optional(),
  enabledSkillIds: z.array(SkillId).default([]),
  enabledPluginIds: z.array(PluginId).default([]),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});

export const SyncDevice = z.object({
  id: DeviceId,
  name: z.string().min(1),
  platform: z.enum(["desktop", "android"]),
  publicKey: z.string(),
  pairedAt: IsoDate,
  lastSeenAt: IsoDate.optional(),
  syncMode: z.enum(["push", "pull", "bidirectional"]),
  excludeSecrets: z.boolean().default(true),
});

export const SyncPackage = z.object({
  schemaVersion: z.literal("0.3"),
  exportedAt: IsoDate,
  sourceDeviceId: DeviceId.optional(),
  payload: z.object({
    providers: z.array(Provider),
    models: z.array(Model),
    groups: z.array(RoutingGroup),
    assistants: z.array(Assistant),
    skills: z.array(Skill),
    plugins: z.array(Plugin),
  }),
  secrets: z.object({ vault: z.string() }).optional(),
});
```

**Zod 之外的跨实体校验**（加载 / 导入后统一跑）：

1. 所有 `providerId` / `modelId` / `groupId` / `memberId` 引用存在。
2. 路由组无环、深度 ≤ 3、`slug` 唯一。
3. `(providerId, wireId)` 不重复。
4. 序列化结果通过密钥扫描。
5. 失效的 `Chat.target` 只告警，不阻断导入。

---

## 10. 验收数据流：添加 Provider → 建 order 组 → 命中备用

### 10.1 添加自定义 Provider

用户填写：名称「中转 A」、协议 OpenAI Compatible、Base URL `https://api.example.com/v1`、Key。

落库：

```json
{
  "id": "prv_01JB7Q9K2M4N8P1R3S5T7V9X0Z",
  "name": "中转 A",
  "protocol": "openai-chat",
  "baseUrl": "https://api.example.com/v1",
  "apiKeys": [
    {
      "id": "key_01JB7Q9K2M4N8P1R3S5T7V9X0Y",
      "label": "主 Key",
      "secretRef": "vault://provider/prv_01JB7Q9K2M4N8P1R3S5T7V9X0Z/key/key_01JB7Q9K2M4N8P1R3S5T7V9X0Y",
      "enabled": true
    }
  ],
  "timeoutMs": 60000,
  "enabled": true,
  "createdAt": "2026-12-04T08:00:00Z",
  "updatedAt": "2026-12-04T08:00:00Z"
}
```

明文 Key 只写入保险库；`providers.json` 中只有 `secretRef`。

### 10.2 拉取 / 添加模型

```json
{
  "id": "mdl_01JB7QA1A2B3C4D5E6F7G8H9J0",
  "providerId": "prv_01JB7Q9K2M4N8P1R3S5T7V9X0Z",
  "name": "中转快模型",
  "wireId": "gpt-fast",
  "capabilities": { "streaming": true, "tools": true, "vision": false, "reasoning": false, "imageGen": false },
  "source": "discovered",
  "enabled": true,
  "createdAt": "2026-12-04T08:01:00Z",
  "updatedAt": "2026-12-04T08:01:00Z"
}
```

备用模型 `mdl_…BACKUP` 来自另一个 Provider（例如 OpenRouter），同理落库。

### 10.3 建 order 路由组

```json
{
  "id": "grp_01JB7QB2B3C4D5E6F7G8H9J0K1",
  "name": "日常",
  "slug": "daily",
  "strategy": "order",
  "members": [
    {
      "id": "gmr_01JB7QB2C3D4E5F6G7H8J9K0L1",
      "ref": { "type": "model", "modelId": "mdl_01JB7QA1A2B3C4D5E6F7G8H9J0" },
      "enabled": true
    },
    {
      "id": "gmr_01JB7QB2D3E4F5G6H7J8K9L0M1",
      "ref": { "type": "model", "modelId": "mdl_01JB7QA1BACKUP0000000000" },
      "enabled": true
    }
  ],
  "failover": {
    "on": ["auth", "payment", "rate_limit", "server", "timeout", "network"],
    "cooldownMs": 60000
  },
  "enabled": true,
  "createdAt": "2026-12-04T08:02:00Z",
  "updatedAt": "2026-12-04T08:02:00Z"
}
```

### 10.4 开聊并命中备用

Chat：

```json
{
  "id": "cht_01JB7QC3C4D5E6F7G8H9J0K1L2",
  "title": "日常对话",
  "target": { "type": "group", "groupId": "grp_01JB7QB2B3C4D5E6F7G8H9J0K1" },
  "params": {},
  "sessionSkillIds": [],
  "sessionPluginIds": [],
  "pinned": false,
  "archived": false,
  "createdAt": "2026-12-04T08:03:00Z",
  "updatedAt": "2026-12-04T08:03:00Z"
}
```

发送消息 → 运行时解析组 → 主模型 429 → 备用成功。assistant 消息的 `modelRun`：

```json
{
  "requested": { "type": "group", "id": "grp_01JB7QB2B3C4D5E6F7G8H9J0K1", "label": "日常" },
  "attempts": [
    {
      "memberId": "gmr_01JB7QB2C3D4E5F6G7H8J9K0L1",
      "modelId": "mdl_01JB7QA1A2B3C4D5E6F7G8H9J0",
      "providerId": "prv_01JB7Q9K2M4N8P1R3S5T7V9X0Z",
      "keyId": "key_01JB7Q9K2M4N8P1R3S5T7V9X0Y",
      "startedAt": "2026-12-04T08:04:00Z",
      "latencyMs": 320,
      "outcome": "error",
      "errorClass": "rate_limit",
      "httpStatus": 429,
      "message": "429 Too Many Requests"
    },
    {
      "memberId": "gmr_01JB7QB2D3E4F5G6H7J8K9L0M1",
      "modelId": "mdl_01JB7QA1BACKUP0000000000",
      "providerId": "prv_01JB7QA1BACKUP0000000000",
      "startedAt": "2026-12-04T08:04:01Z",
      "latencyMs": 880,
      "outcome": "success"
    }
  ],
  "finalModelId": "mdl_01JB7QA1BACKUP0000000000",
  "finalProviderId": "prv_01JB7QA1BACKUP0000000000"
}
```

UI 在消息详情展示「请求：日常 → 实际命中：备用模型」，满足透明可审计。

### 10.5 导出

- `providers[].apiKeys[].secretRef` 原样保留，但保险库内容不导出。
- 导入端发现 `secretRef` 无法解析 → 列出「需补填 Key」的 Provider，用户填完才能启用。
- 导出前密钥扫描通过才允许写文件。

---

## 11. 已确认决策（2026-12-04）

1. **嵌套深度**：路由组最多 3 层（含自身按 1 层计）；超过时编辑器禁止添加并解释。
2. **删除 Provider**：默认阻断并列出引用；用户确认后级联停用 / 删除相关成员，不静默清理。
3. **路由运行时状态**：冷却时间持久化到 `state/routing.json`；轮询游标仅内存，重启归零。
4. **同步包范围**：MVP 只同步配置（Providers / Models / Groups / Assistants / Skills 元数据 / Plugins 元数据），不含聊天历史、Skill 文件与插件二进制；见 [`sync-mvp.md`](./sync-mvp.md)。
5. **`smart` / `usage` 额度字段**：v0.3 只保留 `pricing`；额度（剩余 token / 请求数）等 v1.1 再做。

---

## 附：与产品文档的对应关系

| 产品文档 | 本文 |
|---|---|
| §4.1 Provider / Model | §4.1、§4.2 |
| §4.2 路由组 / failover | §4.3、§6 |
| §4.3 对话 | §4.4、§4.5 |
| §4.4 Skill | §4.6 |
| §4.5 插件 / MCP | §4.7 |
| §5.1 配置与同步 | §4.9、§7 |
| §5.2 助手 | §4.8 |
| §5.3 用量 | `Message.usage`、`Attempt` |
