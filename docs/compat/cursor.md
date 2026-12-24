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
- **响应解析**：`GetUsableModels` 解析 Connect JSON `models[]`（`modelId`/`displayModelId`/`displayName`）；`AvailableModels` 解析 `models[]`（`name`/`clientDisplayName`/`supportsThinking`/`supportsImages`/`variants[].legacySlug`），并去重；可用列表或选择器目录为空、非 JSON、非预期 protobuf content-type 或无法解析映射 `upstream.protocol_error`，不暴露响应体。
- **模型分组与思考程度**：供应商页与对话页把同一基础模型的 effort / thinking / fast 变体合并为一个模型条目；对话页单独选择该模型当前可用的思考程度，发送时解析为对应的可用变体 id。Core 仍存储并使用 `GetUsableModels` 返回的原始可用变体。
- **状态码与错误 trailer 映射**：401 → `auth.reauth_required`；403 → `permission.upstream_denied`（含地区不可用；本地化提示当前地区/套餐/模型权限不允许，不展示上游原文）；429 → `quota.exceeded`（读取 `Retry-After`）；5xx → `upstream.unavailable`；超时 → `timeout.deadline_exceeded`；连接失败 → `network.unreachable`。聊天流式 Connect trailer 按结构化 JSON `error.code` 分类；`details[].debug.details` 的 `Update Required` / 客户端不再受支持提示映射为 `upstream.client_outdated`（建议 `update_app`），不会因外层 `resource_exhausted` 被误判为订阅用量限制；未知或非 JSON trailer → `upstream.protocol_error`。
- **默认模型与对话**：`default_model_set` 校验模型已启用且供应商有已连接账号后存入 `settings`；模型可用性规则见 [FFI 契约的 M2 实现子集](../spec/ffi-contract.md#m2-实现子集当前)。`chat_stream` 仅接受已启用的模型，使用 `POST https://api2.cursor.sh/agent.v1.AgentService/Run`（HTTP/2 双向 Connect-Protobuf，Bearer 鉴权，`content-type: application/connect+proto`）：客户端流式发送 `AgentClientMessage.run_request`（`AgentRunRequest` 含 `conversation_id`、`requested_model`、Ask 模式 `UserMessage`；32 位十六进制会话 id 会格式化为 UUID）、每 5 秒 `client_heartbeat`；服务端返回 `interaction_update`（`text_delta` / `thinking_delta` / `turn_ended`；`turn_ended` 的 `input_tokens` / `output_tokens` 在上游回报时写入该次助手消息）、`exec_server_message.request_context_args`（回传成功且为空的 `request_context_result`）与 `kv_server_message` 的 blob 存取请求（以 `kv_client_message` 应答，blob 保存在该次请求内存中）。响应按 Connect 帧解析，支持 gzip 帧、`turn_ended` 结束与结构化错误 trailer。请求使用 Ask 模式；上游仍可能发起工作区或搜索工具请求，客户端对 `grep`、`read`、`ls`、`shell`、`shell_stream`、写删、diagnostics、fetch、MCP 等 `exec_server_message` 工具请求回传不可用/拒绝结果，并对 web search、web fetch、switch mode 等 `interaction_query` 回传拒绝，不执行本地工具或网络工具；否则服务端会等待应答而不返回 `turn_ended`。首轮把用户消息与后续 assistant 文本写入本地 SQLite 会话；401/403/429/5xx/空响应/解析失败映射为稳定 Core 错误。
- **已知缺口**：当前实验性聊天仅发送最新用户消息，不持久化服务端 checkpoint/KV blob 以支持多轮上下文；不执行工作区工具或 MCP 工具，也不做自动刷新令牌、推理内容 UI、配额查询或流式取消。上游为私有接口，请求字段、响应格式或客户端版本头可能变化。

## 测试与配置

- 默认离线测试使用本地 mock HTTP server 与固定解析夹具，不访问真实 Cursor。
- 可通过环境变量 `POLYROUTE_CURSOR_API_BASE_URL` / `POLYROUTE_CURSOR_LOGIN_BASE_URL` 将 Core 指向 mock/测试实例；仅在开发与 opt-in 测试中使用。
- 已知风险：上游为私有接口，请求字段、响应格式或客户端版本头可能变化；当前保证登录、模型获取、默认模型选择与实验性聊天，不包含配额查询或令牌刷新。
