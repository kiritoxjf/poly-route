# M1 构建记录

本文件记录 M1 骨架（提交 `0e548d7`）的本地构建耗时与产物大小，对应 ADR 0001 中“M1 起测量构建时间与包体”的要求。
测量在干净工作区进行（`git worktree add --detach <path> 0e548d7`），避免其他未提交改动混入。

## 环境

| 项目 | 值 |
| --- | --- |
| 操作系统 | Windows（x64 主机） |
| CPU / 内存 | Intel Core i5-14400 / 31.7 GB |
| Flutter | 3.50.3 stable（framework `493b58a7f9`，engine `9512202666`） |
| Dart | 3.14.3 |
| Rust / Cargo | 1.100.1 |
| JDK | 17.0.16 LTS |
| Android SDK | `D:\Develop\Android\Sdk`，镜像 `android-36;google_apis_playstore;x86_64` |
| 测量时间 | 2026-12-21 |

## 结果（release 构建）

| 平台 | 命令 | 构建耗时 | 产物 | 大小 |
| --- | --- | --- | --- | --- |
| Android | `flutter build apk --release` | 179.1 s（Gradle `assembleRelease`，含 Rust 交叉编译 armv7 / aarch64 / x86_64） | `app/build/app/outputs/flutter-apk/app-release.apk` | 51.33 MiB（53,826,816 字节） |
| Windows | `flutter build windows --release` | 89.2 s（全新工作区首次构建；同一工作区二次构建约 51 s） | `app/build/windows/x64/runner/Release/` | 29.26 MiB（30,684,354 字节，22 个文件） |

说明：

- Android 为通用 APK（armv7 + aarch64 + x86_64 三 ABI）；按 ABI 拆分（`--split-per-abi`）或 App Bundle 分发可进一步减小单设备下载体积。
- Windows 产物目录中占比较大的文件：`flutter_windows.dll` 20.35 MiB、`data/app.so` 6.22 MiB、字体 `InterVariable.ttf` 0.84 MiB + `JetBrainsMonoVariable.ttf` 0.29 MiB、`data/icudtl.dat` 0.82 MiB、`polyroute_ffi.dll` 0.49 MiB、`polyroute.exe` 0.09 MiB。
- Android release 当前使用 debug 签名（`app/android` 中的 TODO），仅用于 M1 本地验证；正式分发前需配置 release 签名，包体数值可能随签名与混淆配置略有变化。
- Android 运行验证在 API 36 x86_64 模拟器完成，结果见下节；尚未在实体真机上测量。
- 临时工作区构建后已移除，不进入仓库。

## Android 模拟器运行验证

| 项目 | 结果 |
| --- | --- |
| 环境 | `polyroute_api36` AVD（`system-images;android-36;google_apis_playstore;x86_64`，`emulator-5554`，1080×2400，系统语言英文） |
| 安装包 | `app-release.apk`（53,826,816 字节），`adb install -r` 成功；`versionName=0.1.0` |
| 冷启动耗时 | `am start -W`（force-stop 后）：`TotalTime 1024 ms`，`WaitTime 1042 ms` |
| 运行内存 | 启动后 `dumpsys meminfo`：`TOTAL PSS 82,257 KB`（约 80.3 MiB），`TOTAL RSS 157,780 KB`（约 154.1 MiB） |
| 对照（debug APK） | 同一模拟器：冷启动 `TotalTime 3832 ms`，`TOTAL PSS 320,506 KB`（约 313.0 MiB）；仅作 debug 开销参考 |

验证路径：

- 首次启动直接进入 Chat 空状态；底部 5 个 tab（Chat / Routing / Providers / Usage / Settings）标签完整显示，选中项语义为 `selected=true`；逐个切换后各页面标题与空状态正确。
- Settings → Core diagnostics：`Core handshake` 显示 Contract `1.0.0`、Core `0.1.0`、Schema `0`、Capabilities `dev.echo`；`Streaming echo` 显示 `Ready`。
- 流式回显：输入 `hello polyroute` 返回 `5 chunks` 与 `Stream complete`；输入 62 字符文本返回 `21 chunks` 与 `Stream complete`。
- 生命周期：切到后台再切回前台后页面状态保留，无崩溃。
- Settings → About 显示版本 `0.1.0`、`Apache License 2.0` 与字体声明；进入 Open-source licenses 成功打开 Flutter `LicensePage` 与许可证列表。
- `logcat` 未出现应用 `FATAL EXCEPTION`、`E/flutter`、`Unhandled Exception` 或 FRB content hash 错误。

说明：release 构建仍使用 debug 签名（见上节），仅用于模拟器验收；模拟器为 x86_64 虚拟化环境，冷启动与内存数值不代表实体机表现。

## Windows 运行验证

| 项目 | 结果 |
| --- | --- |
| 环境 | Windows x64 主机（`10.0.26300.10251`），Intel Core i5-14400 / 31.7 GB，系统语言简体中文 |
| 构建 | `flutter build windows --release` 成功；产物为 `app/build/windows/x64/runner/Release/polyroute.exe` |
| Release 冒烟 | 启动成功并进入“对话”空状态，窗口约 1280×760；最小化后恢复仍存活，页面状态保留 |
| 等价路径测试 | `flutter test integration_test/windows_m1_smoke_test.dart -d windows`：真实 Windows 桌面应用 + 真实 `RustLib`/Rust Core，1 个用例通过 |
| 界面语言 | 系统语言为简体中文时显示中文界面；集成测试固定 `en` locale 校验英文文案与 Semantics 导航标签 |

验证路径：

- 首次启动直接进入 Chat 空状态；宽屏宽度下显示 Navigation Rail，5 个入口（Chat / Routing / Providers / Usage / Settings）标签完整显示；逐个切换后 Routing、Providers、Usage、Settings 的空状态与标题正确。
- Settings → Core diagnostics：`Core handshake` 显示 Contract `1.0.0`、Core `0.1.0`、Schema `0`、Capabilities `dev.echo`；`Streaming echo` 显示 `Ready`。
- 流式回显：输入 `hello polyroute windows` 返回 `8 chunks` 与 `Stream complete`，输出包含完整输入文本。
- 生命周期：集成测试触发 `paused` → `resumed` 生命周期转发且无异常；release 进程最小化/恢复后保持存活、页面状态保留。
- Settings → About 显示版本 `0.1.0`、`Apache License 2.0` 与字体声明；进入 Open-source licenses 成功打开 Flutter `LicensePage`。
- 集成测试结束时 `tester.takeException()` 为空；release 启动与最小化/恢复过程中进程保持存活，无崩溃。

说明：等价路径由真实 Windows 桌面应用的集成测试驱动（debug 构建 + 真实 Rust Core/FRB），release 可执行文件另行验证启动、界面显示与最小化/恢复；Windows 下未使用实体触摸或移动端后台限制场景，相关覆盖仍以 Android 模拟器/真机为准。

## 复现

```sh
cd app
flutter pub get

# Android release APK
flutter build apk --release

# Windows release
flutter build windows --release

# Windows M1 smoke test (real Windows app + real Rust Core)
flutter test integration_test/windows_m1_smoke_test.dart -d windows
```
