# AGENTS.md — 维护备忘录

供多 AI 协作及后备 AI 无缝接管使用，修改或交接前请先核对以下约束。

## 1. 项目定位与核心文件索引

本仓库通过 GitHub Actions 基于 `openjdk/jdk21u` 交叉构建 Android arm64-v8a（API 28+）Headless OpenJDK 21，产出 FCL 专用精简 JRE、完整 JDK 与外部调试符号包。

| 文件 | 职责分工 |
| --- | --- |
| `.github/workflows/build-jdk21-android.yml` | 手动 `workflow_dispatch` 流水线（`jdk_tag`、`debug_level`、`profile`），串联依赖安装、构建、字体注入与校验、双包裁剪/打包、Artifacts 上传及 GitHub Release 自动发布 |
| `scripts/build-jdk21-android.sh` | 核心构建脚本：克隆 `jdk21u`、生成 `pthread`/`rt` 空桩、内联打 bionic 补丁、执行 configure/make images、核查 C2/ZGC、净化 ELF 并执行全量闭环校验 |
| `scripts/build-x11-stubs-android.sh` | 历史/备用 X11 桩库脚本，当前 headless-only 流程未调用 |
| `README.md` | **面向下载与 FCL 使用者**：精简呈现选包表、FCL 免解压导入指引、特性摘要与兼容性 |
| `BUILD_NOTES.md` | **面向维护者与自定义构建者**：集中记录构建规格、configure 参数、fontconfig、bionic 补丁、ELF 校验与裁剪明细 |

## 2. 构建与校验红线

修改编译、补丁或打包逻辑时，以下硬性约束绝对不可破坏：

### 工具链、优化档位与 JVM
- 锁定 **Android NDK r27c**（Clang 18 / LLD 18）与目标平台 **`aarch64-linux-android` API 28**。
- 保留 HotSpot server VM 的 **C2（`compiler2`）与 ZGC（`zgc`）**，`spec.gmk` 检查不可移除。
- 维持 OpenJDK 原生 **`-O3`**，不要在 extra C/C++ flags 中强制 `-O2`。
- 保持 **`--enable-headless-only=yes`**（适配 FCL/Caciocavallo，不引入真实 X11 依赖）。
- 维护 **`compat`（默认）与 `perf` 双档位隔离**：`compat` 保持 `--with-zlib=bundled` 与原文件名；`perf` 仅启用 `--with-zlib=system`、`-march=armv8.5-a+fp16`、`-fno-plt`、`-fno-strict-aliasing`、`-fno-omit-frame-pointer` 与 `-fuse-ld=lld`（不启用 `-flto=thin`，严禁 `-march=armv9-a` 或 SVE/SVE2，显式传递 `AR`/`RANLIB`/`NM`），内置可被 `-XX:` 覆盖的 `SymbolTableSize=131072` 与 `ClassUnloadingWithConcurrentMark=false` 默认值，且产物与 Release 均须带 `-perf` 标识避免覆盖 `compat`。

### bionic 兼容与链接
- `libpthread.a` / `librt.a` 仅以空静态桩供链接，不得产生额外 `DT_NEEDED`。
- `libfontmanager.so` 必须显式链接 **`-lawt_headless`**；继续禁用依赖 ALSA 的 **`libjsound`**。
- 保留现有内联 bionic 补丁（AArch64 TLS helper、`__xpg_strerror_r`、`os_linux.cpp`、`net_util_md.h`、`net_util_md.c` Android 10+ IPv6 探测、`ResolverConfigurationImpl.java` `-Dext.net.resolvPath`、`libsaproc`、`ELF_ST_TYPE` 保护）。

### ELF 净化、页对齐与闭环校验
- **16KB 页对齐**：ldflags 必须保留 `-Wl,-z,max-page-size=16384`，全量 JDK `.so` 所有 `LOAD` 段须满足 `p_align >= 0x4000`。
- **清除 RPATH/RUNPATH**：先 `patchelf --remove-rpath` 再 `termux-elf-cleaner --api-level 28`，断言零残留。
- **API 28 闭环校验**：所有 `DT_NEEDED` 与强未定义符号须在 JDK `lib/` + NDK API 28 系统库闭环内解析；拦截 glibc 专有符号及 `libjvm.so` 未定义 `_Z*` 符号。

### 运行时文件、字体回退与归档裁剪
- **版本号与必选文件**：保留 `--with-version-build="${GITHUB_RUN_NUMBER:-1}"`，断言 `release` 不含 `+-`；校验 `lib/modules` 体积及 `cacerts`、`tzdb.dat`、`java.security`、`net.properties` 非空。
- **字体回退校验**：清理旧 `fontconfig*`，内置 4 个 DejaVu 字体至 `lib/fonts/`，写入 `lib/fontconfig.properties` 与 `lib/fontconfig.Linux.properties`（含 `/system/fonts/NotoSansCJK-Regular.ttc` CJK 回退），经 Boot JDK `FontConfigCheck` 断言 `sun.awt.FontConfiguration.head != null`。
- **扁平根目录压缩包**：JDK 与 JRE 的 `.tar.xz` 根目录必须直接为 `bin/`、`lib/`、`release` 等，严禁 `./` 前缀。
- **FCL JRE 裁剪约束**：必须从同一份已校验镜像复制裁剪（禁止重编或替换库）；移除 `jmods/`、`demo/`、`man/`、`include/`、`lib/src.zip`、`lib/ct.sym`；`bin/` 严格白名单（仅保留 `java`、`keytool`）；符号文件统一剥离至 `*-symbols.tar.gz`，三包写入 `SHA256SUMS.txt`。

## 3. 文档与发布规范

- **对外极简**：`README.md` 与工作流内 Release Notes 模板须面向下载使用者保持简洁，突出推荐下载 `jre21-android-arm64-release.tar.xz` 并说明**无需解压直接导入 FCL**，同时简要提示 headless-only 与不含 `libjsound.so`/OpenAL。
- **底层收纳**：所有 configure 参数、bionic 补丁、fontconfig 配置、ELF 校验及裁剪细节统一写入 `BUILD_NOTES.md`，不得反向堆砌进 `README.md` 或 Release Notes。
- **Release 四件套**：发布附件须保持 `jre21-*.tar.xz`、`jdk21-*.tar.xz`、`jdk21-*-symbols.tar.gz`、`SHA256SUMS.txt` 完整一致，并在 Release Notes 中附带 SHA256 校验块。

## 4. 提交与交接纪律

- **小步提交**：按主题小步原子提交，commit message 清晰写明改动意图（为何改、改了什么）。
- **同步文档**：凡涉及构建参数、默认 JDK/NDK 版本、bionic 补丁、字体配置、校验项或 JRE 裁剪逻辑的变更，必须同步更新 `BUILD_NOTES.md`；如影响选包、导入方式或兼容性，同步更新 `README.md` 与 Release Notes 模板。
- **严禁私自触发 CI/发布**：未经用户明确指令，不得私自触发 GitHub Actions 工作流、推送标签或创建/修改 GitHub Release。
- **清晰交接**：每次任务结束后说明改动文件、验证范围与未提交状态，不残留临时文件，确保后备 AI 可直接接管。
