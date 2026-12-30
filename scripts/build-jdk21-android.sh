#!/usr/bin/env bash
set -euo pipefail

NDK="${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the Android NDK}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
SYSROOT="$TOOLCHAIN/sysroot"
API="${NDK_API:-28}"
TARGET="aarch64-linux-android"

JDK_TAG="${JDK_TAG:-jdk-21.0.13.1-ga}"
DEBUG_LEVEL="${DEBUG_LEVEL:-release}"
BUILD_PROFILE="${BUILD_PROFILE:-compat}"
DEPS_PREFIX="${DEPS_PREFIX:-$PWD/deps}"
WORK_DIR="${WORK_DIR:-$PWD/build}"
JOBS="${JOBS:-$(nproc)}"

case "$BUILD_PROFILE" in
  compat|perf) ;;
  *)
    echo "ERROR: unsupported BUILD_PROFILE '$BUILD_PROFILE' (expected 'compat' or 'perf')" >&2
    exit 1
    ;;
esac

: "${JAVA_HOME:?JAVA_HOME must point to the Boot JDK 21}"

SRC_DIR="$WORK_DIR/jdk21u"
if [ "$BUILD_PROFILE" = "perf" ]; then
  CONF_NAME="android-arm64-perf-$DEBUG_LEVEL"
else
  CONF_NAME="android-arm64-$DEBUG_LEVEL"
fi
BUILD_DIR="$SRC_DIR/build/$CONF_NAME"

# Use the NDK API 28 clang toolchain directly from the NDK bin directory.
# The NDK wrapper scripts locate clang relative to their own directory, so
# their paths must not be relocated through symlinks.
export PATH="$TOOLCHAIN/bin:$PATH"
export CC="$TOOLCHAIN/bin/aarch64-linux-android${API}-clang"
export CXX="$TOOLCHAIN/bin/aarch64-linux-android${API}-clang++"
export AR="$TOOLCHAIN/bin/llvm-ar"
export RANLIB="$TOOLCHAIN/bin/llvm-ranlib"
export STRIP="$TOOLCHAIN/bin/llvm-strip"
export NM="$TOOLCHAIN/bin/llvm-nm"
export OBJCOPY="$TOOLCHAIN/bin/llvm-objcopy"
export READELF="$TOOLCHAIN/bin/llvm-readelf"
export LD="$TOOLCHAIN/bin/ld.lld"

# bionic provides pthread/librt in libc; empty static archives let the linker
# resolve -lpthread and -lrt without adding DT_NEEDED entries.
ANDROID_STUBS_DIR="$DEPS_PREFIX/android-stubs"
mkdir -p "$ANDROID_STUBS_DIR/lib"
printf 'void __android_libc_stub(void) {}\n' > "$ANDROID_STUBS_DIR/empty.c"
"$TOOLCHAIN/bin/aarch64-linux-android${API}-clang" -c -fPIC \
  "$ANDROID_STUBS_DIR/empty.c" -o "$ANDROID_STUBS_DIR/empty.o"
for lib in pthread rt; do
  rm -f "$ANDROID_STUBS_DIR/lib/lib${lib}.a"
  "$TOOLCHAIN/bin/llvm-ar" rcs "$ANDROID_STUBS_DIR/lib/lib${lib}.a" \
    "$ANDROID_STUBS_DIR/empty.o"
done

mkdir -p "$WORK_DIR"
if [ ! -d "$SRC_DIR/.git" ]; then
  rm -rf "$SRC_DIR"
  git clone --depth=1 --branch "$JDK_TAG" https://github.com/openjdk/jdk21u.git "$SRC_DIR"
fi
JDK_COMMIT="$(git -C "$SRC_DIR" rev-parse HEAD)"
echo "OpenJDK commit: $JDK_COMMIT"

cd "$SRC_DIR"

# Work around the ELF_ST_TYPE macro loop in elfSymbolTable on this cross build.
ELF_FILE="$SRC_DIR/src/hotspot/share/utilities/elfFile.hpp"
if ! grep -q '^#ifndef ELF_ST_TYPE' "$ELF_FILE"; then
  sed -i 's|^#define ELF_ST_TYPE ELF64_ST_TYPE$|#ifndef ELF_ST_TYPE\n#define ELF_ST_TYPE ELF64_ST_TYPE\n#endif|' "$ELF_FILE"
fi

# HotSpot's glibc version probe uses confstr values that bionic does not define.
python3 - "$SRC_DIR/src/hotspot/os/linux/os_linux.cpp" <<'PY'
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    lines = f.readlines()

print("--- os_linux.cpp lines 590-630 ---")
for n in range(589, min(630, len(lines))):
    print(f"{n + 1}: {lines[n]}", end="")

changed = False

# 1. glibc/libpthread version probe
start = next((i for i, line in enumerate(lines)
              if line.strip() == "void os::Linux::libpthread_init() {"), None)
if start is None:
    sys.exit("os_linux.cpp: libpthread_init not found")
end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("}")), None)
if end is None:
    sys.exit("os_linux.cpp: end of libpthread_init not found")
body = lines[start + 1:end]
if any("#if !defined(__ANDROID__)" in line for line in body):
    print("os_linux.cpp: Android libpthread patch already present")
else:
    first = next((i for i, line in enumerate(body)
                  if line.startswith("#if !defined(_CS_GNU_LIBC_VERSION)")), None)
    if first is None:
        sys.exit("os_linux.cpp: glibc version check not found")
    last = max(i for i in range(first, len(body)) if body[i].startswith("#endif"))
    body = (body[:first]
            + ["#if !defined(__ANDROID__)\n"]
            + body[first:last + 1]
            + ["#else\n",
               '  os::Linux::set_libc_version("bionic");\n',
               '  os::Linux::set_libpthread_version("bionic");\n',
               "#endif\n"]
            + body[last + 1:])
    lines[start + 1:end] = body
    changed = True
    print("os_linux.cpp: wrapped glibc checks and set bionic version strings")

text = "".join(lines)

# 2. dll_path(): bionic has no dlinfo/RTLD_DI_LINKMAP.
dlinfo_line = "  int res_dli = ::dlinfo(lib, RTLD_DI_LINKMAP, &lmap);\n"
android_dlinfo = ("#if defined(__ANDROID__)\n"
                  "  int res_dli = -1;\n"
                  "#else\n"
                  "  int res_dli = ::dlinfo(lib, RTLD_DI_LINKMAP, &lmap);\n"
                  "#endif\n")
if "#if defined(__ANDROID__)\n  int res_dli = -1;\n" in text:
    print("os_linux.cpp: dlinfo patch already present")
elif dlinfo_line in text:
    text = text.replace(dlinfo_line, android_dlinfo, 1)
    changed = True
    print("os_linux.cpp: guarded dlinfo in dll_path")
else:
    sys.exit("os_linux.cpp: dlinfo call not found")

# 3. os::loadavg(): bionic has no getloadavg.
loadavg_old = ("int os::loadavg(double loadavg[], int nelem) {\n"
               "  return ::getloadavg(loadavg, nelem);\n"
               "}\n")
loadavg_new = ("int os::loadavg(double loadavg[], int nelem) {\n"
               "#if defined(__ANDROID__)\n"
               "  return -1;\n"
               "#else\n"
               "  return ::getloadavg(loadavg, nelem);\n"
               "#endif\n"
               "}\n")
if loadavg_old in text:
    text = text.replace(loadavg_old, loadavg_new, 1)
    changed = True
    print("os_linux.cpp: guarded getloadavg in loadavg")
elif loadavg_new in text:
    print("os_linux.cpp: loadavg patch already present")
else:
    sys.exit("os_linux.cpp: loadavg implementation not found")

if changed:
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print("os_linux.cpp: Android patches applied")
PY

python3 - "$SRC_DIR/src/java.base/unix/native/libnet/net_util_md.h" <<'PY'
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    lines = f.readlines()

if any(line.strip() == "#include <netinet/in.h>" for line in lines):
    print("net_util_md.h: netinet/in.h already included")
    sys.exit(0)

for i, line in enumerate(lines):
    if line.strip() == "#include <sys/socket.h>":
        lines.insert(i + 1, "#include <netinet/in.h>\n")
        break
else:
    sys.exit("net_util_md.h: sys/socket.h include not found")

with open(path, "w", encoding="utf-8") as f:
    f.writelines(lines)
print("net_util_md.h: added #include <netinet/in.h>")
PY

python3 - "$SRC_DIR/src/jdk.hotspot.agent/linux/native/libsaproc/ps_core.c" <<'PY'
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    lines = f.readlines()

print("--- ps_core.c lines 180-210 ---")
for n in range(179, min(210, len(lines))):
    print(f"{n + 1}: {lines[n]}", end="")

start = next((i for i, line in enumerate(lines)
              if line.startswith("static bool core_handle_prstatus(")), None)
if start is None:
    sys.exit("ps_core.c: core_handle_prstatus not found")
end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("}")), None)
if end is None:
    sys.exit("ps_core.c: end of core_handle_prstatus not found")

body = lines[start + 1:end]
if any("#if defined(__ANDROID__)" in line for line in body):
    print("ps_core.c: Android core_handle_prstatus patch already present")
    sys.exit(0)

body = (["#if defined(__ANDROID__)\n",
         "   return false;\n",
         "#else\n"]
        + body
        + ["#endif\n"])
lines[start + 1:end] = body
with open(path, "w", encoding="utf-8") as f:
    f.writelines(lines)
print("ps_core.c: guarded core_handle_prstatus for Android")
PY

python3 - "$SRC_DIR/src/jdk.hotspot.agent/linux/native/libsaproc/ps_proc.c" <<'PY'
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()

old = "    int rc = strerror_r(errno, buf, sizeof(buf));\n"
new = "    int rc = (strerror_r(errno, buf, sizeof(buf)) != NULL) ? 0 : -1;\n"

if new in text:
    print("ps_proc.c: strerror_r patch already present")
    sys.exit(0)
if text.count(old) != 1:
    sys.exit("ps_proc.c: unexpected strerror_r usage")

text = text.replace(old, new)
with open(path, "w", encoding="utf-8") as f:
    f.write(text)
print("ps_proc.c: handled char* strerror_r for Android")
PY

python3 - "$SRC_DIR/src/jdk.hotspot.agent/linux/native/libsaproc/elfmacros.h" <<'PY'
import re
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()

if re.search(r"^[ \t]*#ifndef[ \t]+ELF_ST_TYPE\b", text, re.M):
    print("elfmacros.h: ELF_ST_TYPE guard already present")
    sys.exit(0)

pattern = re.compile(r"^[ \t]*#define[ \t]+ELF_ST_TYPE[ \t]+ELF64_ST_TYPE[ \t]*$", re.M)
match = pattern.search(text)
if match is None:
    sys.exit("elfmacros.h: ELF_ST_TYPE ELF64_ST_TYPE definition not found")

replacement = "#ifndef ELF_ST_TYPE\n" + match.group(0) + "\n#endif"
text = text[:match.start()] + replacement + text[match.end():]
with open(path, "w", encoding="utf-8") as f:
    f.write(text)
print("elfmacros.h: wrapped ELF64_ST_TYPE define")
PY

python3 - "$SRC_DIR" <<'PY'
import sys
from pathlib import Path

src = Path(sys.argv[1])
helper = src / "src/hotspot/os_cpu/linux_aarch64/javaThread_linux_aarch64.hpp"
asm = src / "src/hotspot/os_cpu/linux_aarch64/threadLS_linux_aarch64.S"

text = helper.read_text(encoding="utf-8")
old = "  static Thread *aarch64_get_thread_helper();\n"
new = ("  static Thread *aarch64_get_thread_helper()\n"
       "#ifndef __ANDROID__\n"
       "  ;\n"
       "#else\n"
       "  {\n"
       "    return Thread::current();\n"
       "  }\n"
       "#endif\n")
if new in text:
    print("javaThread_linux_aarch64.hpp: Android helper patch already present")
elif old in text:
    helper.write_text(text.replace(old, new, 1), encoding="utf-8")
    print("javaThread_linux_aarch64.hpp: use Thread::current() helper on Android")
else:
    sys.exit("javaThread_linux_aarch64.hpp: expected declaration not found")

asm_text = asm.read_text(encoding="utf-8")
if "#ifndef __ANDROID__" in asm_text:
    print("threadLS_linux_aarch64.S: Android guard already present")
else:
    asm.write_text("#ifndef __ANDROID__\n" + asm_text + "\n#endif\n", encoding="utf-8")
    print("threadLS_linux_aarch64.S: excluded on Android")
PY

python3 - "$SRC_DIR/src/java.base/unix/native/libjava/jni_util_md.c" <<'PY'
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()

changed = False
if "!defined(__ANDROID__)" in text:
    print("jni_util_md.c: Android guard already present")
elif "#if defined(LINUX) && (defined(_GNU_SOURCE) ||" in text:
    text = text.replace(
        "#if defined(LINUX) && (defined(_GNU_SOURCE) ||",
        "#if defined(LINUX) && !defined(__ANDROID__) && (defined(_GNU_SOURCE) ||",
        1,
    )
    changed = True
    print("jni_util_md.c: excluded __xpg_strerror_r on Android")
else:
    sys.exit("jni_util_md.c: expected glibc strerror_r guard not found")

old_get = ("JNIEXPORT int JNICALL\n"
           "getErrorString(int err, char *buf, size_t len)\n"
           "{\n"
           "    if (err == 0 || len < 1) return 0;\n"
           "    return strerror_r(err, buf, len);\n"
           "}\n")
new_get = ("JNIEXPORT int JNICALL\n"
           "getErrorString(int err, char *buf, size_t len)\n"
           "{\n"
           "    if (err == 0 || len < 1) return 0;\n"
           "#if defined(__ANDROID__)\n"
           "    char* msg = strerror_r(err, buf, len);\n"
           "    if (msg != buf) {\n"
           "        strncpy(buf, msg, len - 1);\n"
           "        buf[len - 1] = 0;\n"
           "    }\n"
           "    return 0;\n"
           "#else\n"
           "    return strerror_r(err, buf, len);\n"
           "#endif\n"
           "}\n")
if new_get in text:
    print("jni_util_md.c: Android getErrorString patch already present")
elif old_get in text:
    text = text.replace(old_get, new_get, 1)
    changed = True
    print("jni_util_md.c: use bionic strerror_r in getErrorString")
else:
    sys.exit("jni_util_md.c: expected getErrorString not found")

if changed:
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
PY

python3 - "$SRC_DIR" <<'PY'
import sys
from pathlib import Path

src = Path(sys.argv[1])

awt = src / "make/modules/java.desktop/lib/Awt2dLibraries.gmk"
lines = awt.read_text(encoding="utf-8").splitlines(keepends=True)
if any("-lawt_headless -ljava" in line and "LIBS_unix" in line for line in lines):
    print("Awt2dLibraries.gmk: libfontmanager already links libawt_headless")
else:
    updated = False
    for i, line in enumerate(lines):
        if "LIBS_unix := -lawt -ljava -ljvm" in line:
            lines[i] = line.replace("-lawt -ljava", "-lawt -lawt_headless -ljava", 1)
            updated = True
            break
    if not updated:
        sys.exit("Awt2dLibraries.gmk: libfontmanager LIBS_unix line not found")
    awt.write_text("".join(lines), encoding="utf-8")
    print("Awt2dLibraries.gmk: libfontmanager links libawt_headless")

lib = src / "make/modules/java.desktop/Lib.gmk"
text = lib.read_text(encoding="utf-8")
if "# TARGETS += $(BUILD_LIBJSOUND)" in text:
    print("Lib.gmk: libjsound already disabled")
else:
    old = "  TARGETS += $(BUILD_LIBJSOUND)\n"
    if text.count(old) != 1:
        sys.exit("Lib.gmk: expected libjsound target line not found")
    new = "  # Android: libjsound needs ALSA, which is not available in the NDK.\n  # TARGETS += $(BUILD_LIBJSOUND)\n"
    lib.write_text(text.replace(old, new, 1), encoding="utf-8")
    print("Lib.gmk: disabled libjsound for Android")
PY

# Android 10+ SELinux blocks reading /proc/net/if_inet6; skip that Linux-only
# probe in IPv6_supported() on Android so IPv6 works whenever AF_INET6 sockets do.
python3 - "$SRC_DIR" <<'PY'
import re
import sys
from pathlib import Path

src = Path(sys.argv[1])
priority = [src / "src/java.base/unix/native/libnet/net_util_md.c"]
seen = set()
candidates = []
for p in priority + sorted((src / "src").rglob("net_util_md.c")):
    if p.is_file() and p not in seen:
        seen.add(p)
        candidates.append(p)

if not candidates:
    sys.exit("ERROR: net_util_md.c not found under " + str(src / "src"))

already_re = re.compile(
    r"^([ \t]*)(#if\s+defined\(__linux__\)\s*&&\s*!defined\(__ANDROID__\))([ \t]*\n"
    r"[ \t]*\{[ \t]*\n[ \t]*FILE\s*\*fP\s*=\s*fopen\(\"/proc/net/if_inet6\",\s*\"r\"\);)",
    re.M,
)
target_re = re.compile(
    r"^([ \t]*)(#ifdef\s+__linux__)([ \t]*\n"
    r"[ \t]*\{[ \t]*\n[ \t]*FILE\s*\*fP\s*=\s*fopen\(\"/proc/net/if_inet6\",\s*\"r\"\);)",
    re.M,
)

patched_hits = []
target_hits = []
for path in candidates:
    text = path.read_text(encoding="utf-8")
    for m in already_re.finditer(text):
        patched_hits.append((path, text, m))
    for m in target_re.finditer(text):
        target_hits.append((path, text, m))

if len(patched_hits) == 1 and not target_hits:
    path, text, m = patched_hits[0]
    rel = path.relative_to(src)
    line = m.group(1) + m.group(2)
    print(f"{rel}: Android IPv6 /proc/net/if_inet6 guard already present: {line}")
elif len(target_hits) == 1 and not patched_hits:
    path, text, m = target_hits[0]
    rel = path.relative_to(src)
    prefix = text[:m.start()]
    suffix = text[m.end():]
    if "IPv6_supported" not in prefix or "socket(AF_INET6" not in prefix or "inet_pton" not in suffix:
        sys.exit(f"ERROR: /proc/net/if_inet6 block in {rel} is not inside expected IPv6_supported() context")
    old_guard = m.group(1) + m.group(2)
    new_guard = m.group(1) + "#if defined(__linux__) && !defined(__ANDROID__)"
    updated = text[:m.start()] + new_guard + m.group(3) + text[m.end():]
    path.write_text(updated, encoding="utf-8")
    print(f"{rel}: guarded /proc/net/if_inet6 in IPv6_supported() for Android:")
    print(f"  BEFORE: {old_guard}")
    print(f"  AFTER:  {new_guard}")
else:
    sys.exit(
        f"ERROR: expected 1 /proc/net/if_inet6 Linux guard in net_util_md.c "
        f"(found {len(target_hits)} unpatched, {len(patched_hits)} patched)"
    )

verify_text = path.read_text(encoding="utf-8")
if len(list(already_re.finditer(verify_text))) != 1 or list(target_re.finditer(verify_text)):
    sys.exit(f"ERROR: verification failed for Android IPv6 guard in {rel}")
PY

# Support FCL's -Dext.net.resolvPath property for DNS SRV queries on Android
# (falls back to /etc/resolv.conf when unset).
python3 - "$SRC_DIR" <<'PY'
import re
import sys
from pathlib import Path

src = Path(sys.argv[1])
priority = [
    src / "src/java.base/unix/classes/sun/net/dns/ResolverConfigurationImpl.java",
    src / "src/jdk.naming.dns/unix/classes/sun/net/dns/ResolverConfigurationImpl.java",
]
seen = set()
candidates = []
for p in priority + sorted((src / "src").rglob("ResolverConfigurationImpl.java")):
    if p.is_file() and p not in seen and "unix" in p.parts:
        seen.add(p)
        candidates.append(p)

if not candidates:
    sys.exit("ERROR: unix ResolverConfigurationImpl.java not found under " + str(src / "src"))

old_expr = 'new FileReader("/etc/resolv.conf")'
new_expr = 'new FileReader(System.getProperty("ext.net.resolvPath", "/etc/resolv.conf"))'

already_re = re.compile(r"^.*" + re.escape(new_expr) + r".*$", re.M)
target_re = re.compile(r"^.*" + re.escape(old_expr) + r".*$", re.M)

patched_hits = []
target_hits = []
for path in candidates:
    text = path.read_text(encoding="utf-8")
    for m in already_re.finditer(text):
        patched_hits.append((path, text, m))
    for m in target_re.finditer(text):
        target_hits.append((path, text, m))

if len(patched_hits) == 1 and not target_hits:
    path, text, m = patched_hits[0]
    rel = path.relative_to(src)
    print(f"{rel}: ext.net.resolvPath patch already present: {m.group(0).strip()}")
elif len(target_hits) == 1 and not patched_hits:
    path, text, m = target_hits[0]
    rel = path.relative_to(src)
    old_line = m.group(0)
    new_line = old_line.replace(old_expr, new_expr, 1)
    updated = text[:m.start()] + new_line + text[m.end():]
    path.write_text(updated, encoding="utf-8")
    print(f"{rel}: enabled -Dext.net.resolvPath fallback for /etc/resolv.conf:")
    print(f"  BEFORE: {old_line.strip()}")
    print(f"  AFTER:  {new_line.strip()}")
else:
    sys.exit(
        f"ERROR: expected 1 FileReader(\"/etc/resolv.conf\") occurrence in ResolverConfigurationImpl.java "
        f"(found {len(target_hits)} unpatched, {len(patched_hits)} patched)"
    )

verify_text = path.read_text(encoding="utf-8")
if len(list(already_re.finditer(verify_text))) != 1 or list(target_re.finditer(verify_text)):
    sys.exit(f"ERROR: verification failed for ext.net.resolvPath patch in {rel}")
PY

if [ "$BUILD_PROFILE" = "perf" ]; then
  # Built-in HotSpot defaults for perf profile (overridable via -XX: flags):
  #   - SymbolTableSize=131072
  #   - ClassUnloadingWithConcurrentMark=false
  python3 - "$SRC_DIR" <<'PY'
import re
import sys
from pathlib import Path

src = Path(sys.argv[1])
hotspot_share = src / "src/hotspot/share"
priority_files = [
    hotspot_share / "runtime/globals.hpp",
    hotspot_share / "gc/shared/gc_globals.hpp",
]
seen = set()
candidates = []
for p in priority_files + sorted(hotspot_share.rglob("*globals*.hpp")):
    if p.is_file() and p not in seen:
        seen.add(p)
        candidates.append(p)

if not candidates:
    sys.exit("ERROR: no HotSpot globals headers found under " + str(hotspot_share))

def find_unique(pattern, label):
    hits = []
    for path in candidates:
        text = path.read_text(encoding="utf-8")
        for m in pattern.finditer(text):
            hits.append((path, text, m))
    if len(hits) != 1:
        sys.exit(f"ERROR: expected exactly 1 match for {label}, found {len(hits)}")
    return hits[0]

# 1. SymbolTableSize -> default 131072 (keep product macro & -XX: overrideability)
sym_macro_re = re.compile(
    r"^([ \t]*product\(\s*uintx\s*,\s*SymbolTableSize\s*,\s*)([A-Za-z0-9_]+)(\s*,.*)$",
    re.M,
)
sym_path, sym_text, sym_match = find_unique(sym_macro_re, "SymbolTableSize")
sym_rel = sym_path.relative_to(src)
sym_default = sym_match.group(2)

if sym_default == "defaultSymbolTableSize":
    const_re = re.compile(
        r"^([ \t]*const\s+size_t\s+defaultSymbolTableSize\s*=\s*)(\d+)(\s*;.*)$",
        re.M,
    )
    const_matches = list(const_re.finditer(sym_text))
    if len(const_matches) != 1:
        sys.exit(f"ERROR: expected 1 defaultSymbolTableSize definition in {sym_rel}, found {len(const_matches)}")
    cm = const_matches[0]
    old_line = cm.group(0)
    if cm.group(2) == "131072":
        print(f"{sym_rel}: defaultSymbolTableSize already patched: {old_line}")
    else:
        tail = cm.group(3).replace("2^15", "2^17")
        new_line = f"{cm.group(1)}131072{tail}"
        sym_text = sym_text[:cm.start()] + new_line + sym_text[cm.end():]
        sym_path.write_text(sym_text, encoding="utf-8")
        print(f"{sym_rel}: SymbolTableSize default patched:")
        print(f"  BEFORE: {old_line}")
        print(f"  AFTER:  {new_line}")
    print(f"  MACRO:  {sym_match.group(0)}")
elif sym_default.isdigit():
    old_line = sym_match.group(0)
    if sym_default == "131072":
        print(f"{sym_rel}: SymbolTableSize already patched: {old_line}")
    else:
        new_line = f"{sym_match.group(1)}131072{sym_match.group(3)}"
        sym_text = sym_text[:sym_match.start()] + new_line + sym_text[sym_match.end():]
        sym_path.write_text(sym_text, encoding="utf-8")
        print(f"{sym_rel}: SymbolTableSize default patched:")
        print(f"  BEFORE: {old_line}")
        print(f"  AFTER:  {new_line}")
else:
    sys.exit(f"ERROR: unexpected SymbolTableSize default expression '{sym_default}' in {sym_rel}")

# 2. ClassUnloadingWithConcurrentMark -> default false (keep product macro & -XX: overrideability)
cu_macro_re = re.compile(
    r"^([ \t]*product\(\s*bool\s*,\s*ClassUnloadingWithConcurrentMark\s*,\s*)(true|false)(\s*,.*)$",
    re.M,
)
cu_path, cu_text, cu_match = find_unique(cu_macro_re, "ClassUnloadingWithConcurrentMark")
cu_rel = cu_path.relative_to(src)
old_cu_line = cu_match.group(0)
if cu_match.group(2) == "false":
    print(f"{cu_rel}: ClassUnloadingWithConcurrentMark already patched: {old_cu_line}")
else:
    new_cu_line = f"{cu_match.group(1)}false{cu_match.group(3)}"
    cu_text = cu_text[:cu_match.start()] + new_cu_line + cu_text[cu_match.end():]
    cu_path.write_text(cu_text, encoding="utf-8")
    print(f"{cu_rel}: ClassUnloadingWithConcurrentMark default patched:")
    print(f"  BEFORE: {old_cu_line}")
    print(f"  AFTER:  {new_cu_line}")

# Post-patch verification
verify_sym = sym_path.read_text(encoding="utf-8")
if sym_default == "defaultSymbolTableSize":
    if not re.search(r"^[ \t]*const\s+size_t\s+defaultSymbolTableSize\s*=\s*131072\s*;", verify_sym, re.M):
        sys.exit(f"ERROR: verification failed for defaultSymbolTableSize=131072 in {sym_rel}")
else:
    if not re.search(r"^[ \t]*product\(\s*uintx\s*,\s*SymbolTableSize\s*,\s*131072\s*,", verify_sym, re.M):
        sys.exit(f"ERROR: verification failed for SymbolTableSize=131072 in {sym_rel}")

verify_cu = cu_path.read_text(encoding="utf-8")
if not re.search(r"^[ \t]*product\(\s*bool\s*,\s*ClassUnloadingWithConcurrentMark\s*,\s*false\s*,", verify_cu, re.M):
    sys.exit(f"ERROR: verification failed for ClassUnloadingWithConcurrentMark=false in {cu_rel}")
PY
fi

EXTRA_CFLAGS="-fPIC -D__linux__"
EXTRA_CXXFLAGS="-fPIC -D__linux__"
EXTRA_LDFLAGS="-L$ANDROID_STUBS_DIR/lib -Wl,--build-id=sha1 -Wl,--undefined-version -Wl,-z,max-page-size=16384"
ZLIB_MODE="bundled"
EXTRA_CONFIGURE_FLAGS="${EXTRA_CONFIGURE_FLAGS:-}"
BUILD_DATE="$(TZ=Asia/Shanghai date +%Y-%m-%d)"
BUILD_TAG="$(TZ=Asia/Shanghai date +%Y%m%d)"
VERSION_OPT="android-$BUILD_TAG"

if [ "$BUILD_PROFILE" = "perf" ]; then
  ZLIB_MODE="system"
  EXTRA_CFLAGS="$EXTRA_CFLAGS -march=armv8.5-a+fp16 -fno-plt -fno-strict-aliasing -fno-omit-frame-pointer"
  EXTRA_CXXFLAGS="$EXTRA_CXXFLAGS -march=armv8.5-a+fp16 -fno-plt -fno-strict-aliasing -fno-omit-frame-pointer"
  EXTRA_LDFLAGS="-L$ANDROID_STUBS_DIR/lib -fuse-ld=lld -Wl,--build-id=sha1 -Wl,--undefined-version -Wl,-z,max-page-size=16384"
  VERSION_OPT="android-perf-$BUILD_TAG"
fi
echo "Build profile: $BUILD_PROFILE (zlib=$ZLIB_MODE)"

# Stage only the desktop headers needed by the build. Copying the individual
# directories avoids adding /usr/include, which would put host glibc headers
# ahead of the NDK sysroot headers.
DEP_INC="$WORK_DIR/dep-include"
mkdir -p "$DEP_INC"
for dep in X11 alsa cups fontconfig; do
  if [ ! -d "$DEP_INC/$dep" ]; then
    cp -R "/usr/include/$dep" "$DEP_INC/"
  fi
done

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
  BUILD_CC=clang BUILD_CXX=clang++ \
  $EXTRA_CONFIGURE_FLAGS

cd "$BUILD_DIR"

# Keep ZGC (including JDK 21 generational ZGC support) and C2 enabled.
for feature in compiler2 zgc; do
  if ! awk -v feature="$feature" -F':=' '
    /^[[:space:]]*JVM_FEATURES_server[[:space:]]*:=/ {
      n = split($2, a, /[[:space:]]+/)
      for (i = 1; i <= n; i++) if (a[i] == feature) found = 1
    }
    END { exit(found ? 0 : 1) }
  ' "$BUILD_DIR/spec.gmk"; then
    echo "ERROR: required server JVM feature '$feature' is not enabled" >&2
    exit 1
  fi
done
echo "JVM features verified: C2 and ZGC enabled"

make images JOBS="$JOBS"

IMAGE_DIR="$BUILD_DIR/images/jdk"
for f in "$IMAGE_DIR/bin/java" "$IMAGE_DIR/bin/javac" \
         "$IMAGE_DIR/lib/server/libjvm.so" "$IMAGE_DIR/lib/modules"; do
  if [ ! -e "$f" ]; then
    echo "ERROR: missing expected artifact: $f" >&2
    exit 1
  fi
done

MODULES_SIZE="$(stat -c%s "$IMAGE_DIR/lib/modules")"
if [ "$MODULES_SIZE" -le 52428800 ]; then
  echo "ERROR: lib/modules is too small: $MODULES_SIZE bytes" >&2
  exit 1
fi
echo "JDK image: $IMAGE_DIR (lib/modules = $MODULES_SIZE bytes)"

# Remove RPATH/RUNPATH and unsupported dynamic entries from every JDK .so.
# termux-elf-cleaner is the primary tool; at API 28 it intentionally keeps
# DT_RUNPATH, so patchelf is run first to ensure both tags are gone. Then
# termux-elf-cleaner (when available) removes other unsupported entries and
# fixes TLS segment alignment. The Python check below asserts both tags are
# gone and LOAD segments are 16KB aligned.
if ! command -v patchelf >/dev/null 2>&1; then
  echo "ERROR: patchelf is required for RPATH/RUNPATH cleanup" >&2
  exit 1
fi
USE_TERMUX_ELF_CLEANER=false
if command -v termux-elf-cleaner >/dev/null 2>&1; then
  USE_TERMUX_ELF_CLEANER=true
fi
echo "Cleaning JDK shared libraries (termux-elf-cleaner=${USE_TERMUX_ELF_CLEANER})"
CLEANED_SO_COUNT=0
while IFS= read -r -d '' so; do
  patchelf --remove-rpath "$so"
  if [ "$USE_TERMUX_ELF_CLEANER" = true ]; then
    termux-elf-cleaner --api-level "$API" --quiet "$so"
  fi
  CLEANED_SO_COUNT=$((CLEANED_SO_COUNT + 1))
done < <(find "$IMAGE_DIR/lib" -type f -name '*.so' -print0)
echo "Cleaned RPATH/RUNPATH from ${CLEANED_SO_COUNT} JDK shared libraries"
# Android API 28 dlopen closure check over every shared library in the image.
python3 - "$TOOLCHAIN" "$IMAGE_DIR" "$BUILD_PROFILE" <<'PY'
import re
import subprocess
import sys
from pathlib import Path

toolchain = Path(sys.argv[1])
image_lib = Path(sys.argv[2]) / "lib"
profile = sys.argv[3]
sys_lib_dir = toolchain / "sysroot/usr/lib/aarch64-linux-android/28"
sys_lib_parent = sys_lib_dir.parent
llvm_readelf = str(toolchain / "bin/llvm-readelf")
llvm_nm = str(toolchain / "bin/llvm-nm")

if not sys_lib_dir.is_dir():
    sys.exit("ERROR: Android API 28 system library directory not found: " + str(sys_lib_dir))

def run_tool(args):
    proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if proc.returncode != 0:
        sys.exit("ERROR: command failed: " + " ".join(args) + ": " + proc.stderr.strip())
    return proc.stdout

def strip_version(symbol):
    return symbol.split("@", 1)[0]

def is_elf(path):
    try:
        with open(path, "rb") as f:
            return f.read(4) == b"\x7fELF"
    except OSError:
        return False

def read_needed(path):
    needed = []
    for line in run_tool([llvm_readelf, "-d", str(path)]).splitlines():
        match = re.search(r"\(NEEDED\).*\[(.+?)\]", line)
        if match:
            needed.append(match.group(1))
    return needed

def read_symbols(path):
    defined = set()
    strong_undefined = set()
    for line in run_tool([llvm_nm, "-D", str(path)]).splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        symbol_type = parts[-2]
        if symbol_type in ("U", "w"):
            continue
        defined.add(strip_version(parts[-1]))
    for line in run_tool([llvm_nm, "-D", "-u", str(path)]).splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[-2] == "U":
            strong_undefined.add(strip_version(parts[-1]))
    return defined, strong_undefined

def read_load_alignments(path):
    aligns = []
    current = []
    for line in run_tool([llvm_readelf, "-l", str(path)]).splitlines():
        if re.match(r"^\s*LOAD\s", line):
            if current:
                aligns.append(current[-1])
            current = line.split()[1:]
        elif current and re.match(r"^\s+0x", line):
            current.extend(line.split())
        elif current:
            aligns.append(current[-1])
            current = []
    if current:
        aligns.append(current[-1])
    parsed = []
    for value in aligns:
        try:
            parsed.append(int(value, 0))
        except ValueError:
            sys.exit("ERROR: could not parse LOAD alignment for " + str(path) + ": " + value)
    return parsed

def read_rpath_tags(path):
    tags = []
    for line in run_tool([llvm_readelf, "-d", str(path)]).splitlines():
        if "(RPATH)" in line:
            tags.append("RPATH")
        if "(RUNPATH)" in line:
            tags.append("RUNPATH")
    return tags

jdk_files = sorted(path for path in image_lib.rglob("*.so") if path.is_file())
if not jdk_files:
    sys.exit("ERROR: no JDK shared libraries found under " + str(image_lib))
sys_files = []
for directory in (sys_lib_dir, sys_lib_parent):
    for path in sorted(directory.glob("*.so")):
        if not path.is_file():
            continue
        if not is_elf(path):
            print("Skipping non-ELF system library: " + str(path))
            continue
        sys_files.append(path)
sys_files = sorted(set(sys_files))
if not sys_files:
    sys.exit("ERROR: no system libraries found under " + str(sys_lib_dir))

all_files = jdk_files + sys_files
by_name = {}
for path in all_files:
    by_name.setdefault(path.name, []).append(path)

exports = {}
strong_undefined = {}
needed = {}
for path in all_files:
    exports[path], strong_undefined[path] = read_symbols(path)
    needed[path] = read_needed(path)

required = set([
    "libjvm.so", "libjava.so", "libnet.so", "libnio.so", "libzip.so",
    "libawt.so", "libawt_headless.so", "libfontmanager.so",
    "libjimage.so", "libverify.so",
])
jdk_names = set(path.name for path in jdk_files)
missing_required = sorted(required - jdk_names)

sys_names = set(path.name for path in sys_files)
perf_missing_sys_libz = False
perf_missing_zip_libz = False
if profile == "perf":
    if "libz.so" not in sys_names:
        perf_missing_sys_libz = True
    zip_libs = [path for path in jdk_files if path.name == "libzip.so"]
    if not zip_libs or not any("libz.so" in needed[path] for path in zip_libs):
        perf_missing_zip_libz = True

bad_load_align = {}
for path in jdk_files:
    aligns = read_load_alignments(path)
    if not aligns:
        bad_load_align[str(path.relative_to(image_lib))] = ["no LOAD segments"]
    else:
        bad = [hex(align) for align in aligns if align < 0x4000]
        if bad:
            bad_load_align[str(path.relative_to(image_lib))] = bad

leftover_rpath = {}
for path in jdk_files:
    tags = read_rpath_tags(path)
    if tags:
        leftover_rpath[str(path.relative_to(image_lib))] = tags
missing_deps = []
for path in jdk_files:
    for dep in needed[path]:
        if dep not in by_name:
            missing_deps.append((str(path.relative_to(image_lib)), dep))

def closure_exports(path):
    seen = set()
    stack = [path]
    result = set()
    while stack:
        current = stack.pop()
        if current in seen:
            continue
        seen.add(current)
        result.update(exports.get(current, set()))
        for dep in needed.get(current, []):
            for dep_path in by_name.get(dep, []):
                if dep_path not in seen:
                    stack.append(dep_path)
    return result

missing_symbols = {}
for path in jdk_files:
    available = closure_exports(path)
    missing = strong_undefined[path] - available
    if missing:
        missing_symbols[str(path.relative_to(image_lib))] = sorted(missing)

glibc_pattern = re.compile(r"^(__xpg_strerror_r|__fxstat|__lxstat|__xstat|__isoc99_|__libc_|__pthread_)")
glibc_whitelist = set(["__libc_current_sigrtmin", "__libc_current_sigrtmax"])
bad_glibc = {}
jvm_undefined_cxx = set()
for path in jdk_files:
    for symbol in strong_undefined[path]:
        if glibc_pattern.match(symbol) and symbol not in glibc_whitelist:
            bad_glibc.setdefault(str(path.relative_to(image_lib)), set()).add(symbol)
        if path.name == "libjvm.so" and symbol.startswith("_Z"):
            jvm_undefined_cxx.add(symbol)
bad_glibc = dict((path, sorted(symbols)) for path, symbols in bad_glibc.items())

failed = False
if missing_required:
    failed = True
    print("ERROR: required JDK libraries missing:", file=sys.stderr)
    for name in missing_required:
        print("  " + name, file=sys.stderr)
if perf_missing_sys_libz:
    failed = True
    print("ERROR: Android API 28 system libz.so not found under " + str(sys_lib_dir), file=sys.stderr)
if perf_missing_zip_libz:
    failed = True
    print("ERROR: perf profile requires libzip.so to link against Android system libz.so", file=sys.stderr)
if missing_deps:
    failed = True
    print("ERROR: unresolved DT_NEEDED libraries:", file=sys.stderr)
    for path, dep in missing_deps:
        print("  " + path + ": " + dep, file=sys.stderr)
if missing_symbols:
    failed = True
    print("ERROR: undefined symbols not found in the DT_NEEDED closure:", file=sys.stderr)
    for path in sorted(missing_symbols):
        print("  " + path + ":", file=sys.stderr)
        for symbol in missing_symbols[path]:
            print("    " + symbol, file=sys.stderr)
if bad_glibc:
    failed = True
    print("ERROR: glibc-only symbols still referenced:", file=sys.stderr)
    for path in sorted(bad_glibc):
        print("  " + path + ":", file=sys.stderr)
        for symbol in bad_glibc[path]:
            print("    " + symbol, file=sys.stderr)
if jvm_undefined_cxx:
    failed = True
    print("ERROR: libjvm.so has undefined C++ symbols:", file=sys.stderr)
    for symbol in sorted(jvm_undefined_cxx):
        print("  " + symbol, file=sys.stderr)
if bad_load_align:
    failed = True
    print("ERROR: JDK shared libraries are not 16KB page aligned (LOAD p_align < 0x4000):", file=sys.stderr)
    for path in sorted(bad_load_align):
        print("  " + path + ": " + ", ".join(bad_load_align[path]), file=sys.stderr)
if leftover_rpath:
    failed = True
    print("ERROR: JDK shared libraries still contain DT_RPATH/DT_RUNPATH:", file=sys.stderr)
    for path in sorted(leftover_rpath):
        print("  " + path + ": " + ", ".join(leftover_rpath[path]), file=sys.stderr)
if failed:
    sys.exit(1)
print("Android API 28 dlopen closure, RPATH removal, and 16KB LOAD alignment check passed (" + profile + "): " + str(len(jdk_files)) + " JDK libraries, " + str(len(sys_files)) + " system libraries")
PY

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "JDK_IMAGE_DIR=$IMAGE_DIR"
    echo "JDK_RELEASE_FILE=$IMAGE_DIR/release"
    echo "JDK_COMMIT=$JDK_COMMIT"
    echo "BUILD_DATE=$BUILD_DATE"
    echo "BUILD_TAG=$BUILD_TAG"
    echo "BUILD_PROFILE=$BUILD_PROFILE"
  } >> "$GITHUB_ENV"
fi
