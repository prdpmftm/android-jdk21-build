#!/usr/bin/env bash
set -euo pipefail

NDK="${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the Android NDK}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
API="${NDK_API:-28}"
FREETYPE_VERSION="${FREETYPE_VERSION:-2.13.2}"
DEPS_PREFIX="${DEPS_PREFIX:-$PWD/deps}"
WORK_DIR="${WORK_DIR:-$PWD/build}"
JOBS="${JOBS:-$(nproc)}"

CC="$TOOLCHAIN/bin/aarch64-linux-android${API}-clang"
AR="$TOOLCHAIN/bin/llvm-ar"
RANLIB="$TOOLCHAIN/bin/llvm-ranlib"
STRIP="$TOOLCHAIN/bin/llvm-strip"

SRC_DIR="$WORK_DIR/freetype-$FREETYPE_VERSION"
INSTALL_PREFIX="$DEPS_PREFIX/freetype"

mkdir -p "$WORK_DIR" "$DEPS_PREFIX"

if [ ! -d "$SRC_DIR" ]; then
  TARBALL="$WORK_DIR/freetype-$FREETYPE_VERSION.tar.xz"
  curl -fL --retry 3 -o "$TARBALL" \
    "https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE_VERSION.tar.xz"
  tar -xJf "$TARBALL" -C "$WORK_DIR"
fi

cd "$SRC_DIR"
./configure \
  --host=aarch64-linux-android \
  --build="$(uname -m)-linux-gnu" \
  --prefix="$INSTALL_PREFIX" \
  CC="$CC" \
  AR="$AR" \
  RANLIB="$RANLIB" \
  STRIP="$STRIP" \
  CFLAGS="-O2 -fPIC" \
  LDFLAGS="-Wl,--build-id=sha1" \
  --with-harfbuzz=no \
  --with-bzip2=no \
  --with-brotli=no \
  --with-png=no \
  --with-zlib=no \
  --enable-shared \
  --disable-static

make -j"$JOBS"
make install

test -f "$INSTALL_PREFIX/include/freetype2/freetype/freetype.h"
test -f "$INSTALL_PREFIX/lib/libfreetype.so"
echo "FreeType $FREETYPE_VERSION installed to $INSTALL_PREFIX"
