#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble persistent Ubuntu 26.04 ARM64 rootfs & Skyward dual-boot ZIP64 package
# for Xiaomi Pad 8 (yupei / SM8735P / TunaP).
#
# Never confuse Xiaomi Pad 8 (yupei / SM8735P) with Pad 8 Pro (piano / SM8750).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
SQUASHFS="${SQUASHFS:-}"
UBUNTU_ISO="${UBUNTU_ISO:-}"
MODS_SRC="${MODS_SRC:-}"
BOOT_DIR="${BOOT_DIR:-}"
FIRMWARE_DIR="${FIRMWARE_DIR:-}"
MESA_TARBALL="${MESA_TARBALL:-}"
SENSORS_DEBS="${SENSORS_DEBS:-}"
SENSORS_RT="${SENSORS_RT:-}"
PREBUILT_USERSPACE_DIR="${PREBUILT_USERSPACE_DIR:-}"
REF_REPO="${REF_REPO:-}"
AUDIOREACH_REPO="${AUDIOREACH_REPO:-}"

BUILD_DIR="${BUILD_DIR:-}"
OUT_DIR="${OUT_DIR:-}"
ZIP_OUT="${ZIP_OUT:-}"
SYSTEM_VERSION="${SYSTEM_VERSION:-26.04-yupei}"
BT_LAA_ADDRESS="${BT_LAA_ADDRESS:-02:88:77:50:00:01}"

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    SUDO="sudo"
fi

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
  --workdir <dir>         Working directory (default: $WORKDIR)
  --ubuntu-iso <path>     Official ubuntu-26.04-desktop-arm64.iso (auto-extracts desktop layers)
  --squashfs <path>       Pre-merged Ubuntu 26.04 ARM64 desktop squashfs (alternative to --ubuntu-iso)
  --firmware-dir <dir>    Extracted firmware directory (default: \$WORKDIR/firmware)
  --boot-dir <dir>        Built boot/init_boot/vendor_boot dir (default: \$WORKDIR/out/boot)
  --mods-dir <dir>        Installed kernel modules dir (default: \$WORKDIR/out/modules)
  --mesa-tarball <path>   Built Mesa tarball (default: \$WORKDIR/out/mesa/yupei-mesa-26.2.6-arm64.tar.gz)
  --sensors-debs <dir>    Built yupei-sensors*.deb directory (default: \$WORKDIR/out/sensors/debs)
  --prebuilt-userspace-dir <dir>
                          Use prebuilt OSS userspace dir from Release to skip C/C++/m4 builds
  --ref-repo <dir>        xiaomipad-8pro-mainline checkout (default: \$WORKDIR/xiaomipad-8pro-mainline)
  --out <dir>             Output directory for Skyward ZIP (default: \$WORKDIR/out/skyward)
  --skip-chroot-apt       Skip chroot apt-get step (offline build)
  -h, --help              Show this help message
EOF
}

SKIP_CHROOT_APT=0
while [ $# -gt 0 ]; do
    case "$1" in
        --workdir)        WORKDIR="$2"; shift 2 ;;
        --ubuntu-iso)     UBUNTU_ISO="$2"; shift 2 ;;
        --squashfs)       SQUASHFS="$2"; shift 2 ;;
        --firmware-dir)   FIRMWARE_DIR="$2"; shift 2 ;;
        --boot-dir)       BOOT_DIR="$2"; shift 2 ;;
        --mods-dir)       MODS_SRC="$2"; shift 2 ;;
        --mesa-tarball)   MESA_TARBALL="$2"; shift 2 ;;
        --sensors-debs)   SENSORS_DEBS="$2"; shift 2 ;;
        --prebuilt-userspace-dir) PREBUILT_USERSPACE_DIR="$2"; shift 2 ;;
        --ref-repo)       REF_REPO="$2"; shift 2 ;;
        --out)            OUT_DIR="$2"; ZIP_OUT="$OUT_DIR/ubuntu-26.04-yupei-skyward.zip"; shift 2 ;;
        --skip-chroot-apt) SKIP_CHROOT_APT=1; shift ;;
        -h|--help)        usage; exit 0 ;;
        *)                echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

WORKDIR="$(abspath "$WORKDIR")"
: "${SQUASHFS:=$WORKDIR/downloads/ubuntu-desktop.squashfs}"
: "${MODS_SRC:=$WORKDIR/out/modules}"
: "${BOOT_DIR:=$WORKDIR/out/boot}"
: "${FIRMWARE_DIR:=$WORKDIR/firmware}"
: "${MESA_TARBALL:=$WORKDIR/out/mesa/yupei-mesa-26.2.6-arm64.tar.gz}"
: "${SENSORS_DEBS:=$WORKDIR/out/sensors/debs}"
: "${SENSORS_RT:=$WORKDIR/out/sensors/runtime-debs}"
: "${REF_REPO:=$WORKDIR/xiaomipad-8pro-mainline}"
: "${AUDIOREACH_REPO:=$WORKDIR/audioreach-topology}"
: "${BUILD_DIR:=$WORKDIR/rootfs-build}"
: "${OUT_DIR:=$WORKDIR/out/skyward}"

[ -n "$UBUNTU_ISO" ] && UBUNTU_ISO="$(abspath "$UBUNTU_ISO")"
SQUASHFS="$(abspath "$SQUASHFS")"
MODS_SRC="$(abspath "$MODS_SRC")"
BOOT_DIR="$(abspath "$BOOT_DIR")"
FIRMWARE_DIR="$(abspath "$FIRMWARE_DIR")"
MESA_TARBALL="$(abspath "$MESA_TARBALL")"
SENSORS_DEBS="$(abspath "$SENSORS_DEBS")"
SENSORS_RT="$(abspath "$SENSORS_RT")"
[ -n "$PREBUILT_USERSPACE_DIR" ] && PREBUILT_USERSPACE_DIR="$(abspath "$PREBUILT_USERSPACE_DIR")"
REF_REPO="$(abspath "$REF_REPO")"
AUDIOREACH_REPO="$(abspath "$AUDIOREACH_REPO")"
BUILD_DIR="$(abspath "$BUILD_DIR")"
OUT_DIR="$(abspath "$OUT_DIR")"
ROOTFS="$BUILD_DIR/rootfs"
ROOTFS_IMG="$BUILD_DIR/rootfs.img"
: "${ZIP_OUT:=$OUT_DIR/ubuntu-26.04-yupei-skyward.zip}"
ZIP_OUT="$(abspath "$ZIP_OUT")"

mkdir -p "$BUILD_DIR" "$OUT_DIR"

# Validate required build inputs upfront
if [ -n "$UBUNTU_ISO" ]; then
    [ -f "$UBUNTU_ISO" ] || { echo "ERROR: Ubuntu ISO not found: $UBUNTU_ISO" >&2; exit 1; }
else
    [ -f "$SQUASHFS" ] || { echo "ERROR: Missing --ubuntu-iso or --squashfs ($SQUASHFS)" >&2; exit 1; }
fi
for req in "$MESA_TARBALL" "$BOOT_DIR/boot.img" "$BOOT_DIR/init_boot.img" "$BOOT_DIR/vendor_boot.img"; do
    if [ ! -f "$req" ]; then
        echo "ERROR: Missing required input: $req" >&2
        exit 1
    fi
done
if [ ! -d "$MODS_SRC/lib/modules" ]; then
    echo "ERROR: Kernel modules directory missing: $MODS_SRC/lib/modules" >&2
    exit 1
fi

if [ -n "$PREBUILT_USERSPACE_DIR" ]; then
    echo "=== [0/7] Using prebuilt open-source userspace binaries from $PREBUILT_USERSPACE_DIR ==="
    SHIM_OUT="$PREBUILT_USERSPACE_DIR/bin/libyupei-llvm-generic.so"
    THP_OUT="$PREBUILT_USERSPACE_DIR/bin/yupei-thp-finger"
    TPLG_BIN="$PREBUILT_USERSPACE_DIR/audio/Xiaomi-Pad-8-tplg.bin"
    for req in "$SHIM_OUT" "$THP_OUT" "$TPLG_BIN"; do
        [ -f "$req" ] || { echo "ERROR: Missing $req in --prebuilt-userspace-dir" >&2; exit 1; }
    done
    if [ -d "$PREBUILT_USERSPACE_DIR/debs" ] && [ ! -d "$SENSORS_DEBS" ]; then
        SENSORS_DEBS="$PREBUILT_USERSPACE_DIR/debs"
    fi
else
    echo "=== [0/7] Building userspace binaries (libyupei-llvm-generic, yupei-thp-finger, audio topology) ==="
    SHIM_OUT="$BUILD_DIR/libyupei-llvm-generic.so"
    make -C "$REPO_ROOT/userspace/libyupei-llvm-generic" \
        CC=aarch64-linux-gnu-gcc \
        TARGET="$SHIM_OUT"

    THP_OUT="$BUILD_DIR/thp-build/yupei-thp-finger"
    if [ ! -d "$REF_REPO/device/piano-thp/src" ]; then
        echo "Cloning xiaomipad-8pro-mainline (for piano-thp C++20 core & audio M4 templates)..."
        git clone --depth=1 https://github.com/yzddmr6/xiaomipad-8pro-mainline.git "$REF_REPO"
    fi
    make -C "$REPO_ROOT/userspace/yupei-thp-finger" \
        CXX=aarch64-linux-gnu-g++ \
        PIANO_THP_SRC="$REF_REPO/device/piano-thp/src" \
        OUT="$BUILD_DIR/thp-build" \
        TARGET="$THP_OUT"

    TPLG_BIN="$BUILD_DIR/Xiaomi-Pad-8-tplg.bin"
    if [ ! -f "$TPLG_BIN" ]; then
        if [ ! -d "$AUDIOREACH_REPO/audioreach" ]; then
            echo "Cloning linux-msm/audioreach-topology..."
            git clone --depth=1 https://github.com/linux-msm/audioreach-topology.git "$AUDIOREACH_REPO"
        fi
        m4 -I "$REF_REPO/device/audio" -I "$AUDIOREACH_REPO" \
            "$REPO_ROOT/audio/Xiaomi-Pad-8.m4" > "$BUILD_DIR/Xiaomi-Pad-8.conf"
        alsatplg -c "$BUILD_DIR/Xiaomi-Pad-8.conf" -o "$TPLG_BIN"
    fi
fi

echo "=== [1/7] Unpacking Ubuntu 26.04 ARM64 Desktop Rootfs ==="
$SUDO rm -rf "$ROOTFS"
if [ -n "$UBUNTU_ISO" ]; then
    command -v 7z >/dev/null 2>&1 || { echo "ERROR: '7z' (p7zip-full) required to unpack --ubuntu-iso" >&2; exit 1; }
    ISO_LAYERS="$BUILD_DIR/iso-layers"
    mkdir -p "$ISO_LAYERS"
    ISO_META_FILE="$ISO_LAYERS/.iso-source"
    ISO_REAL="$(readlink -f "$UBUNTU_ISO" 2>/dev/null || echo "$UBUNTU_ISO")"
    ISO_SIG="$(stat -c '%s:%Y' "$UBUNTU_ISO" 2>/dev/null || echo "unknown")|$ISO_REAL"
    if [ ! -f "$ISO_META_FILE" ] || [ "$(cat "$ISO_META_FILE" 2>/dev/null || true)" != "$ISO_SIG" ]; then
        rm -f "$ISO_LAYERS/minimal.squashfs" "$ISO_LAYERS/minimal.squashfs.part" \
              "$ISO_LAYERS/minimal.standard.squashfs" "$ISO_LAYERS/minimal.standard.squashfs.part" \
              "$ISO_META_FILE"
    fi
    is_valid_squashfs() {
        local f="$1"
        [ -s "$f" ] || return 1
        local magic
        magic="$(od -An -tx1 -N4 "$f" 2>/dev/null | tr -d ' \n')"
        [ "$magic" = "68737173" ] || [ "$magic" = "73717368" ]
    }
    for layer in minimal minimal.standard; do
        layer_dst="$ISO_LAYERS/$layer.squashfs"
        layer_part="$layer_dst.part"
        if ! is_valid_squashfs "$layer_dst"; then
            rm -f "$layer_dst" "$layer_part"
            echo "  Extracting casper/$layer.squashfs from $(basename "$UBUNTU_ISO")..."
            if ! 7z x -so "$UBUNTU_ISO" "casper/$layer.squashfs" > "$layer_part"; then
                rm -f "$layer_part"
                echo "ERROR: failed to extract casper/$layer.squashfs from $UBUNTU_ISO" >&2
                exit 1
            fi
            if ! is_valid_squashfs "$layer_part"; then
                rm -f "$layer_part"
                echo "ERROR: casper/$layer.squashfs missing or invalid in $UBUNTU_ISO (use an Ubuntu 26.04 ARM64 Desktop ISO, not Server ISO)" >&2
                exit 1
            fi
            mv -f "$layer_part" "$layer_dst"
        fi
    done
    printf '%s\n' "$ISO_SIG" > "$ISO_META_FILE"
    # Mount both squashfs layers with overlayfs to preserve whiteouts/opaque dirs cleanly
    MNT_BASE="$BUILD_DIR/mnt-base"
    MNT_DESK="$BUILD_DIR/mnt-desk"
    MNT_OVL="$BUILD_DIR/mnt-ovl"
    mkdir -p "$MNT_BASE" "$MNT_DESK" "$MNT_OVL" "$ROOTFS"
    cleanup_iso_mnt() {
        $SUDO umount -lf "$MNT_OVL" "$MNT_DESK" "$MNT_BASE" 2>/dev/null || true
    }
    trap cleanup_iso_mnt EXIT
    $SUDO mount -t squashfs -o ro,loop "$ISO_LAYERS/minimal.squashfs" "$MNT_BASE"
    $SUDO mount -t squashfs -o ro,loop "$ISO_LAYERS/minimal.standard.squashfs" "$MNT_DESK"
    $SUDO mount -t overlay overlay -o "lowerdir=$MNT_DESK:$MNT_BASE" "$MNT_OVL"
    echo "  Copying merged Ubuntu 26.04 Desktop layers into $ROOTFS..."
    $SUDO cp -a "$MNT_OVL/." "$ROOTFS/"
    cleanup_iso_mnt
    trap - EXIT
else
    $SUDO unsquashfs -d "$ROOTFS" -f -no-progress "$SQUASHFS"
fi

$SUDO mkdir -p \
    "$ROOTFS/usr/lib/firmware" \
    "$ROOTFS/usr/lib/modules" \
    "$ROOTFS/usr/local/bin" \
    "$ROOTFS/usr/local/sbin" \
    "$ROOTFS/usr/local/libexec/piano" \
    "$ROOTFS/usr/share/alsa/ucm2/Qualcomm/sm8735/Xiaomi-Pad-8" \
    "$ROOTFS/usr/share/alsa/ucm2/conf.d/sm8735" \
    "$ROOTFS/usr/share/applications" \
    "$ROOTFS/usr/share/glib-2.0/schemas" \
    "$ROOTFS/etc/skel/Desktop" \
    "$ROOTFS/etc/pipewire/client.conf.d" \
    "$ROOTFS/etc/pipewire/pipewire-pulse.conf.d" \
    "$ROOTFS/etc/pipewire/pipewire.conf.d" \
    "$ROOTFS/etc/yupei" \
    "$ROOTFS/etc/gdm3" \
    "$ROOTFS/etc/tmpfiles.d" \
    "$ROOTFS/etc/sudoers.d" \
    "$ROOTFS/etc/cloud" \
    "$ROOTFS/etc/modules-load.d" \
    "$ROOTFS/etc/modprobe.d" \
    "$ROOTFS/etc/udev/rules.d" \
    "$ROOTFS/etc/environment.d" \
    "$ROOTFS/etc/sysctl.d" \
    "$ROOTFS/etc/NetworkManager/conf.d" \
    "$ROOTFS/etc/apt/preferences.d" \
    "$ROOTFS/etc/systemd/sleep.conf.d" \
    "$ROOTFS/etc/systemd/logind.conf.d" \
    "$ROOTFS/etc/systemd/system.conf.d" \
    "$ROOTFS/etc/systemd/user.conf.d" \
    "$ROOTFS/etc/systemd/system/bluetooth.service.d" \
    "$ROOTFS/etc/systemd/system/gdm.service.d" \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants" \
    "$ROOTFS/etc/systemd/system/local-fs.target.wants" \
    "$ROOTFS/usr/lib/systemd/system" \
    "$ROOTFS/var/lib/yupei/sensors" \
    "$ROOTFS/tmp/.X11-unix"

$SUDO chmod 1777 "$ROOTFS/tmp/.X11-unix"
$SUDO touch "$ROOTFS/etc/cloud/cloud-init.disabled"
$SUDO rm -f "$ROOTFS/etc/apt/sources.list.d/cdrom.sources"
$SUDO rm -f "$ROOTFS/var/lib/AccountsService/users/ubuntu"

echo "=== [2/7] Installing Modular Kernel Modules ==="
$SUDO rm -rf "$ROOTFS/usr/lib/modules/"*
$SUDO cp -a "$MODS_SRC/lib/modules/." "$ROOTFS/usr/lib/modules/"
$SUDO rm -f "$ROOTFS/usr/lib/modules/"*/build "$ROOTFS/usr/lib/modules/"*/source
$SUDO chown -R 0:0 "$ROOTFS/usr/lib/modules"

cat << 'EOF' | $SUDO tee "$ROOTFS/etc/modules-load.d/yupei.conf" >/dev/null
# Xiaomi Pad 8 (yupei / SM8735P) persistent firmware-dependent modules
qcom_pd_mapper
qcom_q6v5_pas
panel_novatek_nt36532
msm
qcom_iris
xiaomi_qbg
bq25980_charger
nt36532e_thp
hid_nanosic_wn8030
hci_uart
ath12k_wifi7
snd_soc_sia91xx
snd_soc_sc8280xp
ir_spi
sc96231_charger
cambistmclkcc_sm8735
camcc_sm8735
i2c_qcom_cci
ov08d10
ov13b10
cn3927
qcom_camss
EOF

cat << 'EOF' | $SUDO tee "$ROOTFS/etc/modprobe.d/blacklist-f2fs.conf" >/dev/null
# Prevent automatic udev/udisks probing of Android userdata (F2FS).
# yupei-switch-os loads f2fs explicitly via modprobe ONLY to mount PARTNAME=metadata.
blacklist f2fs
EOF

echo "=== [3/7] Installing User-Extracted Firmware into /usr/lib/firmware ==="
FW="$ROOTFS/usr/lib/firmware"
$SUDO mkdir -p \
    "$FW/qcom/sm8735/yupei" \
    "$FW/qca" \
    "$FW/ath12k/WCN7750/hw1.0" \
    "$FW/novatek/yupei" \
    "$FW/nanosic/yupei" \
    "$FW/si-in/yupei"

# GPU SQE/AQE/GMU
for f in gen80000_aqe.fw gen80000_sqe.fw gen80600_gmu.bin; do
    $SUDO cp -a "$FIRMWARE_DIR/qcom/$f" "$FW/qcom/$f"
done

# ADSP, WPSS, ZAP, VPU
$SUDO cp -a "$FIRMWARE_DIR/qcom/sm8735/yupei/"* "$FW/qcom/sm8735/yupei/"

# Bluetooth WCN7750
for f in ornbtfw10.mbn ornbtfw10.tlv ornnv10.bin; do
    $SUDO cp -a "$FIRMWARE_DIR/qca/$f" "$FW/qca/$f"
done

# Wi-Fi 7 WCN7750
for f in regdb.bin board.bin m3.bin aux_ucode.bin qdss.cfg; do
    $SUDO cp -a "$FIRMWARE_DIR/ath12k/WCN7750/hw1.0/$f" "$FW/ath12k/WCN7750/hw1.0/$f"
done

# Touch, Keyboard MCU, Quad Speakers, AudioReach Topology
$SUDO cp -a "$FIRMWARE_DIR/novatek/yupei/"*.bin "$FW/novatek/yupei/"
$SUDO cp -a "$FIRMWARE_DIR/nanosic/yupei/MCU_Upgrade.bin" "$FW/nanosic/yupei/MCU_Upgrade.bin"
$SUDO cp -a "$FIRMWARE_DIR/si-in/yupei/sipa.bin" "$FW/si-in/yupei/sipa.bin"
$SUDO cp -a "$TPLG_BIN" "$FW/qcom/sm8735/Xiaomi-Pad-8-tplg.bin"
$SUDO chown -R root:root "$FW"

echo "=== [4/7] Installing Mesa 26.2.6, Audio, Touch, Bluetooth, Sensors ==="
# Remove stock Ubuntu Freedreno Vulkan ICD(s) BEFORE extracting our custom Mesa tarball
# so we never delete a custom tarball's own Turnip ICD manifest.
$SUDO rm -f \
    "$ROOTFS/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json" \
    "$ROOTFS/usr/share/vulkan/icd.d/freedreno_icd.json"
$SUDO tar --no-same-owner -xzf "$MESA_TARBALL" -C "$ROOTFS"
# Pin stock Ubuntu Mesa packages to prevent `apt upgrade` from overwriting LLVM-free Mesa 26.2.6
$SUDO mkdir -p "$ROOTFS/etc/apt/preferences.d"
cat << 'MESAPINEOF' | $SUDO tee "$ROOTFS/etc/apt/preferences.d/99-yupei-hold-mesa" >/dev/null
Package: libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0 mesa-libgallium mesa-vulkan-drivers mesa-va-drivers mesa-vdpau-drivers
Pin: release *
Pin-Priority: -1
MESAPINEOF
$SUDO chmod 0644 "$ROOTFS/etc/apt/preferences.d/99-yupei-hold-mesa"

# Oryon LLVM generic shim
$SUDO install -o 0 -g 0 -m 0755 "$SHIM_OUT" "$ROOTFS/usr/local/libexec/piano/libyupei-llvm-generic.so"
printf 'LD_PRELOAD=/usr/local/libexec/piano/libyupei-llvm-generic.so\n' | $SUDO tee "$ROOTFS/etc/environment.d/50-yupei-llvmpipe.conf" >/dev/null
printf '[Service]\nEnvironment=LD_PRELOAD=/usr/local/libexec/piano/libyupei-llvm-generic.so\n' | $SUDO tee "$ROOTFS/etc/systemd/system/gdm.service.d/50-yupei-llvmpipe.conf" >/dev/null
printf '[Manager]\nDefaultEnvironment="LD_PRELOAD=/usr/local/libexec/piano/libyupei-llvm-generic.so"\n' | $SUDO tee "$ROOTFS/etc/systemd/user.conf.d/50-yupei-llvmpipe.conf" >/dev/null
printf 'kernel.printk = 3 4 1 3\n' | $SUDO tee "$ROOTFS/etc/sysctl.d/99-yupei.conf" >/dev/null

# Audio UCM2 + PipeWire 4ch upmix
$SUDO install -o 0 -g 0 -m 0644 "$REPO_ROOT/audio/ucm2/Qualcomm/sm8735/Xiaomi-Pad-8/Xiaomi-Pad-8.conf" "$ROOTFS/usr/share/alsa/ucm2/Qualcomm/sm8735/Xiaomi-Pad-8/Xiaomi-Pad-8.conf"
$SUDO install -o 0 -g 0 -m 0644 "$REPO_ROOT/audio/ucm2/Qualcomm/sm8735/Xiaomi-Pad-8/HiFi.conf" "$ROOTFS/usr/share/alsa/ucm2/Qualcomm/sm8735/Xiaomi-Pad-8/HiFi.conf"
$SUDO ln -sf "../../Qualcomm/sm8735/Xiaomi-Pad-8/Xiaomi-Pad-8.conf" "$ROOTFS/usr/share/alsa/ucm2/conf.d/sm8735/Xiaomi-Pad-8.conf"
for d in client.conf.d pipewire-pulse.conf.d pipewire.conf.d; do
    $SUDO install -o 0 -g 0 -m 0644 "$REPO_ROOT/audio/pipewire-4ch-upmix.conf" "$ROOTFS/etc/pipewire/$d/50-yupei-4ch-upmix.conf"
done

# NT36532E THP Touch Service (supports both CSOT and BOE panels)
$SUDO install -o 0 -g 0 -m 0755 "$THP_OUT" "$ROOTFS/usr/local/libexec/piano/yupei-thp-finger"
THP_CALIB_INSTALLED=0
for panel in csot boe; do
    if [ -f "$FIRMWARE_DIR/thp-cfg/yupei-${panel}-calibration.json" ]; then
        $SUDO install -o 0 -g 0 -m 0600 \
            "$FIRMWARE_DIR/thp-cfg/yupei-${panel}-calibration.json" \
            "$ROOTFS/usr/local/libexec/piano/yupei-${panel}-calibration.json"
        THP_CALIB_INSTALLED=1
    fi
done
if [ "$THP_CALIB_INSTALLED" -eq 0 ]; then
    echo "ERROR: Missing THP calibration JSON (expected yupei-csot-calibration.json or yupei-boe-calibration.json in $FIRMWARE_DIR/thp-cfg/)" >&2
    exit 1
fi

cat << 'THPWRAPEOF' | $SUDO tee "$ROOTFS/usr/local/libexec/piano/yupei-thp-wrapper" >/dev/null
#!/bin/sh
set -eu
BIN="/usr/local/libexec/piano/yupei-thp-finger"
DEV=""
i=0
while [ "$i" -lt 40 ]; do
    for cand in /dev/nvt-thp-*; do
        if [ -c "$cand" ]; then
            DEV="$cand"
            break
        fi
    done
    [ -n "$DEV" ] && break
    sleep 0.5
    i=$((i + 1))
done
if [ -z "$DEV" ]; then
    echo "yupei-thp-wrapper: timed out waiting for /dev/nvt-thp-* after 20s" >&2
    exit 1
fi
VENDOR="$(cat "/sys/class/misc/$(basename "$DEV")/device/panel_vendor" 2>/dev/null || true)"
CALIB=""
if [ "$VENDOR" = "boe" ] && [ -f "/usr/local/libexec/piano/yupei-boe-calibration.json" ]; then
    CALIB="/usr/local/libexec/piano/yupei-boe-calibration.json"
elif [ "$VENDOR" = "csot" ] && [ -f "/usr/local/libexec/piano/yupei-csot-calibration.json" ]; then
    CALIB="/usr/local/libexec/piano/yupei-csot-calibration.json"
elif [ -f "/usr/local/libexec/piano/yupei-csot-calibration.json" ]; then
    CALIB="/usr/local/libexec/piano/yupei-csot-calibration.json"
elif [ -f "/usr/local/libexec/piano/yupei-boe-calibration.json" ]; then
    CALIB="/usr/local/libexec/piano/yupei-boe-calibration.json"
else
    echo "yupei-thp-wrapper: no THP calibration JSON found in /usr/local/libexec/piano/" >&2
    exit 1
fi
echo "yupei-thp-wrapper: starting NT36532E THP daemon on $DEV (panel=${VENDOR:-unknown}, calib=$CALIB)" >&2
exec "$BIN" "$CALIB" "$DEV"
THPWRAPEOF
$SUDO chmod 0755 "$ROOTFS/usr/local/libexec/piano/yupei-thp-wrapper"

cat << 'THPEOF' | $SUDO tee "$ROOTFS/etc/systemd/system/yupei-thp.service" >/dev/null
[Unit]
Description=Xiaomi Pad 8 (yupei) Novatek NT36532E THP Touch Service
After=systemd-udevd.service systemd-modules-load.service

[Service]
Type=simple
ExecStart=/usr/local/libexec/piano/yupei-thp-wrapper
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
THPEOF
$SUDO ln -sf ../yupei-thp.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/yupei-thp.service"

# Bluetooth LAA address + MGMT helper + yupei-status
printf '%s\n' "$BT_LAA_ADDRESS" | $SUDO tee "$ROOTFS/etc/yupei/bluetooth-address" >/dev/null
$SUDO chmod 0644 "$ROOTFS/etc/yupei/bluetooth-address"
$SUDO install -o 0 -g 0 -m 0755 "$REPO_ROOT/userspace/scripts/yupei-bt-address" "$ROOTFS/usr/local/libexec/piano/yupei-bt-address"
cat << 'BTEOF' | $SUDO tee "$ROOTFS/etc/systemd/system/bluetooth.service.d/50-yupei-address.conf" >/dev/null
[Service]
ExecStartPre=/usr/local/libexec/piano/yupei-bt-address --timeout 25
BTEOF
if [ -f "$ROOTFS/etc/bluetooth/main.conf" ]; then
    $SUDO sed -i 's/^#AutoEnable=true/AutoEnable=true/' "$ROOTFS/etc/bluetooth/main.conf"
fi

$SUDO install -o 0 -g 0 -m 0755 "$REPO_ROOT/userspace/scripts/yupei-status" "$ROOTFS/usr/local/bin/yupei-status"

# ADSP SSC Sensors (.debs + optional open-source hexagonrpcd overlay + user-extracted configs)
if [ -n "$PREBUILT_USERSPACE_DIR" ] && [ -d "$PREBUILT_USERSPACE_DIR/hexagonrpcd-oss" ]; then
    echo "  Installing open-source hexagonrpcd overlay..."
    $SUDO cp -a --no-preserve=ownership "$PREBUILT_USERSPACE_DIR/hexagonrpcd-oss/." "$ROOTFS/"
fi
shopt -s nullglob
for deb in "$SENSORS_RT"/*.deb "$SENSORS_DEBS"/yupei-sensors_*.deb "$SENSORS_DEBS"/yupei-iio-sensor-proxy_*.deb; do
    echo "  Extracting $(basename "$deb")"
    $SUDO dpkg-deb -x "$deb" "$ROOTFS"
done
shopt -u nullglob
# Pin stock Ubuntu iio-sensor-proxy so apt upgrade does not overwrite libssc-enabled yupei-iio-sensor-proxy
cat << 'SENSPINEOF' | $SUDO tee "$ROOTFS/etc/apt/preferences.d/99-yupei-hold-sensors" >/dev/null
Package: iio-sensor-proxy
Pin: release *
Pin-Priority: -1
SENSPINEOF
$SUDO chmod 0644 "$ROOTFS/etc/apt/preferences.d/99-yupei-hold-sensors"
if [ -d "$FIRMWARE_DIR/sensors/odm_etc_sensors" ]; then
    $SUDO mkdir -p "$ROOTFS/usr/share/yupei/sensors/odm"
    $SUDO cp -a "$FIRMWARE_DIR/sensors/odm_etc_sensors/." "$ROOTFS/usr/share/yupei/sensors/odm/"
fi
if [ -d "$FIRMWARE_DIR/sensors/vendor_etc_sensors" ]; then
    $SUDO mkdir -p "$ROOTFS/usr/share/yupei/sensors/vendor"
    $SUDO cp -a "$FIRMWARE_DIR/sensors/vendor_etc_sensors/." "$ROOTFS/usr/share/yupei/sensors/vendor/"
fi
# Always provide the pristine stock-default seed directory expected by sensors-prepare
# (required for non-root --from-fastboot-rom builds and post-quarantine self-healing).
$SUDO mkdir -p "$ROOTFS/usr/share/yupei/sensors/registry/registry"
if [ -d "$ROOTFS/usr/share/yupei" ]; then
    $SUDO chown -R 0:0 "$ROOTFS/usr/share/yupei"
fi
if [ -f "$ROOTFS/usr/lib/systemd/system/yupei-hexagonrpcd-sns.service" ]; then
    $SUDO ln -sf /usr/lib/systemd/system/yupei-hexagonrpcd-sns.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/yupei-hexagonrpcd-sns.service"
fi
if [ -f "$ROOTFS/usr/lib/systemd/system/iio-sensor-proxy.service" ]; then
    $SUDO ln -sf /usr/lib/systemd/system/iio-sensor-proxy.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/iio-sensor-proxy.service"
fi
# Only pre-populate /var/lib/yupei/sensors/registry when a complete persist registry tree
# (with its registry/ subdir) exists; otherwise leave it absent so sensors-prepare seeds
# stock-default-calibration cleanly on first boot.
if [ -d "$FIRMWARE_DIR/sensors/persist_sensors_registry/registry" ]; then
    $SUDO mkdir -p "$ROOTFS/var/lib/yupei/sensors/registry"
    $SUDO cp -a --no-preserve=ownership "$FIRMWARE_DIR/sensors/persist_sensors_registry/." "$ROOTFS/var/lib/yupei/sensors/registry/"
    $SUDO chmod 0700 "$ROOTFS/var/lib/yupei/sensors/registry"
else
    $SUDO rm -rf "$ROOTFS/var/lib/yupei/sensors/registry"
fi
$SUDO chown -R root:root "$ROOTFS/var/lib/yupei"
$SUDO chmod 0700 "$ROOTFS/var/lib/yupei/sensors"

echo "=== [5/7] Configuring System, First-Boot Wizard, Resize, Switcher, and Polish ==="
printf 'xiaomipad-8\n' | $SUDO tee "$ROOTFS/etc/hostname" >/dev/null
if ! grep -q "xiaomipad-8" "$ROOTFS/etc/hosts" 2>/dev/null; then
    printf '127.0.1.1\txiaomipad-8\n' | $SUDO tee -a "$ROOTFS/etc/hosts" >/dev/null
fi

cat << 'FSTABEOF' | $SUDO tee "$ROOTFS/etc/fstab" >/dev/null
# Xiaomi Pad 8 (yupei) Skyward persistent rootfs
# NEVER mount Android userdata (F2FS) from Linux!
/dev/skyward-root / ext4 rw,relatime,errors=remount-ro 0 1
FSTABEOF

printf 'd /tmp/.X11-unix 1777 root root -\n' | $SUDO tee "$ROOTFS/etc/tmpfiles.d/x11-yupei.conf" >/dev/null

cat << 'GDMEOF' | $SUDO tee "$ROOTFS/etc/gdm3/custom.conf" >/dev/null
[daemon]
InitialSetupEnable=true

[security]

[debug]
GDMEOF

# First-boot online resize2fs + ldconfig
cat << 'RSZEOF' | $SUDO tee "$ROOTFS/usr/local/libexec/piano/yupei-resize-root" >/dev/null
#!/bin/sh
set -eu
STAMP=/var/lib/yupei/.firstboot-done
if [ -x /usr/sbin/ldconfig ]; then
    /usr/sbin/ldconfig || true
fi
if [ -b /dev/skyward-root ] && [ -x /usr/sbin/resize2fs ]; then
    /usr/sbin/resize2fs /dev/skyward-root || true
fi
mkdir -p /var/lib/yupei
touch "$STAMP"
RSZEOF
$SUDO chmod 0755 "$ROOTFS/usr/local/libexec/piano/yupei-resize-root"

cat << 'RSZSVCEOF' | $SUDO tee "$ROOTFS/etc/systemd/system/yupei-resize-root.service" >/dev/null
[Unit]
Description=Xiaomi Pad 8 (yupei) First-Boot Online Rootfs Resize & ldconfig
ConditionPathExists=!/var/lib/yupei/.firstboot-done
After=local-fs.target
Before=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/libexec/piano/yupei-resize-root
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
RSZSVCEOF
$SUDO ln -sf ../yupei-resize-root.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/yupei-resize-root.service"

# Fail-Closed Cross-OS Switcher
$SUDO install -o 0 -g 0 -m 0755 "$REPO_ROOT/userspace/scripts/yupei-switch-os" "$ROOTFS/usr/local/bin/yupei-switch-os"

cat << 'SAEOF' | $SUDO tee "$ROOTFS/usr/local/bin/yupei-switch-android" >/dev/null
#!/bin/sh
exec /usr/local/bin/yupei-switch-os android "$@"
SAEOF
$SUDO chmod 0755 "$ROOTFS/usr/local/bin/yupei-switch-android"

cat << 'SREOF' | $SUDO tee "$ROOTFS/usr/local/bin/yupei-reboot-skyward" >/dev/null
#!/bin/sh
exec /usr/local/bin/yupei-switch-os recovery "$@"
SREOF
$SUDO chmod 0755 "$ROOTFS/usr/local/bin/yupei-reboot-skyward"

cat << 'SUDOEOF' | $SUDO tee "$ROOTFS/etc/sudoers.d/90-yupei" >/dev/null
%sudo ALL=(root) NOPASSWD: /usr/local/bin/yupei-status, /usr/local/bin/yupei-switch-os, /usr/local/bin/yupei-switch-android, /usr/local/bin/yupei-reboot-skyward
SUDOEOF
$SUDO chmod 0440 "$ROOTFS/etc/sudoers.d/90-yupei"

cat << 'DESKEOF' | $SUDO tee "$ROOTFS/usr/share/applications/yupei-switch-android.desktop" >/dev/null
[Desktop Entry]
Type=Application
Name=Switch to HyperOS (Android)
Name[zh_CN]=切换到 HyperOS (Android)
Comment=Restore Android boot set and reboot directly into HyperOS
Exec=sudo /usr/local/bin/yupei-switch-android
Icon=system-reboot
Terminal=true
Categories=System;
DESKEOF

cat << 'RECDESKEOF' | $SUDO tee "$ROOTFS/usr/share/applications/yupei-reboot-skyward.desktop" >/dev/null
[Desktop Entry]
Type=Application
Name=Reboot to Skyward Recovery
Name[zh_CN]=重启进入 Skyward Recovery
Comment=Restore stock vendor_boot and reboot into Skyward Recovery UI
Exec=sudo /usr/local/bin/yupei-reboot-skyward
Icon=utilities-system-monitor
Terminal=true
Categories=System;
RECDESKEOF

$SUDO cp -a "$ROOTFS/usr/share/applications/yupei-switch-android.desktop" "$ROOTFS/etc/skel/Desktop/Switch-to-HyperOS.desktop"
$SUDO cp -a "$ROOTFS/usr/share/applications/yupei-reboot-skyward.desktop" "$ROOTFS/etc/skel/Desktop/Reboot-to-Skyward.desktop"
$SUDO chmod 0755 \
    "$ROOTFS/usr/share/applications/yupei-switch-android.desktop" \
    "$ROOTFS/usr/share/applications/yupei-reboot-skyward.desktop" \
    "$ROOTFS/etc/skel/Desktop/Switch-to-HyperOS.desktop" \
    "$ROOTFS/etc/skel/Desktop/Reboot-to-Skyward.desktop"

# Hardware udev rules: LPASS runtime-PM & camera dma_heap access for libcamera SoftISP
cat << 'LPASSEOF' | $SUDO tee "$ROOTFS/etc/udev/rules.d/90-yupei-lpass-pm.rules" >/dev/null
# Xiaomi Pad 8 (yupei / SM8735P): keep LPASS LPI pinctrl & VA macro runtime-PM active
ACTION=="add|bind", SUBSYSTEM=="platform", KERNEL=="7760000.pinctrl", ATTR{power/control}="on"
ACTION=="add|bind", SUBSYSTEM=="platform", KERNEL=="7660000.codec", ATTR{power/control}="on"
LPASSEOF

cat << 'CAMEOF' | $SUDO tee "$ROOTFS/etc/udev/rules.d/90-yupei-camera.rules" >/dev/null
# Xiaomi Pad 8 (yupei / SM8735P): allow libcamera SoftISP access to system dma_heap
SUBSYSTEM=="dma_heap", KERNEL=="system", GROUP="video", MODE="0666", TAG+="uaccess"
CAMEOF

# s2idle sleep policy, power-button / lid-switch suspend, fast 10s shutdown timeout
cat << 'SLEEPEOF' | $SUDO tee "$ROOTFS/etc/systemd/sleep.conf.d/50-yupei-sleep.conf" >/dev/null
[Sleep]
SuspendState=freeze
AllowHibernation=no
AllowHybridSleep=no
AllowSuspendThenHibernate=no
SLEEPEOF

cat << 'LOGEOF' | $SUDO tee "$ROOTFS/etc/systemd/logind.conf.d/50-yupei-power.conf" >/dev/null
[Login]
HandlePowerKey=suspend
HandlePowerKeyLongPress=poweroff
HandleLidSwitch=suspend
HandleLidSwitchExternalPower=suspend
LOGEOF

# Under Qualcomm Gunyah EL2 hypervisor, systemd-hostnamed defaults Chassis to "vm",
# which makes GNOME gsd-media-keys ignore power-button-action='suspend' and force poweroff.
# Pin CHASSIS=convertible so short power-button press suspends cleanly and Settings shows it.
if ! grep -q '^CHASSIS=' "$ROOTFS/etc/machine-info" 2>/dev/null; then
    printf 'CHASSIS=convertible\n' | $SUDO tee -a "$ROOTFS/etc/machine-info" >/dev/null
fi

cat << 'TOEOF' | $SUDO tee "$ROOTFS/etc/systemd/system.conf.d/50-yupei-timeouts.conf" >/dev/null
[Manager]
DefaultTimeoutStopSec=10s
TOEOF

# Mask unattended-upgrades and periodic apt timers
$SUDO rm -f \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants/unattended-upgrades.service" \
    "$ROOTFS/etc/systemd/system/timers.target.wants/apt-daily.timer" \
    "$ROOTFS/etc/systemd/system/timers.target.wants/apt-daily-upgrade.timer"
$SUDO ln -sf /dev/null "$ROOTFS/etc/systemd/system/unattended-upgrades.service"
$SUDO ln -sf /dev/null "$ROOTFS/etc/systemd/system/apt-daily.timer"
$SUDO ln -sf /dev/null "$ROOTFS/etc/systemd/system/apt-daily-upgrade.timer"

# System-wide GNOME schema override (disable auto-brightness jitter, map power button to suspend)
cat << 'GSHEOF' | $SUDO tee "$ROOTFS/usr/share/glib-2.0/schemas/99-yupei.gschema.override" >/dev/null
[org.gnome.settings-daemon.plugins.power]
ambient-enabled=false
power-button-action='suspend'
GSHEOF
SCHEMAS_COMPILED=0
if command -v glib-compile-schemas >/dev/null 2>&1; then
    $SUDO glib-compile-schemas "$ROOTFS/usr/share/glib-2.0/schemas"
    SCHEMAS_COMPILED=1
fi

# Persistent locally-administered Wi-Fi MAC generator (runs once on first boot)
cat << 'MACEOF' | $SUDO tee "$ROOTFS/usr/local/sbin/yupei-init-wifi-mac" >/dev/null
#!/bin/sh
set -eu
CONF="/etc/NetworkManager/conf.d/50-yupei-fixed-mac.conf"
[ -f "$CONF" ] && exit 0
HEX=$(od -An -tx1 -N5 /dev/urandom | tr -d ' \n')
MAC=$(printf '02:%s:%s:%s:%s:%s' \
    "$(echo "$HEX" | cut -c1-2)" \
    "$(echo "$HEX" | cut -c3-4)" \
    "$(echo "$HEX" | cut -c5-6)" \
    "$(echo "$HEX" | cut -c7-8)" \
    "$(echo "$HEX" | cut -c9-10)")
mkdir -p /etc/NetworkManager/conf.d
cat > "$CONF" <<EOF
[connection]
wifi.cloned-mac-address=$MAC

[device]
wifi.scan-rand-mac-address=no
EOF
chmod 0644 "$CONF"
MACEOF
$SUDO chmod 0755 "$ROOTFS/usr/local/sbin/yupei-init-wifi-mac"

cat << 'MACSVCEOF' | $SUDO tee "$ROOTFS/usr/lib/systemd/system/yupei-fixed-mac.service" >/dev/null
[Unit]
Description=Generate persistent locally-administered Wi-Fi MAC for Xiaomi Pad 8 (yupei)
Before=NetworkManager.service
ConditionPathExists=!/etc/NetworkManager/conf.d/50-yupei-fixed-mac.conf

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/yupei-init-wifi-mac

[Install]
WantedBy=multi-user.target
MACSVCEOF
$SUDO ln -sf /usr/lib/systemd/system/yupei-fixed-mac.service \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants/yupei-fixed-mac.service"

# Clean stale generic Ubuntu kernel records & pin flash-kernel to -1
$SUDO rm -f "$ROOTFS/var/lib/initramfs-tools/"*-generic "$ROOTFS/boot/"*-generic* 2>/dev/null || true
cat << 'PINEOF' | $SUDO tee "$ROOTFS/etc/apt/preferences.d/99-yupei-no-flash-kernel" >/dev/null
Package: flash-kernel
Pin: release *
Pin-Priority: -1
PINEOF

if [ "$SKIP_CHROOT_APT" -eq 0 ]; then
    echo "Installing camera userspace packages & purging flash-kernel in chroot..."
    cleanup_chroot() {
        $SUDO umount -lf "$ROOTFS/dev/pts" 2>/dev/null || true
        $SUDO umount -lf "$ROOTFS/dev" 2>/dev/null || true
        $SUDO umount -lf "$ROOTFS/proc" 2>/dev/null || true
        $SUDO umount -lf "$ROOTFS/sys" 2>/dev/null || true
    }
    trap cleanup_chroot EXIT
    $SUDO mount --bind /dev "$ROOTFS/dev"
    $SUDO mount --make-rprivate "$ROOTFS/dev"
    $SUDO mount -t devpts -o gid=5,mode=0620 devpts "$ROOTFS/dev/pts"
    $SUDO mount -t proc proc "$ROOTFS/proc"
    $SUDO mount -t sysfs sysfs "$ROOTFS/sys"
    RESOLV_BACKUP=""
    if [ -L "$ROOTFS/etc/resolv.conf" ] || [ -f "$ROOTFS/etc/resolv.conf" ]; then
        RESOLV_BACKUP=$(readlink "$ROOTFS/etc/resolv.conf" 2>/dev/null || true)
        $SUDO rm -f "$ROOTFS/etc/resolv.conf"
    fi
    $SUDO cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf"
    $SUDO chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive bash -lc '
        set -euo pipefail
        apt-get update
        apt-get purge -y flash-kernel || true
        apt-mark hold flash-kernel || true
        apt-get install -y --no-install-recommends \
            libcamera-tools libspa-0.2-libcamera v4l-utils i2c-tools \
            libqmi-glib5 libqrtr-glib0 libprotobuf-c1 libmbim-glib4 libgudev-1.0-0 \
            gnome-terminal
        if command -v glib-compile-schemas >/dev/null 2>&1; then
            glib-compile-schemas /usr/share/glib-2.0/schemas
        fi
        apt-get clean
        rm -rf /var/lib/apt/lists/*
    '
    SCHEMAS_COMPILED=1
    $SUDO rm -f "$ROOTFS/etc/resolv.conf"
    if [ -n "$RESOLV_BACKUP" ]; then
        $SUDO ln -sf "$RESOLV_BACKUP" "$ROOTFS/etc/resolv.conf"
    fi
    cleanup_chroot
    trap - EXIT
fi

if [ "$SCHEMAS_COMPILED" -eq 0 ]; then
    echo "WARNING: glib-compile-schemas did not run (install libglib2.0-bin on host or omit --skip-chroot-apt); 99-yupei.gschema.override will not take effect until compiled." >&2
fi

# Ensure all injected root-owned paths cannot inherit host UID 1000
$SUDO chown -R 0:0 \
    "$ROOTFS/usr/local/bin" \
    "$ROOTFS/usr/local/sbin" \
    "$ROOTFS/usr/local/libexec/piano" \
    "$ROOTFS/etc/yupei" \
    "$ROOTFS/etc/apt/preferences.d" \
    "$ROOTFS/etc/sudoers.d"

echo "=== [6/7] Building compact ext4 rootfs.img (online resize up to 256 GiB) ==="
USED_BYTES=$($SUDO du -sb "$ROOTFS" | awk '{print $1}')
SIZE_MB=$(( (USED_BYTES / 1048576) + 1536 ))
SIZE_MB=$(( ((SIZE_MB + 63) / 64) * 64 ))
echo "Rootfs directory size: $((USED_BYTES / 1048576)) MiB -> creating ${SIZE_MB} MiB ext4 image"

rm -f "$ROOTFS_IMG"
$SUDO mke2fs -t ext4 -L yupei-ubuntu -b 4096 -m 1 -E resize=262144M -d "$ROOTFS" "$ROOTFS_IMG" "${SIZE_MB}M"
if [ -n "${SUDO_USER:-}" ]; then
    $SUDO chown "$SUDO_USER:$SUDO_USER" "$ROOTFS_IMG"
elif [ "$(id -u)" -ne 0 ]; then
    $SUDO chown "$(id -u):$(id -g)" "$ROOTFS_IMG"
fi
e2fsck -f -p "$ROOTFS_IMG" || [ $? -le 1 ]
ls -lh "$ROOTFS_IMG"

echo "=== [7/7] Packing Skyward Second-System ZIP64 Package ==="
cat > "$BUILD_DIR/system.toml" <<TOMLEOF
id = "ubuntu"
name = "Ubuntu 26.04"
version = "${SYSTEM_VERSION}"
filesystem = "ext4"
init = "/sbin/init"
# 32 GiB minimum (34,359,738,368 bytes); 64-100 GiB recommended in Skyward UI
minimum = 34359738368
TOMLEOF

python3 - "$BUILD_DIR/system.toml" "$BOOT_DIR/boot.img" "$BOOT_DIR/init_boot.img" "$BOOT_DIR/vendor_boot.img" "$ROOTFS_IMG" "$ZIP_OUT" <<'PYEOF'
import sys, zipfile
from pathlib import Path

sys_toml, boot_img, init_boot_img, vendor_boot_img, rootfs_img, out_zip = [Path(p) for p in sys.argv[1:]]
entries = [
    ("system.toml", sys_toml),
    ("boot.img", boot_img),
    ("init_boot.img", init_boot_img),
    ("vendor_boot.img", vendor_boot_img),
    ("rootfs.img", rootfs_img),
]
with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=3, allowZip64=True) as zf:
    for arcname, src in entries:
        print(f"  Packing {arcname} ({src.stat().st_size:,} bytes)...", flush=True)
        zf.write(src, arcname=arcname)
print(f"Done: {out_zip} ({out_zip.stat().st_size:,} bytes)", flush=True)
PYEOF

ls -lh "$ZIP_OUT"
echo "YUPEI_UBUNTU_SKYWARD_ZIP_COMPLETE"
