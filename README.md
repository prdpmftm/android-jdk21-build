<h1 align='center'>OpenJDK 21 for Android arm64-v8a</h1>

<p align='center'>Android arm64-v8a 完整 OpenJDK 21 自动交叉编译 · 提供 FCL 推荐的精简 JRE</p>

<p align='center'>
  <a href='https://github.com/prdpmftm/android-jdk21-build/releases'><img src='https://img.shields.io/github/v/release/prdpmftm/android-jdk21-build?label=Latest%20Release&style=flat-square' alt='Latest Release'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build/releases'><img src='https://img.shields.io/github/downloads/prdpmftm/android-jdk21-build/total?label=Total%20Downloads&style=flat-square' alt='Total Downloads'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build/actions/workflows/build-jdk21-android.yml'><img src='https://img.shields.io/github/actions/workflow/status/prdpmftm/android-jdk21-build/build-jdk21-android.yml?branch=main&label=Actions&style=flat-square' alt='Actions Build Status'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build'><img src='https://img.shields.io/badge/Platform-Android%20API%2028%2B%20arm64--v8a-3DDC84?style=flat-square&logo=android&logoColor=white' alt='Platform: Android API 28+ arm64-v8a'></a>
  <a href='https://github.com/prdpmftm/android-jdk21-build'><img src='https://img.shields.io/badge/License-GPLv2%20with%20Classpath%20Exception-blue?style=flat-square' alt='License: GPLv2 with Classpath Exception'></a>
</p>

基于 [openjdk/jdk21u](https://github.com/openjdk/jdk21u)（默认标签 `jdk-21.0.13.1-ga`）交叉编译的 Android arm64-v8a OpenJDK 21，适用于 Fold Craft Launcher（FCL）等 Android Java 启动器。提供完整 JDK 与 FCL 专用精简 JRE 两种产物。

> [!TIP]
> **FCL 推荐下载 `jre21-android-arm64-release.tar.xz`**：在 [Releases](https://github.com/prdpmftm/android-jdk21-build/releases) 下载后**无需解压**，在 FCL 的 Java 版本管理里直接选择该文件导入即可。需要完整 JDK 开发工具时再下载 `jdk21-android-arm64-release.tar.xz`；不要把 `-symbols.tar.gz` 当作运行时包。

> [!NOTE]
> 本构建使用 `--enable-headless-only=yes`（Caciocavallo headless，不依赖 X11），并去掉 X11 原生库依赖。JDK 模块集合完整保留；为适配 Android，依赖桌面 ALSA 的 `libjsound.so` 未包含，OpenAL 也不由本 JDK 项目构建（需要 OpenAL 的组件/Mod 请自行提供）。

## 快速下载与导入 FCL

1. 打开 Releases 页面：<https://github.com/prdpmftm/android-jdk21-build/releases>。
2. 下载 **`jre21-android-arm64-release.tar.xz`**（FCL 推荐的精简 JRE）；需要完整 JDK 时下载 `jdk21-android-arm64-release.tar.xz`。
3. 在 FCL 中选择导入 Java，**直接选中该 `.tar.xz` 文件**，不要解压。
4. 可选：下载 `SHA256SUMS.txt` 校验文件；`jdk21-android-arm64-release-symbols.tar.gz` 仅供调试，普通运行不需要。

## 构建规格

| 项目 | 当前配置 |
| --- | --- |
| OpenJDK | 21（jdk21u，默认标签 `jdk-21.0.13.1-ga`） |
| 目标平台 | Android arm64-v8a（`aarch64-linux-android`），API 28+（构建目标 API 28） |
| 工具链 | Android NDK r27c / Clang 18（LLD 18） |
| JVM | HotSpot server VM；保留 C2 JIT 与 ZGC（含 Generational ZGC 支持） |
| 编译优化 | 默认 `release`、headless-only；恢复 OpenJDK 原生 `-O3`，不再强制追加 `-O2` |
| 内存页对齐 | `-Wl,-z,max-page-size=16384`；全量校验 LOAD `p_align >= 0x4000` |
| ELF 净化 | 使用 termux-elf-cleaner + patchelf 移除 DT_RPATH / DT_RUNPATH |
| 产物包 | `jre21-android-arm64-release.tar.xz`（FCL 推荐）、`jdk21-android-arm64-release.tar.xz`（完整 JDK）、`jdk21-android-arm64-release-symbols.tar.gz`、`SHA256SUMS.txt` |
| 归档结构 | 扁平 `.tar.xz`，根目录直接是 `bin/`、`lib/`、`release` 等，可直接导入 FCL |

## 已实测环境

| 设备 | 芯片 | 验证环境 | 结果 |
| --- | --- | --- | --- |
| OPPO Find X9 | 联发科天玑 MT6993 | Android SDK 37 / FCL 1.3.5.5 / Minecraft 1.21.1 + NeoForge + 81 个 Mod | 所有 `.so` dlopen 通过，JVM 正常启动 |
| 一加 Ace 3V | 高通骁龙 SM7675 | 同上 | 同上 |

## 当前构建特性

- **源码底座**：OpenJDK 21u，默认标签 `jdk-21.0.13.1-ga`；版本号使用 `GITHUB_RUN_NUMBER` 作为 build 字段。
- **工具链**：Android NDK r27c / Clang 18 / LLD 18，目标 API 28。
- **性能优化**：从 extra C/C++ flags 移除 `-O2`，恢复 OpenJDK/HotSpot 原生 `-O3`；未加入设备特定 `-mcpu` 或高风险 ThinLTO。
- **16KB 内存页适配**：extra ldflags 加入 `-Wl,-z,max-page-size=16384`；ELF 校验全量检查所有 JDK `.so` 的 LOAD 段 `p_align >= 0x4000`。
- **ELF 净化**：打包前使用 termux-elf-cleaner（API 28）与 patchelf 清理 DT_RPATH / DT_RUNPATH，并断言无残留，消除 Android linker 的 unused DT entry 警告。
- **ZGC / C2**：configure 默认编入 server VM 的 C2 与 ZGC（含 Generational ZGC 支持），构建时读取 `spec.gmk` 确认未被禁用。
- **Headless**：`--enable-headless-only=yes`，适配 FCL 的 Caciocavallo headless 运行方式，不依赖真实 X11。
- **bionic 修复**：AArch64 TLS helper、`__xpg_strerror_r`、`os_linux.cpp`、libnet、libsaproc 等兼容补丁保留；`libfontmanager.so` 显式链接 `-lawt_headless`。
- **字体**：内置 DejaVu 字体作为必选保底，并添加 `/system/fonts/NotoSansCJK-Regular.ttc` 作为 CJK 回退；避免 `Fontconfig head is null`。
- **闭环校验**：全量 Android API 28 ELF 闭环校验，检查 DT_NEEDED、强未定义符号、RPATH/RUNPATH 与 16KB LOAD 对齐。
- **双包交付**：完整 JDK 包保留全部开发内容；FCL 精简 JRE 移除 `jmods/`、`demo/`、`man/`、`include/`、`lib/src.zip`、`lib/ct.sym` 及非运行时 bin 工具，保留 `bin/java`、`bin/keytool`、完整 `lib/`、`conf/`、`release`。
- **归档结构**：扁平 `.tar.xz`；共享库依赖通过自身 DT_NEEDED 解析。

<details>
<summary>Android bionic 补丁、16KB 页对齐与 ELF 闭环校验技术细节</summary>

### 性能与内存页

- 移除 extra C/C++ flags 中的 `-O2`，让 OpenJDK release 配置使用原生 `-O3`；未添加任何机型专用 `-mcpu`。
- 所有 JDK 原生共享库的链接都继承 `--with-extra-ldflags`，其中新增 `-Wl,-z,max-page-size=16384`，LOAD 段对齐为 16KB。
- Python 校验调用 NDK `llvm-readelf -l` 逐个解析 JDK `.so` 的 LOAD 段，若 `p_align < 0x4000` 或没有 LOAD 段则构建失败。

### ELF 净化与闭环校验

- 清理阶段先运行 `patchelf --remove-rpath`，再运行 `termux-elf-cleaner --api-level 28 --quiet`；API 28 下 termux-elf-cleaner 会保留受支持的 DT_RUNPATH，因此 patchelf 先保证 DT_RPATH 与 DT_RUNPATH 都被移除。
- Python 校验使用 NDK `llvm-readelf -d` 遍历所有 JDK `.so`，断言不存在 DT_RPATH / DT_RUNPATH。
- 使用 NDK `llvm-readelf -d` 与 `llvm-nm -D` 遍历 `images/jdk/lib/**/*.so`；每个 DT_NEEDED 必须能在 JDK `lib/`（含 `lib/server/`）或 NDK API 28 系统库目录中找到，每个强未定义符号必须存在于该 `.so` 的递归 DT_NEEDED 依赖链导出符号中；非 ELF 的 NDK linker script 会被跳过。
- 校验还会拦截常见 glibc 专有符号和 `libjvm.so` 未定义的 `_Z*` 符号，并检查所有关键 JDK 库存在；任何缺失都会让构建失败。

### Android bionic 补丁

- **AArch64 TLS helper**：`JavaThread::aarch64_get_thread_helper()` 在 Android 下改为直接返回 `Thread::current()`，并在 Android 上排除 `threadLS_linux_aarch64.S`，避免 `Thread::_thr_current` 的 TLS 符号问题。
- **`__xpg_strerror_r`**：`libjava/jni_util_md.c` 在 Android 下跳过 glibc 的 `__xpg_strerror_r` 包装，直接调用 bionic `strerror_r`，并按 bionic 的 `char*` 返回类型处理。
- **`os_linux.cpp` 与 API 28**：用 `#if defined(__ANDROID__)` 保护 glibc/libpthread 版本探测并设置 `bionic` 版本字符串；目标 API 设为 28，以提供 `posix_spawn` 等符号。
- **AWT / fontmanager**：headless 配置下 `libfontmanager.so` 显式链接 `-lawt_headless`，`libjawt.so` 使用 headless 路径；不再构建依赖 X11 的 `libawt_xawt.so` / `libsplashscreen.so`。
- **其他 bionic 兼容补丁**：`elfFile.hpp` / `elfmacros.h` 的 `ELF_ST_TYPE` 保护、`libsaproc` 的 `prstatus_t` / `strerror_r` 处理、`net_util_md.h` 补充 `netinet/in.h` 等。
- **字体**：打包 `lib/fonts/` 下的 DejaVu TTF 与便携式 `lib/fontconfig.properties`（另有 `fontconfig.Linux.properties`），并移除冲突的旧 fontconfig 文件；`sequence.fallback` 追加 `chinese-iso10646`，指向设备常见的 Noto Sans CJK 字体。

### 版本与双包

- configure 使用 `--with-version-date`、`--with-version-pre=""`、`--with-version-opt="android-${BUILD_TAG}"` 和 `--with-version-build="${GITHUB_RUN_NUMBER:-1}"`，消除版本号中的 `+-`。
- FCL 精简 JRE 基于同一份通过打包前校验的镜像复制后裁剪，不在其中重新编译或替换任何库；随后对扁平归档执行 `tar -tJf` 检查，验证必需文件和禁止条目。

</details>

## 手动触发构建

在 GitHub Actions 页面打开 **Build OpenJDK 21 for Android arm64** 工作流，点击 **Run workflow**，可按需设置：

- `jdk_tag`：OpenJDK 21 标签，默认 `jdk-21.0.13.1-ga`
- `debug_level`：`release` 或 `fastdebug`

构建完成后，完整 JDK、FCL 精简 JRE、符号包会上传到 Actions Artifacts，并自动发布到 GitHub Releases（附 `SHA256SUMS.txt`）。

## 许可

OpenJDK 使用 **GPLv2 with Classpath Exception**（`GPL-2.0-only WITH Classpath-exception-2.0`）。详见 [OpenJDK 许可说明](https://openjdk.org/legal/gplv2+ce.html)。
