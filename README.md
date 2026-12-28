# OpenJDK 21 for Android arm64-v8a

面向 Android arm64-v8a 的 OpenJDK 21 构建，基于 [openjdk/jdk21u](https://github.com/openjdk/jdk21u)（默认标签 `jdk-21.0.13-ga`）交叉编译，适用于 Fold Craft Launcher（FCL）等 Android Java 启动器。

## 快速下载与导入 FCL

1. 打开 Releases 页面：<https://github.com/prdpmftm/android-jdk21-build/releases>。
2. 下载 **`jdk21-android-arm64-release.tar.xz`**。
3. **无需解压**：在 FCL 的 Java 版本管理中选择导入，直接选中该 `.tar.xz` 文件即可。
4. `jdk21-android-arm64-release-symbols.tar.gz` 是调试符号包，`SHA256SUMS.txt` 是校验文件，普通运行不需要下载。

> 请直接下载裸 `.tar.xz` 主包，不要把 `-symbols.tar.gz` 当作运行时包。

## 当前已验证的构建特性与 Android bionic 修复

- Android arm64-v8a（`aarch64-linux-android`），API 28；**server VM，release 构建**。
- 工具链：Android NDK **r26d**、Clang 17。
- `--enable-headless-only=yes`，适配 FCL 使用的 Caciocavallo headless 运行方式，不依赖真实 X11。
- 修复 Android bionic 兼容问题：AArch64 TLS helper / `Thread::_thr_current`、`__xpg_strerror_r`、`os_linux.cpp` 的 glibc 检查等。
- `libfontmanager.so` 显式链接 `-lawt_headless`；JDK 原生库依赖通过自身 DT_NEEDED 解析。
- 内置 DejaVu 字体（`lib/fonts/`）和便携式 `lib/fontconfig.properties`（同时提供 `fontconfig.Linux.properties`），避免 `Fontconfig head is null`。
- 所有 JDK `.so` 通过 Android API 28 ELF 闭环校验：DT_NEEDED 均可解析，强未定义符号均存在于递归依赖链（含 NDK API 28 系统库）的导出符号中。
- 产物为扁平 `.tar.xz`，归档根目录直接是 `bin/`、`lib/`、`release` 等，可直接导入 FCL。

**说明：** JDK 模块集合完整保留（不裁剪模块）。本构建不包含依赖 X11 的 `libawt_xawt.so` / `libsplashscreen.so`，也不包含依赖 ALSA 的 `libjsound.so`；不影响 FCL/Caciocavallo 启动和 Minecraft 运行。

## 已实测环境

- OPPO Find X9（联发科天玑 MT6993）
- 一加 Ace 3V（高通骁龙 SM7675）
- Android SDK 37
- FCL 1.3.5.5 + Minecraft 1.21.1 + NeoForge + 81 个 Mod

所有 `.so` 的 dlopen 检查均已通过（0 个缺库/缺符号），JVM 正常启动并执行 Java 代码。

## 手动触发构建

在 GitHub Actions 页面打开 **Build OpenJDK 21 for Android arm64** 工作流，点击 **Run workflow**，可按需设置：

- `jdk_tag`：OpenJDK 21 标签，默认 `jdk-21.0.13-ga`
- `debug_level`：`release` 或 `fastdebug`

构建完成后，运行时包与符号包会上传到 Actions Artifacts，并自动发布到 GitHub Releases（含 `SHA256SUMS.txt`）。

## 许可

OpenJDK 使用 **GPLv2 with Classpath Exception**（`GPL-2.0-only WITH Classpath-exception-2.0`）。详见 [OpenJDK 许可说明](https://openjdk.org/legal/gplv2+ce.html)。
