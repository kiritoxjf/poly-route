# PolyRoute

[English](./README.md) | **简体中文**

[![状态](https://img.shields.io/badge/status-M2%20in%20progress-blue)](#当前状态)
[![平台](https://img.shields.io/badge/platform-iOS%20%7C%20Android-black)](#技术选型)
[![核心](https://img.shields.io/badge/core-Rust-orange)](#技术选型)
[![界面](https://img.shields.io/badge/UI-Flutter-02569B)](#技术选型)
[![许可证](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](#许可证)

> **移动端优先的多模型路由与端侧 Agent 工作台。**

PolyRoute 把用户付费购买的各种模型来源 —— API Key、Coding Plan、订阅账号、远程 magpie 网关 —— 统一到一个可路由、可故障转移、可统计配额的模型池中，并在手机/平板上提供可调用 MCP 工具的端侧 Agent 对话体验。

> [!NOTE]
> **当前状态：M2 — 供应商与对话 MVP 进行中。** M0 设计与 M1 骨架已完成。
> 已落地加密保险库、SQLite、实验性 Cursor 登录、模型目录与 Cursor 流式对话。
> 多供应商路由和配额窗口尚未完成。
> 本 README 是产品与架构基线；工程规范见 [AGENTS.md](./AGENTS.md)。

## 目录

- [当前状态](#当前状态)
- [项目简介](#项目简介)
- [与 magpie 的关系](#与-magpie-的关系)
- [设计原则](#设计原则)
- [范围](#范围)
- [功能特性](#功能特性)
  - [供应商与凭据管理](#供应商与凭据管理)
  - [移动端订阅账号池](#移动端订阅账号池)
  - [路由组与故障转移](#路由组与故障转移)
  - [远程 magpie 集成](#远程-magpie-集成)
  - [端侧 Agent 对话](#端侧-agent-对话)
  - [MCP 与内置工具](#mcp-与内置工具)
  - [用量、配额与成本](#用量配额与成本)
  - [隐私脱敏（分阶段）](#隐私脱敏分阶段)
  - [备份、同步与导入](#备份同步与导入)
- [总体架构](#总体架构)
- [关键技术设计](#关键技术设计)
- [技术选型](#技术选型)
- [仓库结构](#仓库结构)
- [快速开始](#快速开始)
- [路线图](#路线图)
- [测试策略](#测试策略)
- [风险与开放问题](#风险与开放问题)
- [文档](#文档)
- [参与贡献](#参与贡献)
- [许可证](#许可证)

## 当前状态

- **里程碑：** M2 — 供应商与对话 MVP 进行中。M0 与 M1 已完成。
- **仓库内容：** `README.md`、`README.zh-CN.md`、`AGENTS.md`、`DESIGN.md`、`docs/`（设计、契约、ADR）、Rust workspace（`rust/`）、Flutter 应用（`app/`，含 5 tab 主题/导航壳、初始化握手与阻塞式错误页、诊断回显、关于/开源许可证页）、FRB 桥接与开发 CLI、CI 工作流（`.github/workflows/`）、Husky/commitlint（`package.json`、`.husky/`）、工具脚本（`tools/`）
- **已落地的 M2 切片：** SQLite schema v12 + AES-256-GCM 加密保险库；Core 初始化接入应用数据目录与系统安全存储提供的主密钥；实验性 Cursor 订阅登录（系统浏览器 PKCE + 轮询）、令牌加密存储、远程模型目录拉取/缓存、模型启用/禁用、默认模型选择；自定义 API Key 供应商（OpenAI Chat、OpenAI Responses、Anthropic Messages、Gemini）与内置 API Key 预设（ChatGPT、OpenAI、Anthropic、Gemini、DeepSeek、Kimi、GLM、MiniMax、Qwen、OpenRouter、Ollama、LM Studio），先保存再拉取模型，失败时可手动填写模型 ID；models.dev 元数据补全（24 小时缓存与离线种子），以及 Cursor 与 API Key 供应商的流式聊天、会话/消息持久化、Cursor 多轮上下文、流式取消、折叠推理展示，并记录每轮模型、耗时与上游回报的 token，以及用量账本（今天 / 7 天 / 30 天汇总、缓存读取、每日 token 趋势、按供应商/模型/账号分布与最近请求）。未完成项见[路线图](#路线图)。Cursor 限制见 [docs/compat/cursor.md](./docs/compat/cursor.md)。
- 在供应商页主内容区右上角点击「+ 添加供应商」进入添加供应商页，按「订阅」和「API」分区。订阅区列出 Cursor，点选后走订阅登录。API 区列出内置 API Key 预设（ChatGPT、OpenAI、Anthropic、Gemini、DeepSeek、Kimi、GLM、MiniMax、Qwen、OpenRouter、Ollama、LM Studio）。页面右上角「+自定义供应商」进入自定义表单。点选预设后表单预填名称、协议与 Base URL，用户填写 API Key（Ollama 与 LM Studio 可留空）后拉取模型。ChatGPT 是 OpenAI API Key 预设，不是 ChatGPT 订阅登录。每个预设都显示官方 Logo，仅用于识别。自定义供应商进入 API Key 表单（名称、协议、Base URL、掩码 Key、模型 ID）。Key 只进保险库；公网地址必须 HTTPS，仅显式确认的本机/局域网地址可用 HTTP。每张供应商卡片右侧先是启用开关，再是进入详情的箭头。每张供应商卡片只有两行文本。订阅供应商第一行在名称后标注「订阅」，行末显示套餐名，第二行显示邮箱或用户名和模型数量；API Key 供应商第一行末显示掩码 Key。点击供应商卡片进入详情页，可添加或删除账号（至少保留一个账号），每个订阅账号条内展示该账号的套餐用量和余额，并用 Switch 启用或禁用模型分组。不同上下文窗口拆成独立模型行，名称形如 `Grok 4.7 @ 256k`；Cursor 目录提供倍率时，倍率标签紧跟名称右侧；API Key 模型在 models.dev 提供价格时显示每百万 token 的美元价；对话页从已启用的模型中选择默认模型，并在名称中带上供应商名。详见[模型选择规则](./docs/design/screens-and-flows.md#37-对话与流式回复)。
- **下一里程碑：** 完成 M2 供应商与对话 MVP

## 项目简介

PolyRoute 处于移动端 AI 客户端、多供应商路由器和 Agent 运行时的交汇点：

- **所有模型来源一个池：** 厂商 API Key、以 Key 形式售卖的 Coding Plan、OAuth 订阅账号（按移动端可行性支持）、本地/局域网端点以及远程 magpie 网关。
- **持续可用的路由：** 路由组、配额感知选择、冷却、会话粘性与故障转移 —— 配额耗尽或限流不会中断 Agent。
- **设备上的 Agent：** 流式对话、推理展示、工具调用循环、MCP 工具、审批提示、取消、上下文压缩和持久化本地会话。
- **移动端原生安全设计：** 不假设常驻守护进程，密钥存入系统安全存储，明文局域网通信和有副作用的工具都需要显式授权。

## 与 magpie 的关系

[magpie](https://github.com/yetone/magpie) 是 yetone 开发的桌面/服务端 AI Agent 网关：它把 Claude、ChatGPT、Copilot、GLM Coding Plan、Kimi Code、API Key 和本地模型聚合成一个本地网关（默认 `127.0.0.1:3425`），并为几十种 CLI Agent 提供路由组、故障转移、配额统计、隐私脱敏和 MCP 路由等能力。

PolyRoute 要在功能层面达到与 magpie 同类的供应商管理、账号池与路由体验，并增加**移动端本地 Agent 对话**。PolyRoute **不是 magpie 的 fork，也不在其源码上二次开发**：

- magpie 是 Go 编写的桌面/服务端常驻应用，强依赖本地 `claude`/`codex` 二进制、系统 Keychain、Bun 插件运行时、常驻 localhost 网关和桌面 Agent 配置文件改写 —— 这些前提在 iOS/Android 上不成立。
- PolyRoute 采用 **Flutter + Rust Core** 独立实现，遵守 clean-room 原则：只参考公开文档、协议与行为语义，不复制 magpie 的 Go 代码、界面文案或品牌资源。
- 兼容性放在**协议层与数据层**：
  - PolyRoute 可以把**远程 magpie** 当作一个 upstream provider 使用（OpenAI/Anthropic/Gemini 兼容协议 + 可选管理 API）。
  - 供应商、模型目录、路由组语义与 magpie 保持概念对齐；并分阶段支持导入其加密备份。
  - PolyRoute 自己的核心接口也按兼容协议设计，未来可按需暴露给其他客户端。

PolyRoute 与 yetone/magpie 项目及作者无隶属关系；提及 "magpie" 仅用于说明兼容对象。

## 设计原则

1. **Mobile-first** —— 核心以库的形式运行在 App 进程内，不假设常驻守护进程或 localhost 网关。
2. **Rust 单一事实源** —— 业务逻辑、状态机、网络、存储全部在 Rust Core；Flutter 只负责 UI、平台能力和生命周期适配。
3. **处处流式与可取消** —— 所有模型请求、Agent 循环和工具调用都支持流式输出、取消、超时和增量持久化。
4. **凭据最小暴露** —— 密钥只存在系统安全存储或加密保险库中，不进入日志、崩溃报告、SQLite 明文或 Flutter 业务状态。
5. **安全默认值** —— 工具调用默认需要确认；`web_fetch`/MCP 默认阻止 SSRF；明文 HTTP 仅允许用户显式开启的局域网场景。
6. **兼容但不抄袭** —— 通过协议文档和兼容性测试对齐 magpie 行为，绝不复制其源码。
7. **诚实的能力边界** —— 订阅支持因厂商而异；不可行或高风险的路径明确标注并隔离，不伪装成官方支持。

## 范围

### 目标（v1）

- 管理多种模型来源：API Key 预设/自定义供应商、多个 Key、订阅账号（按厂商可行性）、本地/局域网端点、远程 magpie。
- 与 magpie 同类的供应商管理：模型列表拉取与刷新、`models.dev` 元数据补全、模型暴露选择、fallback、多 Key/账号、代理、权重与限额、启用/禁用、连通性测试。
- 路由组与故障转移：`order` / `rotate` / `usage` / `smart` 模式、`stays` 会话粘性、配额与冷却、嵌套路由组。
- 端侧 Agent 对话：多轮会话、流式回复、推理内容展示、工具调用循环、上下文压缩、附件（图片/文本/文件选择器）。
- MCP 工具：Streamable HTTP（及兼容 HTTP+SSE）、OAuth 登录、工具审批策略、工具命名空间。
- 内置移动端工具：Web 搜索、网页抓取、文件读取（用户选择）、剪贴板、系统分享、通知。
- 用量与配额：token/费用统计、请求日志、路由决策追踪、订阅配额窗口。
- 远程 magpie 集成：作为 provider 拉取模型并对话；可选读取远程配额/用量、接入远程 MCP Hub、只读管理 API。
- 加密备份与恢复；分阶段支持 WebDAV/S3/GitHub 同步和 magpie 备份导入。
- 分阶段支持隐私脱敏（规则 + 可选本地模型）。

### 非目标（v1）

- 不 fork、不内嵌、不翻译复制 magpie 源码。
- 不做桌面 Agent 配置改写（Claude Code/Codex/OpenCode 等 CLI 配置）、WSL、Docker、菜单栏应用或终端会话恢复。
- 不实现 Bun 插件运行时；移动端扩展统一走 **MCP + 原生工具适配器**。
- 不在移动端常驻对外提供服务的 localhost 网关（核心接口以进程内 FFI 为主；开发用 CLI 或未来可选前台网关另行评估）。
- 不在端侧运行本地 LLM 推理（不排除未来把本地推理服务作为 provider 接入）。
- 不绕过厂商配额、限流或付费墙；不提供订阅凭据导出/共享能力。
- 不做团队协作、多租户或云端托管服务。

## 功能特性

### 供应商与凭据管理

PolyRoute 覆盖 magpie 的供应商管理心智模型，并适配移动端交互。

| 能力 | 设计 |
| --- | --- |
| 供应商类型 | `api_key`（预设/自定义 OpenAI 或 Anthropic 兼容、Gemini 等）、`subscription`（按厂商实现 OAuth/设备码）、`magpie_remote`（远程 magpie 网关）、`local_endpoint`（局域网/自建 OpenAI 兼容服务） |
| 预设与自定义 | 内置常见厂商预设（Anthropic、OpenAI、Gemini、DeepSeek、Kimi、GLM、MiniMax、Qwen、OpenRouter、Ollama、LM Studio 等）；支持自定义 `base_url`、协议形状、额外 headers、图标 |
| 多 Key | 同一供应商可添加多个 Key/账号；支持命名、启用/禁用、排序、权重、单 Key 代理、额度/消费上限、状态与最近错误 |
| 模型目录 | 优先从厂商 API 拉取；用 [models.dev](https://models.dev) 补全显示名、推理档位、上下文窗口、最大输出、模态、价格；支持手动刷新、缓存与离线种子；可用 Switch 启用或禁用对外暴露的模型，支持 fallback 模型列表 |
| 连通性测试 | 按模型或轻量端点测试鉴权与连通性；错误分类展示（鉴权失败、网络、限流、余额不足） |
| 代理与网络 | 每个供应商/账号可配置 HTTP/SOCKS 代理；TLS 默认开启；局域网明文需显式授权 |
| 导入 | 分阶段支持导入 magpie 加密备份中的 providers/settings（不含订阅登录态）、通过深链/二维码导入远程 magpie 连接信息 |
| 敏感操作 | Key 只写入加密保险库；UI 只展示掩码；导出默认不含 Key，除非用户主动选择带密钥的加密备份 |

模型标识统一为 `provider/model`（远程 magpie 的模型按 magpie 返回的 id 保存），路由组以 `group/<id>` 作为逻辑模型标识。

### 移动端订阅账号池

这是移动端最大的差异点。原则：**适配器隔离 + 能力矩阵 + 风险提示 + 远程桥接兜底**。

| 类型 | 移动端策略 | 说明与风险 |
| --- | --- | --- |
| API Key / Coding Plan（GLM、Kimi Code、MiniMax Coding Plan 等） | 原生支持 | 按 Key 管理；有官方 usage/配额接口则展示窗口，否则本地统计 token/费用并明确标注 |
| ChatGPT / Codex 订阅 | 原生 OAuth 适配器（实验性） | 通过系统浏览器完成授权，支持手动粘贴 code 或设备码流程；调用 ChatGPT 后端 Responses API。属于非官方客户端用法，需明确风险提示与特性开关 |
| GitHub Copilot | 原生 GitHub Device Flow + Copilot token 交换（实验性） | 支持多账号；遵循用户自身 Copilot 计划限制 |
| Claude Pro/Max | **不原生支持；通过远程 magpie 提供** | magpie 文档说明 Anthropic 会把第三方 Agent 的 system prompt 归类为第三方流量，magpie 因此驱动真实本地 `claude` 二进制并通过 MCP 桥接工具。移动端无法可靠运行该二进制，PolyRoute 不做伪装绕过；用户在电脑/NAS 上运行 magpie，PolyRoute 通过远程 magpie 使用其 Claude 订阅池 |
| Gemini Code Assist / Antigravity | 暂缓 / 实验性；优先远程 magpie | 依赖 Google Cloud 项目与账号限制，移动端原生 OAuth 与合规风险较高 |
| Grok / Qoder / Devin / Cursor 等 | 按需迭代适配器；优先远程 magpie | 各厂商 API 与登录方式差异大，统一放进可插拔、默认实验性的适配器 |
| 远程 magpie | 原生支持 | 一个远程 magpie 即可覆盖其背后的订阅账号、路由组和模型池；可选通过网关 API 读取配额与账号信息 |

账号池通用设计：

- **统一 `Account` 抽象：** 属于某个 `Provider`；凭据类型为 `api_key` 或 `oauth`，带标签、启用状态、代理、权重/上限、冷却状态、最近使用时间。
- **登录流程：**
  - 优先系统浏览器（iOS `ASWebAuthenticationSession` / Android Custom Tabs）或设备码流程；不在内嵌 WebView 中收集厂商密码。
  - 由于 iOS 应用进入后台后本地 loopback 回调可能被挂起，默认采用"浏览器打开授权页 + 用户复制 code 粘贴回 App"或设备码流程（与 magpie 管理 API 的 signin 思路一致）。
  - OAuth token 刷新在 Rust Core 中串行化（每账号单飞锁）；刷新后的 token 写回安全存储；刷新失败标记账号需重新登录但不自动删除。
- **账号选择与配额：**
  - 支持 5 小时/日/周/月等配额窗口（来自厂商 usage 接口或本地统计），记录重置时间。
  - 支持 90%/98% 阈值、冷却（rate limit/failure）、账号粘性（会话保持在已回答的账号上）与手动 pin。
  - 远程 magpie 场景：可通过 `GET /v1/magpie/accounts?models=1`、`GET /v1/magpie/quotas` 展示远程账号与配额，并在请求头 `X-Magpie-Account: <pin>` 指定账号；写入类管理操作默认不做，仅用户明确授权管理员 Key 后可开启。
- **合规与商店风险：** 非官方订阅适配器必须可独立关闭/隐藏，首次启用展示风险说明；不实现任何绕过限额、伪造客户端或共享账号的逻辑。具体厂商条款与 App Store/Play 审核影响需在对应适配器立项时单独评估。

### 路由组与故障转移

路由组将多个模型/账号组合为一个逻辑模型，供端侧 Agent 直接选择。

| 模式 | 语义 | 阶段 |
| --- | --- | --- |
| `order` | 按顺序使用，失败/耗尽后切换下一个 | M4 首批 |
| `rotate` | 每轮对话切换到下一个成员 | M4 首批 |
| `usage` | 优先最近用量最少的成员/账号 | M4 首批 |
| `smart`（配额优先） | 在有余量的账号中优先使用最接近重置时间的，减少配额浪费 | M4/M5 |
| `pace` | 按每周剩余配额与重置时间的速率选择 | M5 |
| `weight` | 按权重平滑分配请求 | M5 |
| `fast` | 优先最近首 token 更快、输出更快的成员 | M5 |

其他语义对齐 magpie：

- `stays`：`auto` / `session` / `turn` / `off` / `strict`，控制对话粘性；`strict` 不自动切换，错误直接返回。
- 路由组可嵌套；成员可指定 `provider/model` 或 `provider/model#<account>`。
- `listed=no` 可隐藏被路由组代表的底层模型（仅当客户端/Agent 模型列表需要时）。
- fallback 模型位于同一 provider 账号之后、resting 账号之前；resting 账号永不丢弃，仅在唯一可用时重试。
- **故障转移边界：** 只有在**尚未向用户输出任何内容 delta 之前**才自动切换账号/模型；一旦已有可见输出或工具调用开始，流中断应保存已生成内容并提示错误/允许重试，避免重复输出。工具调用执行后不自动重放有副作用的工具。
- 每个请求记录路由决策（候选、排除原因、实际尝试、耗时、错误分类），可在"路由追踪"中查看。
- 配额/用量按整数单位存储（token 为 `u64`，费用为微美元 `i64`），避免浮点误差；价格来自模型目录并允许用户覆盖。

### 远程 magpie 集成

把远程 magpie 当作一等 provider，同时复用其网关协议：

- **连接配置：** 名称、Base URL（`http(s)://host:3425`）、Gateway Key（存保险库）、可选代理、TLS 校验选项；支持二维码/深链导入连接信息。
- **模型发现：** `GET /v1/models`（含 `display_name`、`owned_by`、reasoning levels、`context_window`、`max_output_tokens`、`modalities`）；必要时用 `/v1/models?kind=...` 获取非聊天模型。
- **对话请求：** 优先使用与目标模型原生协议一致的端点（`/v1/chat/completions`、`/v1/responses`、`/v1/messages`、`/v1beta/models/...`），减少转换损耗；失败时可回退到统一适配层。
- **可观测性（可选）：**
  - `GET /api/hello` 探测是否为 magpie 及版本。
  - 请求头 `X-Magpie-Session` 传递会话 ID；`GET /v1/magpie/route?session=<id>` 获取路由决策。
  - `GET /v1/magpie/quotas`、`GET /v1/magpie/accounts?models=1` 展示远程订阅配额/账号；`X-Magpie-Account: <pin>` 固定账号。
  - `GET /v1/magpie/usage` / `/v1/magpie/usage/requests` 展示远程用量（受 Gateway Key 权限限制）。
- **MCP Hub：** 可把远程 magpie 的 `/mcp/magpie/hub`（或按 Agent 的 `/mcp/magpie/hub/{agent}`）添加为 MCP Server，复用其 Library 中的 MCP 工具（需 magpie 开启 MCP router）。
- **管理 API（可选、默认只读）：** `/v1/magpie/admin/...` 需要管理员 Gateway Key（`local`/`any`）。PolyRoute 可读取 providers、routing-groups、account-groups 做展示；写入/登录类操作默认不开放，避免移动端误操作和密钥扩散。
- **网络与安全：** 局域网连接需 magpie 开启 "Share on local network" 并使用 Gateway Key；推荐 HTTPS 反向代理；明文 HTTP 仅对用户显式添加的私有地址开启；不把 Gateway Key 发送到其他主机。

### 端侧 Agent 对话

Agent 运行在手机/平板本地（Rust Core），模型请求可走本地供应商、订阅账号或远程 magpie。

核心循环：

1. 组装上下文：Agent 配置（system prompt/instructions、模型或路由组、工具策略、MCP 列表、reasoning effort、最大步数、上下文压缩设置）、会话历史、附件。
2. 通过路由层发起流式请求，将 canonical 事件实时推送到 Flutter（文本 delta、reasoning delta、工具调用参数增量、用量、路由决策、错误）。
3. 若模型返回工具调用：按工具策略校验（自动允许/询问用户/拒绝），并行执行只读工具，串行或确认后执行有副作用工具，将结果作为 tool result 追加到消息并继续下一轮。
4. 达到最终回答、最大步数、用户取消或不可恢复错误时结束；全程持久化消息与事件，支持进程重启后恢复未完成会话状态。

关键设计：

- **Agent Profile：** 可保存多个配置（如"日常助手""研究""代码问答"），包含指令、默认模型/路由组、工具与 MCP 开关、审批策略、生成参数。
- **工具审批：** 默认对非只读/未标注安全的工具要求确认；审批 UI 展示工具名、参数摘要、来源（内置/MCP Server）；支持"本次允许/始终允许该工具/拒绝"；后台挂起时审批保持待处理。
- **取消与超时：** 每次运行有 `run_id` 和取消令牌；取消后停止流、终止未开始工具、保存部分输出；网络超时分级（连接/首 token/空闲/总时长）。
- **上下文管理：** 基于模型目录的上下文窗口估算 token；接近阈值时按策略压缩（摘要旧消息/保留最近轮次与工具结果）；附件图片按模型模态能力传入或先做 OCR/描述。单一持续对话保留最近一段原文；更早且尚未精炼的内容先折叠为可展开摘要。精炼、冷归档、记忆过期与技能管理见 [docs/design/conversation-memory.md](./docs/design/conversation-memory.md)，不属于 M2。折叠在 M3 落地，精炼在 M3 之后落地。
- **持久化：** 消息按 part 存储（文本、reasoning、tool call、tool result、附件引用），流式过程中增量落盘；支持会话搜索（FTS5）、重命名、置顶、删除/回收站、导出 Markdown/JSON。在 M3 之后的精炼落地前，单一对话保留完整消息历史。
- **错误体验：** 区分可重试（限流/网络/5xx，展示重试与切换模型）、需用户操作（重新登录、余额不足、MCP 鉴权）、请求错误（上下文超限、参数/内容策略）。

### MCP 与内置工具

- **传输：** 移动端只支持远程传输 —— Streamable HTTP（首选）和旧版 HTTP+SSE；不支持 `stdio` MCP（开发用 CLI 可支持，用于测试）。
- **协议能力：** 初始化/版本协商、`tools/list`、`tools/call`；后续按需支持 resources/prompts、sampling/elicitation（若客户端能力允许）。工具名对模型展示时命名空间化：`mcp__<server>__<tool>`，避免冲突。
- **鉴权：** 支持 Bearer Token / 自定义 Header 和 MCP OAuth（PKCE、动态客户端注册如服务器支持）；token 存保险库；服务器需显式添加，局域网/自签证书需用户确认。
- **工具策略：** 按 Server 和单工具配置 allow/ask/deny；参考 MCP 工具注解（`readOnlyHint`/`destructiveHint`）但默认不信任，未标注的工具按 ask 处理。
- **结果处理：** 限制返回大小、超时、取消；工具输出中的不可信内容在提示中明确标记，降低 prompt injection 风险。
- **内置工具（按阶段启用）：**
  - `web_search`：可配置搜索 API（Tavily、Brave、Exa、Firecrawl、SearXNG 等）或多个 Key 轮换；无搜索 API 时可路由到支持原生搜索的模型/远程 magpie 搜索工具。
  - `web_fetch`：HTML 转 Markdown、大小/类型/超时限制；默认阻止访问 localhost、私有网段、链路本地地址和云元数据地址（SSRF 防护），重定向逐跳校验。
  - `file_read`：仅通过系统文件选择器读取用户选中的文件副本；iOS 沙盒外文件不直接访问。
  - `clipboard` / `share` / `notification`：需用户触发或明确授权。
  - 后续：图片生成/理解、语音转写等通过远程 magpie 或厂商 API 提供。

### 用量、配额与成本

- 每次请求记录：会话/运行 ID、供应商、模型、账号/Key、输入/输出/缓存/推理 token、费用（微美元）、耗时、首 token 延迟、状态、错误分类、路由尝试。
- 配额快照：订阅账号窗口（已用/上限/重置时间/来源）；API Key 余额或本地估算；记录历史用于图表与提醒。
- 费用计算：模型目录价格（每百万 token，区分输入/输出/缓存读写/推理）+ 用户自定义覆盖；未知价格标记为未知，不显示误导性的 0。
- 提醒：配额窗口即将重置但剩余较多、余额不足、账号连续失败/需重新登录（本地通知，可关闭）。

### 隐私脱敏（分阶段）

对齐 magpie 的 Privacy Masking 理念，但移动端分步实现：

- 默认关闭；开启后在请求离开设备前，将 API Key、私钥、token、邮箱、银行卡/证件号（可校验规则）等替换为确定性占位符（如 `{{API_KEY_xxxx}}`），在流式文本与工具调用参数中还原；占位符映射只存内存，不落盘。
- 策略支持 Mask / Warn / Block；支持用户自定义词与正则；`example.com`/`.test`/`.invalid` 示例邮箱不处理。
- 可选本地 NER 模型（按需下载，CoreML/ONNX/llama.cpp 等）用于姓名、地址等无规则敏感信息，作为后续增强；注意包体与性能。
- 脱敏在路由/协议转换之前执行，日志与路由追踪中只记录占位符和统计信息。

### 备份、同步与导入

- **自有加密备份：** AES-256-GCM，密钥由用户口令经 Argon2id（或兼容需要的 PBKDF2）派生；内容包含 providers、settings、Agent profiles、MCP 配置、可选密钥、可选会话/用量；明确区分"含密钥"与"不含密钥"。
- **同步（后续）：** WebDAV / S3 / GitHub 私有仓库等，条件写 + 合并策略；同步文件在本地加密后再上传；设备端冲突以字段级合并，避免丢失。
- **magpie 备份导入（后续）：** magpie 备份为 AES-256-GCM + PBKDF2-SHA256，包含 providers（可选含 Key）、settings、profiles、library、可选 usage，不包含订阅登录态。PolyRoute 可独立实现该格式的只读解析并导入可映射字段；在格式验证完成前标记为实验性，不复制其源码。
- 订阅凭据不参与任何导出/同步；换机需重新登录或通过远程 magpie 使用。

## 总体架构

```
┌──────────────────────────────────────────────────────────────┐
│ Flutter App（UI + 平台能力）                                   │
│  Chat / Agents / Providers / Accounts / Routing / MCP / Usage │
│  Riverpod + go_router + 系统浏览器 OAuth + 文件选择/分享/通知      │
└───────────────▲──────────────────────────────┬───────────────┘
                │ flutter_rust_bridge v2        │ platform services
                │ typed commands + streams      │ (secure vault, lifecycle)
┌───────────────┴──────────────────────────────▼───────────────┐
│ Rust Core（进程内库，tokio runtime）                            │
│                                                              │
│  ffi ── agent ── mcp ── routing ── provider ── protocol        │
│             │          │            │                         │
│          storage    masking      sync                         │
│                                                              │
│  SQLite（配置/会话/用量）      Secret Vault（OS 安全存储）         │
└───────────┬───────────────────────┬──────────────────────────┘
            │ HTTPS/SSE/WebSocket   │ Streamable HTTP / SSE
            ▼                       ▼
   LLM 厂商 API / 远程 magpie     MCP Servers
```

### Rust Crate 规划

| Crate | 职责 | 不负责 |
| --- | --- | --- |
| `polyroute-core` | 领域模型、ID、错误类型、配置结构、共享 trait（Clock/Rng/SecretStore 等）、平台无关工具 | 网络、数据库、FFI |
| `polyroute-protocol` | canonical 消息/内容/流事件模型；OpenAI Chat/Responses、Anthropic Messages、Gemini 的请求/响应/SSE 编解码与转换 | 账号选择、路由、持久化 |
| `polyroute-provider` | 供应商预设、模型目录（vendor + models.dev）、鉴权与 OAuth 适配器、配额读取、请求执行 | 路由策略、会话存储 |
| `polyroute-routing` | 路由组、账号/Key 选择、故障转移、粘性、冷却、限额、决策追踪 | 协议解析、UI |
| `polyroute-agent` | Agent 循环、上下文组装/压缩、工具注册与执行、审批状态机、运行控制 | 具体传输实现 |
| `polyroute-mcp` | MCP 客户端（Streamable HTTP/SSE）、JSON-RPC、OAuth、工具发现与调用 | 通用 Agent 决策 |
| `polyroute-storage` | SQLite schema/迁移/查询、FTS、用量账本、会话持久化 | 密钥明文存储 |
| `polyroute-masking` | 脱敏规则、占位符映射、流式还原、策略 | 路由决策 |
| `polyroute-sync` | 加密备份格式、WebDAV/S3/GitHub 同步、magpie 备份导入 | 凭据导出 |
| `polyroute-ffi` | FRB 暴露的命令、事件流、错误映射、取消令牌 | 业务逻辑 |
| `polyroute-cli`（dev） | 桌面/CI 测试入口，mock server、脚本化对话、可选本地调试网关 | 移动端发布物 |

依赖方向保持单向：`core` ← `protocol` ← `provider` ← `routing` ← `agent`；上层可组合 `storage`/`mcp`/`masking`/`sync`；`ffi` 只做薄封装。禁止循环依赖，`core`/`protocol` 不得依赖 IO 或平台 API。

### Flutter 分层

- `lib/core/`：FRB 生成绑定封装、平台服务（安全存储主密钥、OAuth 浏览器、文件选择、分享、通知、生命周期）、主题与本地化。
- `lib/features/<feature>/`：按功能划分 `presentation` / `application`（Riverpod controller）/ `data`（只调用 FFI，不直接发模型请求）。
- Dart 中不保存长期密钥、不维护第二份业务数据库、不直接解析供应商协议。

## 关键技术设计

### 协议适配与流式

- 内部使用 canonical 模型表达消息、内容块（text/image/tool_use/tool_result/reasoning）、工具定义、生成参数和流事件（`TextDelta`、`ReasoningDelta`、`ToolCallStart/ArgsDelta/End`、`Usage`、`Stop`、`Error`）。
- 每个协议适配器负责：请求编码、响应/SSE 解码、工具调用增量拼装、错误体解析、usage 提取、推理字段映射、停止原因归一化。
- SSE 解析要求：处理 CRLF/LF、多行 `data:`、注释行、跨 chunk 的 UTF-8 多字节字符与 JSON 片段、`[DONE]`、空事件、流中断与尾包 usage。
- 转换层只做有明确语义的映射；无法表达的能力（如某些 provider 的专有字段）在 provider 适配器内通过扩展字段透传或显式降级并记录。
- 非流式请求可由同一适配器消费流后聚合；请求取消通过 tokio cancellation + 关闭 HTTP body 实现。

### 凭据与密钥保险库

- 设备首次启动生成随机主密钥，存入 iOS Keychain / Android Keystore（通过 `flutter_secure_storage` 或原生通道）；Rust 启动时获取主密钥解密本地加密保险库（或按条目加密后写入 SQLite 的密文列）。
- 凭据以 `secret_ref` 被业务表引用；明文仅在发起请求时在 Rust 内存中短暂使用，使用 `secrecy`/`zeroize` 降低残留。
- 日志、错误消息、路由追踪、崩溃上报统一脱敏；禁止打印 Authorization/Header/URL query 中的敏感参数；测试夹具必须使用假密钥。
- Token 刷新按账号加锁（single-flight），避免并发刷新导致轮换 token 失效；刷新结果原子写回。
- 远程 magpie 的 Gateway Key、MCP token、同步/备份口令遵循同一存储模型；同步/备份口令不落盘明文。

### Agent 运行时与生命周期

- Agent 运行状态机：`Idle -> Streaming -> AwaitingApproval -> ExecutingTool -> Streaming -> ... -> Completed | Cancelled | Failed`。
- 每次运行持久化状态与已产生事件；App 被系统挂起或终止后，重启可恢复为"已中断"，允许用户重试/继续，而不是假装仍在运行。
- iOS：默认前台运行；进入后台时通过 `beginBackgroundTask` 争取短暂收尾时间，超时则暂停并持久化；长任务不承诺后台完成。
- Android：默认同 iOS；可选"长任务前台服务"（带常驻通知）用于需要持续运行的 Agent 会话（M2/M3 评估），并遵守电池优化/通知权限。
- 工具执行在 Rust 侧有超时与取消；有副作用的工具执行前必须完成审批，审批结果绑定到具体 `tool_call_id`，防止重放/错配。

### 数据模型（SQLite 高层）

| 表 | 关键内容 |
| --- | --- |
| `providers` | id、名称、类型、预设、base_url、协议形状、启用、代理、headers、模型暴露/fallback 配置、图标 |
| `credentials` | id、provider_id、类型、标签、secret_ref、启用、排序/权重、限额、冷却/状态、最近错误、代理覆盖 |
| `models` | provider_id、远程模型 id、显示名、能力、上下文、最大输出、推理档位、价格、来源、可见性、刷新时间 |
| `routing_groups` | id、名称、成员、模式、stays、listed、启用、嵌套/上下文配置 |
| `agent_profiles` | id、名称、instructions、模型/路由引用、工具策略、MCP 绑定、生成参数、最大步数、压缩配置 |
| `mcp_servers` | id、名称、URL、传输、auth_ref、headers、启用、工具策略、最近状态 |
| `sessions` / `messages` / `parts` | 会话元数据、消息、内容块（含 reasoning/tool call/tool result/附件引用） |
| `usage_records` | 请求/会话/模型/账号、token 分项、费用微美元、延迟、状态、错误分类、时间 |
| `quota_snapshots` | 账号、窗口类型、已用/上限、重置时间、来源、抓取时间 |
| `affinity` | 会话到账号/Key 的粘性记录与条件 |
| `route_attempts` | 请求路由决策、尝试顺序、排除原因、结果 |
| `settings` / `sync_state` | 应用设置、同步游标与冲突状态 |
| 记忆、技能、精炼回执、冷归档 | M3 之后规划；见 [docs/design/conversation-memory.md](./docs/design/conversation-memory.md)。`USER` / `MEMORY` 只作查看和导出形态，事实源仍是 SQLite |

迁移只追加、前向执行，带版本号；外键开启、WAL 模式；时间统一 UTC ISO-8601/Unix 毫秒。会话内容可按后续需求增加 SQLCipher 或应用层加密（先依赖系统沙盒与文件保护，配合生物识别锁）。

### 移动端限制与对策

| 限制 | 对策 |
| --- | --- |
| iOS 不能常驻本地网关/守护进程 | Core 作为库运行；不假设 daemon；长任务前台优先，后台短暂收尾 |
| 本地 CLI/Keychain 订阅发现不可用 | 不做 CLI 桥接；Claude 等通过远程 magpie；原生只做可移植 OAuth/设备码适配器 |
| Bun 插件运行时不可用 | 用 MCP + Rust 原生工具适配器替代 |
| 文件系统沙盒 | 文件选择器导入副本 + 分享/导出；不越权读其他 App 文件 |
| 后台网络与流式限制 | 增量持久化事件；挂起即标记中断；Android 可选前台服务 |
| 局域网/明文 HTTP 限制 | iOS ATS/Android network security config 仅对用户显式允许的主机放开；推荐 HTTPS |
| 包体与本地模型 | 默认不内置大模型；脱敏 NER 等按需下载，可卸载 |
| 系统浏览器 OAuth 回调 | 手动粘贴 code / 设备码优先，必要时前台 loopback 作为备选 |

### 安全与隐私清单

- 威胁模型覆盖：恶意/被攻破的 MCP Server、模型返回的 prompt injection 工具调用、恶意网页（SSRF/超大响应）、局域网中间人、设备丢失、备份文件泄露、日志/崩溃泄露。
- `web_fetch` 与 MCP HTTP 客户端必须做 DNS/IP 校验（含重定向后目标）、协议白名单（http/https）、响应大小与超时限制、禁止访问云元数据与私网地址（用户显式允许的局域网 MCP 除外）。
- 工具审批默认严格；MCP Server 可标记可信但用户可随时撤销；工具输出按不可信内容处理。
- 远程 magpie/同步使用最小权限 Gateway Key/Token；不请求管理员权限除非用户明确开启只读管理视图。
- 发布构建关闭调试日志；崩溃上报前脱敏；不集成默认开启的行为分析/遥测（如需统计应明确 opt-in）。

## 技术选型

| 层 | 选型 | 说明 |
| --- | --- | --- |
| 移动端 UI | Flutter（Dart 3, stable） | 单代码库覆盖 iOS/Android；生态成熟 |
| 状态/路由 | Riverpod + go_router | 明确分层、可测试 |
| 桥接 | flutter_rust_bridge v2 | 类型安全命令、异步、流式事件；生成代码提交并由 CI 校验 |
| 核心语言 | Rust（stable，edition 2021+） | 性能、内存安全、跨平台复用；移动端静态库/动态库 |
| 异步/网络 | tokio + reqwest（rustls，HTTP/2，stream，socks 代理） | 避免 OpenSSL 交叉编译问题 |
| 序列化 | serde / serde_json | 协议与配置 |
| 错误/日志 | thiserror（库）/ anyhow（CLI）+ tracing（脱敏层） | 结构化日志，禁止敏感字段 |
| 存储 | SQLite（rusqlite bundled）+ 版本化迁移 + FTS5 | 事务可靠、离线优先 |
| 加密 | aes-gcm、argon2、pbkdf2、zeroize、secrecy、sha2 | 保险库/备份；magpie 备份兼容读取需要 PBKDF2-SHA256 |
| 平台插件 | flutter_secure_storage、local_auth、url_launcher、file_picker、share_plus、flutter_local_notifications 等 | 版本在脚手架时锁定 |
| 测试 | cargo test、wiremock/axum mock、Flutter widget/integration test | 协议金样本、路由模拟、端到端 mock |

具体版本将在 M1 脚手架时固定到 `rust-toolchain.toml`、`Cargo.lock`、`pubspec.lock` 与 CI 配置中。

## 仓库结构

```
polyroute/
├── README.md                  # 英文 README（主版本）
├── README.zh-CN.md            # 简体中文 README
├── AGENTS.md                  # 编码 Agent 工程规范
├── DESIGN.md                  # 视觉设计系统（深色 / 科技感 / 高信息密度）
├── LICENSE                    # Apache License 2.0
├── .editorconfig              # 格式与空白字符规则
├── .gitattributes             # LF 归一化、二进制/生成文件标记
├── .gitignore                 # 构建产物、密钥与本地配置
├── commitlint.config.mjs      # 提交信息规则
├── package.json               # 提交钩子工具（Husky + commitlint）
├── .husky/commit-msg          # Git commit-msg 钩子
├── rust-toolchain.toml        # 固定 Rust 工具链（1.100.1）
├── docs/
│   ├── design/                # 页面清单、信息架构与核心用户流程
│   ├── spec/                  # Flutter–Rust FFI 契约与错误模型
│   ├── adr/                   # 架构决策记录（0000 模板、0001–0005）
│   ├── compat/                # magpie 协议/备份兼容说明与测试向量
│   └── subsystems/            # 各子系统细化设计（随实现补充）
├── rust/                      # Cargo workspace
│   ├── Cargo.toml
│   ├── crates/
│   │   ├── core/
│   │   ├── protocol/
│   │   ├── provider/
│   │   ├── routing/
│   │   ├── agent/
│   │   ├── mcp/
│   │   ├── storage/
│   │   ├── masking/
│   │   ├── sync/
│   │   └── ffi/
│   └── cli/                   # 开发/测试 CLI（非移动端发布物）
├── app/                       # Flutter 应用
│   ├── lib/{core,features,l10n}/
│   ├── test/
│   ├── rust_builder/          # FRB cargokit 插件（Android/iOS/Windows）
│   ├── windows/
│   ├── ios/
│   └── android/
├── tools/                     # 构建/代码生成/检查脚本（Windows junction 辅助脚本）
└── .github/workflows/         # CI，以及由版本标签触发的 GitHub Release 构建
```

## 快速开始

前置要求：Flutter 3.50.3（Dart 3.14.3）、Rust 1.100.1（由 `rust-toolchain.toml` 固定）、`flutter_rust_bridge_codegen` 2.13.0；Android 构建需要 JDK 17 与 Android SDK。

```sh
# Rust workspace
cd rust
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# CLI 冒烟检查
cargo run -p polyroute-cli -- handshake
cargo run -p polyroute-cli -- echo "你好，PolyRoute 👋" --chunk-size 3

# Flutter 应用
cd ../app
flutter pub get
flutter gen-l10n
flutter analyze --no-pub
flutter test --no-pub

# 运行 M1 回显骨架（Windows 桌面或 Android 真机/模拟器）
flutter run -d windows

# 推送版本标签后，由 GitHub Actions 构建 Android APK 与 Windows 压缩包并创建预发布。
# Android APK 目前使用 debug 签名，仅供侧载测试。
# Android 任务会在打包前刷新 release 插件注册。
git tag v0.1.0
git push origin v0.1.0

# 修改 FFI 暴露接口后重新生成桥接代码
flutter_rust_bridge_codegen generate
```

Windows 注意事项：

- 如果 `flutter build windows` 或 `flutter run -d windows` 报 `Building with plugins requires symlink support`，可开启 Developer Mode，或无需管理员权限创建目录 junction：

  ```powershell
  pwsh -File tools/ensure_windows_plugin_junctions.ps1
  ```

- iOS 构建需要 macOS + Xcode；Chrome/Web 不是 Rust Core/FRB 路径的支持目标。

Android 注意事项：

- 首次 Android 构建会下载 Gradle 9.5.0、AGP/Kotlin 依赖、Android SDK Build-Tools 36，并通过 Cargokit 安装 Rust Android targets。请确保可访问 Maven/Gradle 与 Rust 分发包服务器，或在本地环境配置镜像（不要把本机镜像配置提交到仓库）。

完整工程流程、架构边界与安全要求见 [AGENTS.md](./AGENTS.md)。

## 路线图

| 里程碑 | 内容 | 验收标准 |
| --- | --- | --- |
| **M0 设计**（已完成） | `README.md`、`README.zh-CN.md`、`AGENTS.md`、提交规范、设计契约、ADR | 架构与边界达成一致 |
| **M1 骨架**（已完成） | Rust workspace + Flutter App + FRB 桥接 + CLI 测试壳 + CI | 双端可构建；`cargo test`/`flutter test` 通过；最小流式回显通道可用 |
| **M2 供应商与对话 MVP**（当前） | 加密保险库、SQLite、API Key 预设/自定义、models.dev 目录、OpenAI Chat + Anthropic + Gemini 适配器、流式聊天 UI、会话持久化、用量账本。已落地：保险库、SQLite、Cursor 对话切片、自定义 API Key 供应商与四种协议适配器、内置 API Key 预设、models.dev 目录补全。已落地用量账本：完成的轮次、区间汇总、缓存读取、每日 token 趋势、按供应商/模型/账号分布与最近请求。自定义日期和配额窗口尚未完成。 | 添加供应商 → 拉取模型 → 选择模型 → 流式对话 → 重启后历史保留 |
| **M3 端侧 Agent + MCP** | Agent 循环、工具审批、MCP Streamable HTTP/OAuth、内置 web_search/web_fetch/file_read/share、上下文压缩、取消与恢复 | 模型可调用 MCP 工具完成多步任务；审批/取消/错误路径有测试；已压缩历史可展开，原文仍保留 |
| **M4 路由与账号池** | 路由组（order/rotate/usage/smart）、多 Key/账号、故障转移、粘性、配额展示、订阅适配器（ChatGPT/Copilot 实验性）、远程 magpie provider | 配额耗尽自动切换；路由追踪可见；远程 magpie 模型可对话 |
| **M5 同步与增强** | 加密备份/恢复、WebDAV/S3/GitHub 同步、magpie 备份导入、pace/weight/fast 模式、隐私脱敏规则、远程 magpie 配额/用量/MCP Hub/只读管理 | 备份跨设备恢复；兼容性测试通过；脱敏流式还原正确 |
| **M6 打磨** | 本地 NER 脱敏、更多订阅适配器、Android 前台服务、Library/instructions、性能与无障碍、商店合规审查 | 发布候选 |

M3 之后再做对话精炼、3 天冷归档、记忆过期与技能管理，规则见 [docs/design/conversation-memory.md](./docs/design/conversation-memory.md)。这项工作尚未排入后续里程碑。

每个里程碑内部优先保证：**数据不丢、密钥不泄、流式可取消、错误可理解。**

## 测试策略

- **协议层：** 为 OpenAI Chat/Responses、Anthropic Messages、Gemini 记录脱敏后的 SSE/JSON 金样本，覆盖工具调用增量、reasoning、usage、错误流、多字节分片、中断流；适配器往返测试。
- **供应商/路由：** 本地 mock HTTP server；路由选择使用注入的假时钟/假随机/假配额做确定性测试；模拟 429/5xx/超时/鉴权失败/流中断，验证故障转移边界与粘性。
- **存储/安全：** 迁移升级测试、备份加解密往返、magpie 备份兼容向量（格式确认后）、密钥脱敏测试、保险库锁定/解锁、并发 token 刷新单飞。
- **Agent/MCP：** 脚本化模型响应驱动 Agent 循环；mock MCP Server 覆盖 Streamable HTTP/OAuth/工具审批/取消/超时/超大响应；prompt injection 与 SSRF 用例。
- **Flutter：** 聊天流式渲染、审批弹窗、供应商表单、错误与空状态 widget test；关键流程在模拟器/真机做集成测试（安全存储、OAuth 返回、前后台切换）。
- **契约测试（可选、手动/定时）：** 对真实远程 magpie 实例验证 `/v1/models`、流式对话、配额/用量接口与 MCP Hub；默认 CI 不访问外网、不使用真实密钥。
- **CI 门禁：** `cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace`、`flutter analyze`、`flutter test`、FRB 生成代码一致性检查。

## 风险与开放问题

1. **订阅原生适配的可行性与合规：** ChatGPT/Codex、Copilot 等 OAuth 流程在移动端的可用性、回调方式、厂商条款与商店审核需逐项验证；适配器必须可独立关闭。
2. **Claude 订阅：** 确定走远程 magpie；无桌面/NAS 的用户无法使用 Claude 订阅，需在产品中清晰说明。
3. **远程 magpie 管理 API 的权限模型：** 只读展示是否需要管理员 Key、如何避免 Key 权限过大；默认最小权限。
4. **magpie 备份格式兼容：** 需确认格式版本与稳定测试向量；在验证前不承诺完全兼容。
5. **iOS 后台长任务：** 产品上接受前台优先，还是为特定场景引入后台刷新/通知收尾，需要 M3 前定稿。
6. **本地脱敏模型：** 模型选型、包体/内存占用、下载与更新策略待评估。

## 文档

- [README.md](./README.md) —— 英文产品与架构概览（主版本）
- [README.zh-CN.md](./README.zh-CN.md) —— 简体中文版
- [AGENTS.md](./AGENTS.md) —— 工程约束、架构规则、测试、安全与提交规范
- [DESIGN.md](./DESIGN.md) —— 视觉与交互设计系统（v1 仅深色、科技感、高信息密度；token、动效、数据可视化、图标、文案与无障碍规范）
- [docs/design/screens-and-flows.md](./docs/design/screens-and-flows.md) —— 信息架构、页面清单、核心用户流程与状态约定
- [docs/design/conversation-memory.md](./docs/design/conversation-memory.md) —— 单一对话的折叠、精炼、冷归档、记忆与技能；折叠在 M3，精炼在 M3 之后
- [docs/spec/ffi-contract.md](./docs/spec/ffi-contract.md) —— Flutter–Rust FFI 契约：命令、流、DTO、版本协商、背压与密钥边界
- [docs/spec/error-model.md](./docs/spec/error-model.md) —— 错误分类、稳定错误码、重试语义、建议动作、脱敏详情与本地化映射
- [docs/adr/](./docs/adr/) —— 架构决策记录（0001 技术栈与 clean-room、0002 本地存储与保险库、0003 路由与故障转移、0004 远程 magpie 兼容、0005 许可证、0006 持续对话记忆生命周期）
- `docs/compat/` —— magpie 协议/数据兼容说明与测试向量
- `docs/subsystems/` —— 各子系统细化设计（随实现补充）

中英文 README 如有不一致，以英文版 `README.md` 为准；内容变更请在同一次提交中同步两版。

## 参与贡献

- 修改前请阅读 [AGENTS.md](./AGENTS.md)。
- 遵循 [commitlint.config.mjs](./commitlint.config.mjs) 定义的提交格式：`<type>(<scope>): <subject>`；摘要精炼（≤ 50 字符）、一个提交只做一件事，中英文均可。
- 保持 clean-room：不要复制 yetone/magpie 的代码、界面文案或资源。
- 行为变更同步更新文档与测试；默认测试必须离线且不使用真实凭据。
- 提交钩子/CI 就绪后，不要使用 `--no-verify` 绕过提交检查。

## 许可证

PolyRoute 采用 **Apache License 2.0** 许可证，完整文本见 [LICENSE](./LICENSE)。

除非另有明确声明，提交到本仓库的贡献均按 Apache-2.0 授权。第三方依赖保留各自许可证；Apache-2.0 不授予 PolyRoute 名称或 Logo 的商标使用权。

[magpie](https://github.com/yetone/magpie) 采用 MIT 许可证。PolyRoute 是独立实现，不复制其源码或资源；PolyRoute 与 magpie 项目及作者无隶属关系，也未获其背书。
