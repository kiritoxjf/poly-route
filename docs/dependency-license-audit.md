# 第三方依赖许可证审查记录

本记录对应 [ADR 0005](./adr/0005-license.md) 中“M1 引入依赖时记录许可证检查”的要求，审查基线为提交 `57fc439` 时的锁文件：

- Rust：`rust/Cargo.lock`（workspace 共 93 个包，其中 11 个为 PolyRoute 自有 crate，82 个为外部依赖）
- Flutter/Dart：`app/pubspec.lock`（55 个包，含 Flutter SDK 与本地 `polyroute_ffi`）
- Node 工具链：`package-lock.json`（123 个 dev-only 包）
- 字体与图标资源：`app/assets/fonts/`、`lucide_icons_flutter`

审查日期：2026-12-22。

## 审查结论

- **未发现 GPL、AGPL、LGPL、SSPL、MPL 等 copyleft 或禁止使用的许可证**。
- Rust、Flutter 与 Node 依赖均为宽松许可证（MIT、Apache-2.0、BSD-3-Clause、ISC、0BSD、Zlib、Unlicense、Unicode-3.0、Python-2.0 等）。
- 所有锁定包均可识别许可证，没有缺失许可证元数据的第三方包；`allo-isolate 0.1.27` 的 `Cargo.toml` 未填 SPDX 字段，但包内 `LICENSE` 为 Apache License 2.0。
- 字体仅使用 SIL Open Font License 1.1 的 Inter 与 JetBrains Mono，OFL 文本随字体保存：
  - `app/assets/fonts/Inter-OFL.txt`
  - `app/assets/fonts/JetBrainsMono-OFL.txt`
- 图标使用 Lucide（ISC）；`lucide_icons_flutter` 包装包自身为 MIT；Material 图标来自 Flutter SDK（BSD-3-Clause）。
- 结论：M1 依赖许可证符合 ADR 0005，无阻塞项。

## 直接依赖

### Rust 运行时依赖

| 依赖 | 版本 | 许可证 | 用途 / 说明 |
| --- | --- | --- | --- |
| `flutter_rust_bridge` | 2.13.0 | MIT | `polyroute-ffi` 的 FRB 运行时与生成代码依赖 |
| PolyRoute workspace crates | 0.1.0 | Apache-2.0 | 自有代码，`license.workspace = true` |

### Flutter/Dart 直接依赖

| 依赖 | 版本 | 类型 | 许可证 |
| --- | --- | --- | --- |
| `flutter` | SDK | main | BSD-3-Clause（Flutter SDK） |
| `flutter_localizations` | SDK | main | BSD-3-Clause（Flutter SDK） |
| `flutter_riverpod` | 3.5.0 | main | MIT |
| `flutter_rust_bridge` | 2.13.0 | main | MIT |
| `go_router` | 18.2.1 | main | BSD-3-Clause |
| `intl` | 0.20.3 | main | BSD-3-Clause |
| `lucide_icons_flutter` | 4.0.5 | main | MIT |
| `material_ui` | 1.14.0 | main | BSD-3-Clause |
| `polyroute_ffi` | 0.0.1（本地路径） | main | Apache-2.0（workspace） |
| `flutter_lints` | 6.0.0 | dev | BSD-3-Clause |
| `flutter_test` | SDK | dev | BSD-3-Clause（Flutter SDK） |
| `integration_test` | SDK | dev | BSD-3-Clause（Flutter SDK） |

### Node 提交工具依赖（仅开发使用，不随应用分发）

| 依赖 | 版本 | 许可证 |
| --- | --- | --- |
| `@commitlint/cli` | 19.8.1 | MIT |
| `@commitlint/config-conventional` | 19.8.1 | MIT |
| `husky` | 9.1.7 | MIT |

## 传递依赖汇总

| 生态 | 包数量 | 许可证分布 | 结论 |
| --- | --- | --- | --- |
| Rust（外部依赖） | 82 | MIT OR Apache-2.0：55；MIT：10；Apache-2.0 OR MIT：4；MIT/Apache-2.0：3；Unlicense OR MIT：3；Apache-2.0/MIT：2；Apache-2.0（LICENSE 文件）：1；0BSD OR MIT OR Apache-2.0：1；MIT OR Zlib OR Apache-2.0：1；Zlib OR Apache-2.0 OR MIT：1；(MIT OR Apache-2.0) AND Unicode-3.0：1 | 全部宽松，无 copyleft |
| Flutter/Dart | 55 | BSD-3-Clause：35；BSD-3-Clause（Flutter SDK）：8；MIT：7；Apache-2.0：4；Apache-2.0（workspace）：1 | 全部宽松，无 copyleft |
| Node（dev-only） | 123 | MIT：88；Apache-2.0：22；ISC：10；Python-2.0：1；BSD-3-Clause：1；(MIT OR Apache-2.0)：1 | 仅本地提交工具，全部宽松 |

说明：Rust 的 `unicode-ident` 使用 `(MIT OR Apache-2.0) AND Unicode-3.0` 组合许可，Unicode-3.0 为宽松许可；`adler2`（0BSD）、`bytemuck`（Zlib/Apache-2.0/MIT）、`miniz_oxide`（MIT/Zlib/Apache-2.0）均为宽松多选许可。Node 的 `Python-2.0` 包为 Python 许可证文本，属于宽松许可，且仅在开发环境使用。

## 完整清单

### Rust 外部依赖（82）

- **MIT OR Apache-2.0（55）**：android_log-sys 0.3.2, android_logger 0.15.1, anyhow 1.0.105, backtrace 0.3.77, bitflags 2.13.2, block-buffer 0.10.4, bumpalo 3.20.4, cc 1.15.0, cfg-if 1.0.5, crypto-common 0.1.7, dart-sys 4.1.5, digest 0.10.7, env_filter 0.1.4, find-msvc-tools 0.1.18, futures 0.3.34, futures-channel 0.3.34, futures-core 0.3.34, futures-executor 0.3.34, futures-io 0.3.34, futures-macro 0.3.34, futures-sink 0.3.34, futures-task 0.3.34, futures-util 0.3.34, gimli 0.34.1, hashbrown 0.14.5, hermit-abi 0.5.3, hex 0.4.3, js-sys 0.3.107, lazy_static 1.5.1, libc 0.2.192, lock_api 0.4.14, log 0.4.35, md-5 0.10.6, num_cpus 1.17.0, once_cell 1.21.4, parking_lot_core 0.9.12, proc-macro2 1.0.107, quote 1.0.47, regex 1.13.2, regex-automata 0.4.19, regex-syntax 0.8.12, rustversion 1.0.23, scopeguard 1.2.0, shlex 2.0.1, smallvec 1.16.7, syn 2.0.119, syn 3.0.10, typenum 1.20.1, wasm-bindgen 0.2.130, wasm-bindgen-futures 0.4.80, wasm-bindgen-macro 0.2.130, wasm-bindgen-macro-support 0.2.130, wasm-bindgen-shared 0.2.130, web-sys 0.3.107, windows-link 0.2.1
- **MIT（10）**：build-target 0.4.0, dashmap 5.5.3, delegate-attr 0.3.1, flutter_rust_bridge 2.13.0, flutter_rust_bridge_macros 2.13.0, generic-array 0.14.7, oslog 0.2.0, redox_syscall 0.5.18, slab 0.4.12, tokio 1.55.0
- **Apache-2.0 OR MIT（4）**：addr2line 0.27.1, object 0.40.0, pin-project-lite 0.2.19, portable-atomic 1.15.0
- **MIT/Apache-2.0（3）**：rustc-demangle 0.1.28, threadpool 1.8.1, version_check 0.9.5
- **Unlicense OR MIT（3）**：aho-corasick 1.1.5, byteorder 1.5.1, memchr 2.8.4
- **Apache-2.0/MIT（2）**：atomic 0.5.3, console_error_panic_hook 0.1.7
- **Apache-2.0（1）**：allo-isolate 0.1.27（包内 `LICENSE`）
- **(MIT OR Apache-2.0) AND Unicode-3.0（1）**：unicode-ident 1.0.27
- **0BSD OR MIT OR Apache-2.0（1）**：adler2 2.0.1
- **MIT OR Zlib OR Apache-2.0（1）**：miniz_oxide 0.9.1
- **Zlib OR Apache-2.0 OR MIT（1）**：bytemuck 1.25.2

### Flutter/Dart 依赖（55）

- **BSD-3-Clause（35）**：args 2.7.0, async 2.13.1, boolean_selector 2.1.2, characters 1.4.1, collection 1.19.1, crypto 3.0.8, cupertino_ui 1.1.8, file 7.0.1, fixnum 1.1.1, flutter_lints 6.0.0, go_router 18.2.1, intl 0.20.3, leak_tracker 11.0.2, leak_tracker_flutter_testing 3.0.10, leak_tracker_testing 3.0.2, lints 6.1.0, listen 1.0.1, logging 1.3.0, matcher 0.12.20, material_ui 1.14.0, meta 1.19.0, path 1.9.1, platform 3.2.0, plugin_platform_interface 2.1.8, process 5.0.6, source_span 1.10.2, stack_trace 1.12.2, stream_channel 2.1.4, string_scanner 1.4.1, sync_http 0.3.2, term_glyph 1.2.2, test_api 0.7.14, vector_math 2.4.4, vm_service 15.4.0, web 1.1.2
- **BSD-3-Clause（Flutter SDK，8）**：flutter 0.0.0, flutter_driver 0.0.0, flutter_localizations 0.0.0, flutter_test 0.0.0, flutter_web_plugins 0.0.0, fuchsia_remote_debug_protocol 0.0.0, integration_test 0.0.0, sky_engine 0.0.0
- **MIT（7）**：build_cli_annotations 2.1.1, flutter_riverpod 3.5.0, flutter_rust_bridge 2.13.0, lucide_icons_flutter 4.0.5, riverpod 3.5.0, state_notifier 1.0.0, uuid 4.7.0
- **Apache-2.0（4）**：clock 1.1.3, fake_async 1.3.3, material_color_utilities 0.13.0, webdriver 3.2.0
- **Apache-2.0（workspace，1）**：polyroute_ffi 0.0.1

## 复核方式

- Rust：`cargo metadata --manifest-path rust/Cargo.toml --format-version 1 --locked`，检查每个外部包的 `license`、`license_file` 与 `manifest_path`；本次额外人工核对 `allo-isolate` 的 `LICENSE`。
- Flutter/Dart：读取 `app/pubspec.lock`，在 Pub 缓存/Flutter SDK 对应包目录检查 `LICENSE`/`COPYING` 文件；Flutter SDK 包统一按 SDK 根 `LICENSE`（BSD-3-Clause）记录。
- Node：读取 `package-lock.json` 中每个包的 `license` 字段（dev-only）。
- 后续新增或升级依赖时，应同步更新本记录；若引入 GPL/AGPL/SSPL 等 copyleft 或无法识别许可证的依赖，先停止合入并补充 ADR 决策。
