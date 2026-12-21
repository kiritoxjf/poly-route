# 0001. 技术栈与 clean-room 边界

- 状态：Accepted
- 日期：2026-12-21
- 决策者：项目发起人与架构设计
- 相关文档：[README.md](../../README.md)、[AGENTS.md](../../AGENTS.md)、[DESIGN.md](../../DESIGN.md)、[docs/spec/ffi-contract.md](../spec/ffi-contract.md)

## 背景

PolyRoute 的目标是在 magpie 的供应商管理能力基础上，增加**移动端优先**的端侧 Agent 对话体验，并兼容远程 magpie。magpie 是面向桌面/服务端的本地网关：依赖本机 `claude`/`codex` 等二进制、系统 Keychain、Bun 运行时与常驻 `localhost` 网关，且 Claude 订阅需要驱动真实本地 `claude` 客户端。这些前提在 iOS/Android 上不可可靠复现，因此不能直接在 magpie 源码上二次开发。

需要同时满足：

- 移动端离线可用：模型供应商管理、路由、端侧 Agent 与 MCP 工具调用在 App 进程内完成；
- 高性能流式与本地加密/存储能力；
- 清晰的 clean-room 边界，避免复制 magpie 代码、素材或界面文案；
- 与远程 magpie 通过公开 HTTP 接口互操作，而不是嵌入其实现。

## 决策

1. **UI 使用 Flutter**（iOS / Android 首发），状态管理 Riverpod、导航 go_router；设计系统按 `DESIGN.md` 落地。
2. **核心使用 Rust Core，以进程内库形式运行**，通过 `flutter_rust_bridge` v2 暴露给 Dart；不假设常驻 daemon、localhost 网关或本机 CLI。
3. Rust workspace 按职责拆分 crates：`polyroute-core`、`polyroute-protocol`、`polyroute-provider`、`polyroute-routing`、`polyroute-agent`、`polyroute-mcp`、`polyroute-storage`、`polyroute-masking`、`polyroute-sync`、`polyroute-ffi`，以及开发用 `polyroute-cli`；依赖方向遵循 `AGENTS.md`。
4. **Rust Core 是业务逻辑、网络、存储与状态机的唯一事实源**；Dart 只负责 UI、平台服务（系统浏览器/OAuth 回调、Keychain/Keystore 主密钥、文件选择、分享、通知、生命周期）与 FFI 包装层，不解析厂商协议、不维护第二份业务数据库。
5. **端侧 Agent + MCP 工具**运行在 Core 内；MCP 仅支持 Streamable HTTP 与 HTTP+SSE，移动端不支持 `stdio`；内置工具（`web_search`、`web_fetch`、剪贴板、分享、通知等）由 Core 编排并经审批策略约束。
6. **与 magpie 的关系**：支持与 magpie 同类的供应商/路由组管理能力，并可添加远程 magpie 作为 `magpie_remote` 供应商；只通过其公开 HTTP 端点互操作（详见 ADR 0004），不复制、不内嵌 magpie 源码/资源。
7. **Clean-room**：不阅读/复制 magpie 源码来移植实现；仅依据公开文档、协议规范与可观察 HTTP 行为独立实现。UI 不复制 Linear/magpie 的 Logo、专有字体、截图或品牌素材。
8. 项目许可证采用 Apache-2.0（见 ADR 0005）。

## 备选方案

| 方案 | 结论 | 原因 |
| --- | --- | --- |
| 在 yetone/magpie 源码上二次开发 | 未采用 | 依赖桌面二进制/常驻 localhost/Bun/Keychain，移动端不可行；Claude 订阅依赖本地 `claude` 二进制；与移动端架构冲突 |
| Flutter + Dart 单语言核心 | 未采用 | 加密、SQLite、流式网络、MCP/工具运行时与性能隔离更适合 Rust；Dart 生态在系统级加密与跨平台核心复用上不足 |
| React Native / 其他 UI + Rust | 未采用 | 团队选择 Flutter；当前方案已确定 Flutter + Rust Core |
| 服务端网关模式（云端转发所有请求） | 未采用 | 与本地优先/隐私目标冲突，增加运营成本与密钥托管风险；远程 magpie 作为可选补充而非必需 |
| 直接在 Dart 调用各厂商 API 与 MCP | 未采用 | 业务逻辑分散、难测试、密钥边界与错误模型难统一 |

## 后果

### 正面

- 移动端离线可用，密钥与对话数据默认留在设备；不依赖桌面常驻进程。
- Rust Core 可被 Flutter、CLI 与测试共享；流式、取消、审批、存储与加密行为一致。
- Clean-room 降低许可证与维护风险，远程 magpie 通过稳定 HTTP 协议松耦合。

### 负面与代价

- 需要维护 Rust + Dart 双语言、FRB 代码生成与移动端 Rust 交叉编译工具链。
- Rust Core 增加包体与构建复杂度；调试需跨 FFI 边界定位。
- 远程 magpie 的能力受其公开 API 限制；Claude 订阅用户必须拥有可访问的远程 magpie。

### 风险与缓解

- **FRB 升级/生成漂移**：固定版本并提交生成文件，CI 做生成一致性检查；生成文件不手改。
- **移动端构建/包体超限**：M1 起在真机测量构建时间与包体；裁剪未用 feature，避免不必要依赖。
- **双语言边界膨胀**：FFI 只暴露类型化命令/流与独立 DTO；业务规则只在 Rust，Dart 不复制逻辑。
- **Clean-room 漂移**：评审时检查是否复制 magpie 源码/素材/文案；只参考公开文档与协议。

## 实施与验证

- M1：创建 Flutter app 与 Rust workspace 骨架，打通 FRB v2 初始化/握手；CI 运行 `cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace`、`flutter analyze`、`flutter test`、生成代码一致性检查，以及 Android debug APK 与 Windows release 平台构建（上传构建产物）。构建耗时与包体见 [M1 构建记录](../m1-build-record.md)。
- M2–M3：按 README 架构落地 provider/routing/storage/agent/mcp；默认测试离线、使用 mock 服务器与假密钥。
- 依赖方向与 clean-room 约束由 `AGENTS.md` 与代码评审保证；架构变更需新增/更新 ADR。

## 参考

- [README.md](../../README.md)：产品定位、架构、路线图
- [AGENTS.md](../../AGENTS.md)：工程约束、目录与依赖规则
- [docs/spec/ffi-contract.md](../spec/ffi-contract.md)：Flutter–Rust 边界契约
