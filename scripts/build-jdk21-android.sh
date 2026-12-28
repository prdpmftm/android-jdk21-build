#!/usr/bin/env bash
set -euo pipefail

NDK="${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the Android NDK}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
SYSROOT="$TOOLCHAIN/sysroot"
API="${NDK_API:-24}"
TARGET="aarch64-linux-android"

JDK_TAG="${JDK_TAG:-jdk-21.0.13-ga}"
DEBUG_LEVEL="${DEBUG_LEVEL:-release}"
DEPS_PREFIX="${DEPS_PREFIX:-$PWD/deps}"
WORK_DIR="${WORK_DIR:-$PWD/build}"
JOBS="${JOBS:-$(nproc)}"
FREETYPE_PREFIX="${FREETYPE_PREFIX:-$DEPS_PREFIX/freetype}"

: "${JAVA_HOME:?JAVA_HOME must point to the Boot JDK 21}"

SRC_DIR="$WORK_DIR/jdk21u"
CONF_NAME="android-arm64-$DEBUG_LEVEL"
BUILD_DIR="$SRC_DIR/build/$CONF_NAME"

# Generic target-prefixed wrappers that point at the API 24 NDK toolchain.
TOOLS_DIR="$WORK_DIR/toolchain-bin"
mkdir -p "$TOOLS_DIR"
ln -sf "$TOOLCHAIN/bin/aarch64-linux-android${API}-clang" "$TOOLS_DIR/$TARGET-clang"
ln -sf "$TOOLCHAIN/bin/aarch64-linux-android${API}-clang++" "$TOOLS_DIR/$TARGET-clang++"
ln -sf "$TOOLCHAIN/bin/llvm-ar" "$TOOLS_DIR/$TARGET-ar"
ln -sf "$TOOLCHAIN/bin/llvm-ranlib" "$TOOLS_DIR/$TARGET-ranlib"
ln -sf "$TOOLCHAIN/bin/llvm-strip" "$TOOLS_DIR/$TARGET-strip"
ln -sf "$TOOLCHAIN/bin/llvm-nm" "$TOOLS_DIR/$TARGET-nm"
ln -sf "$TOOLCHAIN/bin/llvm-objcopy" "$TOOLS_DIR/$TARGET-objcopy"
ln -sf "$TOOLCHAIN/bin/ld.lld" "$TOOLS_DIR/$TARGET-ld"
export PATH="$TOOLS_DIR:$PATH"
export CC="$TARGET-clang" CXX="$TARGET-clang++" AR="$TARGET-ar" \
  RANLIB="$TARGET-ranlib" STRIP="$TARGET-strip" NM="$TARGET-nm" \
  OBJCOPY="$TARGET-objcopy" LD="$TARGET-ld"

mkdir -p "$WORK_DIR"
if [ ! -d "$SRC_DIR/.git" ]; then
  rm -rf "$SRC_DIR"
  git clone --depth=1 --branch "$JDK_TAG" https://github.com/openjdk/jdk21u.git "$SRC_DIR"
fi
JDK_COMMIT="$(git -C "$SRC_DIR" rev-parse HEAD)"
echo "OpenJDK commit: $JDK_COMMIT"

cd "$SRC_DIR"

EXTRA_FLAGS="-O2 -fPIC -D__ANDROID_API__=$API -D__linux__"
EXTRA_CONFIGURE_FLAGS="${EXTRA_CONFIGURE_FLAGS:-}"

bash configure \
  --with-conf-name="$CONF_NAME" \
  --openjdk-target="$TARGET" \
  --with-toolchain-type=clang \
  --with-sysroot="$SYSROOT" \
  --with-boot-jdk="$JAVA_HOME" \
  --with-jvm-variants=server \
  --with-debug-level="$DEBUG_LEVEL" \
  --with-native-debug-symbols=external \
  --with-freetype="$FREETYPE_PREFIX" \
  --with-libjpeg=bundled \
  --with-giflib=bundled \
  --with-libpng=bundled \
  --with-lcms=bundled \
  --with-zlib=bundled \
  --with-extra-cflags="$EXTRA_FLAGS" \
  --with-extra-cxxflags="$EXTRA_FLAGS" \
  --with-extra-ldflags="-Wl,--build-id=sha1" \
  --disable-warnings-as-errors \
  --disable-precompiled-headers \
  --disable-manpages \
  --enable-headless-only=no \
  $EXTRA_CONFIGURE_FLAGS

cd "$BUILD_DIR"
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

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "JDK_IMAGE_DIR=$IMAGE_DIR"
    echo "JDK_RELEASE_FILE=$IMAGE_DIR/release"
    echo "JDK_COMMIT=$JDK_COMMIT"
  } >> "$GITHUB_ENV"
fi
