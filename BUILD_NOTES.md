# 构建与开发说明

面向维护者、Fork 用户和需要自定义构建的用户。下载与安装请看 [README.md](README.md)。

## 手动触发构建

在 GitHub Actions 打开 **Build OpenJDK 21 for Android arm64**，点击 **Run workflow**：

- `jdk_tag`：OpenJDK 21 标签，默认 `jdk-21.0.13.1-ga`
- `debug_level`：`release` 或 `fastdebug`
- `profile`：`compat`（默认通用稳定档）或 `perf`（现代中高端/旗舰 SoC 高性能优化档）

工作流文件：[.github/workflows/build-jdk21-android.yml](.github/workflows/build-jdk21-android.yml)

流程：安装依赖与 termux-elf-cleaner → 安装 Boot JDK 21 → 安装 Android NDK r27c → configure/make images → 清理 ELF → 全量 ELF 闭环校验 → 打包 JDK/精简 JRE/符号包 → 上传 Artifacts → 使用内置 GITHUB_TOKEN 发布 GitHub Release。

## 构建规格

| 项目 | 当前配置 |
| --- | --- |
| OpenJDK | 21（jdk21u，默认标签 `jdk-21.0.13.1-ga`） |
| 目标平台 | Android arm64-v8a（`aarch64-linux-android`），API 28+（构建目标 API 28） |
| 工具链 | Android NDK r27c / Clang 18（LLD 18） |
| JVM | HotSpot server VM；保留 C2 JIT 与 ZGC（含 Generational ZGC 支持） |
| 编译优化 | 默认 `release`、headless-only；OpenJDK 原生 `-O3`（不额外强制 `-O2`）；支持 `compat` / `perf` 双档位 |
| 内存页对齐 | `-Wl,-z,max-page-size=16384`；全量校验 LOAD `p_align >= 0x4000` |
| ELF 净化 | termux-elf-cleaner + patchelf 移除 DT_RPATH / DT_RUNPATH |
| 产物包 | `compat` 档：`jre21-android-arm64-release.tar.xz`、`jdk21-android-arm64-release.tar.xz`、`jdk21-android-arm64-release-symbols.tar.gz`；`perf` 档在架构段后追加 `-perf`（如 `jre21-android-arm64-perf-release.tar.xz`）；均附带 `SHA256SUMS.txt` |
| 归档结构 | 扁平 `.tar.xz`，根目录直接是 `bin/`、`lib/`、`release` 等 |

## 优化档位对比（`compat` vs `perf`）

| 维度 | `compat`（默认） | `perf`（高性能优化档） |
| --- | --- | --- |
| 适用设备 | 全部 Android API 28+ arm64-v8a（含骁龙 7s Gen 2、778G 等 ARMv8.2 设备） | 天玑 9300/9400/9500/9600、骁龙 8 Gen 2 及以上（含 8 至尊版 / 8 Elite Gen 5）、骁龙 7 Gen 1 / 7+ Gen 2 / 7 Gen 3 / 7+ Gen 3 / 7s Gen 3 / 7 Gen 4 及以上 |
| zlib | `--with-zlib=bundled` | `--with-zlib=system`（链接 Android 系统 `libz.so`，ELF 闭环校验确认 `libzip.so` 依赖 `libz.so`） |
| EXTRA C/C++ flags | `-fPIC -D__linux__` | `-fPIC -D__linux__ -march=armv8.5-a+fp16 -fno-plt -fno-strict-aliasing -fno-omit-frame-pointer`（已移除 `-flto=thin` 以排查 OPPO Find X9 上 `SymbolTable::clean_dead_entries` `je_free` 崩溃；不使用 `-march=armv9-a` 或 SVE/SVE2，兼容 ARMv8.7-A 骁龙 8 至尊版 Oryon Gen 2） |
| EXTRA ldflags | `-L$ANDROID_STUBS_DIR/lib -Wl,--build-id=sha1 -Wl,--undefined-version -Wl,-z,max-page-size=16384` | 同左并追加 `-fuse-ld=lld`（显式传 `AR=llvm-ar`、`RANLIB=llvm-ranlib`、`NM=llvm-nm`；已移除 `-flto=thin`） |
| HotSpot 内置默认值 | OpenJDK 上游默认 | 补丁内置 `SymbolTableSize=131072`（`defaultSymbolTableSize`）与 `ClassUnloadingWithConcurrentMark=false`（保留 `-XX:` 命令行覆盖能力；FCL 只需填写 `-Xms2048m -Xmx4096m`，不要加 `-XX:MaxGCPauseMillis=20`） |
| 版本后缀 / 产物命名 | `android-<date>` / 无 `-perf` | `android-perf-<date>` / 文件名与 Release Tag 含 `-perf` |

## 已实测环境

| 设备 | 芯片 | 验证环境 | 结果 |
| --- | --- | --- | --- |
| OPPO Find X9 | 联发科天玑 MT6993 | Android SDK 37 / FCL 1.3.5.5 / Minecraft 1.21.1 + NeoForge + 81 个 Mod | 所有 `.so` dlopen 通过，JVM 正常启动 |
| 一加 Ace 3V | 高通骁龙 SM7675 | 同上 | 同上 |

## 当前构建特性

- **源码底座**：OpenJDK 21u，默认标签 `jdk-21.0.13.1-ga`；版本号使用 `GITHUB_RUN_NUMBER` 作为 build 字段。
- **工具链**：Android NDK r27c / Clang 18 / LLD 18，目标 API 28。
- **性能优化**：从 extra C/C++ flags 移除 `-O2`，恢复 OpenJDK/HotSpot 原生 `-O3`；`compat` 档保持通用兼容，`perf` 档按需启用 `--with-zlib=system`、`-march=armv8.5-a+fp16`、`-fno-plt`、`-fno-strict-aliasing`、`-fno-omit-frame-pointer` 与 `-fuse-ld=lld`（为解决 `SymbolTable::clean_dead_entries` `je_free` 崩溃排查已移除 `-flto=thin`），并在 HotSpot 源码中内置 `SymbolTableSize=131072` 与 `ClassUnloadingWithConcurrentMark=false` 默认值（仍支持 `-XX:` 覆盖；FCL 只需填写 `-Xms2048m -Xmx4096m`，不要加 `-XX:MaxGCPauseMillis=20`）。
- **16KB 内存页适配**：extra ldflags 加入 `-Wl,-z,max-page-size=16384`；ELF 校验全量检查所有 JDK `.so` 的 LOAD 段 `p_align >= 0x4000`。
- **ELF 净化**：打包前使用 termux-elf-cleaner（API 28）与 patchelf 清理 DT_RPATH / DT_RUNPATH，并断言无残留。
- **ZGC / C2**：configure 默认编入 server VM 的 C2 与 ZGC（含 Generational ZGC 支持），构建时读取 `spec.gmk` 确认未被禁用。
- **Headless**：`--enable-headless-only=yes`，适配 FCL 的 Caciocavallo headless 运行方式，不依赖真实 X11。
- **bionic 修复**：AArch64 TLS helper、`__xpg_strerror_r`、`os_linux.cpp`、libnet、libsaproc 等兼容补丁保留；`libfontmanager.so` 显式链接 `-lawt_headless`。
- **字体**：内置 DejaVu 字体作为必选保底，并添加 `/system/fonts/NotoSansCJK-Regular.ttc` 作为 CJK 回退；避免 `Fontconfig head is null`。
- **闭环校验**：全量 Android API 28 ELF 闭环校验，检查 DT_NEEDED、强未定义符号、RPATH/RUNPATH 与 16KB LOAD 对齐；`perf` 档额外验证 NDK API 28 `libz.so` 存在且被 `libzip.so` 链接。
- **双包交付**：完整 JDK 包保留全部开发内容；FCL 精简 JRE 移除了非运行时文件，详见下文。
- **归档结构**：扁平 `.tar.xz`；共享库依赖通过自身 DT_NEEDED 解析。

## configure 关键参数

默认（`compat`）`EXTRA_CFLAGS`/`EXTRA_CXXFLAGS="-fPIC -D__linux__"`、`ZLIB_MODE="bundled"`；`perf` 档追加 `-march=armv8.5-a+fp16 -fno-plt -fno-strict-aliasing -fno-omit-frame-pointer`、ldflags 追加 `-fuse-ld=lld`（不含 `-flto=thin`）且 `ZLIB_MODE="system"`。关键参数如下（完整参数见 [scripts/build-jdk21-android.sh](scripts/build-jdk21-android.sh)）：

```bash
bash configure \
  --with-conf-name="$CONF_NAME" \
  --openjdk-target="$TARGET" \
  --with-toolchain-type=clang \
  --with-sysroot="$SYSROOT" \
  --with-boot-jdk="$JAVA_HOME" \
  --with-version-date="$BUILD_DATE" \
  --with-version-pre="" \
  --with-version-opt="$VERSION_OPT" \
  --with-version-build="${GITHUB_RUN_NUMBER:-1}" \
  --with-build-jdk="$JAVA_HOME" \
  --with-jvm-variants=server \
  --with-debug-level="$DEBUG_LEVEL" \
  --with-native-debug-symbols=external \
  --with-freetype=bundled \
  --with-libjpeg=bundled \
  --with-giflib=bundled \
  --with-libpng=bundled \
  --with-lcms=bundled \
  --with-zlib="$ZLIB_MODE" \
  --with-alsa-include="$DEP_INC" \
  --with-cups-include="$DEP_INC" \
  --with-fontconfig-include="$DEP_INC" \
  --x-includes="$DEP_INC" \
  --x-libraries="$SYSROOT/usr/lib" \
  --with-extra-cflags="$EXTRA_CFLAGS" \
  --with-extra-cxxflags="$EXTRA_CXXFLAGS" \
  --with-extra-ldflags="$EXTRA_LDFLAGS" \
  --disable-warnings-as-errors \
  --disable-precompiled-headers \
  --disable-manpages \
  --enable-headless-only=yes \
  CC="$CC" CXX="$CXX" AR="$AR" RANLIB="$RANLIB" STRIP="$STRIP" NM="$NM" \
  OBJCOPY="$OBJCOPY" READELF="$READELF" \
  BUILD_CC=clang BUILD_CXX=clang++
```

CC/CXX/AR/RANLIB/STRIP/NM/OBJCOPY/READELF 等由 NDK r27c 工具链设置；configure 默认启用 ZGC 与 C2，构建脚本会检查 `spec.gmk` 中的 `JVM_FEATURES_server`。

## fontconfig 配置

打包阶段在 `lib/fontconfig.properties` 写入以下配置，并复制为 `fontconfig.Linux.properties`；同时移除镜像中冲突的旧 fontconfig 文件。Java `FontConfiguration` 校验会确认 `head` 不为 null。

```properties
version=1

dialog.plain.latin-1=DejaVu Sans
dialog.bold.latin-1=DejaVu Sans Bold
dialog.italic.latin-1=DejaVu Sans
dialog.bolditalic.latin-1=DejaVu Sans Bold

sansserif.plain.latin-1=DejaVu Sans
sansserif.bold.latin-1=DejaVu Sans Bold
sansserif.italic.latin-1=DejaVu Sans
sansserif.bolditalic.latin-1=DejaVu Sans Bold

serif.plain.latin-1=DejaVu Serif
serif.bold.latin-1=DejaVu Serif
serif.italic.latin-1=DejaVu Serif
serif.bolditalic.latin-1=DejaVu Serif

monospaced.plain.latin-1=DejaVu Sans Mono
monospaced.bold.latin-1=DejaVu Sans Mono
monospaced.italic.latin-1=DejaVu Sans Mono
monospaced.bolditalic.latin-1=DejaVu Sans Mono

dialoginput.plain.latin-1=DejaVu Sans Mono
dialoginput.bold.latin-1=DejaVu Sans Mono
dialoginput.italic.latin-1=DejaVu Sans Mono
dialoginput.bolditalic.latin-1=DejaVu Sans Mono

sequence.allfonts=latin-1
sequence.fallback=dejavu,chinese-iso10646

allfonts.dejavu=DejaVu Sans
allfonts.chinese-iso10646=Noto Sans CJK SC

filename.DejaVu_Sans=$JRE_LIB_FONTS/DejaVuSans.ttf
filename.DejaVu_Sans_Bold=$JRE_LIB_FONTS/DejaVuSans-Bold.ttf
filename.DejaVu_Serif=$JRE_LIB_FONTS/DejaVuSerif.ttf
filename.DejaVu_Sans_Mono=$JRE_LIB_FONTS/DejaVuSansMono.ttf
filename.Noto_Sans_CJK_SC=/system/fonts/NotoSansCJK-Regular.ttc
```

DejaVu 字体来自打包阶段复制到 `lib/fonts/` 的 `DejaVuSans.ttf`、`DejaVuSans-Bold.ttf`、`DejaVuSerif.ttf`、`DejaVuSansMono.ttf`；CJK 回退指向设备常见的 Noto Sans CJK。

## ELF 净化与闭环校验

- workflow 在 runner 上编译 termux-elf-cleaner v3.0.1（同时安装 patchelf 作为回退）。
- 清理阶段先运行 `patchelf --remove-rpath`，再运行 `termux-elf-cleaner --api-level 28 --quiet`；API 28 下 termux-elf-cleaner 会保留受支持的 DT_RUNPATH，因此先由 patchelf 保证 DT_RPATH 与 DT_RUNPATH 都被移除。
- Python 校验使用 NDK `llvm-readelf -d` 遍历所有 JDK `.so`，断言不存在 DT_RPATH / DT_RUNPATH。
- 使用 NDK `llvm-readelf -l` 全量检查 LOAD 段对齐，若 `p_align < 0x4000` 或没有 LOAD 段则构建失败。
- 使用 NDK `llvm-readelf -d` 与 `llvm-nm -D` 遍历 `images/jdk/lib/**/*.so`；每个 DT_NEEDED 必须能在 JDK `lib/`（含 `lib/server/`）或 NDK API 28 系统库目录中找到，每个强未定义符号必须存在于该 `.so` 的递归 DT_NEEDED 依赖链导出符号中；非 ELF 的 NDK linker script 会被跳过。
- 校验还会拦截常见 glibc 专有符号和 `libjvm.so` 未定义的 `_Z*` 符号，并检查关键 JDK 库存在；任何缺失都会让构建失败。

## Android bionic 补丁

- **AArch64 TLS helper**：`JavaThread::aarch64_get_thread_helper()` 在 Android 下改为直接返回 `Thread::current()`，并在 Android 上排除 `threadLS_linux_aarch64.S`，避免 `Thread::_thr_current` 的 TLS 符号问题。
- **`__xpg_strerror_r`**：`libjava/jni_util_md.c` 在 Android 下跳过 glibc 的 `__xpg_strerror_r` 包装，直接调用 bionic `strerror_r`，并按 bionic 的 `char*` 返回类型处理。
- **`os_linux.cpp` 与 API 28**：用 `#if defined(__ANDROID__)` 保护 glibc/libpthread 版本探测并设置 `bionic` 版本字符串；目标 API 设为 28，以提供 `posix_spawn` 等符号。
- **AWT / fontmanager**：headless 配置下 `libfontmanager.so` 显式链接 `-lawt_headless`，`libjawt.so` 使用 headless 路径；不再构建依赖 X11 的 `libawt_xawt.so` / `libsplashscreen.so`。
- **Android 10+ IPv6 与 FCL DNS 解析**：在 `libnet/net_util_md.c` 的 `IPv6_supported()` 中使用 `#if defined(__linux__) && !defined(__ANDROID__)` 跳过受 Android 10+ SELinux 限制的 `/proc/net/if_inet6` 检查，确保 `socket(AF_INET6, ...)` 可用时正常启用 IPv6；在 `sun/net/dns/ResolverConfigurationImpl.java` 中改为 `System.getProperty("ext.net.resolvPath", "/etc/resolv.conf")`，兼容 FCL 传入的 `resolv.conf` 以支持 Minecraft DNS SRV 记录查询。
- **其他 bionic 兼容补丁**：`elfFile.hpp` / `elfmacros.h` 的 `ELF_ST_TYPE` 保护、`libsaproc` 的 `prstatus_t` / `strerror_r` 处理、`net_util_md.h` 补充 `netinet/in.h` 等。

## 版本号与双包发布

- configure 使用 `--with-version-date`、`--with-version-pre=""`、`--with-version-opt="android-$BUILD_TAG"` 和 `--with-version-build="${GITHUB_RUN_NUMBER:-1}"`，消除版本号中的 `+-`。
- FCL 精简 JRE 从同一份通过打包前校验的镜像复制后裁剪，不在其中重新编译或替换库；随后对归档执行 `tar -tJf` 检查。
- JRE 包移除 `jmods/`、`demo/`、`man/`、`include/`、`lib/src.zip`、`lib/ct.sym`，以及 `bin/` 下除 `java`、`keytool` 外的工具；保留 `bin/java`、`bin/keytool`、完整 `lib/`（除上述两项）、`conf/`、`release`。
- `tar -tJf` 校验要求无 `./` 前缀、扁平根目录，并检查必需文件、禁止裁剪项及 bin 白名单。
- `SHA256SUMS.txt` 同时列出 JRE 包、完整 JDK 包与符号包；Release 附件也包含对应文件。

## 相关文件

- [scripts/build-jdk21-android.sh](scripts/build-jdk21-android.sh)
- [.github/workflows/build-jdk21-android.yml](.github/workflows/build-jdk21-android.yml)
