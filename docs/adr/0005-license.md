# 0005. 项目许可证

- 状态：Accepted
- 日期：2026-12-21
- 决策者：项目发起人
- 相关文档：[README.md](../../README.md)、[AGENTS.md](../../AGENTS.md)、[LICENSE](../../LICENSE)

## 背景

PolyRoute 初始文档阶段将许可证标记为待定（建议 MIT 或 Apache-2.0）。项目需要明确许可证以：

- 允许他人使用、修改与分发（含商业用途），符合开源项目预期；
- 为贡献者与使用者提供明确的专利授权，降低专利诉讼风险；
- 与 Rust / Flutter 生态常见依赖（MIT/Apache-2.0/BSD）兼容；
- 不复制 magpie 代码，保持 clean-room 边界。

## 决策

- PolyRoute 自身采用 **Apache License 2.0**（SPDX：`Apache-2.0`）。
- 仓库根目录提供完整 `LICENSE` 文本（来自 Apache 官方 `LICENSE-2.0.txt`）；README 中英文版本更新许可证徽章与章节；`AGENTS.md` 待决事项移除许可证项。
- 未来 Rust crate 的 `Cargo.toml` 与发布元数据使用 `license = "Apache-2.0"`；第三方依赖保留各自许可证与版权声明，按需维护第三方声明文件。
- 提交贡献默认按 Apache-2.0 授权（除非贡献者明确另行声明）。
- Apache-2.0 不授予 PolyRoute 名称/Logo 的商标使用权；不得暗示官方背书。
- 设计参考（如 Linear 的 DESIGN.md 思路）不复制其品牌素材/专有字体；字体使用 OFL 许可替代（Inter / JetBrains Mono），图标 Lucide 为 ISC，magpie 为 MIT 但本项目不复制其代码或素材。

## 备选方案

| 方案 | 结论 | 原因 |
| --- | --- | --- |
| Apache-2.0 | 采用 | 宽松许可 + 显式专利授权/专利反击条款，适合应用与 Rust 生态；与主流依赖兼容 |
| MIT | 未采用 | 更简短，但缺少显式专利授权；专利风险由项目与用户自行承担 |
| MIT OR Apache-2.0 双许可 | 未采用 | Rust 生态常见，但应用项目单一许可证更清晰，降低合规与理解成本 |
| GPL/AGPL/BSL/专有 | 未采用 | 与开源协作/移动应用分发目标不符或限制过强 |

## 后果

### 正面

- 明确、可执行的许可与专利授权；贡献与分发规则清晰。
- 与绝大多数 Rust/Flutter/Dart 依赖许可证兼容，便于后续引入依赖与发布。

### 负面与代价

- 需要保留 `LICENSE` 与第三方许可证/声明；发布/分发时需检查依赖许可证（尤其 GPL/AGPL/SSPL 等不兼容项）。
- Apache-2.0 文本较长，贡献者需遵守 NOTICE/变更声明等要求（如有 NOTICE 文件）。

### 风险与缓解

- **依赖许可证冲突**：M1/M2 引入依赖时做许可证审查；禁止未经批准引入 GPL/AGPL/SSPL 等 copyleft 依赖；字体仅使用 OFL，图标 Lucide（ISC），供应商 Logo 仅作识别用途。
- **品牌/商标误用**：README 明确不隶属/未获 magpie、Linear 等背书；不复制其 Logo/专有字体/截图。
- **贡献者许可不一致**：在 README/贡献指南中说明提交即按 Apache-2.0 授权；大型外部贡献可补充 DCO/CLA（后续按需）。

## 实施与验证

- M0：提交 `LICENSE`、本 ADR，更新中英文 README 许可证徽章/章节与 `AGENTS.md` 待决事项。
- M1：Rust workspace/crate 元数据写 `license = "Apache-2.0"`；引入依赖时记录许可证检查（见 [第三方依赖许可证审查记录](../dependency-license-audit.md)）；Flutter 应用关于页展示开源许可证（使用 Flutter 内置许可页并保留本 LICENSE）。
- 发布前：检查分发包包含 LICENSE/第三方声明，确认无未授权品牌素材或专有字体。

## 参考

- [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0)
- [LICENSE](../../LICENSE)
- [README.md](../../README.md)：License / 许可证章节
