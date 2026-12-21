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
- 尚未在真机或模拟器上测量启动时间与安装后占用；接入 Android 模拟器/真机后补充。
- 临时工作区构建后已移除，不进入仓库。

## 复现

```sh
cd app
flutter pub get

# Android release APK
flutter build apk --release

# Windows release
flutter build windows --release
```
