# PolyRoute Error Model

> 状态：M0 基线草案（v1）。本文是 PolyRoute Rust Core 与 FFI 边界的错误分类、稳定错误码、重试语义、结构化建议动作、脱敏详情与 UI 文案映射的事实源。
>
> 相关文档：[docs/spec/ffi-contract.md](./ffi-contract.md)、[DESIGN.md](../../DESIGN.md) §13（文案公式）与 §14（无障碍）、[README.md](../../README.md)（安全与隐私基线）。

## 1. 已定决策

- 错误码采用**稳定小写命名空间字符串**（`<domain>.<reason>`，如 `provider.network_timeout`、`routing.no_candidate`）。
- 错误结构同时携带 `category`、`retryable`、`retry_after_ms` 与类型化 `suggested_actions`；UI 不通过字符串匹配错误码来猜按钮。
- `details` 只包含**白名单脱敏字段**；原始上游响应体、headers、Authorization、完整 URL query、堆栈、文件路径与用户内容永不跨 FFI。
- Core 返回稳定错误码与安全的 fallback `message`；Flutter 以 ARB 按 `code` + 参数生成本地化主文案，保证中英双语一致。
- 新增错误码、动作、分类、详情键属于 minor 兼容变更；删除/重命名/改变语义属于 major。

## 2. 规范错误结构

跨 FFI 的规范类型为 `CoreErrorDto`（Rust 领域层可称 `CoreError`，由 `polyroute-ffi` 1:1 映射）：

```text
CoreErrorDto {
  code: String,                       // 稳定错误码，<domain>.<reason>，小写 snake_case
  category: ErrorCategoryDto,         // 粗分类，见 §3
  message: String,                    // 英文 fallback，简短、用户安全、无密钥/原始上游内容
  retryable: bool,                    // 同一操作重试是否可能成功且不会造成重复副作用
  retry_after_ms: Option<u64>,        // 已知的等待时间（限流重置/冷却/退避）；未知为 None
  suggested_actions: Vec<SuggestedActionDto>,  // 0..=3 个，按推荐优先级排序
  details: ErrorDetailsDto,           // 白名单脱敏字段，见 §5
  diagnostic_id: String,              // 随机 ID（UUID），用于关联本地脱敏日志
}
```

规则：

- `code` 一经发布不得改变含义或复用；同一语义只使用一个码，不新增别名。
- `message` 是**降级用**英文说明（例如旧版 Flutter 不认识新错误码时），不参与正常本地化；不得包含上游原始错误文本、堆栈、密钥、完整 URL、用户输入或工具参数。
- `retryable=true` 仅表示"用户再次发起同一操作可能成功且不会重复副作用"；不授权 Core 或 UI 自动重试（自动重试规则见 §7）。
- `suggested_actions` 不携带任意 URL、文案或代码；只给动作类型与安全目标 ID，由 Flutter 决定本地化标签与布局。
- 所有错误对象序列化后上限约 16 KiB；`field_errors` 最多 32 条，`details.context` 最多 16 条。

## 3. 错误分类（ErrorCategory）

| category | 含义 | 典型 retryable | 典型 suggested_actions |
| --- | --- | --- | --- |
| `validation` | 输入/参数/格式/范围错误 | false | 无（由表单字段错误引导） |
| `auth` | 未登录、登录失效、OAuth/设备码失败 | false | `reauth` / `edit_provider` |
| `permission` | 权限或策略拒绝（含工具策略、SSRF 拦截） | false | `open_settings` |
| `not_found` | 资源不存在 | false | 视场景 |
| `conflict` | 状态冲突、重复、已解决/已失效 | false | `retry`（仅在重新发起安全时） |
| `rate_limit` | 上游限流、账号冷却 | true | `retry` / `wait` / `switch_model` |
| `quota` | 配额/余额不足 | false | `wait` / `switch_model` |
| `network` | DNS、连接、代理、TLS、连接中断 | 视原因 | `retry` / `open_settings` |
| `timeout` | 连接/首 token/空闲/总超时、审批/设备码过期 | true | `retry` |
| `cancelled` | 用户取消 | false | 无或 `retry` |
| `upstream` | 供应商 API 返回错误或无效响应 | 视原因 | `retry` / `switch_model` |
| `routing` | 路由组无候选、严格模式拒绝切换 | false | `wait` / `edit_routing` / `switch_model` |
| `agent` | 上下文超限、步数上限、运行/审批状态错误 | false | `compact_context` / `switch_model` / `retry` |
| `tool` | 工具执行失败、超时、被策略拒绝、结果过大 | false（只读工具可例外） | 视场景 |
| `mcp` | MCP 连接、协议、鉴权、工具发现问题 | 视原因 | `retry` / `reauth` / `open_settings` |
| `stream` | FFI 订阅落后/队列溢出 | true | `retry`（重新订阅） |
| `storage` | SQLite busy/IO/损坏/迁移/版本冲突 | 视原因 | `retry` / `open_settings` |
| `crypto` | 保险库、密钥材料、系统安全存储 | 视原因 | `retry` |
| `backup` | 备份格式、口令、版本、损坏、导入冲突 | false | `retry` / `update_app` |
| `sync` | 同步鉴权、网络、冲突、远端变化 | 视原因 | `retry` / `reauth` / `open_settings` |
| `core` | 未初始化、重复初始化、契约不兼容 | false | `update_app` |
| `internal` | 未预期内部错误/捕获的 panic | false | 无 |

- 分类用于统计、日志与 UI 图标/语气，不替代 `code`；一个 `code` 的分类固定，不随场景变化。
- 同一 `code` 的 `retryable` 默认值固定；仅当代码明确标注"视原因"时可按子原因区分（例如只读工具超时可重试，副作用工具超时不可重试）。

## 4. 结构化建议动作

```text
SuggestedActionDto {
  kind: ErrorActionKindDto,
  target: Option<ActionTargetDto>,
}

ErrorActionKindDto =
  | retry
  | reauth
  | open_settings
  | edit_provider
  | edit_routing
  | switch_model
  | wait
  | update_app
  | compact_context

ActionTargetDto {
  provider_id: Option<ProviderId>,
  account_id: Option<AccountId>,
  routing_group_id: Option<RoutingGroupId>,
  mcp_server_id: Option<McpServerId>,
  session_id: Option<SessionId>,
  settings_section: Option<SettingsSectionDto>,
  model_ref: Option<String>,
}

SettingsSectionDto =
  network | providers | mcp | usage | privacy | appearance | backup | about
```

语义与 UI 约定：

| action | 含义 | target | UI 典型文案（zh / en） |
| --- | --- | --- | --- |
| `retry` | 重新执行当前操作或重新订阅 | 无（操作由调用上下文决定） | 重试 / Retry |
| `reauth` | 重新登录/重新授权 | `account_id` 或 `provider_id` 或 `mcp_server_id` | 重新登录 / Sign in again；重新授权 / Reauthorize |
| `open_settings` | 打开设置对应分组 | `settings_section` | 打开网络设置 / Open network settings 等 |
| `edit_provider` | 编辑供应商配置（API Key/Base URL 等） | `provider_id` | 编辑供应商 / Edit provider |
| `edit_routing` | 编辑路由组 | `routing_group_id`（可选） | 编辑路由组 / Edit routing group |
| `switch_model` | 切换当前会话的模型/路由组 | `session_id`（可选）、`model_ref`（可选建议） | 切换模型 / Switch model |
| `wait` | 等待后重试（与 `retry_after_ms` 配合） | 无 | 等待 {n} 秒 / Wait {n}s（或倒计时禁用重试） |
| `update_app` | 升级 App/Core | 无 | 更新 PolyRoute / Update PolyRoute |
| `compact_context` | 压缩会话历史 | `session_id`（可选） | 压缩历史 / Compact history |

- Core 按推荐优先级返回 0–3 个动作；UI 可按当前页面上下文隐藏不适用动作（例如已在设置页时不再显示"打开设置"），但不得凭空生成破坏性动作。
- `suggested_actions` 只给类型和目标 ID，不含 URL 或用户可见文案；标签、图标和顺序由 Flutter 按 DESIGN.md §13 与无障碍规范渲染。
- 未知动作类型（旧客户端遇到新 Core）必须安全跳过，不崩溃、不猜测执行。
- 带 `retry_after_ms` 的错误：若包含 `retry`，UI 必须禁用重试按钮并显示倒计时，或改为 `wait` 动作；不得立即自动重试。

## 5. 脱敏详情（ErrorDetailsDto）

```text
ErrorDetailsDto {
  provider_id: Option<ProviderId>,
  account_id: Option<AccountId>,
  routing_group_id: Option<RoutingGroupId>,
  mcp_server_id: Option<McpServerId>,
  session_id: Option<SessionId>,
  run_id: Option<RunId>,
  operation_id: Option<OperationId>,
  tool_name: Option<String>,                 // 工具名本身允许展示（不含参数）
  upstream_status: Option<u16>,              // HTTP 状态码
  upstream_code: Option<String>,             // 供应商错误码/类型，白名单字符且 <=64
  upstream_request_id: Option<String>,       // 供应商 request id，白名单字符且 <=128
  field_errors: Vec<FieldErrorDto>,          // 表单字段级错误，最多 32 条
  context: Vec<DetailEntryDto>,              // 固定白名单键，最多 16 条
}

FieldErrorDto {
  field: String,        // 字段路径，如 "base_url"、"members[0].model"；仅 [A-Za-z0-9_.\[\]-]，<=128
  code: String,         // 稳定校验码，见 §6.1
  message: String,      // 英文 fallback，不含用户输入/密钥
}

DetailEntryDto {
  key: DetailKeyDto,    // 固定枚举，见下
  value: String,        // 去除控制字符，<=128 字符，不含换行
}

DetailKeyDto =
  contract_expected | contract_actual | schema_version
  | reset_at_ms | limit | actual
```

白名单与清洗规则（`polyroute-ffi` 统一执行）：

- `upstream_status`：仅 `100..=599`，否则丢弃。
- `upstream_code`：必须匹配 `^[A-Za-z0-9._:-]{1,64}$`，否则丢弃；不得包含空格、JSON、引号、URL 或错误正文。
- `upstream_request_id`：必须匹配 `^[A-Za-z0-9._:/-]{1,128}$`，否则丢弃。
- `field`：必须匹配 `^[A-Za-z0-9_.\[\]-]{1,128}$`，否则替换为 `"_form"`；`message` 不包含用户输入原值。
- `context` 只允许上表 6 个键，值去除控制字符/换行并截断到 128 字符；未知键丢弃。
- **禁止**进入错误对象的内容：上游响应体原文、请求/响应 headers、Authorization/API Key/token、带 query 或凭据的 URL、Cookie、用户消息/提示词、工具参数与结果、文件路径、SQL、Rust 错误链/backtrace、panic payload、设备标识。
- 上游错误只解析并保留状态码、错误类型/码、request id；解析失败时这些字段为 `None`，仅保留本地分类与 `diagnostic_id`。
- `diagnostic_id` 使用随机 UUID/ULID 生成，与密钥/内容无关；本地脱敏日志可用它关联内部错误链与堆栈，仅保存在设备本地且不默认上传。

## 6. 错误码注册表

> 命名规则：`<domain>.<reason>`，全小写 snake_case；`domain` 为稳定模块名，`reason` 使用过去分词/名词/形容词（如 `auth_invalid`、`no_candidate`、`not_found`）。下表为 v1 基线；实现时新增码必须先登记到本表与 `polyroute-core` 的集中错误码常量模块。`retryable` 列是默认值；"视原因"在备注说明。

### 6.1 通用与校验

| code | category | retryable | suggested_actions | 说明 |
| --- | --- | --- | --- | --- |
| `validation.invalid_argument` | validation | false | — | 参数校验失败；`details.field_errors` 给出字段错误 |
| `validation.required` | validation | false | — | 必填字段缺失（字段级错误码） |
| `validation.invalid_format` | validation | false | — | 格式错误（字段级错误码） |
| `validation.invalid_url` | validation | false | — | URL 非法或协议不被允许（仅 http/https） |
| `validation.invalid_model_ref` | validation | false | — | 模型/路由组引用格式错误（应为 `provider/model` 或 `group/<id>`） |
| `validation.out_of_range` | validation | false | — | 数值/长度越界；`context.limit` / `context.actual` |
| `validation.too_long` | validation | false | — | 字段或列表超长 |
| `validation.unsupported_value` | validation | false | — | 不支持的模式/枚举值 |
| `validation.not_found` | not_found | false | — | 通用资源不存在（优先使用领域专用码） |
| `conflict.already_exists` | conflict | false | — | 通用重复冲突（优先使用领域专用码） |
| `internal.unexpected` | internal | false | — | 未预期内部错误或捕获的 panic；不暴露 payload/堆栈 |
| `stream.lagged` | stream | true | `retry` | 事件订阅队列溢出；用最后 `seq` 重新订阅/重放 |
| `operation.not_found` | not_found | false | — | 长任务不存在 |
| `operation.not_cancellable` | conflict | false | — | 长任务已终态或不可取消 |
| `core.not_initialized` | core | false | — | 未调用 `core_initialize` 或初始化失败 |
| `core.already_initialized` | core | false | — | 重复初始化且参数不同 |
| `core.contract_incompatible` | core | false | `update_app` | 契约 major 不匹配或客户端 minor 高于 Core；`context` 带期望/实际版本 |
| `core.storage_migration_failed` | storage | false | `open_settings(backup)` | SQLite 迁移失败；不自动删库，引导恢复/诊断 |
| `storage.busy` | storage | true | `retry` | SQLite busy/locked；可带 `retry_after_ms` |

### 6.2 M2 订阅与模型获取（Cursor 实验性适配器）

| code | category | retryable | suggested_actions | 说明 |
| --- | --- | --- | --- | --- |
| `auth.pending` | auth | true | `wait` | 浏览器授权尚未完成；`auth_complete` 轮询时返回 |
| `auth.failed` | auth | false | `reauth` | 授权会话过期或被拒绝；需重新发起登录 |
| `auth.reauth_required` | auth | false | `reauth` | 上游返回 401，订阅登录失效；不自动删除账号 |
| `auth.session_not_found` | auth | false | `reauth` | 临时授权会话不存在或已取消 |
| `quota.exceeded` | quota | true | `wait` | 上游 429/订阅用量限制；`retry_after_ms` 可选；结构化 trailer 须错误码为 `resource_exhausted`/`rate_limited` 且不是客户端版本拒绝 |
| `upstream.client_outdated` | upstream | false | `update_app` | 上游明确拒绝过旧客户端（如 Connect trailer 的 `Update Required`）；不误判为配额，不回显上游正文 |
| `permission.upstream_denied` | permission | false | — | 上游 403（区域/套餐/模型限制）；不暴露原始响应；本地化提示地区/套餐/模型权限不允许 |
| `network.unreachable` | network | true | `retry` | 无法连接上游或本地网络失败 |
| `timeout.deadline_exceeded` | timeout | true | `retry` | 请求超时 |
| `upstream.unavailable` | upstream | true | `retry` | 上游 5xx/临时不可用 |
| `upstream.protocol_error` | upstream | false | `retry` | 响应格式无法解析或协议不匹配（不回显响应体） |
| `provider.not_found` | not_found | false | — | 供应商不存在 |
| `account.not_found` | not_found | false | — | 账号不存在 |
| `storage.failed` | storage | false | — | 本地 SQLite 操作失败 |
| `core.storage_migration_failed` | core | false | — | 本地数据库迁移失败；不自动删库 |
| `crypto.vault_unavailable` | crypto | false | — | 保险库无法解密/密钥材料不足 |
| `storage.io_error` | storage | false | — | 本地存储 I/O 失败（如磁盘满） |
| `storage.corrupt` | storage | false | `open_settings(backup)` | 数据库/文件损坏 |
| `storage.not_found` | not_found | false | — | 存储记录不存在 |
| `storage.revision_conflict` | conflict | true | `retry` | 并发写入冲突；重新读取后可重试 |
| `crypto.vault_locked` | crypto | true | `retry` | 保险库/设备解锁状态暂不可用 |
| `crypto.decrypt_failed` | crypto | false | `open_settings(backup)` | 保险库解密失败 |
| `crypto.invalid_key` | validation | false | — | 主密钥格式/长度非法 |
| `crypto.secure_storage_unavailable` | crypto | true | `retry` | 系统 Keychain/Keystore 暂不可用或未授权 |
| `masking.invalid_rule` | validation | false | `open_settings(privacy)` | 脱敏规则非法（正则/长度等） |

### 6.2 供应商、账号与授权

| code | category | retryable | suggested_actions | 说明 |
| --- | --- | --- | --- | --- |
| `provider.not_found` | not_found | false | — | 供应商不存在 |
| `provider.already_exists` | conflict | false | — | 供应商名称/配置重复 |
| `provider.invalid_config` | validation | false | `edit_provider` | Base URL/协议/模型配置非法 |
| `provider.auth_invalid` | auth | false | `edit_provider` | API Key 无效、被撤销或 Gateway Key 错误 |
| `provider.permission_denied` | permission | false | `edit_provider` | 凭据无权访问该模型/接口 |
| `provider.rate_limited` | rate_limit | true | `retry`, `switch_model` | 429/限流；`retry_after_ms` 可用时必填 |
| `provider.insufficient_balance` | quota | false | `switch_model`, `open_settings(providers)` | 余额不足/欠费；不自动重试 |
| `provider.quota_exhausted` | quota | false | `wait`, `switch_model` | 配额耗尽；重置时间已知时给 `retry_after_ms` |
| `provider.network_unreachable` | network | true | `retry`, `open_settings(network)` | DNS/连接/代理失败 |
| `provider.tls_error` | network | false | `edit_provider`, `open_settings(network)` | 证书/握手校验失败；不自动跳过校验 |
| `provider.network_timeout` | timeout | true | `retry` | 连接/首 token/空闲/总超时 |
| `provider.upstream_error` | upstream | true | `retry`, `switch_model` | 上游 5xx/临时服务错误 |
| `provider.invalid_response` | upstream | true | `retry`, `switch_model` | 上游响应/SSE 无法解析 |
| `provider.model_not_found` | not_found | false | `switch_model`, `open_settings(providers)` | 模型不存在或未暴露 |
| `provider.content_policy` | upstream | false | `switch_model` | 上游内容安全策略拒绝 |
| `provider.context_length_exceeded` | validation | false | `compact_context`, `switch_model` | 上游因上下文长度拒绝请求 |
| `account.not_found` | not_found | false | — | 账号不存在 |
| `account.disabled` | permission | false | `open_settings(providers)` | 账号被用户停用 |
| `account.reauth_required` | auth | false | `reauth` | OAuth/订阅账号需重新登录；`retry_after_ms` 无 |
| `account.credentials_missing` | auth | false | `reauth` | 凭据缺失/被清除 |
| `account.cooldown_active` | rate_limit | true | `wait`, `switch_model` | 账号冷却中；`retry_after_ms` 为剩余冷却 |
| `account.quota_exhausted` | quota | false | `wait`, `switch_model` | 账号配额耗尽；重置时间已知时给 `retry_after_ms` |
| `auth.cancelled` | cancelled | false | `retry` | 用户取消授权 |
| `auth.denied` | permission | false | `retry` | 用户在授权页拒绝 |
| `auth.state_mismatch` | auth | false | `retry` | OAuth state/PKCE 校验失败 |
| `auth.device_code_expired` | timeout | false | `retry` | 设备码过期 |
| `auth.callback_invalid` | validation | false | `retry` | 回调 code/URL 非法 |
| `auth.provider_error` | auth | true | `retry` | 授权服务端临时错误 |
| `auth.timeout` | timeout | true | `retry` | 等待授权超时 |

### 6.3 路由、Agent 与工具

| code | category | retryable | suggested_actions | 说明 |
| --- | --- | --- | --- | --- |
| `routing.no_candidate` | routing | false | `wait`, `edit_routing`, `switch_model` | 路由组无可用候选；最早重置时间已知时给 `retry_after_ms` |
| `routing.group_not_found` | not_found | false | `edit_routing` | 路由组不存在 |
| `routing.cycle` | validation | false | `edit_routing` | 嵌套路由组循环 |
| `routing.invalid_member` | validation | false | `edit_routing` | 成员格式/引用非法 |
| `routing.strict_failover_denied` | routing | false | `edit_routing`, `switch_model` | `stays=strict` 禁止切换，保留原始失败上下文 |
| `routing.trace_not_found` | not_found | false | — | 路由追踪记录不存在 |
| `agent.profile_not_found` | not_found | false | `open_settings(about)` | 智能体配置不存在（设置→智能体入口） |
| `agent.session_not_found` | not_found | false | — | 会话不存在 |
| `agent.run_not_found` | not_found | false | — | run 不存在 |
| `agent.run_not_active` | conflict | false | — | run 已终态，不能取消/恢复 |
| `agent.run_not_resumable` | conflict | false | `retry` | 中断 run 无法安全继续，由 UI 引导重试 |
| `agent.approval_not_found` | not_found | false | — | 审批不存在 |
| `agent.approval_already_resolved` | conflict | false | — | 审批已解决且 decision 不同；UI 刷新状态 |
| `agent.approval_mismatch` | validation | false | — | `approval_id` 与 `tool_call_id` 不匹配 |
| `agent.approval_invalidated` | conflict | false | `retry` | run 中断/后台挂起后审批失效，绝不自动批准 |
| `agent.approval_expired` | timeout | false | `retry` | 审批超时失效，绝不自动批准 |
| `agent.context_overflow` | agent | false | `compact_context`, `switch_model` | 本地上下文预估超限/需要压缩 |
| `agent.max_steps_exceeded` | agent | false | `retry` | 达到最大步数，可继续新 run |
| `agent.invalid_profile` | validation | false | — | 智能体配置字段非法 |
| `agent.cancelled` | cancelled | false | — | 用户取消 run（已保留部分输出） |
| `chat.cancelled` | cancelled | false | — | 用户停止对话流（已保留部分输出） |
| `tool.not_found` | not_found | false | `open_settings(mcp)` | 工具不存在/已下线 |
| `tool.denied_by_policy` | permission | false | `open_settings(mcp)` | 工具策略拒绝（allow/ask/deny 中的 deny） |
| `tool.denied_by_user` | permission | false | — | 用户拒绝审批（通常作为工具结果呈现，非致命错误） |
| `tool.execution_failed` | tool | false* | — | 工具执行失败；只读且明确可重试时可由 Core 设为 true |
| `tool.timeout` | timeout | false* | — | 工具超时；副作用工具绝不可自动重试，只读工具可设 true |
| `tool.cancelled` | cancelled | false | — | 工具被取消 |
| `tool.result_too_large` | tool | false | — | 工具输出超过上限，已截断/拒绝 |
| `tool.unsafe_url_blocked` | permission | false | — | SSRF/私网/环回/云元数据地址被拦截 |
| `tool.permission_denied` | permission | false | — | 系统权限（剪贴板/通知等）被拒绝 |
| `mcp.server_not_found` | not_found | false | `open_settings(mcp)` | MCP Server 不存在 |
| `mcp.invalid_config` | validation | false | `open_settings(mcp)` | URL/传输/认证配置非法 |
| `mcp.transport_unsupported` | validation | false | `open_settings(mcp)` | 移动端不支持 `stdio` 等传输 |
| `mcp.connection_failed` | network | true | `retry`, `open_settings(mcp)` | 连接失败/超时/网络错误 |
| `mcp.tls_error` | network | false | `open_settings(mcp)` | MCP TLS/证书校验失败 |
| `mcp.protocol_error` | mcp | true | `retry` | JSON-RPC/MCP 协议错误或无效响应 |
| `mcp.auth_required` | auth | false | `reauth` | 需要 OAuth/Bearer 授权；target `mcp_server_id` |
| `mcp.auth_failed` | auth | false | `reauth` | MCP 鉴权失败/令牌失效 |
| `mcp.tool_not_found` | not_found | false | `open_settings(mcp)` | MCP 工具不存在，建议刷新工具列表 |
| `mcp.tool_call_failed` | mcp | false | — | MCP 工具调用失败（非超时/取消） |

\* 仅当工具明确只读且操作幂等时，Core 才可把 `tool.execution_failed` / `tool.timeout` 标记为 `retryable=true`；副作用/破坏性工具必须为 `false`。

### 6.4 备份、同步与其它

| code | category | retryable | suggested_actions | 说明 |
| --- | --- | --- | --- | --- |
| `backup.invalid_format` | validation | false | — | 不是受支持的 PolyRoute 备份文件 |
| `backup.unsupported_version` | validation | false | `update_app` | 备份格式版本高于当前 App 支持 |
| `backup.wrong_passphrase` | backup | false | — | 口令错误；`field_errors` 指向 `passphrase`，UI 保持输入 |
| `backup.corrupt` | backup | false | — | 密文/校验/结构损坏 |
| `backup.import_conflict` | conflict | false | — | 导入预览/应用冲突，由 UI 展示冲突项 |
| `backup.export_failed` | backup | true | `retry` | 导出 I/O 失败或操作被中断 |
| `sync.invalid_config` | validation | false | `open_settings(backup)` | 同步远端配置非法 |
| `sync.auth_failed` | auth | false | `reauth` | 同步远端鉴权失败 |
| `sync.network_failed` | network | true | `retry` | 同步网络失败 |
| `sync.conflict` | conflict | false | — | 同步合并冲突，需 UI 引导处理 |
| `sync.remote_changed` | conflict | true | `retry` | 条件写入失败（远端已变化），重新合并后重试 |

## 7. 重试与故障转移规则

- **Core 自动重试**只允许用于幂等网络操作（连接测试、GET 模型/配额目录、同步条件读/写重试等），且必须在超时预算内并遵守 `retry_after_ms`；不得自动重试创建/删除/审批/工具执行等非幂等操作。
- **Agent run 自动故障转移**只发生在首个可见 delta 发出之前；一旦有可见输出或工具已开始执行，流中断只保存部分输出并返回错误（`retryable` 视错误而定），不自动切换/重放。副作用工具永不自动重放。
- **UI 重试**：仅当 `retryable=true` 或 `suggested_actions` 含 `retry` 时显示重试入口；若 `retry_after_ms` 存在，禁用并倒计时或显示 `wait`；不得在用户未操作时自动触发非幂等重试。
- **审批**：任何超时/过期/后台挂起只导致审批失效，绝不自动批准。
- **未知错误码**：Flutter 显示本地化通用标题 + fallback `message`（若存在）+ `diagnostic_id` 与可展开技术详情；不得把未知码当作成功或静默吞掉。

## 8. 本地化与 UI 文案

- Core 不负责最终用户文案；Flutter 在 `app/lib/l10n/` 建立 `error.<code>` 映射（ARB，zh-CN + en-US），按 [DESIGN.md](../../DESIGN.md) §13 公式"发生了什么 + 可以做什么"生成主文案，最多 2 句。
- 参数来源仅限安全字段：`details` 中资源名称/ID、`retry_after_ms`、`context` 白名单值；不得把 `upstream_code`/`upstream_request_id` 放进主文案，只放技术详情。
- 技术详情（可折叠）可显示：`code`、`diagnostic_id`、`upstream_status`、`upstream_code`、`upstream_request_id`、`retry_after_ms`、`context`、字段错误；提供"复制详情"按钮，复制内容必须再次脱敏且不含任何原始上游响应/密钥。
- 基线文案示例（与 DESIGN.md §13 一致）：

| code | zh-CN 主文案 | en-US 主文案 |
| --- | --- | --- |
| `provider.network_timeout` | 无法连接到 {provider}：请求超时。请检查网络或代理后重试。 | Can't reach {provider}: the request timed out. Check your network or proxy and try again. |
| `account.reauth_required` | {account} 账号需要重新登录。请重新授权后继续使用。 | Your {account} account needs to sign in again. Reauthorize it to continue. |
| `routing.no_candidate` | 当前路由组没有可用模型。所有账号都在冷却或配额已耗尽；请等待重置或切换模型。 | No models are available in this routing group. All accounts are cooling down or out of quota. Wait for a reset or switch models. |
| `agent.context_overflow` | 对话已超出模型上下文窗口。请压缩历史或切换到上下文更大的模型。 | This conversation exceeds the model's context window. Compact the history or switch to a model with a larger context. |
| `mcp.connection_failed` | 无法连接 MCP Server「{server}」。请检查地址和网络，或重新登录授权。 | Can't connect to MCP server "{server}". Check the URL and network, or sign in again. |
| `stream.lagged` | 实时更新落后，正在重新同步… | Live updates fell behind. Resyncing… |
| `core.contract_incompatible` | 应用与核心组件版本不兼容。请更新 PolyRoute 后重试。 | This app and core build are incompatible. Update PolyRoute and try again. |
| `backup.wrong_passphrase` | 备份口令不正确。请重新输入。 | The backup passphrase is incorrect. Enter it again. |

- 所有已注册错误码在 M1 建立 l10n 覆盖检查：新增码若缺少 zh-CN/en-US 映射，测试失败（可临时使用通用文案但必须在同一变更补齐）。
- 无障碍：错误出现时通过 live region 播报主文案；字段错误与输入框关联；错误卡片/弹层的按钮使用明确动词；不要只靠红色表达错误。

## 9. 实现约束与测试

- Rust：各 crate 使用 `thiserror` 定义领域错误；`polyroute-core` 提供集中 `ErrorCode` 常量/`ErrorCategory`/`SuggestedAction`/`CoreError`；`polyroute-ffi` 统一映射为 DTO 并执行 §5 清洗；禁止在业务代码散落字符串错误码。
- `anyhow` 仅用于 CLI/测试，不得出现在 FFI 错误类型；FFI 边界用 `catch_unwind` 捕获 panic，映射为 `internal.unexpected`，panic payload 不进入 DTO，仅以脱敏方式记录位置/类型。
- 日志：结构化记录 `diagnostic_id`、`code`、`category`、`retryable`、`provider_id`/`account_id`/`run_id`/`operation_id`、`upstream_status`、耗时；不记录密钥、Authorization、完整 URL、消息正文、工具参数/结果、原始响应体。Release 关闭 debug 日志。
- 测试（M1 起纳入默认离线测试）：
  - 错误码注册表快照测试：每个码有固定 category/retryable 默认值/合法动作；禁止重复码或复用语义；
  - 清洗测试：用含假密钥、Authorization、邮箱/内容、超长字符串、非法字符的上游错误/panic 构造错误，断言 DTO 与日志不含敏感原文，字段被丢弃/截断，大小不超上限；
  - 动作测试：`suggested_actions` 目标合法（如 `reauth` 带 account/provider/mcp id；`open_settings` 带合法 section）；未知动作/分类在 Dart 侧安全降级；
  - 重试规则测试：副作用工具/可见输出后的 run 不自动重试；审批过期不自动批准；`retry_after_ms` 存在时 UI 禁用重试；
  - 本地化覆盖测试：所有已注册 code 在 zh-CN/en-US ARB 中存在主文案；Widget test 覆盖错误卡片、技术详情、复制脱敏与无障碍播报；
  - panic 边界测试：模拟 panic 返回 `internal.unexpected` 且不泄漏 payload/堆栈。
