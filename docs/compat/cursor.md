# Cursor 实验性订阅适配器（兼容性与差异记录）

## 定位

- 独立 clean-room 实现，仅依据公开可观察的 CLI 登录与 API 行为；不复制任何第三方源码，也不代表 Cursor 官方支持。
- 首次连接前 UI 显示实验性/非官方风险提示；适配器可整体移除而不影响其他供应商。
- 令牌只存在于 Rust 内存与 AES-256-GCM 加密保险库，不跨 FFI 返回；DTO 仅暴露 `has_secret` 与账号状态。

## 已实现行为

- **登录**：生成 PKCE S256 verifier/challenge 与随机 uuid；打开系统浏览器
  `https://cursor.com/loginDeepControl?challenge=...&uuid=...&mode=login&redirectTarget=sand&supportsSelectedTeamLogin=true`；
  前端按 `auth_start` 返回的 `poll_interval_ms` 轮询 `auth_complete`（Core 内部请求 `GET https://api2.cursor.sh/auth/poll?uuid=...&verifier=...`），未完成返回可重试的 `auth.pending`。
- **令牌**：成功响应包含 `accessToken`、`refreshToken`（`refreshToken` 允许为空），加密写入 SQLite 保险库；当前切片未实现自动刷新，401 统一映射 `auth.reauth_required`，不自动删除账号。
- **模型目录**：`POST https://api2.cursor.sh/aiserver.v1.AiService/AvailableModels`，Bearer 鉴权，Connect JSON 请求（`{"useModelParameters":true}`），请求头 `connect-protocol-version: 1`、`x-cursor-client-version`、`x-cursor-client-type: cli`。
- **响应解析**：兼容 `models`（对象数组，支持 `name`/`modelName`/`id`、`displayName`、`supportsThinking`/`supportsImages` 及 snake_case 变体）、`modelNames`/`model_names`（字符串数组），并去重；返回空目录或 protobuf/非 JSON 响应映射 `upstream.protocol_error`，不暴露响应体。
- **状态码映射**：401 → `auth.reauth_required`；403 → `permission.upstream_denied`；429 → `quota.exceeded`（读取 `Retry-After`）；5xx → `upstream.unavailable`；超时 → `timeout.deadline_exceeded`；连接失败 → `network.unreachable`。

## 测试与配置

- 默认离线测试使用本地 mock HTTP server 与固定解析夹具，不访问真实 Cursor。
- 可通过环境变量 `POLYROUTE_CURSOR_API_BASE_URL` / `POLYROUTE_CURSOR_LOGIN_BASE_URL` 将 Core 指向 mock/测试实例；仅在开发与 opt-in 测试中使用。
- 已知风险：上游为私有接口，请求字段、响应格式或客户端版本头可能变化；当前仅保证登录与模型获取，不包含推理/聊天调用、配额查询或令牌刷新。
