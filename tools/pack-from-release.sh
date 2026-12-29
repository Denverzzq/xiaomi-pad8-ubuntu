#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble a ready-to-flash Skyward Ubuntu 26.04 ZIP directly from the
# open-source prebuilt Release archives + user-extracted device firmware +
# official Ubuntu 26.04 ARM64 Desktop ISO (or merged squashfs), without
# requiring any cross-compiler toolchain or external AOSP/busybox downloads.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
RELEASE_DIR="${RELEASE_DIR:-}"
FIRMWARE_DIR="${FIRMWARE_DIR:-}"
UBUNTU_ISO="${UBUNTU_ISO:-}"
SQUASHFS="${SQUASHFS:-}"
OUT_DIR="${OUT_DIR:-}"
SKIP_CHROOT_APT=0
MKBOOTIMG="${MKBOOTIMG:-}"
AVBTOOL="${AVBTOOL:-}"
UFDT_APPLY="${UFDT_APPLY:-}"
BUSYBOX_ARM64="${BUSYBOX_ARM64:-}"

abspath() {
    if command -v realpath >/dev/null 2>&1; then
        realpath -m "$1"
    else
        python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$1"
    fi
}

usage() {
    cat <<EOF
Usage: $(basename "$0") --release-dir <dir> --firmware-dir <dir> (--ubuntu-iso <iso> | --squashfs <sqfs>) [options]

Assemble ubuntu-26.04-yupei-skyward.zip from official GitHub Release prebuilt
open-source archives (no kernel/Mesa/C++ cross-compilation or AOSP downloads needed).

Options:
  --release-dir <dir>    Directory containing downloaded Release archives & SHA256SUMS.assets
  --firmware-dir <dir>   Directory populated by tools/extract-firmware.sh
  --ubuntu-iso <path>    Official ubuntu-26.04-desktop-arm64.iso (recommended)
  --squashfs <path>      Pre-merged Ubuntu 26.04 ARM64 desktop squashfs (alternative)
  --workdir <dir>        Working directory (default: $WORKDIR)
  --out <dir>            Output directory (default: \$WORKDIR/out/skyward)
  --mkbootimg <path>     Override mkbootimg.py (bundled in Release userspace-tools)
  --avbtool <path>       Override avbtool.py (bundled in Release userspace-tools)
  --ufdt <path>          Override ufdt_apply_overlay (bundled in Release userspace-tools)
  --busybox <path>       Override static aarch64 busybox (bundled in Release userspace-tools)
  --skip-chroot-apt      Skip chroot apt-get step
  -h, --help             Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --release-dir)     RELEASE_DIR="$2"; shift 2 ;;
        --firmware-dir)    FIRMWARE_DIR="$2"; shift 2 ;;
        --ubuntu-iso)      UBUNTU_ISO="$2"; shift 2 ;;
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

WORKDIR="$(abspath "$WORKDIR")"
: "${RELEASE_DIR:=$WORKDIR/release}"
: "${FIRMWARE_DIR:=$WORKDIR/firmware}"
: "${OUT_DIR:=$WORKDIR/out/skyward}"

RELEASE_DIR="$(abspath "$RELEASE_DIR")"
FIRMWARE_DIR="$(abspath "$FIRMWARE_DIR")"
OUT_DIR="$(abspath "$OUT_DIR")"
[ -n "$UBUNTU_ISO" ] && UBUNTU_ISO="$(abspath "$UBUNTU_ISO")"
[ -n "$SQUASHFS" ] && SQUASHFS="$(abspath "$SQUASHFS")"
[ -n "$MKBOOTIMG" ] && MKBOOTIMG="$(abspath "$MKBOOTIMG")"
[ -n "$AVBTOOL" ] && AVBTOOL="$(abspath "$AVBTOOL")"
[ -n "$UFDT_APPLY" ] && UFDT_APPLY="$(abspath "$UFDT_APPLY")"
[ -n "$BUSYBOX_ARM64" ] && BUSYBOX_ARM64="$(abspath "$BUSYBOX_ARM64")"

[ -d "$RELEASE_DIR" ] || { echo "ERROR: Release directory not found: $RELEASE_DIR" >&2; exit 1; }
if [ -z "$UBUNTU_ISO" ] && [ -z "$SQUASHFS" ]; then
    echo "ERROR: Please specify --ubuntu-iso /path/to/ubuntu-26.04-desktop-arm64.iso (or --squashfs)." >&2
    exit 1
fi

if [ -f "$RELEASE_DIR/SHA256SUMS.assets" ]; then
    echo "=== [1/4] Verifying Release archives against SHA256SUMS.assets ==="
    (cd "$RELEASE_DIR" && sha256sum -c SHA256SUMS.assets)
fi

pick_latest_archive() {
    local label="$1"
    shift
    local matches=("$@")
    if [ "${#matches[@]}" -eq 0 ]; then
        echo "ERROR: Missing $label in $RELEASE_DIR" >&2
        exit 1
    fi
    local chosen
    chosen="$(printf '%s\n' "${matches[@]}" | sort -V | tail -n 1)"
    if [ "${#matches[@]}" -gt 1 ]; then
        echo "Note: multiple $label archives found in $RELEASE_DIR; selecting newest: $(basename "$chosen")" >&2
    fi
    printf '%s\n' "$chosen"
}

shopt -s nullglob
KERNEL_TGZ_LIST=("$RELEASE_DIR"/yupei-ubuntu-*-kernel-modules.tar.gz)
MESA_TGZ_LIST=("$RELEASE_DIR"/yupei-ubuntu-*-mesa-*-arm64.tar.gz)
USERSPACE_TGZ_LIST=("$RELEASE_DIR"/yupei-ubuntu-*-userspace-tools.tar.gz)
shopt -u nullglob

KERNEL_TGZ="$(pick_latest_archive "yupei-ubuntu-*-kernel-modules.tar.gz" "${KERNEL_TGZ_LIST[@]}")"
MESA_TGZ="$(pick_latest_archive "yupei-ubuntu-*-mesa-*-arm64.tar.gz" "${MESA_TGZ_LIST[@]}")"
USERSPACE_TGZ="$(pick_latest_archive "yupei-ubuntu-*-userspace-tools.tar.gz" "${USERSPACE_TGZ_LIST[@]}")"

STAGE_DIR="$WORKDIR/release-unpacked"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/kernel" "$STAGE_DIR/userspace"

echo "=== [2/4] Unpacking open-source Release archives ==="
tar -xzf "$KERNEL_TGZ" -C "$STAGE_DIR/kernel"
tar -xzf "$USERSPACE_TGZ" -C "$STAGE_DIR/userspace"

HOST_TOOLS="$STAGE_DIR/userspace/host-tools"
[ -z "$MKBOOTIMG" ] && [ -f "$HOST_TOOLS/mkbootimg.py" ] && MKBOOTIMG="$HOST_TOOLS/mkbootimg.py"
[ -z "$AVBTOOL" ] && [ -f "$HOST_TOOLS/avbtool.py" ] && AVBTOOL="$HOST_TOOLS/avbtool.py"
[ -z "$UFDT_APPLY" ] && [ -x "$HOST_TOOLS/ufdt_apply_overlay" ] && UFDT_APPLY="$HOST_TOOLS/ufdt_apply_overlay"
[ -z "$BUSYBOX_ARM64" ] && [ -x "$HOST_TOOLS/busybox-aarch64" ] && BUSYBOX_ARM64="$HOST_TOOLS/busybox-aarch64"

# Ensure private THP calibration JSON is generated from the user's extracted INI if missing
THP_INI="$FIRMWARE_DIR/thp-cfg/yupei_nova_csot_thp_config.ini"
THP_JSON="$FIRMWARE_DIR/thp-cfg/yupei-csot-calibration.json"
if [ ! -f "$THP_JSON" ] && [ -f "$THP_INI" ] && [ -f "$HOST_TOOLS/extract-thp-calibration.py" ]; then
    echo "Generating private $THP_JSON from user-extracted stock INI..."
    python3 "$HOST_TOOLS/extract-thp-calibration.py" --input "$THP_INI" --output "$THP_JSON"
fi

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
    --firmware-dir "$FIRMWARE_DIR"
    --boot-dir "$WORKDIR/out/boot"
    --mods-dir "$WORKDIR/out/modules"
    --mesa-tarball "$MESA_TGZ"
    --prebuilt-userspace-dir "$STAGE_DIR/userspace"
    --out "$OUT_DIR"
)
if [ -n "$UBUNTU_ISO" ]; then
    UBUNTU_ARGS+=(--ubuntu-iso "$UBUNTU_ISO")
else
    UBUNTU_ARGS+=(--squashfs "$SQUASHFS")
fi
[ "$SKIP_CHROOT_APT" -eq 1 ] && UBUNTU_ARGS+=(--skip-chroot-apt)
"$REPO_ROOT/tools/build-ubuntu-skyward.sh" "${UBUNTU_ARGS[@]}"
