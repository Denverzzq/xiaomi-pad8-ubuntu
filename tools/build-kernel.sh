#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build Linux 7.4-rc2 mainline kernel, persistent DTB, modules, initramfs, and
# AVB-signed Boot Image v4 trio (boot.img, init_boot.img, vendor_boot.img)
# for Xiaomi Pad 8 (yupei / SM8735P).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
FIRMWARE_DIR="${FIRMWARE_DIR:-}"
KERNEL_SRC="${KERNEL_SRC:-}"
OUT_BOOT="${OUT_BOOT:-}"
OUT_MODS="${OUT_MODS:-}"
KEY_DIR="${KEY_DIR:-}"
AVB_KEY="${AVB_KEY:-}"

UPSTREAM_KERNEL_URL="${UPSTREAM_KERNEL_URL:-https://github.com/yzddmr6/linux-sm8750.git}"
UPSTREAM_KERNEL_BASE="${UPSTREAM_KERNEL_BASE:-e87020348}"
JOBS="${JOBS:-$(nproc)}"

MKBOOTIMG="${MKBOOTIMG:-}"
AVBTOOL="${AVBTOOL:-}"
UFDT_APPLY="${UFDT_APPLY:-}"
BUSYBOX_ARM64="${BUSYBOX_ARM64:-}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --workdir <dir>        Working directory (default: $WORKDIR)
  --firmware-dir <dir>   Extracted firmware + stock-dt dir (default: \$WORKDIR/firmware)
  --out-boot <dir>       Output dir for boot/init_boot/vendor_boot (default: \$WORKDIR/out/boot)
  --out-mods <dir>       Output dir for installed kernel modules (default: \$WORKDIR/out/modules)
  --prebuilt-kernel-dir <dir>
                         Use prebuilt OSS kernel dir (Image, DTB, lib/modules) from Release
                         to skip kernel clone & cross-compilation
  --mkbootimg <path>     Path to AOSP mkbootimg.py (auto-detected if omitted)
  --avbtool <path>       Path to AOSP avbtool.py (auto-detected if omitted)
  --ufdt <path>          Path to ufdt_apply_overlay binary (auto-detected if omitted)
  --busybox <path>       Path to static aarch64 busybox binary (auto-detected if omitted)
  --skip-pack            Build kernel + DTB + modules only (skip boot image packing)
  -j, --jobs <N>         Parallel build jobs (default: $JOBS)
  -h, --help             Show this help message
EOF
}

abspath() {
    if command -v realpath >/dev/null 2>&1; then
        realpath -m "$1"
    else
        python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$1"
    fi
}

PREBUILT_KERNEL_DIR="${PREBUILT_KERNEL_DIR:-}"
SKIP_PACK=0
while [ $# -gt 0 ]; do
    case "$1" in
        --workdir)      WORKDIR="$2"; shift 2 ;;
        --firmware-dir) FIRMWARE_DIR="$2"; shift 2 ;;
        --out-boot)     OUT_BOOT="$2"; shift 2 ;;
        --out-mods)     OUT_MODS="$2"; shift 2 ;;
        --prebuilt-kernel-dir) PREBUILT_KERNEL_DIR="$2"; shift 2 ;;
        --mkbootimg)    MKBOOTIMG="$2"; shift 2 ;;
        --avbtool)      AVBTOOL="$2"; shift 2 ;;
        --ufdt)         UFDT_APPLY="$2"; shift 2 ;;
        --busybox)      BUSYBOX_ARM64="$2"; shift 2 ;;
        --skip-pack)    SKIP_PACK=1; shift ;;
        -j|--jobs)      JOBS="$2"; shift 2 ;;
        -h|--help)      usage; exit 0 ;;
        *)              echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

WORKDIR="$(abspath "$WORKDIR")"
: "${FIRMWARE_DIR:=$WORKDIR/firmware}"
: "${KERNEL_SRC:=$WORKDIR/linux-yupei}"
: "${OUT_BOOT:=$WORKDIR/out/boot}"
: "${OUT_MODS:=$WORKDIR/out/modules}"
: "${KEY_DIR:=$WORKDIR/keys}"
: "${AVB_KEY:=$KEY_DIR/avb-signing.pem}"

FIRMWARE_DIR="$(abspath "$FIRMWARE_DIR")"
KERNEL_SRC="$(abspath "$KERNEL_SRC")"
OUT_BOOT="$(abspath "$OUT_BOOT")"
OUT_MODS="$(abspath "$OUT_MODS")"
KEY_DIR="$(abspath "$KEY_DIR")"
AVB_KEY="$(abspath "$AVB_KEY")"
[ -n "$PREBUILT_KERNEL_DIR" ] && PREBUILT_KERNEL_DIR="$(abspath "$PREBUILT_KERNEL_DIR")"
[ -n "$MKBOOTIMG" ] && MKBOOTIMG="$(abspath "$MKBOOTIMG")"
[ -n "$AVBTOOL" ] && AVBTOOL="$(abspath "$AVBTOOL")"
[ -n "$UFDT_APPLY" ] && UFDT_APPLY="$(abspath "$UFDT_APPLY")"
[ -n "$BUSYBOX_ARM64" ] && BUSYBOX_ARM64="$(abspath "$BUSYBOX_ARM64")"

mkdir -p "$WORKDIR" "$OUT_BOOT" "$OUT_MODS" "$KEY_DIR"

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || { echo "ERROR: required command '$1' not found" >&2; exit 1; }
}

require_cmd python3
require_cmd openssl
require_cmd lz4

if [ -n "$PREBUILT_KERNEL_DIR" ]; then
    echo "=== [1-3/6] Using prebuilt open-source kernel & modules from $PREBUILT_KERNEL_DIR ==="
    IMAGE_PATH="$PREBUILT_KERNEL_DIR/Image"
    MAINLINE_DTB="$PREBUILT_KERNEL_DIR/sm8735-xiaomi-yupei-persistent.dtb"
    for req in "$IMAGE_PATH" "$MAINLINE_DTB"; do
        [ -f "$req" ] || { echo "ERROR: Missing $req in --prebuilt-kernel-dir" >&2; exit 1; }
    done
    [ -d "$PREBUILT_KERNEL_DIR/lib/modules" ] || { echo "ERROR: Missing lib/modules in --prebuilt-kernel-dir" >&2; exit 1; }
    rm -rf "$OUT_MODS/lib/modules"
    mkdir -p "$OUT_MODS/lib"
    cp -a "$PREBUILT_KERNEL_DIR/lib/modules" "$OUT_MODS/lib/"
else
    require_cmd git
    require_cmd make
    require_cmd aarch64-linux-gnu-gcc

    echo "=== [1/6] Preparing Linux kernel source at $KERNEL_SRC ==="
    PATCH_LIST=("$REPO_ROOT/patches/kernel/"*.patch)
    PATCH_SIG="$(sha256sum "${PATCH_LIST[@]}" | sha256sum | awk '{print $1}')"
    PATCH_STAMP="$KERNEL_SRC/.yupei-patches-sha256"
    if [ ! -d "$KERNEL_SRC/.git" ]; then
        echo "Cloning $UPSTREAM_KERNEL_URL..."
        git clone "$UPSTREAM_KERNEL_URL" "$KERNEL_SRC"
        git -C "$KERNEL_SRC" checkout -b yupei-mainline "$UPSTREAM_KERNEL_BASE"
        echo "Applying ${#PATCH_LIST[@]} Xiaomi Pad 8 (yupei) kernel patches..."
        git -C "$KERNEL_SRC" -c user.name="yupei-builder" -c user.email="builder@localhost" \
            am "${PATCH_LIST[@]}"
        printf '%s\n' "$PATCH_SIG" > "$PATCH_STAMP"
    else
        echo "Using existing kernel checkout at $KERNEL_SRC (HEAD=$(git -C "$KERNEL_SRC" rev-parse --short HEAD))."
        KERNEL_GIT_DIR="$(git -C "$KERNEL_SRC" rev-parse --absolute-git-dir)"
        if [ -d "$KERNEL_GIT_DIR/rebase-apply" ]; then
            echo "Detected interrupted git am session in $KERNEL_SRC — aborting before re-applying patches..."
            git -C "$KERNEL_SRC" am --abort
            rm -f "$PATCH_STAMP"
        fi
        CUR_SIG="$(cat "$PATCH_STAMP" 2>/dev/null || true)"
        if [ "$CUR_SIG" != "$PATCH_SIG" ]; then
            if [ -n "$(git -C "$KERNEL_SRC" status --porcelain --untracked-files=no)" ]; then
                echo "ERROR: $KERNEL_SRC has uncommitted changes and patch series changed; commit/stash or remove $KERNEL_SRC." >&2
                exit 1
            fi
            echo "Patch series updated or incomplete — re-applying all ${#PATCH_LIST[@]} patches onto $UPSTREAM_KERNEL_BASE..."
            git -C "$KERNEL_SRC" checkout -B yupei-mainline "$UPSTREAM_KERNEL_BASE"
            git -C "$KERNEL_SRC" -c user.name="yupei-builder" -c user.email="builder@localhost" \
                am "${PATCH_LIST[@]}"
            printf '%s\n' "$PATCH_SIG" > "$PATCH_STAMP"
        fi
    fi

    echo "=== [2/6] Configuring and cross-compiling Image, DTB, and modules ($JOBS jobs) ==="
    cp -f "$REPO_ROOT/configs/yupei-persistent.config" "$KERNEL_SRC/.config"
    make -C "$KERNEL_SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
    make -C "$KERNEL_SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$JOBS" \
        Image qcom/sm8735-xiaomi-yupei-persistent.dtb modules

    echo "=== [3/6] Installing kernel modules into $OUT_MODS ==="
    rm -rf "$OUT_MODS/lib/modules"
    make -C "$KERNEL_SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
        INSTALL_MOD_PATH="$OUT_MODS" INSTALL_MOD_STRIP=1 modules_install
    rm -f "$OUT_MODS/lib/modules/"*/build "$OUT_MODS/lib/modules/"*/source

    IMAGE_PATH="$KERNEL_SRC/arch/arm64/boot/Image"
    MAINLINE_DTB="$KERNEL_SRC/arch/arm64/boot/dts/qcom/sm8735-xiaomi-yupei-persistent.dtb"
fi

if [ "$SKIP_PACK" -eq 1 ]; then
    echo "Skipping boot image packing (--skip-pack)."
    ls -lh "$IMAGE_PATH" "$MAINLINE_DTB"
    exit 0
fi

# Locate required Android boot image tools
find_tool() {
    local current="$1"
    shift
    if [ -n "$current" ] && [ -e "$current" ]; then
        echo "$current"
        return 0
    fi
    for cand in "$@"; do
        if [ -e "$cand" ]; then
            echo "$cand"
            return 0
        fi
    done
    return 1
}

UFDT_APPLY="$(find_tool "$UFDT_APPLY" \
    "$(command -v ufdt_apply_overlay 2>/dev/null || true)" \
    "$WORKDIR/tools/ufdt_apply_overlay" \
    "$WORKDIR/xiaomipad-8pro-mainline/tools/local/ufdt_apply_overlay")" || {
    echo "ERROR: ufdt_apply_overlay not found. Build libufdt or pass --ufdt <path>." >&2
    exit 1
}

MKBOOTIMG="$(find_tool "$MKBOOTIMG" \
    "$(command -v mkbootimg 2>/dev/null || true)" \
    "$(command -v mkbootimg.py 2>/dev/null || true)" \
    "$WORKDIR/tools/aosp-mkbootimg/mkbootimg.py")" || {
    echo "ERROR: AOSP mkbootimg.py not found. Clone platform/system/tools/mkbootimg or pass --mkbootimg <path>." >&2
    exit 1
}

AVBTOOL="$(find_tool "$AVBTOOL" \
    "$(command -v avbtool 2>/dev/null || true)" \
    "$(command -v avbtool.py 2>/dev/null || true)" \
    "$WORKDIR/tools/avb/avbtool.py")" || {
    echo "ERROR: AOSP avbtool.py not found. Fetch platform/external/avb/avbtool.py or pass --avbtool <path>." >&2
    exit 1
}

BUSYBOX_ARM64="$(find_tool "$BUSYBOX_ARM64" \
    "$WORKDIR/tools/busybox-arm64/usr/bin/busybox" \
    "$WORKDIR/tools/busybox-aarch64")" || {
    echo "ERROR: Static ARM64 busybox binary not found. Place static aarch64 busybox at" >&2
    echo "       $WORKDIR/tools/busybox-aarch64 or pass --busybox <path>." >&2
    exit 1
}

STOCK_BASE_DTB="$FIRMWARE_DIR/stock-dt/stock-base.dtb"
STOCK_OVERLAY_DTBO="$FIRMWARE_DIR/stock-dt/yupei-dtbo.dtbo"
for req in "$STOCK_BASE_DTB" "$STOCK_OVERLAY_DTBO"; do
    if [ ! -f "$req" ]; then
        echo "ERROR: Missing stock DT input: $req" >&2
        echo "       Run tools/extract-firmware.sh first." >&2
        exit 1
    fi
done

echo "=== [4/6] Preparing overlay-isolated boot DTB via prepare-boot-dtb-yupei.py ==="
DTB_STAGE="$OUT_BOOT/dtb-stage"
rm -rf "$DTB_STAGE"
python3 "$REPO_ROOT/tools/prepare-boot-dtb-yupei.py" \
    --mainline-dtb "$MAINLINE_DTB" \
    --stock-base "$STOCK_BASE_DTB" \
    --stock-overlay "$STOCK_OVERLAY_DTBO" \
    --ufdt "$UFDT_APPLY" \
    --output "$DTB_STAGE"
BOOT_DTB="$DTB_STAGE/yupei-boot.dtb"

echo "=== [5/6] Building Skyward initramfs-skyward.cpio.lz4 ==="
INITRAMFS_LIST="$OUT_BOOT/initramfs.list"
cat > "$INITRAMFS_LIST" <<EOF
dir . 0755 0 0
dir /bin 0755 0 0
dir /dev 0755 0 0
dir /proc 0755 0 0
dir /sys 0755 0 0
dir /tmp 0755 0 0
dir /newroot 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
file /init $REPO_ROOT/userspace/initramfs/init 0755 0 0
file /bin/busybox $BUSYBOX_ARM64 0755 0 0
slink /bin/sh busybox 0777 0 0
slink /bin/mount busybox 0777 0 0
slink /bin/umount busybox 0777 0 0
slink /bin/mkdir busybox 0777 0 0
slink /bin/cat busybox 0777 0 0
slink /bin/sleep busybox 0777 0 0
slink /bin/ln busybox 0777 0 0
slink /bin/ls busybox 0777 0 0
slink /bin/mknod busybox 0777 0 0
slink /bin/switch_root busybox 0777 0 0
slink /bin/reboot busybox 0777 0 0
slink /bin/poweroff busybox 0777 0 0
slink /bin/sync busybox 0777 0 0
slink /bin/dmesg busybox 0777 0 0
slink /bin/echo busybox 0777 0 0
slink /bin/grep busybox 0777 0 0
slink /bin/sed busybox 0777 0 0
slink /bin/tr busybox 0777 0 0
slink /bin/dd busybox 0777 0 0
slink /bin/printf busybox 0777 0 0
slink /bin/cut busybox 0777 0 0
slink /bin/chmod busybox 0777 0 0
EOF

pack_cpio_list() {
    local list_file="$1"
    local out_lz4="$2"
    local gen="$KERNEL_SRC/usr/gen_init_cpio"
    if [ -x "$gen" ]; then
        "$gen" "$list_file" | lz4 -l -12 --favor-decSpeed -c > "$out_lz4"
    else
        # Pure-Python newc CPIO writer (works without kernel source tree)
        python3 - "$list_file" <<'PY' | lz4 -l -12 --favor-decSpeed -c > "$out_lz4"
import sys, pathlib

def emit(name, mode, uid, gid, data=b"", rdev_maj=0, rdev_min=0, ino=1):
    name = name.lstrip("/")
    if not name or name == ".":
        return b""
    nb = name.encode("utf-8") + b"\x00"
    nlink = 2 if (mode & 0o170000) == 0o040000 else 1
    hdr = (
        f"070701{ino:08x}{mode:08x}{uid:08x}{gid:08x}{nlink:08x}"
        f"{0:08x}{len(data):08x}{0:08x}{0:08x}{rdev_maj:08x}{rdev_min:08x}"
        f"{len(nb):08x}{0:08x}"
    ).encode("ascii")
    out = hdr + nb
    out += b"\x00" * ((4 - len(out) % 4) % 4)
    out += data
    out += b"\x00" * ((4 - len(out) % 4) % 4)
    return out

ino = 721
buf = bytearray()
for raw in pathlib.Path(sys.argv[1]).read_text().splitlines():
    parts = raw.split()
    if not parts or parts[0].startswith("#"):
        continue
    kind = parts[0]
    if kind == "dir":
        buf += emit(parts[1], 0o040000 | int(parts[2], 8), int(parts[3]), int(parts[4]), ino=ino)
    elif kind == "nod":
        t = 0o020000 if parts[5] == "c" else 0o060000
        buf += emit(parts[1], t | int(parts[2], 8), int(parts[3]), int(parts[4]), rdev_maj=int(parts[6]), rdev_min=int(parts[7]), ino=ino)
    elif kind == "file":
        data = pathlib.Path(parts[2]).read_bytes()
        buf += emit(parts[1], 0o100000 | int(parts[3], 8), int(parts[4]), int(parts[5]), data=data, ino=ino)
    elif kind == "slink":
        buf += emit(parts[1], 0o120000 | int(parts[3], 8), int(parts[4]), int(parts[5]), data=parts[2].encode("utf-8"), ino=ino)
    ino += 1
buf += emit("TRAILER!!!", 0, 0, 0, ino=0)
sys.stdout.buffer.write(buf)
PY
    fi
}

pack_cpio_list "$INITRAMFS_LIST" "$OUT_BOOT/initramfs-skyward.cpio.lz4"

printf 'dir . 0755 0 0\n' > "$OUT_BOOT/vendor-empty.list"
pack_cpio_list "$OUT_BOOT/vendor-empty.list" "$OUT_BOOT/vendor-ramdisk-empty.cpio.lz4"
printf 'yupei.boot=skyward\n' > "$OUT_BOOT/vendor-bootconfig.txt"

echo "=== [6/6] Packing & AVB-signing Boot Image v4 trio (boot, init_boot, vendor_boot) ==="
if [ ! -f "$AVB_KEY" ]; then
    echo "Generating local 4096-bit RSA AVB signing key at $AVB_KEY..."
    openssl genrsa -out "$AVB_KEY" 4096
    chmod 0600 "$AVB_KEY"
fi

run_mkbootimg() {
    if [[ "$MKBOOTIMG" == *.py ]]; then
        python3 "$MKBOOTIMG" "$@"
    else
        "$MKBOOTIMG" "$@"
    fi
}

run_avbtool() {
    if [[ "$AVBTOOL" == *.py ]]; then
        python3 "$AVBTOOL" "$@"
    else
        "$AVBTOOL" "$@"
    fi
}

KERNEL_CMDLINE="rdinit=/init console=tty0 loglevel=4 log_buf_len=2M panic=15 deferred_probe_timeout=-1 clk_ignore_unused pd_ignore_unused bootconfig"

# 1. boot.img (96 MiB = 100663296 bytes)
run_mkbootimg \
    --header_version 4 \
    --kernel "$IMAGE_PATH" \
    --cmdline "$KERNEL_CMDLINE" \
    --os_version 15.0.0 \
    --os_patch_level 2026-09 \
    -o "$OUT_BOOT/boot.raw.img"
cp -f "$OUT_BOOT/boot.raw.img" "$OUT_BOOT/boot.img"
run_avbtool add_hash_footer \
    --image "$OUT_BOOT/boot.img" \
    --partition_name boot \
    --partition_size 100663296 \
    --algorithm SHA256_RSA4096 \
    --key "$AVB_KEY" \
    --rollback_index 1788220800 \
    --prop com.android.build.boot.os_version:15 \
    --prop com.android.build.boot.security_patch:2026-09-01 \
    --prop com.android.build.boot.fingerprint:Xiaomi/yupei/yupei:15/AQ3A.250226.002/OS4.0.12.0.XPZCN:user/release-keys

# 2. init_boot.img (8 MiB = 8388608 bytes)
run_mkbootimg \
    --header_version 4 \
    --ramdisk "$OUT_BOOT/initramfs-skyward.cpio.lz4" \
    --os_version 15.0.0 \
    --os_patch_level 2026-09 \
    -o "$OUT_BOOT/init_boot.raw.img"
cp -f "$OUT_BOOT/init_boot.raw.img" "$OUT_BOOT/init_boot.img"
run_avbtool add_hash_footer \
    --image "$OUT_BOOT/init_boot.img" \
    --partition_name init_boot \
    --partition_size 8388608 \
    --algorithm SHA256_RSA4096 \
    --key "$AVB_KEY" \
    --rollback_index 0 \
    --prop com.android.build.init_boot.os_version:17 \
    --prop com.android.build.init_boot.security_patch:2026-09-01 \
    --prop com.android.build.init_boot.fingerprint:Xiaomi/yupei/miproduct:17/CP2A.260605.016/OS4.0.12.0.XPZCNXM:user/release-keys

# 3. vendor_boot.img (96 MiB = 100663296 bytes)
run_mkbootimg \
    --header_version 4 \
    --pagesize 4096 \
    --base 0x10000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x01000000 \
    --tags_offset 0x00000100 \
    --dtb_offset 0x01f00000 \
    --dtb "$BOOT_DTB" \
    --vendor_ramdisk "$OUT_BOOT/vendor-ramdisk-empty.cpio.lz4" \
    --vendor_bootconfig "$OUT_BOOT/vendor-bootconfig.txt" \
    --vendor_boot "$OUT_BOOT/vendor_boot.raw.img"
cp -f "$OUT_BOOT/vendor_boot.raw.img" "$OUT_BOOT/vendor_boot.img"
run_avbtool add_hash_footer \
    --image "$OUT_BOOT/vendor_boot.img" \
    --partition_name vendor_boot \
    --partition_size 100663296 \
    --algorithm SHA256_RSA4096 \
    --key "$AVB_KEY" \
    --rollback_index 0 \
    --prop com.android.build.vendor_boot.fingerprint:Xiaomi/yupei/yupei:15/AQ3A.250226.002/OS4.0.12.0.XPZCN:user/release-keys

ls -lh "$OUT_BOOT/boot.img" "$OUT_BOOT/init_boot.img" "$OUT_BOOT/vendor_boot.img"
echo "YUPEI_KERNEL_AND_BOOT_BUILD_COMPLETE"
