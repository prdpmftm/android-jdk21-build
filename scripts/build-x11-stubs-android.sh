#!/usr/bin/env bash
set -euo pipefail

NDK="${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the Android NDK}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
API="${NDK_API:-28}"
DEPS_PREFIX="${DEPS_PREFIX:-$PWD/deps}"
CC="$TOOLCHAIN/bin/aarch64-linux-android${API}-clang"

X11_PREFIX="$DEPS_PREFIX/x11"
X11_INCLUDE="$X11_PREFIX/include"
X11_LIB="$X11_PREFIX/lib"

mkdir -p "$X11_INCLUDE" "$X11_LIB"

if [ ! -d "$X11_INCLUDE/X11" ]; then
  cp -R /usr/include/X11 "$X11_INCLUDE/"
fi

STUB_SRC="$X11_PREFIX/x11_stub.c"
cat > "$STUB_SRC" <<'EOF'
/* Placeholder implementation used only so the target linker has a library
   with the expected soname when building libawt_xawt.so. */
void __android_x11_stub(void) {}
EOF

for lib in X11 Xext Xrender Xrandr Xtst Xt Xi; do
  "$CC" -shared -fPIC -Wl,-soname,"lib${lib}.so" \
    -o "$X11_LIB/lib${lib}.so" "$STUB_SRC"
done

for lib in X11 Xext Xrender Xrandr Xtst Xt Xi; do
  test -f "$X11_LIB/lib${lib}.so"
done

echo "X11 stub libraries installed to $X11_LIB"
