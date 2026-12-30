# Cursor 实验性订阅适配器（兼容性与差异记录）

## 定位

- 独立 clean-room 实现，仅依据公开可观察的 CLI 登录与 API 行为；不复制任何第三方源码，也不代表 Cursor 官方支持。
- 首次连接前 UI 显示实验性/非官方风险提示；适配器可整体移除而不影响其他供应商。
- 令牌只存在于 Rust 内存与 AES-256-GCM 加密保险库，不跨 FFI 返回；DTO 仅暴露 `has_secret` 与账号状态。

## 已实现行为

- **登录**：生成 PKCE S256 verifier/challenge 与随机 uuid；打开系统浏览器
  `https://cursor.com/loginDeepControl?challenge=...&uuid=...&mode=login&redirectTarget=cli`；
  前端按 `auth_start` 返回的 `poll_interval_ms` 轮询 `auth_complete`（Core 内部请求 `GET https://api2.cursor.sh/auth/poll?uuid=...&verifier=...`），未完成返回可重试的 `auth.pending`。
- **令牌**：成功响应包含 `accessToken`、`refreshToken`（`refreshToken` 允许为空），加密写入 SQLite 保险库；当前切片未实现自动刷新，401 统一映射 `auth.reauth_required`，不自动删除账号。
- **模型目录**：与 CLI 模型选择器一致，先调用 `POST https://api2.cursor.sh/agent.v1.AgentService/GetUsableModels`（Connect JSON，body `{}`，Bearer 鉴权，`content-type: application/json`）取得当前订阅套餐/地区可用的原始变体 ID；再调用 `POST https://api2.cursor.sh/aiserver.v1.AiService/AvailableModels`（body `{"useModelParameters":true,"doNotUseMarkdown":true}`）作为模型选择器目录。两次请求均发送 `connect-protocol-version: 1`、`user-agent: connect-es/1.6.1`、`x-cursor-client-version: cli-2026.12.15-99da7c2`、`x-cursor-client-type: cli`、`x-ghost-mode: true` 与设备 IANA `x-cursor-timezone`，以便服务端按真实 CLI 身份决定返回内容。登录必须使用 `redirectTarget=cli`（令牌 `signInSurface` 为 `agent_cli`）；实测使用 `redirectTarget=sand` 取得的令牌会返回包含 Claude/GPT 的完整目录，切换为 `cli` 重新登录后服务端只返回当前地区/套餐可用模型。
- **模型筛选**：选择器目录跳过 `isHidden`、`isChatOnly`、`onlySupportsCmdK`、`supportsAgent=false` 的条目及 CLI 已知隐藏名称（`claude-4.5-haiku`、`claude-4.5-haiku-thinking`、`gemini-2.5-pro`、`gemini-2.5-flash`、`claude-haiku-4-5`）；每个模型的 `variants[].legacySlug` 再与 `GetUsableModels` 的 `modelId`/`displayModelId` 白名单求交集，仅输出交集内变体。不硬编码国家/地区模型屏蔽表，也不伪造地区；模型可用性由服务端按登录入口、账号、套餐与地区决定，地区/套餐/模型权限不可用时由聊天请求的 403 错误映射告知用户。
- **响应解析**：`GetUsableModels` 解析 Connect JSON `models[]`（`modelId`/`displayModelId`/`displayName`）；`AvailableModels` 解析 `models[]`（`name`/`clientDisplayName`/`supportsThinking`/`supportsImages`/`contextTokenLimit`/`contextTokenLimitForMaxMode`/`price`/`variants[].legacySlug`/`variants[].parameterValues`/`variants[].isMaxMode`），并去重。上下文上限按 token 保存；`price`（或 `multiplier`）是账号相对倍率，按千分之一保存，但当前 CLI 目录响应实际不返回该字段，此时倍率标签隐藏。缺少的字段保持未知，不补默认值；可用列表或选择器目录为空、非 JSON、非预期 protobuf content-type 或无法解析映射 `upstream.protocol_error`，不暴露响应体。
- **上下文分档与 Max 模式**：同一 `legacySlug` 的变体若按 `parameterValues` 的 `context` 给出不同上下文窗口（如 `300k`/`1m`），或目录给出更大的 `contextTokenLimitForMaxMode`，会拆成标准档与 `legacySlug@max` 两个模型条目，各带自己的上下文上限。发送聊天请求时去掉 `@max` 后缀，并把 `AgentRunRequest.requested_model.max_mode`（字段 2）与 `model_details.max_mode`（字段 7）置为 1；标准档保持 0。模型展示名形如 `Grok 4.7 @ 256k`。
- **模型分组与思考程度**：供应商页与对话页把同一基础模型、同一上下文窗口的 effort / thinking / fast 变体合并为一个模型条目；不同上下文窗口不合并。对话页单独选择该模型当前可用的思考程度，发送时解析为对应的可用变体 id。Core 仍存储并使用 `GetUsableModels` 返回的原始可用变体（Max 档加 `@max` 后缀）。
- **状态码与错误 trailer 映射**：401 → `auth.reauth_required`；403 → `permission.upstream_denied`（含地区不可用；本地化提示当前地区/套餐/模型权限不允许，不展示上游原文）；429 → `quota.exceeded`（读取 `Retry-After`）；5xx → `upstream.unavailable`；超时 → `timeout.deadline_exceeded`；连接失败 → `network.unreachable`。聊天流式 Connect trailer 按结构化 JSON `error.code` 分类；`details[].debug.details` 的 `Update Required` / 客户端不再受支持提示映射为 `upstream.client_outdated`（建议 `update_app`），不会因外层 `resource_exhausted` 被误判为订阅用量限制；未知或非 JSON trailer → `upstream.protocol_error`。
- **默认模型与对话**：`default_model_set` 校验模型已启用且供应商有已连接账号后存入 `settings`；模型可用性规则见 [FFI 契约的 M2 实现子集](../spec/ffi-contract.md#m2-实现子集当前)。`chat_stream` 仅接受已启用的模型，使用 `POST https://api2.cursor.sh/agent.v1.AgentService/Run`（HTTP/2 双向 Connect-Protobuf，Bearer 鉴权，`content-type: application/connect+proto`）：客户端流式发送 `AgentClientMessage.run_request`（`AgentRunRequest` 含 `conversation_id`、`requested_model`、Ask 模式 `UserMessage`；32 位十六进制会话 id 会格式化为 UUID）、每 5 秒 `client_heartbeat`；服务端返回 `interaction_update`（`text_delta` / `thinking_delta` / `turn_ended`；`turn_ended` 的 `input_tokens` / `output_tokens` 在上游回报时写入该次助手消息）、`exec_server_message.request_context_args`（回传成功且为空的 `request_context_result`）与 `kv_server_message` 的 blob 存取请求（以 `kv_client_message` 应答）。服务端 `conversation_checkpoint_update` 与 KV blob 按会话写入 SQLite；下一轮把 checkpoint 原样放回 `conversation_state`，并把已保存 blob 作为 `pre_fetched_blobs` 发出，同时用这些 blob 应答 Get。没有已保存 checkpoint 的旧会话不能从本地消息恢复此前轮次。checkpoint、单个 blob 或单会话 blob 总量超限时返回 `upstream.protocol_error`，不丢弃已有上下文。blob 不跨 FFI 返回，也不写入日志。响应按 Connect 帧解析，支持 gzip 帧、`turn_ended` 结束与结构化错误 trailer。请求使用 Ask 模式；上游仍可能发起工作区或搜索工具请求，客户端对已知 `exec_server_message` 工具请求（含 `grep`、`read`、`redacted_read`、`ls`、`shell`、`shell_stream`、写删、diagnostics、fetch、MCP、`conversation_search` 等）回传不可用/拒绝结果；`shell_stream` 拒绝后再发送 stream close。未识别的工具字段用 exec throw 应答。`span_context` 与 `machine_id` 只是元数据，不当作工具。对已知 `interaction_query`（含 web search、web fetch、switch mode、ask question、create plan、PR 管理等）按各自的拒绝或错误字段回应，不执行本地工具或网络工具。未应答时服务端会等待而不返回 `turn_ended`。首轮把用户消息与后续 assistant 文本写入本地 SQLite 会话；401/403/429/5xx/空响应/解析失败映射为稳定 Core 错误。
- **账号展示**：登录完成后请求 `POST https://api2.cursor.sh/aiserver.v1.AuthService/GetEmail`（Connect JSON，body `{}`，Bearer 鉴权），优先保存 `email`，没有邮箱时保存 `name` 或 `username`。打开供应商页时会再刷新一次。读取失败保留已有标签，不记录令牌或响应体。
- **套餐名**：登录后刷新模型或打开供应商页时，先请求 `POST https://api2.cursor.sh/aiserver.v1.DashboardService/GetPlanInfo`（Connect JSON，body `{}`，Bearer 鉴权），读取 `planInfo.planName`。失败时回退 `GET https://api2.cursor.sh/auth/full_stripe_profile`，把 `membershipType` 映射为展示名。套餐名只作为展示文本写入 `providers.plan_name`；上游失败保留已有值，不记录令牌或响应体。
- **套餐用量**：打开 Cursor 供应商详情页时，按账号分别请求 `POST https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage`（Connect JSON，body `{}`，Bearer 鉴权）。读取 `planUsage.includedSpend`（缺省时用 `totalSpend`）、`limit`、`totalPercentUsed`、`autoPercentUsed`、`apiPercentUsed`，以及 `billingCycleEnd`。金额按美分处理；余额为上限减已用。`billingCycleEnd` 可以是纪元毫秒数字、数字字符串或 RFC3339。缺少的字段保持未知，不补 0。读取失败在详情页显示“暂时无法读取套餐用量”，不记录令牌或响应体。企业或团队席位可能不返回 `planUsage`。
- **流式取消**：`chat_stream` 可带客户端 `request_id`，并在准备本轮之前登记。`chat_cancel(request_id)` 在该轮仍在进行时返回 true；未知或已结束的 id 返回 false。Cursor 与 API Key 流在等待时约每 50ms 检查取消。取消后终态错误码为 `chat.cancelled`，已生成文本保留，Cursor checkpoint 与 KV blob 仍写入本地。
- **推理展示**：上游返回的推理文本与可见回复分开。对话页默认折叠为一行摘要，点击后展开。推理文本和时长写入消息，重启后仍可展开。
- **用量账本**：Cursor 对话结束后写入 `usage_records`。Cursor 目录没有 models.dev 美元价格，费用保持未知，界面显示“—”。Cursor 没有公开的缓存字段，缓存读取保持未知。
- **已知缺口**：不执行工作区工具或 MCP 工具，也不做自动刷新令牌。上游为私有接口，请求字段、响应格式或客户端版本头可能变化。

## 测试与配置

- 默认离线测试使用本地 mock HTTP server 与固定解析夹具，不访问真实 Cursor。
- 可通过环境变量 `POLYROUTE_CURSOR_API_BASE_URL` / `POLYROUTE_CURSOR_LOGIN_BASE_URL` 将 Core 指向 mock/测试实例；仅在开发与 opt-in 测试中使用。
- 已知风险：上游为私有接口，请求字段、响应格式或客户端版本头可能变化；当前保证登录、模型获取、默认模型选择、详情页套餐用量展示与实验性聊天，不包含令牌刷新。
