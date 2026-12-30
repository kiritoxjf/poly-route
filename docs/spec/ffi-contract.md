# PolyRoute FFI Contract

> 状态：M0 基线草案（v1）。本文是 Flutter 与 Rust Core 之间 `polyroute-ffi` 边界的事实源；实现与本文冲突时先更新本文并评审。
>
> 相关文档：[README.md](../../README.md)（架构与产品基线）、[AGENTS.md](../../AGENTS.md)（工程约束）、[docs/design/screens-and-flows.md](../design/screens-and-flows.md)（界面流程）、[docs/spec/error-model.md](./error-model.md)（错误模型）。

## 1. 已定决策

| 决策 | 结论 |
| --- | --- |
| 交互模型 | **类型化命令 + 按 `run_id` / `operation_id` 订阅的 scoped stream**；列表/状态变化用 `watch_changes` 失效通知 + 分页查询 |
| 流式背压 | 文本/推理/工具参数 delta 按 **16ms 窗口合批**（最长 33ms 强制刷新）；每订阅者有界队列；溢出时关闭订阅并以 `stream.lagged` 提示从持久化日志重放；取消用 `run_id` + `CancellationToken` |
| 错误码 | 稳定小写命名空间字符串（如 `account.reauth_required`）+ `ErrorCategory` + 结构化字段 + 类型化 `suggested_actions` |
| 版本 | Semver 契约版本 + 初始化握手；同 major 向后兼容（只增不删），major 不匹配快速失败 |
| DTO 边界 | 独立 FFI DTO，不直接暴露领域模型；密钥只进不出；错误详情仅白名单脱敏字段 |

## 2. 范围与原则

- 本文覆盖 `polyroute-ffi` 暴露给 Flutter 的命令、流、DTO、生命周期、版本协商与安全边界；不规定 `polyroute-core`/`provider`/`routing`/`agent` 的内部 Rust API。
- `polyroute-ffi` 只做**薄封装**：参数校验、DTO 映射、命令编排、事件转换、错误映射；不包含网络、路由、存储或 Agent 业务规则。
- Core 是业务状态唯一事实源；Dart 不维护第二份业务数据库、不解析厂商协议、不直接发起模型请求。Dart 可以缓存 UI 视图模型，但以 Core 返回/推送的数据为准。
- 所有跨 FFI 类型使用独立 DTO（`*Dto` 后缀），与领域模型解耦；DTO 字段显式命名，不传内部句柄、Rust trait 对象、内部错误链或密钥引用。
- 所有 fallible 命令返回 `Result<T, CoreErrorDto>`；错误结构与语义以 [error-model.md](./error-model.md) 为准。FFI 边界不得 panic，panic 必须被捕获并映射为 `internal.unexpected`。
- 逻辑签名用伪 Rust 表示；实际 FRB 生成签名/类型名以 `flutter_rust_bridge` v2 代码生成为准，生成文件不得手改。Dart 侧只在 `app/lib/core/ffi/` 包装层直接引用生成绑定，feature 层不得直接 import 生成代码。

## 3. 初始化、握手与版本

### 3.1 生命周期命令

```rust
// 伪签名；实际以 FRB 生成为准
fn core_initialize(init: CoreInitDto) -> Result<HandshakeDto, CoreErrorDto>;
fn core_handshake() -> Result<HandshakeDto, CoreErrorDto>;
fn core_set_lifecycle(state: CoreLifecycleStateDto) -> Result<LifecycleAckDto, CoreErrorDto>;
```

- `core_initialize` **必须**是第一个成功调用的命令，且只初始化一次：
  - 校验契约版本、打开 SQLite、执行前向迁移、初始化加密保险库/密钥材料；
  - 成功返回 `HandshakeDto`；之后重复调用同参数返回同一握手（幂等），不同参数返回 `core.already_initialized`。
  - 契约不兼容返回 `core.contract_incompatible`（不可重试，建议动作 `update_app`）；Core 保持未初始化状态，Flutter 显示阻塞式升级页，不进入业务界面。
  - 迁移失败返回 `core.storage_migration_failed`（`storage.*` 分类同样映射）；Flutter 显示恢复/备份引导，不自动删库。
- 初始化前调用任何其他命令/流，返回 `core.not_initialized`。
- `core_handshake` 无副作用，返回当前契约/能力信息，用于调试与前后台恢复后重新确认。
- `core_set_lifecycle` 由 Flutter 平台生命周期服务调用：
  - `foreground`：恢复前台；Core 对账持久化的活动 run/operation，将无活动任务的状态标记为 `interrupted` 并发出变更通知；待审批失效（见 §6.5）。
  - `background`：进入后台；Core 可继续当前任务一小段时间，不承诺后台长期运行；不启动新任务。
  - `background_expiring`：系统即将挂起/后台时间到期；Core 取消活动网络/工具任务，持久化部分输出，将 run 标记为 `interrupted`，使待审批失效。
- iOS/Android 的 `beginBackgroundTask`、前台服务、通知权限由 Flutter 平台服务负责；Core 不直接调用平台生命周期 API。

#### M1 实现子集（当前）

- M1 已落地 `core_initialize`、`core_handshake`、`core_set_lifecycle` 与结构化 `CoreErrorDto`；`CoreInitDto` 当前仅包含 `client_contract_version`、`app_version`、`platform`、`locale`。`data_dir` 与 `master_key` 在 M2 落地 SQLite 与保险库时按本契约追加，M1 不传递未使用的路径或密钥。
- M1 启动流程：`main()` 先 `RustLib.init()`，再调用 `core_initialize`；失败（含 `core.contract_incompatible`）或握手版本不匹配时显示阻塞式启动错误页，不进入业务界面。前台/后台切换通过 `WidgetsBindingObserver` 转发 `core_set_lifecycle`。
- `echo_stream` 是 M1 开发/诊断用回显通道（Settings → Core diagnostics），不承载业务事件；正式流式 run 语义（取消、背压、重放、`stream.lagged`）随 M2/M3 按 §6 实现。

#### M2 实现子集（当前）

- `core_initialize` 已接收 `data_dir` 与只写 `master_key`（32 字节，Flutter 从系统安全存储读取/生成）；Core 打开 `polyroute.sqlite3`、执行前向迁移（schema v2 追加 `settings`/`conversations`/`messages`，v3 追加 `disabled_models`，v4 追加消息用量列，v5 追加 `providers.protocol`/`base_url`/`allow_insecure_http`，v6 追加 `providers.enabled`/`plan_name`，v7 追加 `models.context_token_limit`/`context_token_limit_max`/`price_milli`，v8 追加 `models.max_output_tokens`/`reasoning_levels`/`input_price_micros`/`output_price_micros`，v9 追加 `cursor_checkpoints`/`cursor_blobs`，v10 追加消息的 `thinking` 与 `thinking_duration_ms`，v11 追加 `usage_records`，v12 追加 `usage_records.cache_read_tokens`）并初始化 AES-256-GCM 保险库，密钥缓冲用后 zeroize。
- 握手 `capabilities` 包含 `provider.subscription.cursor`、`chat.cursor`、`provider.custom`、`provider.preset.chatgpt`、`provider.presets`、`chat.api_key`、`catalog.models_dev`、`chat.cancel`、`chat.reasoning`、`usage.ledger`；`schema_version` 为 12，契约版本为 `1.16.0`（`1.16.0` 为用量 DTO 追加可选 `cache_read_tokens`，并新增 `usage_daily` 与 `usage_breakdown`。`1.15.0` 新增 `usage_summary` 与 `usage_record_list`。`1.14.0` 为 `ChatEventDto` 追加可选 `thinking_delta` 与 `thinking_duration_ms`，并为 `ChatMessageDto` 追加可选 `thinking` 与 `thinking_duration_ms`。`1.13.0` 新增可选 `ChatSendDto.request_id` 与同步命令 `chat_cancel(request_id)`。`1.12.0` 为 `ModelDto` 追加 `max_output_tokens`、`reasoning_levels`、`input_price_micros`、`output_price_micros`，并在 API Key 供应商拉取、手动添加和探测时用 models.dev 补全元数据；`1.11.0` 新增 `provider.presets` 与内置 API Key 预设 `kind`：`chatgpt`、`openai`、`anthropic`、`gemini`、`deepseek`、`kimi`、`glm`、`minimax`、`qwen`、`openrouter`、`ollama`、`lmstudio`，其中 `ollama`/`lmstudio` 允许空 API Key；`1.10.0` 为 `ProviderCreateDto` 新增 `kind`：空或 `custom` 为自定义供应商；其他值返回 `validation.invalid_argument`。`1.9.0` 新增 `provider_set_enabled`、`provider_refresh_plan`、`account_create`、`account_delete`、`account_plan_usage`，以及 `ProviderDto` 的 `enabled`、`plan_name`）。v5 迁移追加 `providers.protocol`/`base_url`/`allow_insecure_http`；v6 追加 `providers.enabled`（默认启用）与 `plan_name`；v7 追加模型的 `context_token_limit`、`context_token_limit_max` 与 `price_milli`；v8 追加 `max_output_tokens`、`reasoning_levels` 与整数微美元价格；v9 追加 Cursor 会话 checkpoint 与 KV blob；v10 追加消息推理文本与时长。`ModelDto` 在目录提供时返回这些字段，缺失时为空。`price_milli` 仍只表示 Cursor 的账号相对倍率，不用 models.dev 价格填充。禁用供应商会清除该供应商的默认模型，且不能用于选择默认模型或发起对话。
- 新增命令：`auth_start(provider_kind)`、`auth_complete(auth_id)`（轮询，未完成返回 `auth.pending`）、`auth_cancel(auth_id)`、`provider_list`、`account_list(provider_id?)`、`account_create(provider_id, label, api_key)`（仅用于自定义与内置 API Key 预设供应商，按 `provider_id + label` 复用或新建账号）、`account_delete(account_id)`（删除账号及其密钥，供应商只剩一个账号时拒绝删除）、`account_plan_usage(account_id)`（该 Cursor 账号的当前周期用量；非 Cursor、无令牌或上游失败时返回 null；金额为美元美分，缺失字段保持空值）、`provider_fetch_models(provider_id)`、`model_list(provider_id)`。对应 DTO 只返回 `has_secret`/状态，不返回明文令牌或 `secret_ref`。
- 自定义 API Key 供应商命令：`provider_create(ProviderCreateDto { name, protocol, base_url, api_key, allow_insecure_http, model_ids, kind })`、`provider_add_models(provider_id, model_ids)`、`provider_probe_models(ProviderProbeDto)`、`provider_test_model(ProviderProbeDto)`；`provider_fetch_models` 对自定义与内置 API Key 预设供应商拉取目录并合并保留手动模型 ID。除 `ollama` 与 `lmstudio` 外，内置预设必须提供 API Key；`chatgpt` 预设不是 ChatGPT 订阅登录。`protocol` 取 `openai_chat`、`openai_responses`、`anthropic_messages`、`gemini`。API Key 只写不返回；`ProviderDto` 仅给出 `protocol`、`base_url` 与模型数量。Base URL 规则：公网必须 HTTPS；仅显式确认后的本机/局域网地址允许 HTTP；拒绝凭据、查询串、片段与云元数据地址。`provider_probe_models` 返回模型列表，`provider_test_model` 只返回成功/延迟或分类错误，不回传上游正文。供应商先保存再拉取模型，拉取失败保留供应商，可重试或使用手动模型 ID。
- 自定义供应商的 `chat_stream` 发送完整会话历史；错误码复用 `provider.auth_invalid`（`edit_provider`）、`provider.rate_limited`、`provider.network_unreachable`、`provider.tls_error`、`provider.network_timeout`、`provider.upstream_error`、`provider.invalid_response` 等。
- `models_set_enabled(provider_id, model_ids, enabled)` 原子修改当前目录中指定的模型 ID，并返回该供应商的最新目录。`ModelDto.enabled` 为可选字段，缺省视为启用。目录刷新不清除禁用记录；禁用默认模型会清除默认选择。空列表、目录外 ID 或尝试为禁用模型设置默认/发起对话时返回 `validation.invalid_argument`。
- 默认模型与对话命令：`default_model_get`、`default_model_set(provider_id, model_id)`、`chat_conversation_list`、`chat_message_list(conversation_id)`、`chat_stream(request: ChatSendDto)`、`chat_cancel(request_id)`。`ChatSendDto.request_id` 可选；Flutter 应始终传入。该 id 在准备本轮之前登记。`chat_cancel` 为同步命令，该轮仍在进行时返回 true，未知或已结束的 id 返回 false。Cursor 与 API Key 流在等待时约每 50ms 检查取消。取消后终态 `error_code` 为 `chat.cancelled`，已生成文本保留。`chat_stream` 通过 stream 发送增量 `ChatEventDto { seq, conversation_id, delta, done, error_code? }`；推理增量以可选 `thinking_delta` 发出，不混入可见 `delta`。成功结束的终态事件可带 `model_id`、`duration_ms`、`input_tokens`、`output_tokens`、`thinking_duration_ms`。失败以稳定的 `error_code` 结束，不暴露上游正文；用户消息在发送前持久化，assistant 文本、推理与本次用量在完成后持久化。只有推理、没有可见文本的轮次也会保存。Gemini 仅在模型标记支持推理时请求 `includeThoughts`；返回的 `thought` 片段不进入可见回复。Cursor 会话的 checkpoint 与 KV blob 在该轮结束后写入本地，供下一轮恢复上下文；这些字节不出现在 DTO 中。
- 已落地的适配器为 `cursor`（实验性、非官方，详见 `docs/compat/cursor.md`）、自定义 API Key 的四种协议，以及全部内置 API Key 预设（`kind` 见上）。API Key 供应商的模型列表仍以厂商返回为准；models.dev 只补全显示名、推理档位、上下文、最大输出、图像输入与每百万 token 的微美元价格。目录缓存在应用数据目录，有效期 24 小时；拉取失败时使用过期缓存，再使用内置离线种子。补全失败不导致厂商拉取失败。Cursor 目录不走 models.dev。对话成功、失败或取消后写入 `usage_records`，不保存消息正文。`usage_summary(from_ms, to_ms)`、`usage_record_list(from_ms, to_ms, limit, offset)`、`usage_daily(from_ms, to_ms, tz_offset_ms)` 与 `usage_breakdown(from_ms, to_ms, group)` 返回区间汇总、最近记录、按本地日汇总和按供应商/模型/账号分布。没有记录的日期不补零。仅当输入/输出 token 与目录中的输入/输出价格都已知时才估算费用（微美元）；否则费用为空，界面显示“—”。缓存读取只记录上游公开字段：OpenAI Chat 的 `prompt_tokens_details.cached_tokens`、Responses 的 `input_tokens_details.cached_tokens`、Anthropic 的 `cache_read_input_tokens`、Gemini 的 `cachedContentTokenCount`。未回报时保持空值。费用估算不计入缓存 token。推理 token、首 token 延迟、配额窗口和路由追踪不在本切片。

### 3.2 握手 DTO

```text
CoreInitDto {
  client_contract_version: String,   // Flutter 绑定编译时的契约版本，如 "1.0.0"
  app_version: String,               // 构建版本，仅诊断
  platform: String,                  // "ios" | "android"
  locale: String,                    // BCP 47，如 "zh-CN" / "en-US"，用于默认值，不用于错误主文案
  data_dir: String,                  // 应用私有可写目录（Flutter 平台服务提供）
  master_key: SecretBytes,           // 只写；见 §7；Core 立即 zeroize 临时缓冲
}

HandshakeDto {
  contract_version: String,          // 当前 Core 实现的契约版本（semver）
  core_version: String,              // PolyRoute Core 版本
  schema_version: u32,               // 当前 SQLite schema 版本
  capabilities: Vec<String>,         // 可选能力/实验特性，如 "provider.subscription.chatgpt"
  initialized_at_ms: i64,            // UTC Unix 毫秒
}
```

- 契约版本从 `1.0.0` 开始：
  - **patch**：文档/实现修复，不改变 wire 形状与语义；
  - **minor**：只增不删——新增命令、流事件、可选 DTO 字段、能力字符串、错误码/动作枚举值（客户端必须对未知值有安全降级）；
  - **major**：删除/重命名字段或命令、改变字段语义、新增必填字段、改变默认行为等不兼容变更。
- 兼容判定：major 必须相同；`client_contract_version` 的 minor 不得高于 Core 的 minor（防止旧 Core 配新绑定）。不匹配返回 `core.contract_incompatible`，并在安全详情中给出 `contract_expected` / `contract_actual`。
- Dart 包装层在 `core_initialize` 后检查 `HandshakeDto.contract_version` 与自身常量；即使 Core 未返回错误，不匹配也必须进入阻塞升级页。
- `capabilities` 用于实验性功能/可选子系统开关（如订阅适配器、远程 magpie 管理读取、备份导入）；缺失能力时 UI 隐藏或禁用对应入口，不得仅靠 App 版本判断。

## 4. 命令与查询约定

### 4.1 命名与返回

- 命令名：`snake_case`，动词开头；查询 `list_*` / `get_*` / `query_*`，变更 `create_*` / `update_*` / `delete_*` / `set_*` / `start_*` / `cancel_*` / `resolve_*`，长任务 `*_start` 返回 `operation_id`。
- 所有 I/O 命令均为 async（FRB 异步调用），不得阻塞 Flutter UI isolate；Core 内部并发安全，写操作在事务中串行化到 SQLite。
- 查询分页统一：

```text
PageRequestDto { cursor: Option<String>, limit: u32 }  // 默认 50，最大 200；cursor 对客户端不透明
PageDto<T>     { items: Vec<T>, next_cursor: Option<String>, has_more: bool }
```

- 排序稳定且每个查询文档化（默认 `updated_at_ms DESC, id DESC`）；游标基于稳定排序键，不因新数据插入而重复/跳过已读项。
- 变更命令返回更新后的资源 DTO（或 `*AckDto { id, revision }`）；列表/集合通过查询或 `watch_changes` 刷新。DTO 包含 `revision: u64`（或集合 `revision`）用于诊断与并发冲突，Dart 不自行递增。
- 幂等性：
  - `run_start` 接受 `client_request_id`；同一 session 内相同 `client_request_id` 的重复调用返回已有 `RunHandleDto`，不创建第二个 run。
  - `run_cancel` / `operation_cancel` 幂等：对已终止 run 返回当前终态 ack。
  - `approval_resolve` 对同一 `approval_id` + 相同 decision 的重复调用幂等返回成功；不同 decision 返回 `agent.approval_already_resolved`。
  - 其余创建类命令通过唯一约束防止重复（如 provider 名称冲突返回 `provider.already_exists`），不静默覆盖。
- 参数校验失败返回 `validation.invalid_argument`（或更具体校验码），`details.field_errors` 列出字段级错误；不得在业务层用字符串解析错误。
- 连接/连通性测试（`provider_test_connection`、`mcp_test_connection`）的预期失败（网络/鉴权/协议）返回 `Ok(ConnectionTestResultDto { ok: false, error: Some(CoreErrorDto) })`，方便 UI 展示分类错误；参数非法等调用错误才返回 `Err`。

### 4.2 `watch_changes`（失效通知，不是数据通道）

```rust
fn watch_changes(scopes: Vec<ChangeScopeDto>) -> Stream<ChangeEventDto>;
```

```text
ChangeScopeDto = providers | accounts | routing_groups | agent_profiles | mcp_servers
               | sessions | run_states | usage | quotas | settings

ChangeEventDto {
  scope: ChangeScopeDto,
  revision: u64,
  kind: ChangeKindDto,        // reset | upsert | delete
  entity_ids: Vec<String>,    // reset 时为空
  timestamp_ms: i64,
}
```

- 订阅时对每个 scope 先发一条 `reset`，随后合并（debounce 约 50ms）同一 scope 的变更通知；`entity_ids` 最多 200 个，超过时改为 `reset`。
- **事件只是失效提示**：Dart 必须通过对应查询命令重新拉取数据，不得把事件 payload 当事实源，也不得本地增量合并后不回查。
- 队列溢出时 Core 关闭该订阅并返回 `stream.lagged`；Dart 包装层重新订阅并对所有 scope 重新查询。
- 该流只服务 UI 响应式刷新，不承载 token delta/工具事件；Agent 实时事件只走 `run_subscribe`。

## 5. 命令目录（按领域）

> 下表是 M0 基线命令集合与命名约定；具体字段随 M1/M2 实现追加并保持本文同步。所有命令都遵循 §4 与错误模型。

| 领域 | 命令 | 说明 |
| --- | --- | --- |
| Core / 设置 | `core_initialize`, `core_handshake`, `core_set_lifecycle`, `watch_changes`, `settings_get`, `settings_update` | 生命周期、契约、设置 |
| 供应商与模型 | `provider_list`, `provider_get`, `provider_create`, `provider_update`, `provider_delete`, `provider_set_enabled`, `provider_test_connection`, `provider_fetch_models`, `model_list`, `model_update_exposure`, `model_refresh_catalog` | 预设/自定义供应商、模型目录、暴露与 fallback 列表；远程 magpie 复用 provider 命令 |
| 账号与订阅授权 | `account_list`, `account_get`, `account_create`, `account_update`, `account_delete`, `account_set_enabled`, `account_refresh_quota`, `auth_start`, `auth_complete`, `auth_cancel` | API Key 账号直接创建；OAuth/设备码经 `auth_*`，令牌不跨 FFI 返回 |
| 路由组 | `routing_group_list`, `routing_group_get`, `routing_group_create`, `routing_group_update`, `routing_group_delete`, `routing_trace_get` | 模式、stays、嵌套、成员；按 `run_id`/`request_id` 查路由追踪 |
| 智能体 | `agent_profile_list`, `agent_profile_get`, `agent_profile_create`, `agent_profile_update`, `agent_profile_delete` | 指令、默认模型/组、工具策略、审批策略、步数/压缩配置 |
| 会话 | `session_list`, `session_get`, `session_create`, `session_update`, `session_delete`, `session_restore`, `session_search`, `message_list` | 重命名/置顶/回收站/搜索；消息分页读取 |
| Agent 运行 | `run_start`, `run_get`, `run_subscribe`, `run_cancel`, `run_resume`, `run_retry`, `approval_list_pending`, `approval_get`, `approval_resolve` | 运行与审批核心，见 §6；`run_resume`/`run_retry` 的恢复语义由 agent-runtime 规范细化，本契约固定其句柄/事件形式 |
| MCP | `mcp_server_list`, `mcp_server_get`, `mcp_server_create`, `mcp_server_update`, `mcp_server_delete`, `mcp_test_connection`, `mcp_refresh_tools`, `mcp_auth_start`, `mcp_auth_complete`, `mcp_auth_cancel`, `mcp_tool_policy_set` | 仅 Streamable HTTP / HTTP+SSE；`stdio` 返回 `mcp.transport_unsupported` |
| 用量与配额 | `usage_summary`, `usage_timeseries`, `usage_requests`, `quota_list`, `quota_refresh` | 整数 token/费用；未知价格用 `None`/`pricing_known=false` |
| 备份 / 同步 / 操作 | `backup_export_start`, `backup_import_inspect`, `backup_import_start`, `sync_start`, `operation_get`, `operation_subscribe`, `operation_cancel` | 长任务返回 `operation_id`，进度走操作流，终态结果由领域查询获取 |
| 脱敏 | `masking_settings_get`, `masking_settings_update`, `masking_preview` | 预览脱敏/还原结果；映射仅内存 |
| 诊断 | `diagnostics_export` | 导出已脱敏诊断包（显式用户操作；绝不含密钥/消息正文） |

## 6. Agent 运行、事件流与审批

### 6.1 核心签名

```rust
fn run_start(req: RunStartDto) -> Result<RunHandleDto, CoreErrorDto>;
fn run_get(run_id: RunId) -> Result<RunSnapshotDto, CoreErrorDto>;
fn run_subscribe(run_id: RunId, after_seq: u64) -> Stream<RunEventDto>;
fn run_cancel(run_id: RunId) -> Result<RunCancelAckDto, CoreErrorDto>;
fn approval_get(approval_id: ApprovalId) -> Result<ApprovalDetailDto, CoreErrorDto>;
fn approval_resolve(req: ApprovalResolveDto) -> Result<ApprovalResolutionDto, CoreErrorDto>;
```

```text
RunStartDto {
  session_id: SessionId,
  client_request_id: String,          // 幂等键，建议 UUID；同一 session 内唯一
  agent_profile_id: Option<AgentProfileId>,  // 缺省用会话/全局默认
  model_ref: Option<String>,          // "group/<id>" 或 "provider/model"，缺省用 profile 默认
}

RunHandleDto {
  run_id: RunId,
  session_id: SessionId,
  user_message_id: MessageId,
  assistant_message_id: MessageId,
}

RunSnapshotDto {
  run_id: RunId,
  session_id: SessionId,
  state: RunStateDto,
  last_seq: u64,
  stop_reason: Option<StopReasonDto>,
  usage: Option<UsageDto>,
  error: Option<CoreErrorDto>,
  routing_trace_id: Option<String>,
  pending_approval_ids: Vec<ApprovalId>,
}
```

- `run_start` 创建持久化 run 与用户/助手消息占位后立即返回句柄；**不**在命令返回中携带事件。Flutter 随后必须调用 `run_subscribe(run_id, 0)`；即使订阅晚于产生事件，也可从持久化日志完整重放。
- `run_subscribe` 语义见 §6.4。`run_get` 用于无流场景的当前快照。
- `run_cancel` 立即返回 `RunCancelAckDto { run_id, state }`；取消通过 `CancellationToken` 传播到 HTTP 流与工具执行，清理完成后以终态事件收尾。取消不删除已生成内容。

### 6.2 Run 事件信封

```text
RunEventDto {
  run_id: RunId,
  seq: u64,                 // 每个 run 内从 1 开始，严格递增、无空洞
  timestamp_ms: i64,        // UTC Unix 毫秒
  kind: RunEventKindDto,    // 带 payload 的枚举变体，见下表
}
```

| `kind` 变体 | 关键字段 | 说明 |
| --- | --- | --- |
| `run_started` | `session_id`, `user_message_id`, `assistant_message_id` | 首个事件（seq=1） |
| `route_selected` | `request_id`, `trace_id`, `provider_id`, `model_id`, `account_id?`, `routing_group_id?`, `attempt_index`, `failover_occurred` | 每次选定/切换候选时发出；故障转移仅发生在首个可见 delta 之前；失败发生在可见输出/工具执行之后时不切换 |
| `part_started` | `message_id`, `part_id`, `part_kind` (`text`/`reasoning`/`tool_call`/`tool_result`/`attachment`) | 新建内容块；UI 据此建立有序 part |
| `text_delta` | `message_id`, `part_id`, `delta` | 可见文本增量；可合批 |
| `reasoning_delta` | `message_id`, `part_id`, `delta` | 推理增量；可合批，默认折叠 |
| `tool_call_started` | `tool_call_id`, `tool_name`, `source_kind` (`builtin`/`mcp`), `source_id?`, `risk` (`read_only`/`side_effect`/`destructive`) | 模型发起工具调用 |
| `tool_call_args_delta` | `tool_call_id`, `delta` | 工具参数 JSON 增量；可合批 |
| `tool_call_completed` | `tool_call_id`, `status` (`succeeded`/`failed`/`cancelled`/`denied`), `result_preview?`, `error?` | 结果预览截断（约 2 KiB，脱敏）；完整结果从会话消息读取 |
| `approval_requested` | `approval_id`, `tool_call_id`, `tool_name`, `source_kind`, `source_id?`, `args_preview`, `risk`, `expires_at_ms?` | 等待用户审批；`args_preview` 截断（约 4 KiB）；完整参数用 `approval_get` |
| `approval_resolved` | `approval_id`, `tool_call_id`, `decision` (`allow_once`/`always_allow_tool`/`deny`) | 审批结果事件 |
| `usage_updated` | `usage: UsageDto` | 中间/最终用量；最终值以终态前最后一个事件为准 |
| `context_compacted` | `removed_message_count`, `summary_part_id?`, `tokens_before?`, `tokens_after?` | 发生上下文压缩时发出（M3 可选） |
| `run_state_changed` | `state`, `stop_reason?`, `error?`, `final_message_id?` | 状态变化与终态；终态事件后流正常关闭 |

```text
RunStateDto = streaming | awaiting_approval | executing_tool | completed | cancelled | failed | interrupted
StopReasonDto = end_turn | max_steps | cancelled | error | interrupted
UsageDto {
  input_tokens: u64, output_tokens: u64,
  cache_read_tokens: u64, cache_write_tokens: u64, reasoning_tokens: u64,
  cost_micro_usd: Option<i64>,     // None = 价格未知，绝不填 0 冒充
  pricing_known: bool,
  source: UsageSourceDto,          // provider | estimated | mixed
}
```

### 6.3 顺序、持久化与合批

- 每个 run 的事件在发出前持久化到 SQLite；`seq` 从 1 连续递增。合批后的 delta 作为一个事件持久化并分配一个 `seq`；合批窗口默认 16ms、最长 33ms 强制刷新，进程被强杀时最多丢失一个未刷新窗口的内容，已发送/已持久化事件不丢。
- **非 delta 事件必须立即刷新**：发出 `part_started`、`tool_call_started`、`tool_call_completed`、`approval_requested`、`approval_resolved`、`route_selected`、`run_state_changed` 或任何终态事件前，先刷新该 run 已缓冲的 delta，确保顺序与内容完整。
- 合批只合并同一目标（同一 `message_id` + `part_id`，或同一 `tool_call_id`）的相邻 delta；不同目标的 delta 不跨目标合并。
- 终态事件（`run_state_changed` 进入 `completed` / `cancelled` / `failed` / `interrupted`）是该 run 最后一个事件；随后流正常结束。失败时 `error` 必填（`CoreErrorDto`），`stop_reason=error`；取消 `cancelled`；后台挂起/恢复对账 `interrupted`。
- 事件可重放：`seq` 是幂等/去重键；UI 忽略 `seq <= last_processed_seq`。

### 6.4 `run_subscribe` 重放与背压

- 参数 `after_seq`：只返回 `seq > after_seq` 的事件；`after_seq=0` 从 seq 1 重放。允许同一 run 多个订阅者，各自维护游标/队列。
- 订阅流程：先从 SQLite 按 `seq` 顺序重放已持久化事件，再无缝切换到实时事件；切换边界不重复、不丢事件（重放最后 seq 与实时缓冲去重）。
- 若 run 已终止且 `after_seq` 小于终态 seq：重放至终态事件后正常关闭；若 `after_seq >= last_seq`：不发送事件，直接关闭（调用方可用 `run_get` 获取终态）。
- 每个订阅者有界出站队列（约 **1024 事件或 2 MiB**，先到者为准）。队列满时：
  1. 先更积极地合并待发 delta（保留全部文本，只减少事件数）；
  2. 若仍无法入队（例如状态事件风暴或消费者停滞），Core **不丢事件、不阻塞 Agent 循环**，关闭该订阅并返回错误 `stream.lagged`（`retryable=true`，`suggested_actions=[retry]`）；
  3. 已产生事件仍在 SQLite；Dart 包装层以最后已处理的 `seq` 自动调用 `run_subscribe(run_id, after_seq=last_seq)` 续订（带退避，默认最多自动重试 3 次，之后向 UI 展示可重试错误）。
- 取消与背压互不影响：`run_cancel` 不依赖事件流消费速度；即使没有订阅者，run 也在 Core 内继续直到终态或进程终止。

### 6.5 审批语义

```text
ApprovalResolveDto {
  approval_id: ApprovalId,
  tool_call_id: ToolCallId,
  decision: ApprovalDecisionDto,   // allow_once | always_allow_tool | deny
}

ApprovalResolutionDto {
  approval_id: ApprovalId,
  tool_call_id: ToolCallId,
  decision: ApprovalDecisionDto,
  resolved_at_ms: i64,
  run_state: RunStateDto,
}
```

- 审批绑定具体 `approval_id` + `tool_call_id`；任一不匹配返回 `agent.approval_mismatch`，不得批准其他调用。
- 允许一次/始终允许/拒绝由 Core 校验并持久化；`always_allow_tool` 只作用于该工具（来源 + 工具名），不扩大到同服务器其他工具；策略更新需可撤销（设置/MCP 工具策略）。
- 审批等待不自动批准；`expires_at_ms` 仅表示失效时间，过期返回 `agent.approval_expired` 或事件/快照标记失效，绝不自动批准。
- 后台挂起、进程重启、run 进入 `interrupted` 后，未决审批全部失效：`approval_resolve` 返回 `agent.approval_invalidated`（不可重试；建议动作 `retry` 或由 UI 引导重试 run）。失效的审批不可恢复。
- 副作用工具一旦开始执行，不因自动故障转移/自动重试而重放；工具执行失败返回 `tool_call_completed(status=failed, error=...)`，由 Agent 决定是否请求模型继续或终止。
- `approval_get(approval_id)` 返回审批详情（工具名、来源、参数、风险、`tool_call_id`、状态）；参数按当前脱敏策略展示并限制大小（约 64 KiB），不写入日志。

### 6.6 长任务操作流

- `backup_export_start`、`backup_import_start`、`sync_start`、`model_refresh_catalog`（批量/远程）等长任务返回 `OperationHandleDto { operation_id }`。
- `operation_subscribe(operation_id, after_seq)` 返回 `OperationEventDto { operation_id, seq, timestamp_ms, kind }`，`kind` 包含 `progress { phase, current, total?, message_key? }`、`state_changed`、`completed`、`failed { error }`、`cancelled`；终态后关闭。终态业务结果通过对应领域查询获取（如 `backup_import_result(operation_id)`），事件不携带无类型 JSON。
- 重放、背压、取消语义与 run 流一致：`seq` 持久化递增，队列满返回 `stream.lagged`，`operation_cancel` 幂等。
- 普通短命令（增删改查、单次连接测试）直接返回结果，不创建操作流。

## 7. DTO、密钥与安全边界

### 7.1 字段约定

- ID 一律为不透明 UTF-8 字符串 newtype（实现默认 UUIDv7；客户端不得解析或假设格式）。时间统一 UTC Unix 毫秒 `i64`（字段名 `*_ms`）；时长毫秒 `u64`；token 数 `u64`；金额微美元 `i64`（`*_micro_usd`，与 README 数据模型一致）；权重 `u32`。禁止用浮点表示金额/token 计数。
- 所有可选字段显式 `Option<T>`（Dart nullable）；枚举使用稳定字符串/DTO 枚举，协议状态类字段允许未来新增值时，Dart 必须有安全默认分支。
- 文本内容（消息正文、工具参数/结果）按分页/大小上限传输；列表接口不内联大段消息或工具输出。
- DTO 不包含内部文件路径、SQL、堆栈、trait 对象、密钥引用（`secret_ref`）或原始上游响应体。
- DTO 的 `Debug`/日志输出必须脱敏；敏感输入 DTO 不派生 `Debug`/`Clone`（或自定义脱敏实现）。

### 7.2 密钥只进不出

以下数据为**只写**：初始化 `master_key`、供应商/账号 API Key、OAuth access/refresh token、远程 magpie Gateway Key、代理密码、自定义 header 值（可能含密钥）、MCP auth token、备份/同步口令、同步远端凭据。

- 写入：通过创建/更新命令参数传入；Rust 立即转入 `secrecy::SecretString`/zeroize 缓冲；SQLite 只存 `secret_ref` 与加密保险库密文。
- 读取：任何 DTO/事件/错误都**不返回明文**，也不返回 `secret_ref`；只返回：
  - `has_secret: bool`
  - `secret_masked: Option<String>`（统一掩码函数，如 `sk-…abcd`；过短则全掩码 `••••`）
  - `secret_status: missing | valid | needs_reauth | invalid`（按领域适用）
- 更新密钥用显式动作，避免编辑其他字段时误清空：

```text
SecretUpdateDto = keep | replace { value: String } | clear
```

- Flutter 侧：密钥输入框关闭自动纠错/剪贴板建议，保存后立即清空 controller；不得写入 Riverpod 持久状态、日志、分析、崩溃报告或剪贴板；`toString` 不输出值。
- OAuth：`auth_start` 返回 `auth_id`、`authorize_url`、可选 `verification_url`/`user_code`、`expires_at_ms`；Flutter 用系统浏览器/设备码流程，绝不在内嵌 WebView 收集密码。`auth_complete` 把回调 code/URL 交给 Rust，由 Core 完成 state/PKCE 校验与换 token；token 不跨 FFI 返回，成功只返回账号 DTO。`auth_cancel` 幂等并清理临时会话。

### 7.3 错误与诊断

- 所有错误映射为 `CoreErrorDto`（结构见 [error-model.md](./error-model.md)）；只含白名单脱敏字段，不含上游响应体、headers、Authorization、完整 URL query、堆栈、文件路径或用户内容。
- `diagnostic_id` 为随机 ID，仅用于关联本地脱敏日志；不得由密钥/内容派生。
- 日志默认不记录消息正文、工具参数/结果、密钥、完整请求头；只记录 ID、长度、耗时、状态分类与错误码。Release 构建关闭 debug 日志；`diagnostics_export` 只在用户显式触发时导出脱敏诊断信息。

## 8. Flutter 包装层与测试要求

- `app/lib/core/ffi/` 提供唯一 Core 客户端封装：
  - 初始化与握手检查、阻塞升级页触发；
  - `CoreErrorDto` → Dart 异常/结果映射，并保留 `suggested_actions` 与 `details` 供 UI 渲染；
  - `run_subscribe` / `operation_subscribe` 的 `seq` 去重、`stream.lagged` 自动续订与退避、终态关闭处理；
  - 生命周期转发（foreground/background/background_expiring）；
  - 日志脱敏与密钥参数禁止打印。
- 测试（M1 起纳入默认离线测试）：
  - 契约版本兼容矩阵（同 major 旧客户端/新 Core 可通；新客户端/旧 Core 或 major 不同失败；未初始化/重复初始化）；
  - 所有错误映射到稳定 `code` 且 `suggested_actions` 合法；无 `unwrap`/panic 穿越 FFI；
  - run 事件：`seq` 连续、delta 合批保序、非 delta 前刷新、终态关闭、按 `after_seq` 重放无重复/无丢失；
  - 背压：慢订阅者触发 `stream.lagged` 后可续订恢复且内容不丢；取消幂等；审批绑定 `tool_call_id`、重复/不同决策、后台失效；
  - 密钥不泄漏：序列化 DTO、Debug 输出、错误详情、日志中不出现测试密钥明文；
  - 幂等：`run_start` 同 `client_request_id` 不重复建 run；`run_cancel`/`approval_resolve` 重复调用符合 §4.1。
- 文档维护：新增/修改命令、事件、DTO 字段、错误码或动作枚举时，先更新本文与 [error-model.md](./error-model.md)，再生成绑定并提交生成文件。
