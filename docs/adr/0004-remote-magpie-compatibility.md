# 0004. 远程 magpie 兼容与只读管理边界

- 状态：Accepted
- 日期：2026-12-21
- 决策者：项目发起人与架构设计
- 相关文档：[README.md](../../README.md)、[AGENTS.md](../../AGENTS.md)、[docs/spec/ffi-contract.md](../spec/ffi-contract.md)、[docs/spec/error-model.md](../spec/error-model.md)

## 背景

PolyRoute 不复制 magpie，但希望：

- 支持与 magpie 同类的供应商/路由组/账号池管理能力；
- 允许用户添加**远程 magpie** 作为模型来源，复用其聚合的供应商与订阅账号（包括 Claude Pro/Max）；
- 在不复制 magpie 源码、不导出订阅凭据的前提下，读取远程 magpie 的模型、配额/账号/用量等可观测信息；
- 保持移动端安全边界：远程 magpie 的 Gateway Key、管理员 Key 属于高价值凭据，明文 LAN 连接有窃听风险。

## 决策

1. **供应商类型**：远程 magpie 作为 `magpie_remote` 供应商，配置 Base URL、Gateway Key、可选管理读取开关；Gateway Key 只存保险库，DTO 只返回掩码与状态。
2. **协议兼容范围**（以 magpie 公开文档与 `/api/hello` 探测为准）：
   - 必需：`GET /api/hello`、`GET /v1/models`、`POST /v1/chat/completions`、`POST /v1/responses`、`POST /v1/messages`；
   - 兼容读取：`/v1beta/models/{model}:generateContent`（Gemini 协议）、`/v1/magpie/quotas`、`/v1/magpie/accounts?models=1`、`/v1/magpie/usage`、`/v1/magpie/route?session=`；
   - 可选：远程 MCP Hub（`/mcp/magpie/hub`、`/mcp/magpie/hub/{agent}`）按 MCP Streamable HTTP/HTTP+SSE 接入；管理 API `/v1/magpie/admin/...` 默认**只读**，仅在用户显式开启且提供管理员 Key 时读取必要信息，v1 不实现管理写操作；
   - 端点缺失/版本差异时优雅降级（隐藏对应面板），不把探测失败当致命错误。
3. **会话与账号提示**：请求按需附带 `X-Magpie-Session`（PolyRoute 会话/运行关联 ID）用于路由追踪；仅当用户显式固定账号/路由组时发送 `X-Magpie-Account: <pin>`；不伪造/不缓存订阅凭据。
4. **Claude 订阅边界**：Claude Pro/Max **不提供原生登录/伪装**，仅通过远程 magpie 使用；无桌面/NAS 的用户需在首次引导与供应商页明确知晓。其他订阅适配器（ChatGPT/Codex、Copilot 等）为独立、可关闭的实验性能力，需逐项验证 OAuth 回调、条款与商店审核；不得用"看起来能用"的私有接口伪装官方支持。
5. **传输安全**：
   - 默认要求 HTTPS 且校验证书；
   - 自签证书不默认跳过校验；如需信任，用户显式确认并限定该主机（M2 可仅支持系统信任链，自签支持另行评估）；
   - 明文 HTTP（包括局域网 `http://192.168.x.x` / `.local`）必须由用户显式授权并持久化按主机确认，UI 持续警示；不得自动从 HTTPS 降级；
   - URL 仅允许 `http`/`https`；不把 Gateway/Admin Key 发送到非配置主机；日志/错误不记录 Key、完整 URL query 或原始响应体。
6. **备份兼容**：
   - PolyRoute 使用自有 `.polyroute-backup` 格式（见 ADR 0002）；
   - magpie 备份（AES-256-GCM + PBKDF2-SHA256，含 providers/settings/profiles/library/可选 usage，不含订阅登录态）的导入属于后续实验性能力，需先确认格式版本与稳定测试向量并写入 `docs/compat/magpie.md`；在验证前不承诺兼容，不导出订阅凭据。
7. **兼容性测试**：使用本地 mock magpie server 与脱敏响应夹具覆盖 hello/models/chat/responses/messages/quotas/accounts/usage/route 与缺失端点；真实远程实例测试仅手动、使用测试 Key，不进入默认离线测试。

## 备选方案

| 方案 | 结论 | 原因 |
| --- | --- | --- |
| 原生 Claude Pro/Max 订阅适配 | 未采用 | Anthropic 将第三方 Agent system prompt 视为第三方流量；需驱动真实本地 `claude` 二进制，移动端不可可靠实现且有条款/合规风险 |
| 内嵌/移植 magpie 网关 | 未采用 | 移动端不可行且违反 clean-room 边界 |
| 默认要求管理员 Key 才能接入远程 magpie | 未采用 | 权限过大；普通推理只需 Gateway Key；管理读取按最小权限可选 |
| 默认允许明文 HTTP LAN | 未采用 | 局域网窃听/中间人可窃取 Gateway Key 与对话；必须显式授权 |
| 强制 magpie 备份双向兼容 | 未采用 | 格式版本与向量未确认；先自有格式，magpie 导入验证后渐进支持 |

## 后果

### 正面

- 移动端可复用远程 magpie 的 Claude 订阅与聚合能力，同时保持本地供应商/Agent 离线可用。
- 只读管理边界降低管理员 Key 泄漏与误操作风险；优雅降级减少对 magpie 版本的硬耦合。
- Clean-room 与明确兼容文档便于独立演进。

### 负面与代价

- Claude 订阅强依赖用户自备远程 magpie；无桌面/NAS 用户无法使用 Claude 订阅。
- magpie API 演进可能导致字段/端点变化，需要探测、兼容层与测试夹具维护。
- 明文 LAN 与自签证书的支持涉及额外 UX/安全权衡；v1 可能限制自签证书场景。
- magpie 备份导入推迟，用户迁移需手动重新录入供应商/API Key（订阅登录态本就不能导出）。

### 风险与缓解

- **管理员 Key 过度授权**：默认只读、可选开启、最小权限提示；不提供管理写操作；错误/日志脱敏。
- **中间人/Key 泄漏**：HTTPS 优先；明文需显式按主机授权并持续警示；Key 只存保险库；SSRF/重定向策略（M2）防止 Key 被带到其他主机。
- **magpie 协议变化**：`/api/hello` 能力探测 + 版本记录 + mock 契约测试；缺失端点降级；`docs/compat/magpie.md` 记录已验证版本。
- **备份兼容误承诺**：文档明确"实验性/待验证"；未确认前不实现导入 UI 的可用入口。
- **订阅适配合规**：实验性适配器独立开关、首次启用风险提示、不使用内嵌 WebView 收集密码；待商店审核结论后再决定默认可见性。

## 实施与验证

- M2：`magpie_remote` 供应商配置/连通性测试（`/api/hello`、`/v1/models`）、HTTPS/明文授权 UX、Key 掩码与日志脱敏测试；mock server 契约测试。
- M4：远程 magpie 作为路由组成员、会话头/账号固定、配额/账号/用量只读面板（能力探测 + 降级）。
- M5：远程 MCP Hub 可选接入、同步/备份增强；magpie 备份格式确认后另立 compat 文档与测试向量，再评估实验性导入。
- 验收：默认离线测试不含真实远程 Key；错误模型使用 `provider.*`/`account.*`/`mcp.*` 稳定错误码与建议动作。

## 参考

- [README.md](../../README.md)：与 magpie 的关系、订阅矩阵、远程 magpie 功能
- [AGENTS.md](../../AGENTS.md)：clean-room、安全与待决事项
- [docs/spec/ffi-contract.md](../spec/ffi-contract.md)：provider 命令与错误边界
- [docs/spec/error-model.md](../spec/error-model.md)：网络/TLS/鉴权错误与动作
