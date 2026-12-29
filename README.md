<h1 align='center'>OpenJDK 21 for Android arm64-v8a</h1>

<p align='center'>Android arm64-v8a OpenJDK 21 · 可直接导入 FCL 的运行时</p>

<p align='center'>
  <a href='https://github.com/prdpmftm/android-jdk21-build/releases'><img src='https://img.shields.io/github/v/release/prdpmftm/android-jdk21-build?label=Latest%20Release&style=flat-square' alt='Latest Release'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build/releases'><img src='https://img.shields.io/github/downloads/prdpmftm/android-jdk21-build/total?label=Total%20Downloads&style=flat-square' alt='Total Downloads'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build/actions/workflows/build-jdk21-android.yml'><img src='https://img.shields.io/github/actions/workflow/status/prdpmftm/android-jdk21-build/build-jdk21-android.yml?branch=main&label=Actions&style=flat-square' alt='Actions Build Status'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build'><img src='https://img.shields.io/badge/Platform-Android%20API%2028%2B%20arm64--v8a-3DDC84?style=flat-square&logo=android&logoColor=white' alt='Platform: Android API 28+ arm64-v8a'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build'><img src='https://img.shields.io/badge/License-GPLv2%20with%20Classpath%20Exception-blue?style=flat-square' alt='License: GPLv2 with Classpath Exception'></a>
</p>

基于 [openjdk/jdk21u](https://github.com/openjdk/jdk21u)（默认标签 `jdk-21.0.13.1-ga`）构建的 Android arm64-v8a OpenJDK 21，适用于 Fold Craft Launcher（FCL）等 Android Java 启动器，提供 FCL 专用精简 JRE 与完整 JDK 两种产物。

> [!TIP]
> **FCL 用户请直接下载 [`jre21-android-arm64-release.tar.xz`](https://github.com/prdpmftm/android-jdk21-build/releases)**。下载后**无需解压**，在 FCL 的 Java 版本管理里直接选择该文件导入即可。

> [!NOTE]
> 本构建采用 headless-only（Caciocavallo）模式，不依赖 X11；未包含桌面 ALSA 的 `libjsound.so`，OpenAL 也不由本 JDK 项目构建（需要 OpenAL 的组件/Mod 请自行提供）。

## 下载

从 [Releases](https://github.com/prdpmftm/android-jdk21-build/releases) 下载：

| 文件 | 用途 |
| --- | --- |
| **`jre21-android-arm64-release.tar.xz`** | **FCL 通用推荐（`compat` 档）**：精简 JRE，无需解压，直接导入 FCL |
| **`jre21-android-arm64-perf-release.tar.xz`** | **FCL 现代中高端/旗舰推荐（`perf` 档）**：启用底层编译优化的精简 JRE，无需解压直接导入 |
| `jdk21-android-arm64[-perf]-release.tar.xz` | 完整 JDK，适合开发、调试或需要完整工具链的场景 |
| `jdk21-android-arm64[-perf]-release-symbols.tar.gz` | 外部调试符号包，普通运行不需要 |
| `SHA256SUMS.txt` | 以上压缩包的 SHA-256 校验值 |

### 构建档位说明（`compat` vs `perf`）

- **`compat`（默认通用档，文件名不含 `-perf`）**：面向全部 Android API 28+ arm64-v8a 设备，兼容性最佳；不确定设备架构时请直接选此档。
- **`perf`（高性能优化档，文件名含 `-perf`）**：面向现代中高端与旗舰 SoC 启用底层编译优化，并已内置 `SymbolTableSize=131072` 与 `ClassUnloadingWithConcurrentMark=false` 默认值（仍可通过 `-XX:` 覆盖）；FCL 只需填写 `-Xms2048m -Xmx4096m` 即可（不要加 `-XX:MaxGCPauseMillis=20`）。**适用范围**：
  - 联发科天玑 9300 / 9400 / 9500 / 9600 系列
  - 高通骁龙 8 Gen 2 及以上（含骁龙 8 至尊版 / 8 Elite Gen 5）
  - 高通骁龙 7 Gen 1 / 7+ Gen 2 / 7 Gen 3 / 7+ Gen 3 / 7s Gen 3 / 7 Gen 4 及以上
  - **注意**：骁龙 7s Gen 2、778G 等 ARMv8.2 老架构设备**不支持 `perf` 档**，请使用 `compat` 档。

## 特性摘要

- 基于 OpenJDK 21u（默认 `jdk-21.0.13.1-ga`）与 Android NDK r27c，面向 Android arm64-v8a / API 28+。
- 内置 DejaVu 与 CJK 字体回退，采用 16KB 页对齐，版本号由构建自动生成，并通过全量 ELF 闭环校验。

**兼容性：** 已在 OPPO Find X9（天玑 MT6993）与一加 Ace 3V（骁龙 SM7675）上实测通过（FCL 1.3.5.5 + Minecraft 1.21.1 + NeoForge + 81 个 Mod）。

## 许可

OpenJDK 使用 **GPLv2 with Classpath Exception**（`GPL-2.0-only WITH Classpath-exception-2.0`）。详见 [OpenJDK 许可说明](https://openjdk.org/legal/gplv2+ce.html)。

---

构建方式、configure/fontconfig 配置、裁剪与校验等技术细节见 [BUILD_NOTES.md](BUILD_NOTES.md)。
