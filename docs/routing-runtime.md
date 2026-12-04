# PolyRoute — 路由运行时简规 v0.3

> 状态：**Step 4 草案（2026-12-04）**，待用户确认。  
> 对齐：`docs/data-model-v0.3.md`、`docs/product-design-v1.md` §4.2、`docs/wireframes-v0.3.md`、`docs/sync-mvp.md` §6、`docs/magpie-reference.md` §5。  
> 范围：MVP 实现 `order` / `rotate` + 基础 failover + OpenAI Chat 适配 + 桌面网关；`smart` / `usage` / `sticky` / 配额探测留接口，v1.1 实现。

---

## 0. 一句话

一次请求进来后：解析目标（模型 / 组 / 能力槽）→ 展开成员 → 过滤 → 按策略选出 attempt 链 → 每次 attempt 打 Provider（含 Key 轮换）→ 写 `ModelRun` / 网关日志 → 成功或全员失败返回。

---

## 1. 请求入口

| 入口 | 谁发起 | 目标从哪来 | 会话 ID |
|---|---|---|---|
| 应用对话 | 桌面 / 安卓 Chat UI | `Chat.target` 或发送时临时覆盖 | `cht_…` |
| 桌面网关 | 外部客户端（OpenCode、Codex、VS Code、安卓连桌面） | 请求体 `model` 字段 | 网关侧生成 `ses_…`，或透传客户端 session |
| 路由测试 | 工作台「测试路由」 | 当前编辑的 `RoutingGroup` | 临时，不写入 Chat |
| 能力槽（v0.4） | 标题生成 / 视觉 / 搜索等内部调用 | `CapabilitySlot.target` | 归属触发它的 Chat / 网关会话 |

统一变成内部 `RouteRequest`：

```ts
interface RouteRequest {
  source: "app" | "gateway" | "test" | "slot";
  capability: "chat" | "vision" | "image_gen" | "web_search" | "title" | "embedding"; // MVP 固定 chat
  target: TargetRef;          // model | group
  messages: OpenAIMessage[];  // 已规范化
  params: ChatParams;
  tools?: ToolDef[];
  hasImages: boolean;
  needsTools: boolean;
  sessionKey: string;         // cht_… 或 gateway ses_…
  clientId?: string;          // 网关客户端标识
  signal: AbortSignal;
}
```

---

## 2. 总流程

```
RouteRequest
  │
  ├─ (可选) 能力槽解析 → 得到 TargetRef
  │
  ├─ resolveTarget(target)
  │     model → 单成员伪组
  │     group → 加载 RoutingGroup，展开嵌套（≤3，防环）
  │
  ├─ filterMembers(members, request)
  │     enabled / Provider.enabled / Model.enabled
  │     requires vs capabilities / hasImages / needsTools
  │     cooldown 未过期 → skip
  │     (v1.1) 配额耗尽 → skip
  │
  ├─ pickOrder(strategy, filtered, state, sessionKey)
  │     order  | rotate | sticky钩子 | smart/usage 占位
  │
  ├─ for each candidate (直到成功或 maxAttempts):
  │     tryMember → tryKeys → HTTP
  │     写 Attempt
  │     成功 → 更新 sticky / rotateCursor / 返回
  │     失败 → classify → 是否 failover → cooldown
  │
  └─ 全失败 → AggregateError（每位成员最后错误摘要）
```

---

## 3. 目标解析与嵌套展开

### 3.1 直接选模型

`target.type === "model"` 时，构造只含一个成员的伪组：

- `strategy = "order"`
- `failover.on = []`（单模型不 failover 到别处）
- `memberId` 为空；`Attempt.memberId` 省略

### 3.2 路由组展开

递归展开 `ref.type === "group"` 的成员：

1. 深度从根计，**最多 3 层**（根 = 1）；超限成员标记 `skipped`，原因 `nesting_limit`。
2. 路径上出现重复 `groupId` → 成环；该边跳过，原因 `cycle`。
3. 子组 `enabled === false` → 整支跳过。
4. 展开结果是**平坦的叶子成员列表**（每个指向一个 Model），保留：
   - 来源路径（调试用）
   - 叶子自己的 `weight` / `timeoutMs` / `requires`
   - 叶子 `memberId`（冷却 / sticky 以叶子为准）
5. 子组自身的 `strategy` **不参与**父组调度：父组只把子组当作“可展开的成员袋”。  
   > MVP 简化：嵌套组 = 成员展开，不做“子组内再跑一轮策略”。若以后要子组独立策略，另开 RFC。

### 3.3 能力槽（接口预留，MVP 可硬编码 chat）

```
capability → CapabilitySlot.target → TargetRef → 同上 resolveTarget
```

- 槽未配置 → 回退到默认 chat 目标；内部调用（如标题）失败则静默降级，不阻断主对话。
- 槽目标解析失败 → 返回明确错误，UI 提示“能力槽未配置”。

---

## 4. 成员过滤

按顺序检查，不通过则 `Attempt.outcome = "skipped"` 并记原因（不计入 `maxAttempts` 的“失败次数”，但写入轨迹便于透明）：

| 顺序 | 条件 | skip 原因 |
|---|---|---|
| 1 | `member.enabled === false` | `member_disabled` |
| 2 | Provider / Model 不存在或 `enabled === false` | `target_disabled` |
| 3 | `requires` 含 `vision` 但 `!model.capabilities.vision` 或 `!hasImages` 且请求声明需要视觉 | `capability_mismatch` |
| 4 | `requires` 含 `tools` 但 `!model.capabilities.tools` 且 `needsTools` | `capability_mismatch` |
| 5 | `requires` 含 `reasoning` 但 `!model.capabilities.reasoning` | `capability_mismatch` |
| 6 | `memberCooldown[memberId]` 未过期 | `cooldown` |
| 7 | （v1.1）Provider 配额窗口 `used >= limit` 且非 unlimited | `quota_exhausted` |
| 8 | （v1.1）sticky 锁定其他成员且当前不是锁定者，且未失败过 | 由 sticky 路径处理，不在此 skip |

过滤后若列表为空 → 立即失败：`no_eligible_members`。

---

## 5. 策略

### 5.1 `order`（MVP）

按 `members` 数组顺序（展开后保持深度优先、同层原序）依次尝试。

```
function pickOrder_order(members):
  return members  // 已过滤，保持稳定顺序
```

### 5.2 `rotate`（MVP）

加权轮询。游标 **仅内存**，进程重启归零（已确认）。

```
function pickOrder_rotate(members, groupId, state):
  // 把每个成员按 weight（默认 1，范围 1..100）展开成圆环上的格子
  ring = flattenByWeight(members)
  if ring.length == 0: return []
  start = state.rotateCursorMem[groupId] % ring.length   // 内存表，不写 routing.json
  ordered = ring[start..] + ring[0..start)
  // 去重但保持首次出现顺序 → 实际 attempt 顺序
  return uniquePreserveOrder(ordered)

// 请求成功或“可计次的失败 attempt”结束后：
state.rotateCursorMem[groupId] = (start + 1) % ring.length
```

说明：

- 冷却中的成员在过滤阶段已去掉，不占本轮格子，但游标仍 +1，避免一直打同一格。
- `weight` 只影响选中频率，不影响 failover 是否发生。

### 5.3 `sticky`（接口预留，v1.1）

```
stickyKey = sessionKey + ":" + groupId
```

- 若 `state.sticky[stickyKey]` 存在且成员仍启用、未在冷却 → **先试它**。
- 失败且命中 failover → 清 sticky，按组策略（默认 order）继续。
- 成功 → 写入 / 刷新 sticky（`until` 可配置，默认随会话）。
- 失效条件：成员禁用、模型 / Provider 删除、组 `members` 结构性变更（增删改 ref）、用户手动“解除粘滞”。

MVP：读取 sticky 表但不启用策略；UI 不展示 sticky 选项为可选（或灰显“v1.1”）。

### 5.4 `smart` / `usage`（占位）

- 选择器与 Zod 已允许这两个值。
- 运行时若遇到 → **降级为 `order`**，并打日志 `strategy_fallback`。
- v1.1：`smart` 用近期延迟 / 错误率；`usage` 用 `pricing` + 配额快照。

### 5.5 配额过滤钩子（v1.1）

不改变 failover 集合，只影响“谁有资格被选”：

1. 过滤阶段去掉 `quota_exhausted`。
2. `usage` 策略在候选内按「剩余额度降序，同额按单价升序」。
3. 与 cooldown 的关系：先配额，再冷却，再策略排序。

---

## 6. Failover 触发表

### 6.1 错误分类 ← HTTP / 客户端

| 来源 | 映射为 `ErrorClass` |
|---|---|
| HTTP 401 / 403 | `auth` |
| HTTP 402；正文含 insufficient / balance / billing / quota exceeded（启发式） | `payment` |
| HTTP 429 | `rate_limit` |
| HTTP 5xx | `server` |
| 客户端超时（`timeoutMs`） | `timeout` |
| DNS / 连接拒绝 / 复位 | `network` |
| HTTP 400 + 内容过滤类正文 | `content_filter` |
| 其他 HTTP 400 | `invalid_request` |
| 用户停止 / AbortSignal | `canceled` |
| 其余 | `unknown` |

正文启发式只用于 `payment` / `content_filter` 增强；不确定时宁可不 failover。

### 6.2 是否切换成员

```
if attempt.outcome == "error"
   and errorClass in group.failover.on
   and attemptsUsed < maxAttempts
   and 还有未尝试的合格成员:
     → 冷却当前成员，继续下一个
else
     → 停止，返回错误
```

默认 `failover.on`：

```ts
["auth", "payment", "rate_limit", "server", "timeout", "network"]
```

默认 **不** 触发：`invalid_request`、`content_filter`、`canceled`、`unknown`。

`maxAttempts`：默认 = 过滤后启用成员数，上限 **10**。

### 6.3 冷却

- 成员失败且触发 failover → `memberCooldown[memberId] = now + failover.cooldownMs`（默认 60_000）。
- **冷却持久化**到 `state/routing.json`（已确认）；重启后仍生效，直到时间过期。
- `canceled` 不冷却。
- 用户在 UI「清除冷却」可删对应键。

### 6.4 全员失败

返回结构（应用层与网关共用语义）：

```ts
{
  code: "routing_exhausted",
  message: "所有成员均失败",
  attempts: Attempt[],        // 含 skipped
  lastErrors: { memberId?: string; modelId: string; errorClass: ErrorClass; message: string }[]
}
```

网关映射为 HTTP 502 或 429（若最后一次为 `rate_limit` 可对客户端返回 429）；正文为 OpenAI 风格 `error.message`，不泄露 Key。

---

## 7. Provider 内多 Key

在**单次成员 attempt** 内：

```
for key in provider.apiKeys where enabled:
  if keyCooldown[key.id] 未过期: continue
  发请求
  成功 → 记录 keyId，返回成功
  失败:
    classify
    if errorClass in [auth, payment, rate_limit]:
      keyCooldown[key.id] = now + 60s   // 持久化
      换下一把 Key
    else:
      成员失败，跳出 Key 循环
所有 Key 失败 → 成员失败，errorClass = 最后一次
```

- Key 冷却持久化（与成员冷却相同文件）。
- `Attempt.keyId` 记录实际使用的 Key；日志展示用 `label`，不写密钥。

---

## 8. 伪代码（核心）

```ts
async function route(req: RouteRequest): Promise<RouteResult> {
  const modelRun: ModelRun = {
    requested: snapshot(req.target),
    attempts: [],
  };

  const group = await resolveToGroup(req.target); // 模型→伪组
  const leaves = expandMembers(group, { maxDepth: 3 });
  const eligible = filterMembers(leaves, req, loadRoutingState());

  if (eligible.length === 0) {
    throw routingError("no_eligible_members", modelRun);
  }

  let ordered = pickByStrategy(group.strategy, eligible, group.id, req.sessionKey);
  // sticky 钩子：若 v1.1 启用，把 sticky 成员移到队首
  ordered = applyStickyHook(ordered, group.id, req.sessionKey);

  const maxAttempts = Math.min(
    group.failover.maxAttempts ?? ordered.length,
    10
  );
  let used = 0;

  for (const member of ordered) {
    if (used >= maxAttempts) break;
    const attempt = await tryMember(member, req); // 内部含 Key 轮换与 HTTP
    modelRun.attempts.push(attempt);

    if (attempt.outcome === "skipped") continue;

    used += 1;

    if (attempt.outcome === "success") {
      bumpRotateCursor(group);
      rememberSticky(group.id, req.sessionKey, member.id);
      modelRun.finalModelId = attempt.modelId;
      modelRun.finalProviderId = attempt.providerId;
      return { ok: true, modelRun, response: attempt.response };
    }

    // error
    if (!group.failover.on.includes(attempt.errorClass!)) {
      break; // 不可 failover
    }
    setMemberCooldown(member.id, group.failover.cooldownMs);
    // 继续下一个
  }

  bumpRotateCursor(group); // 失败也推进轮询，避免粘死
  throw routingExhausted(modelRun);
}
```

`tryMember` 负责：拼 URL（Base URL 规范化见数据模型 §4.1）、设超时（成员覆盖 > Provider 默认）、流式 / 非流式、把上游 SSE 原样或转成统一事件、中止信号。

---

## 9. 流式与中止

- **流式**：第一个成员若已向客户端写出正文（SSE `content` 非空），**禁止** failover 到下一成员（避免双份回复）。  
  - 若仅写出 role / 空 chunk 尚未有正文 → 可取消并 failover。
  - 网关与应用 UI 同一规则。
- **中止**：`canceled` 不冷却、不 failover；已写出的部分保留，消息状态 `stopped`。
- **重新生成**：新 `ModelRun`，不复用上一次 attempt 链；rotate 游标照常受影响。

---

## 10. OpenAI 兼容网关

### 10.1 监听

- 默认 `127.0.0.1:8787`；设置里可改端口；绑定 `0.0.0.0` 需二次确认。
- 鉴权：`Authorization: Bearer <32 字节 token>`；`/health` 可无鉴权或仅返回 ok（建议 **无鉴权只回 `{ ok: true, version }`**，不含模型列表）。

### 10.2 路径

| 方法 | 路径 | 行为 |
|---|---|---|
| `GET` | `/health` | `{ ok: true, version, uptimeMs }` |
| `GET` | `/v1/models` | 启用中的 Model + RoutingGroup；组的 `id` 为 `group/<slug>` |
| `POST` | `/v1/chat/completions` | 走 `route()`；`model` 支持 `mdl` 的 wire 映射或 `group/<slug>` |

`/v1/models` 单项示例：

```json
{
  "id": "group/daily",
  "object": "model",
  "owned_by": "polyroute",
  "polyroute": {
    "kind": "group",
    "groupId": "grp_…",
    "strategy": "order"
  }
}
```

真实模型的 `id` 使用 `Model.wireId` **可能冲突**（多家都叫 `gpt-4o`）。网关暴露规则：

1. 组：`group/<slug>`（唯一）。
2. 模型：优先 `Model.wireId`；若冲突，暴露为 `provider/<providerId>/<wireId>`，并在 `polyroute.modelId` 里给内部 id。
3. 请求里两者都接受；内部解析到唯一 `Model` / `RoutingGroup`。

### 10.3 请求 / 响应

- 只实现 **Chat Completions** 形状（`messages`、`stream`、`temperature`、`max_tokens`、`tools`…）。
- 上游若非 OpenAI，由 Provider 适配层转换；MVP 仅 `openai-chat`，适配层基本是透传。
- 响应头可加：`X-PolyRoute-Model`、`X-PolyRoute-Provider`、`X-PolyRoute-Attempts`（次数）；不把 Key 标签放到头里。
- 流式：`text/event-stream`，结束发 `data: [DONE]`。

### 10.4 客户端 shape（预留）

Magpie 的 `client-shapes` 表明 Codex 等会对请求动手脚。MVP：

- 按 `User-Agent` / 显式 `X-PolyRoute-Client` 记录 `clientId`。
- 不做字段改写；v1.1 再按客户端抹平差异。

---

## 11. Provider 适配

| 协议 | MVP | 说明 |
|---|---|---|
| `openai-chat` | ✅ | `baseUrl` 规范化 + `/chat/completions`；SSE 与 JSON 两种 |
| `openai-responses` | 预留 | schema 已有；运行时返回 `protocol_unsupported` |
| `anthropic-messages` | 二期 | 需 messages 角色映射与 header `x-api-key` |
| `gemini` | 二期 | |

Base URL 规范化（重申数据模型规则）：

1. 去尾 `/`。
2. 以 `#` 结尾 → 去 `#`，**不再补 `/v1`**。
3. 否则 path 为空或 `/` → 补 `/v1`。
4. 请求 URL = `baseUrl + "/chat/completions"`。

超时：`member.timeoutMs ?? provider.timeoutMs ?? 60_000`，从发出请求起算；流式空闲超时可另设（MVP 用同一值）。

---

## 12. 可观测性

### 12.1 `ModelRun` / `Attempt`（应用对话）

每条 assistant 消息挂 `modelRun`，字段见数据模型 §4.5。UI「查看尝试」直接读它。

建议 MVP 即扩展（向后兼容）：

```ts
interface ModelRun {
  // …既有字段
  source?: "app" | "gateway" | "test" | "slot";
  clientId?: string;
  sessionKey?: string;
  ttftMs?: number;            // 首 token
}
```

### 12.2 网关日志（对齐 Magpie usage 精简集）

按天追加 `logs/gateway/YYYY-MM-DD.jsonl`，每行：

```ts
{
  t: string;                  // ISO
  rid: string;                // 请求 id
  clientId?: string;
  sessionKey?: string;
  requested: string;          // group/daily 或 wireId
  finalModelId?: string;
  finalProviderId?: string;
  attempts: number;
  status: "ok" | "error" | "canceled";
  errorClass?: ErrorClass;
  in?: number;
  out?: number;
  ms?: number;
  ttftMs?: number;
}
```

- 写入时机：请求开始（可选占位）、每次 attempt 结束、请求结束。
- 网关「实时」页读当日文件尾部 + 内存 ring buffer（最近 N 条）。
- **不写** 密钥、Authorization、消息正文（MVP）；v1.1 可对 `gateway-conversations` 做开关。

### 12.3 路由状态文件

```ts
// state/routing.json — 可删可重建
interface RoutingStatePersisted {
  memberCooldown: Record<string, string>;  // 持久
  keyCooldown: Record<string, string>;      // 持久
  sticky: Record<string, { memberId: string; until: string }>; // 持久（策略启用前可空写）
}
// rotateCursor → 仅内存 Map，不进文件
```

与已确认决策一致：**冷却持久化；轮询游标仅内存，重启归零**。

---

## 13. 与 UI 的契约

| UI 事件 | 运行时行为 |
|---|---|
| 对话发送 | `source=app`，写 Message + ModelRun |
| 行内「主模型 429，已切换」 | 存在 `outcome=error` 且后续有 `success` 的 attempt |
| 查看尝试 | 展示全部 attempts（含 skipped） |
| 测试路由 | `source=test`，不写 Chat；预览区显示轨迹 |
| 保存路由组 | 校验环 / 深度 / 空成员 / 策略；不跑网络 |
| 清除冷却 | 删 `memberCooldown` / `keyCooldown` 对应键 |

---

## 14. 验收清单（Step 4 → 实现时）

- [ ] `order`：成员 A 返回 429 → 自动打 B → 会话完成；详情两条 attempt。
- [ ] `rotate`：连续 10 次请求按权重分布；重启后游标归零。
- [ ] 冷却：A 失败后 60s 内被 skip；重启后冷却仍在。
- [ ] 嵌套：深度 3 成功；深度 4 成员被 skip；成环边跳过且保存时阻断。
- [ ] 流式已出正文后上游断线 → **不** failover；消息 `error` 或截断可辨。
- [ ] 用户停止 → `canceled`，不冷却。
- [ ] 网关：`GET /v1/models` 含 `group/<slug>`；`POST /v1/chat/completions` 选组可跑通。
- [ ] 网关鉴权失败 → 401；无 token 不碰路由。
- [ ] 仅实现 `openai-chat`；其他协议明确报错。
- [ ] 日志无密钥；Attempt 有 `errorClass`。
- [ ] `smart` / `usage` 配置存在时降级 `order` 且可观测。

---

## 15. 非目标（本简规不做）

- Intent 路由、A/B 百分比、`pace-drain` 类策略名。
- 多模型同问并行（产品可选，另规）。
- Anthropic / Gemini 适配实现。
- 配额探测 HTTP、余额 UI（只留过滤钩子）。
- 客户端配置一键写入（`ClientConnection` 属设置域，运行时只消费已配置的 token）。

---

## 16. 下一步

1. 用户确认本简规（尤其：嵌套组只展开不子调度、流式出字后不 failover、网关模型 id 冲突规则）。
2. 确认后更新 `docs/HANDOFF.md` / `product-design-v1.md` §11 Step 4。
3. **不要**建 monorepo，直到用户说「开工」。
