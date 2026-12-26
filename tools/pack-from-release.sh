#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble a ready-to-flash Skyward Ubuntu 26.04 ZIP directly from the
# open-source prebuilt Release archives + user-extracted device firmware,
# without requiring any cross-compiler toolchain (GCC/G++/Meson/m4).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
RELEASE_DIR="${RELEASE_DIR:-$WORKDIR/release}"
FIRMWARE_DIR="${FIRMWARE_DIR:-$WORKDIR/firmware}"
SQUASHFS="${SQUASHFS:-$WORKDIR/downloads/ubuntu-desktop.squashfs}"
OUT_DIR="${OUT_DIR:-$WORKDIR/out/skyward}"
SKIP_CHROOT_APT=0
MKBOOTIMG="${MKBOOTIMG:-}"
AVBTOOL="${AVBTOOL:-}"
UFDT_APPLY="${UFDT_APPLY:-}"
BUSYBOX_ARM64="${BUSYBOX_ARM64:-}"

usage() {
    cat <<EOF
Usage: $(basename "$0") --release-dir <dir> --firmware-dir <dir> --squashfs <path> [options]

Assemble ubuntu-26.04-yupei-skyward.zip from official GitHub Release prebuilt
open-source archives (no kernel/Mesa/C++ cross-compilation needed).

Options:
  --release-dir <dir>    Directory containing downloaded Release archives & SHA256SUMS.assets
  --firmware-dir <dir>   Directory populated by tools/extract-firmware.sh
  --squashfs <path>      Ubuntu 26.04 ARM64 desktop squashfs
  --workdir <dir>        Working directory (default: $WORKDIR)
  --out <dir>            Output directory (default: $OUT_DIR)
  --mkbootimg <path>     Path to AOSP mkbootimg.py (optional, auto-detected)
  --avbtool <path>       Path to AOSP avbtool.py (optional, auto-detected)
  --ufdt <path>          Path to ufdt_apply_overlay (optional, auto-detected)
  --busybox <path>       Path to static aarch64 busybox (optional, auto-detected)
  --skip-chroot-apt      Skip chroot apt-get step
  -h, --help             Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --release-dir)     RELEASE_DIR="$2"; shift 2 ;;
        --firmware-dir)    FIRMWARE_DIR="$2"; shift 2 ;;
        --squashfs)        SQUASHFS="$2"; shift 2 ;;
        --workdir)         WORKDIR="$2"; shift 2 ;;
        --out)             OUT_DIR="$2"; shift 2 ;;
        --mkbootimg)       MKBOOTIMG="$2"; shift 2 ;;
        --avbtool)         AVBTOOL="$2"; shift 2 ;;
        --ufdt)            UFDT_APPLY="$2"; shift 2 ;;
        --busybox)         BUSYBOX_ARM64="$2"; shift 2 ;;
        --skip-chroot-apt) SKIP_CHROOT_APT=1; shift ;;
        -h|--help)         usage; exit 0 ;;
        *)                 echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[ -d "$RELEASE_DIR" ] || { echo "ERROR: Release directory not found: $RELEASE_DIR" >&2; exit 1; }

if [ -f "$RELEASE_DIR/SHA256SUMS.assets" ]; then
    echo "=== [1/4] Verifying Release archives against SHA256SUMS.assets ==="
    (cd "$RELEASE_DIR" && sha256sum -c SHA256SUMS.assets)
fi

shopt -s nullglob
KERNEL_TGZ=("$RELEASE_DIR"/yupei-ubuntu-*-kernel-modules.tar.gz)
MESA_TGZ=("$RELEASE_DIR"/yupei-ubuntu-*-mesa-*-arm64.tar.gz)
USERSPACE_TGZ=("$RELEASE_DIR"/yupei-ubuntu-*-userspace-tools.tar.gz)
shopt -u nullglob

[ "${#KERNEL_TGZ[@]}" -ge 1 ] || { echo "ERROR: Missing yupei-ubuntu-*-kernel-modules.tar.gz in $RELEASE_DIR" >&2; exit 1; }
[ "${#MESA_TGZ[@]}" -ge 1 ] || { echo "ERROR: Missing yupei-ubuntu-*-mesa-*-arm64.tar.gz in $RELEASE_DIR" >&2; exit 1; }
[ "${#USERSPACE_TGZ[@]}" -ge 1 ] || { echo "ERROR: Missing yupei-ubuntu-*-userspace-tools.tar.gz in $RELEASE_DIR" >&2; exit 1; }

STAGE_DIR="$WORKDIR/release-unpacked"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/kernel" "$STAGE_DIR/userspace"

echo "=== [2/4] Unpacking open-source Release archives ==="
tar -xzf "${KERNEL_TGZ[0]}" -C "$STAGE_DIR/kernel"
tar -xzf "${USERSPACE_TGZ[0]}" -C "$STAGE_DIR/userspace"

echo "=== [3/4] Isolating your stock DTBO & signing boot/init_boot/vendor_boot locally ==="
BOOT_ARGS=(
    --workdir "$WORKDIR"
    --firmware-dir "$FIRMWARE_DIR"
    --prebuilt-kernel-dir "$STAGE_DIR/kernel"
    --out-boot "$WORKDIR/out/boot"
    --out-mods "$WORKDIR/out/modules"
)
[ -n "$MKBOOTIMG" ] && BOOT_ARGS+=(--mkbootimg "$MKBOOTIMG")
[ -n "$AVBTOOL" ] && BOOT_ARGS+=(--avbtool "$AVBTOOL")
[ -n "$UFDT_APPLY" ] && BOOT_ARGS+=(--ufdt "$UFDT_APPLY")
[ -n "$BUSYBOX_ARM64" ] && BOOT_ARGS+=(--busybox "$BUSYBOX_ARM64")
"$REPO_ROOT/tools/build-kernel.sh" "${BOOT_ARGS[@]}"

echo "=== [4/4] Assembling Skyward-flashable Ubuntu 26.04 ZIP ==="
UBUNTU_ARGS=(
    --workdir "$WORKDIR"
    --squashfs "$SQUASHFS"
    --firmware-dir "$FIRMWARE_DIR"
    --boot-dir "$WORKDIR/out/boot"
    --mods-dir "$WORKDIR/out/modules"
    --mesa-tarball "${MESA_TGZ[0]}"
    --prebuilt-userspace-dir "$STAGE_DIR/userspace"
    --out "$OUT_DIR"
)
[ "$SKIP_CHROOT_APT" -eq 1 ] && UBUNTU_ARGS+=(--skip-chroot-apt)
"$REPO_ROOT/tools/build-ubuntu-skyward.sh" "${UBUNTU_ARGS[@]}"
