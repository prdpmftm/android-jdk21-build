<h1 align='center'>OpenJDK 21 for Android arm64-v8a</h1>

<p align='center'>Android arm64-v8a 完整 OpenJDK 21 自动交叉编译 · 适配 Fold Craft Launcher（FCL）</p>

<p align='center'>
  <a href='https://github.com/prdpmftm/android-jdk21-build/releases'><img src='https://img.shields.io/github/v/release/prdpmftm/android-jdk21-build?label=Latest%20Release&style=flat-square' alt='Latest Release'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build/releases'><img src='https://img.shields.io/github/downloads/prdpmftm/android-jdk21-build/total?label=Total%20Downloads&style=flat-square' alt='Total Downloads'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build/actions/workflows/build-jdk21-android.yml'><img src='https://img.shields.io/github/actions/workflow/status/prdpmftm/android-jdk21-build/build-jdk21-android.yml?branch=main&label=Actions&style=flat-square' alt='Actions Build Status'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build'><img src='https://img.shields.io/badge/Platform-Android%20API%2028%2B%20arm64--v8a-3DDC84?style=flat-square&logo=android&logoColor=white' alt='Platform: Android API 28+ arm64-v8a'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build'><img src='https://img.shields.io/badge/License-GPLv2%20with%20Classpath%20Exception-blue?style=flat-square' alt='License: GPLv2 with Classpath Exception'></a>
</p>

基于 [openjdk/jdk21u](https://github.com/openjdk/jdk21u)（默认标签 `jdk-21.0.13-ga`）交叉编译的 Android arm64-v8a 完整 JDK 镜像，适用于 Fold Craft Launcher（FCL）等 Android Java 启动器。

> [!TIP]
> **快速导入 FCL：** 在 [Releases](https://github.com/prdpmftm/android-jdk21-build/releases) 下载 `jdk21-android-arm64-release.tar.xz`，**无需解压**，在 FCL 的 Java 版本管理里直接选择该文件导入即可。不要把 `-symbols.tar.gz` 当作主包。

> [!NOTE]
> 本构建使用 `--enable-headless-only=yes`（Caciocavallo headless，不依赖 X11），并去掉了 X11 原生库依赖。JDK 模块集合完整保留；为适配 Android，依赖桌面 ALSA 的 `libjsound.so` 未包含，OpenAL 也不由本 JDK 项目构建（需要 OpenAL 的组件/Mod 请自行提供）。

## 快速下载与导入 FCL

1. 打开 Releases 页面：<https://github.com/prdpmftm/android-jdk21-build/releases>。
2. 下载 **`jdk21-android-arm64-release.tar.xz`**（运行时主包）。
3. 在 FCL 中选择导入 Java，**直接选中该 `.tar.xz` 文件**，不要解压。
4. 可选：下载 `SHA256SUMS.txt` 校验文件；`jdk21-android-arm64-release-symbols.tar.gz` 仅供调试，普通运行不需要。

## 构建规格

| 项目 | 当前配置 |
| --- | --- |
| OpenJDK | 21（jdk21u，默认标签 `jdk-21.0.13-ga`） |
| 目标平台 | Android arm64-v8a（`aarch64-linux-android`），API 28+（构建目标 API 28） |
| 工具链 | Android NDK r26d / Clang 17 |
| JVM | HotSpot server VM |
| 构建级别 | 默认 `release`（工作流可选 `fastdebug`），headless-only |
| 运行时主包 | `jdk21-android-arm64-release.tar.xz` |
| 其它产物 | `jdk21-android-arm64-release-symbols.tar.gz`、`SHA256SUMS.txt` |
| 归档结构 | 扁平 `.tar.xz`，根目录直接是 `bin/`、`lib/`、`release` |

## 已实测设备

| 设备 | 芯片 | 验证环境 | 结果 |
| --- | --- | --- | --- |
| OPPO Find X9 | 联发科天玑 MT6993 | Android SDK 37 / FCL 1.3.5.5 / Minecraft 1.21.1 + NeoForge + 81 个 Mod | 所有 `.so` dlopen 通过，JVM 正常启动 |
| 一加 Ace 3V | 高通骁龙 SM7675 | 同上 | 同上 |

## 当前已验证的构建特性

- **NDK r26d / Clang 17 / API 28**，面向 `aarch64-linux-android`。
- **server VM、release 构建**（默认配置）。
- **`--enable-headless-only=yes`**，适配 FCL 使用的 Caciocavallo headless 运行方式，不依赖真实 X11。
- **Android bionic 兼容修复**：AArch64 TLS helper / `Thread::_thr_current`、`__xpg_strerror_r`、`os_linux.cpp` 的 glibc 检查等。
- **`libfontmanager.so` 显式链接 `-lawt_headless`**；JDK 原生库依赖通过自身 DT_NEEDED 解析。
- **内置 DejaVu 字体与 `fontconfig.properties`**（同时提供 `fontconfig.Linux.properties`），避免 `Fontconfig head is null`。
- **全量 Android API 28 ELF 闭环校验**：检查所有 JDK `.so` 的 DT_NEEDED 与强未定义符号。
- **扁平 `.tar.xz` 结构**：根目录直接是 `bin/`、`lib/`、`release` 等，可直接导入 FCL。
- **JDK 模块集合完整保留**，不裁剪模块。

<details>
<summary>Android bionic 补丁与 ELF 闭环校验技术细节</summary>

- **AArch64 TLS helper**：`JavaThread::aarch64_get_thread_helper()` 在 Android 下改为直接返回 `Thread::current()`，并在 Android 上排除 `threadLS_linux_aarch64.S`，避免 `Thread::_thr_current` 的 TLS 符号问题。
- **`__xpg_strerror_r`**：`libjava/jni_util_md.c` 在 Android 下跳过 glibc 的 `__xpg_strerror_r` 包装，直接调用 bionic `strerror_r`，并按 bionic 的 `char*` 返回类型处理。
- **`os_linux.cpp` 与 API 28**：用 `#if defined(__ANDROID__)` 保护 glibc/libpthread 版本探测并设置 `bionic` 版本字符串；目标 API 设为 28，以提供 `posix_spawn` 等符号。
- **AWT / fontmanager**：headless 配置下 `libfontmanager.so` 显式链接 `-lawt_headless`，`libjawt.so` 使用 headless 路径；不再构建依赖 X11 的 `libawt_xawt.so` / `libsplashscreen.so`。
- **字体**：打包 `lib/fonts/` 下的 DejaVu TTF 与便携式 `lib/fontconfig.properties`（另有 `fontconfig.Linux.properties`），并移除冲突的旧 fontconfig 文件。
- **其他 bionic 兼容补丁**：`elfFile.hpp` / `elfmacros.h` 的 `ELF_ST_TYPE` 保护、`libsaproc` 的 `prstatus_t` / `strerror_r` 处理、`net_util_md.h` 补充 `netinet/in.h` 等。
- **ELF 闭环校验**：构建结束后用 NDK `llvm-readelf -d` 与 `llvm-nm -D` 遍历 `images/jdk/lib/**/*.so`；每个 DT_NEEDED 必须能在 JDK `lib/`（含 `lib/server/`）或 NDK API 28 系统库目录中找到，每个强未定义符号必须存在于该 `.so` 的递归 DT_NEEDED 依赖链导出符号中；非 ELF 的 NDK linker script 会被跳过。校验还会拦截常见 glibc 专有符号和 `libjvm.so` 未定义的 `_Z*` 符号，任何缺失都会让构建失败。

</details>

## 手动触发构建

在 GitHub Actions 页面打开 **Build OpenJDK 21 for Android arm64** 工作流，点击 **Run workflow**，可按需设置：

- `jdk_tag`：OpenJDK 21 标签，默认 `jdk-21.0.13-ga`
- `debug_level`：`release` 或 `fastdebug`

构建完成后，运行时包与符号包会上传到 Actions Artifacts，并自动发布到 GitHub Releases（含 `SHA256SUMS.txt`）。

## 许可

OpenJDK 使用 **GPLv2 with Classpath Exception**（`GPL-2.0-only WITH Classpath-exception-2.0`）。详见 [OpenJDK 许可说明](https://openjdk.org/legal/gplv2+ce.html)。
