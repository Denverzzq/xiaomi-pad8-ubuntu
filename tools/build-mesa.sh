#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Cross-compile LLVM-free Mesa 26.2.6 (Freedreno + Turnip Adreno 825) for
# Ubuntu 26.04 (resolute) ARM64 on Xiaomi Pad 8 (yupei / SM8735P).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
MESA_WORK="${MESA_WORK:-}"
REF_REPO="${REF_REPO:-}"
OUT_DIR="${OUT_DIR:-}"
MESA_VERSION="${MESA_VERSION:-26.2.6}"
MESA_URL="${MESA_URL:-https://archive.mesa3d.org/mesa-${MESA_VERSION}.tar.xz}"
REF_REPO_URL="${REF_REPO_URL:-https://github.com/yzddmr6/xiaomipad-8pro-mainline.git}"
JOBS="${JOBS:-$(nproc)}"

abspath() {
    if command -v realpath >/dev/null 2>&1; then
        realpath -m "$1"
    else
        python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$1"
    fi
}

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --workdir <dir>    Working directory (default: $WORKDIR)
  --ref-repo <dir>   Path to xiaomipad-8pro-mainline checkout (default: \$WORKDIR/xiaomipad-8pro-mainline)
  --out <dir>        Output directory for tarball (default: \$WORKDIR/out/mesa)
  -j, --jobs <N>     Parallel build jobs (default: $JOBS)
  -h, --help         Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --workdir)  WORKDIR="$2"; shift 2 ;;
        --ref-repo) REF_REPO="$2"; shift 2 ;;
        --out)      OUT_DIR="$2"; shift 2 ;;
        -j|--jobs)  JOBS="$2"; shift 2 ;;
        -h|--help)  usage; exit 0 ;;
        *)          echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

WORKDIR="$(abspath "$WORKDIR")"
: "${MESA_WORK:=$WORKDIR/mesa}"
: "${REF_REPO:=$WORKDIR/xiaomipad-8pro-mainline}"
: "${OUT_DIR:=$WORKDIR/out/mesa}"
MESA_WORK="$(abspath "$MESA_WORK")"
REF_REPO="$(abspath "$REF_REPO")"
OUT_DIR="$(abspath "$OUT_DIR")"

SYSROOT="$MESA_WORK/sysroot"
MESON="$MESA_WORK/bin/meson"
SRC="$MESA_WORK/src/mesa-${MESA_VERSION}-yupei"
BUILD="$MESA_WORK/build-arm64"
STAGE="$MESA_WORK/stage-arm64"
TARBALL_IN="$MESA_WORK/inputs/mesa-${MESA_VERSION}.tar.xz"
TARBALL_OUT="$OUT_DIR/yupei-mesa-${MESA_VERSION}-arm64.tar.gz"

mkdir -p "$MESA_WORK/inputs" "$MESA_WORK/src" "$OUT_DIR"

echo "=== [1/6] Ensuring reference repo & Ubuntu 26.04 ARM64 sysroot ==="
if [ ! -d "$REF_REPO/mesa" ]; then
    echo "Cloning $REF_REPO_URL -> $REF_REPO..."
    git clone --depth=1 "$REF_REPO_URL" "$REF_REPO"
fi

if [ ! -x "$MESON" ] || [ ! -d "$SYSROOT/usr/include" ]; then
    python3 "$REPO_ROOT/tools/setup-resolute-sysroot.py" --workdir "$MESA_WORK"
fi

if [ ! -f "$TARBALL_IN" ]; then
    echo "Downloading $MESA_URL..."
    curl -fsSL -o "${TARBALL_IN}.part" "$MESA_URL"
    mv -f "${TARBALL_IN}.part" "$TARBALL_IN"
fi

echo "=== [2/6] Preparing fresh patched Mesa ${MESA_VERSION} tree for Adreno 825 ==="
rm -rf "$SRC" "$BUILD" "$STAGE"
tar -xf "$TARBALL_IN" -C "$MESA_WORK/src"
mv "$MESA_WORK/src/mesa-${MESA_VERSION}" "$SRC"

PATCHES=(
    "$REF_REPO/mesa/piano-fixes.patch"
    "$REF_REPO/mesa/turnip-a8xx-runtime-unroll.patch"
    "$REF_REPO/mesa/turnip-ssbo-wide-reads.patch"
    "$REF_REPO/mesa/turnip-a8xx-word-reuse.patch"
    "$REF_REPO/mesa/freedreno-thread-safe-tex-seqno.patch"
    "$REF_REPO/mesa/freedreno-explicit-sync.patch"
    "$REF_REPO/mesa/freedreno-syncobj-fd.patch"
    "$REF_REPO/mesa/ir3-relative-const-alias.patch"
    "$REF_REPO/mesa/ir3-float-helper-order.patch"
    "$REF_REPO/mesa/ir3-float-saturation.patch"
    "$REPO_ROOT/patches/mesa/0001-yupei-adreno825.patch"
)

for p in "${PATCHES[@]}"; do
    echo "Applying $(basename "$p")..."
    patch -d "$SRC" -p1 --batch --forward --fuzz=0 -i "$p"
done

echo "=== [3/6] Generating Meson ARM64 cross file ==="
CC_WRAP="'aarch64-linux-gnu-gcc'"
CXX_WRAP="'aarch64-linux-gnu-g++'"
if command -v ccache >/dev/null 2>&1; then
    CC_WRAP="['ccache', 'aarch64-linux-gnu-gcc']"
    CXX_WRAP="['ccache', 'aarch64-linux-gnu-g++']"
fi

cat > "$MESA_WORK/arm64-resolute-cross.ini" <<EOF
[binaries]
c = $CC_WRAP
cpp = $CXX_WRAP
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'
wayland-scanner = '/usr/bin/wayland-scanner'

[built-in options]
c_args = ['-isystem', '$SYSROOT/usr/include', '-isystem', '$SYSROOT/usr/include/aarch64-linux-gnu', '-ffile-prefix-map=$SRC=/mesa']
cpp_args = ['-isystem', '$SYSROOT/usr/include', '-isystem', '$SYSROOT/usr/include/aarch64-linux-gnu', '-ffile-prefix-map=$SRC=/mesa']
c_link_args = ['-L$SYSROOT/usr/lib/aarch64-linux-gnu', '-Wl,-rpath-link,$SYSROOT/usr/lib/aarch64-linux-gnu']
cpp_link_args = ['-L$SYSROOT/usr/lib/aarch64-linux-gnu', '-Wl,-rpath-link,$SYSROOT/usr/lib/aarch64-linux-gnu']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[properties]
sys_root = '$SYSROOT'
pkg_config_libdir = '$SYSROOT/usr/lib/aarch64-linux-gnu/pkgconfig:$SYSROOT/usr/share/pkgconfig'
EOF

echo "=== [4/6] Configuring & compiling Mesa ${MESA_VERSION} (Freedreno + Turnip, LLVM-free) ==="
export PYTHONHASHSEED=0
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/aarch64-linux-gnu/pkgconfig:$SYSROOT/usr/share/pkgconfig"
unset PKG_CONFIG_PATH || true

"$MESON" setup "$BUILD" "$SRC" \
    --cross-file "$MESA_WORK/arm64-resolute-cross.ini" \
    --prefix=/usr \
    --libdir=lib/aarch64-linux-gnu \
    --buildtype=release \
    --optimization=2 \
    --wrap-mode=nofallback \
    -Db_ndebug=true \
    -Db_lto=false \
    -Dgallium-drivers=freedreno,softpipe \
    -Dvulkan-drivers=freedreno \
    -Dvulkan-manifest-per-architecture=false \
    -Dfreedreno-kmds=msm \
    -Dplatforms=wayland,x11 \
    -Degl=enabled \
    -Dgbm=enabled \
    -Dglx=dri \
    -Dglvnd=enabled \
    -Dgles1=disabled \
    -Dgles2=enabled \
    -Dllvm=disabled \
    -Dgallium-va=disabled \
    -Dvideo-codecs=[] \
    -Dvalgrind=disabled \
    -Dbuild-tests=false \
    -Dspirv-tools=disabled \
    -Dlibunwind=disabled \
    -Dlmsensors=disabled

ninja -C "$BUILD" -j"$JOBS"

echo "=== [5/6] Staging & verifying Adreno 825 device entry ==="
"$MESON" install -C "$BUILD" --no-rebuild --destdir "$STAGE"
grep -n -C 2 "Adreno (TM) 825" "$BUILD/src/freedreno/common/freedreno_devices.h"

echo "=== [6/6] Packaging $TARBALL_OUT ==="
tar --owner=0 --group=0 -czf "$TARBALL_OUT" -C "$STAGE" .
ls -lh "$TARBALL_OUT"
echo "YUPEI_MESA_BUILD_COMPLETE"
