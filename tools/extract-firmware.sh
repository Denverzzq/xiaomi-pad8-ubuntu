#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Extract and verify proprietary firmware, sensor configs, THP calibration, and
# stock DTBO/vendor_boot DTB for Xiaomi Pad 8 (yupei / SM8735P).
#
# Proprietary vendor files are NEVER committed to this repository; users must
# extract them from their own Xiaomi Pad 8 device or official HyperOS fastboot ROM.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
OUT_DIR="${FIRMWARE_DIR:-$WORKDIR/firmware}"
REF_REPO="${REF_REPO:-$WORKDIR/xiaomipad-8pro-mainline}"

usage() {
    cat <<EOF
Usage:
  $(basename "$0") --from-adb [options]
  $(basename "$0") --from-fastboot-rom <rom_dir> [options]
  $(basename "$0") --verify [firmware_dir]

Modes:
  --from-adb                   Pull required firmware, sensor configs, persist sensor
                               registry, dtbo_a, and vendor_boot_a from a rooted
                               Xiaomi Pad 8 running HyperOS over ADB.
  --from-fastboot-rom <dir>    Extract firmware and stock DT from an unpacked official
                               Xiaomi HyperOS fastboot package directory (containing
                               NON-HLOS.bin, BTFM.bin, dtbo.img, vendor_boot.img,
                               and optionally unpacked vendor/ & odm/ trees).
  --verify [dir]               Verify all required firmware files exist in [dir]
                               (default: \$FIRMWARE_DIR or \$WORKDIR/firmware).

Options:
  --out <dir>                  Destination firmware directory (default: $OUT_DIR)
  --vendor-dir <dir>           Unpacked Android /vendor root (for --from-fastboot-rom)
  --odm-dir <dir>              Unpacked Android /odm root (for --from-fastboot-rom)
  --ref-repo <dir>             Path to xiaomipad-8pro-mainline checkout (for THP
                               calibration extraction via extract-thp-calibration.py)
  -h, --help                   Show this help message
EOF
}

extract_dtbs_from_images() {
    local stock_dt_dir="$1"
    python3 - "$stock_dt_dir" <<'PYEOF'
import struct
import sys
from pathlib import Path

try:
    import libfdt
except ImportError:
    print("WARNING: python3-libfdt not installed; skipping automatic DTB/DTBO extraction from images.", file=sys.stderr)
    print("Install python3-libfdt and re-run --verify or extract stock-base.dtb & yupei-dtbo.dtbo manually.", file=sys.stderr)
    sys.exit(0)

out_dir = Path(sys.argv[1])
dtbo_img = out_dir / "dtbo_a.img"
vboot_img = out_dir / "vendor_boot_a.img"

# 1. Extract yupei board overlay (xiaomi,miboard-id = <0xa 0x0>) from dtbo_a.img
if dtbo_img.is_file():
    raw = dtbo_img.read_bytes()
    found_dtbo = False
    if len(raw) < 24:
        print(f"  [WARN] dtbo_a.img is too small ({len(raw)} bytes); skipping DTBO extraction", file=sys.stderr)
    else:
        magic = struct.unpack_from(">I", raw, 0)[0]
        if magic == 0xd7b7ab1e:
            # Android DTBO table v0/v1 (big-endian)
            _, total_sz, hdr_sz, entry_sz, entry_cnt, entry_off = struct.unpack_from(">IIIIII", raw, 0)
            for i in range(entry_cnt):
                e_off = entry_off + i * entry_sz
                if e_off + 8 > len(raw):
                    break
                dt_sz, dt_off = struct.unpack_from(">II", raw, e_off)
                if dt_off + dt_sz > len(raw):
                    continue
                blob = raw[dt_off : dt_off + dt_sz]
                try:
                    fdt = libfdt.Fdt(blob)
                    if fdt.getprop(0, "xiaomi,miboard-id").as_uint32_list() == [0xa, 0]:
                        (out_dir / "yupei-dtbo.dtbo").write_bytes(blob)
                        print(f"  [OK] Extracted yupei-dtbo.dtbo (entry #{i}, {len(blob)} bytes)")
                        found_dtbo = True
                        break
                except Exception:
                    continue
        elif magic == 0xd00dfeed:
            (out_dir / "yupei-dtbo.dtbo").write_bytes(raw)
            print(f"  [OK] Copied raw yupei-dtbo.dtbo ({len(raw)} bytes)")
            found_dtbo = True
        if not found_dtbo:
            print("  [WARN] Could not locate xiaomi,miboard-id=<0xa 0x0> entry in dtbo_a.img", file=sys.stderr)

# 2. Extract stock base DTB from vendor_boot_a.img (Boot Image v3/v4 VNDRBOOT)
if vboot_img.is_file():
    raw = vboot_img.read_bytes()
    if len(raw) >= 2104 and raw[:8] == b"VNDRBOOT":
        hdr_ver, page_sz, _, _, vrs = struct.unpack_from("<IIIII", raw, 8)
        hdr_sz, dtb_sz = struct.unpack_from("<II", raw, 2096)
        if page_sz == 0:
            print("  [WARN] vendor_boot_a.img has page_size=0; skipping", file=sys.stderr)
            dtb_region = b""
        else:
            def align(n, p):
                return ((n + p - 1) // p) * p
            dtb_off = align(hdr_sz, page_sz) + align(vrs, page_sz)
            dtb_region = raw[dtb_off : dtb_off + dtb_sz]
        # Walk concatenated FDTs in dtb_region and strictly pick SM8735P (TunaP, msm-id 0x2b6)
        pos = 0
        chosen = None
        while pos + 8 <= len(dtb_region):
            if dtb_region[pos : pos + 4] != b"\xd0\x0d\xfe\xed":
                pos += 4
                continue
            sz = struct.unpack_from(">I", dtb_region, pos + 4)[0]
            if sz == 0 or pos + sz > len(dtb_region):
                break
            blob = dtb_region[pos : pos + sz]
            try:
                fdt = libfdt.Fdt(blob)
                msm_id = fdt.getprop(0, "qcom,msm-id").as_uint32_list()
                board_id = fdt.getprop(0, "qcom,board-id").as_uint32_list()
                compat_raw = fdt.getprop(0, "compatible", quiet=(libfdt.NOTFOUND,))
                compat = compat_raw.decode("utf-8", errors="ignore") if compat_raw != -libfdt.NOTFOUND else ""
                # msm-id pairs are <soc_id rev>; Xiaomi Pad 8 (SM8735P / TunaP) is 0x2b6
                soc_ids = msm_id[0::2]
                if 0x2b6 in soc_ids or "qcom,tunap" in compat:
                    chosen = blob
                    break
                if chosen is None and msm_id and board_id:
                    chosen = blob
            except Exception:
                pass
            pos += sz
        if chosen is not None:
            (out_dir / "stock-base.dtb").write_bytes(chosen)
            print(f"  [OK] Extracted stock-base.dtb ({len(chosen)} bytes)")
        else:
            print("  [WARN] Could not find FDT with qcom,msm-id/qcom,board-id in vendor_boot_a.img", file=sys.stderr)
    else:
        print(f"  [WARN] vendor_boot_a.img is invalid/truncated ({len(raw)} bytes) or lacks VNDRBOOT magic", file=sys.stderr)
PYEOF
}

map_wcn7750_wifi_files() {
    local fw_dir="$1"
    local src="$fw_dir/qcom/sm8735/yupei"
    local dst="$fw_dir/ath12k/WCN7750/hw1.0"
    mkdir -p "$dst"
    if [ -f "$src/regdb_xiaomi.bin" ]; then cp -f "$src/regdb_xiaomi.bin" "$dst/regdb.bin"; fi
    if [ -f "$src/bd_p82.elf" ]; then cp -f "$src/bd_p82.elf" "$dst/board.bin"; fi
    if [ -f "$src/phy_ucode.elf" ]; then cp -f "$src/phy_ucode.elf" "$dst/m3.bin"; fi
    if [ -f "$src/aux_ucode.elf" ]; then cp -f "$src/aux_ucode.elf" "$dst/aux_ucode.bin"; fi
    if [ -f "$src/qdss_trace_config_perf_v1.cfg" ]; then cp -f "$src/qdss_trace_config_perf_v1.cfg" "$dst/qdss.cfg"; fi
    return 0
}

maybe_extract_thp_calibration() {
    local fw_dir="$1"
    local extractor=""
    local need_any=0
    local panel ini out_json

    for panel in csot boe; do
        ini="$fw_dir/thp-cfg/yupei_nova_${panel}_thp_config.ini"
        out_json="$fw_dir/thp-cfg/yupei-${panel}-calibration.json"
        if [ -f "$ini" ] && [ ! -f "$out_json" ]; then
            need_any=1
            break
        fi
    done
    if [ "$need_any" -eq 0 ]; then
        return 0
    fi

    for cand in \
        "$REF_REPO/tools/extract-thp-calibration.py" \
        "$WORKDIR/release-unpacked/userspace/host-tools/extract-thp-calibration.py"; do
        if [ -f "$cand" ]; then
            extractor="$cand"
            break
        fi
    done
    if [ -z "$extractor" ] && command -v git >/dev/null 2>&1; then
        echo "Cloning xiaomipad-8pro-mainline (for MIT extract-thp-calibration.py)..."
        if git clone --depth=1 https://github.com/yzddmr6/xiaomipad-8pro-mainline.git "$REF_REPO"; then
            extractor="$REF_REPO/tools/extract-thp-calibration.py"
        fi
    fi

    for panel in csot boe; do
        ini="$fw_dir/thp-cfg/yupei_nova_${panel}_thp_config.ini"
        out_json="$fw_dir/thp-cfg/yupei-${panel}-calibration.json"
        if [ ! -f "$ini" ] || [ -f "$out_json" ]; then
            continue
        fi
        if [ -n "$extractor" ] && [ -f "$extractor" ]; then
            echo "=== Generating private yupei-${panel}-calibration.json from stock INI ==="
            python3 "$extractor" --input "$ini" --output "$out_json" || \
                echo "  [WARN] Automatic calibration extraction failed for ${panel}; check $extractor options." >&2
        else
            echo "Note: Found $ini, but extract-thp-calibration.py not present."
            echo "      It will also be generated automatically during tools/pack-from-release.sh."
        fi
    done
}

adb_pull_root_file() {
    local remote="$1"
    local local_dst="$2"
    local tmp_dst="${local_dst}.part"
    mkdir -p "$(dirname "$local_dst")"
    rm -f "$tmp_dst"
    if adb pull "$remote" "$tmp_dst" >/dev/null 2>&1 && [ -s "$tmp_dst" ]; then
        mv -f "$tmp_dst" "$local_dst"
        return 0
    fi
    rm -f "$tmp_dst"
    # Fallback via su -c cat for root-protected files/partitions (redirect remote stderr to avoid corrupting binary stream)
    if adb shell "su -c 'test -r \"$remote\"'" >/dev/null 2>&1; then
        if adb exec-out "su -c 'cat \"$remote\" 2>/dev/null'" > "$tmp_dst" && [ -s "$tmp_dst" ]; then
            mv -f "$tmp_dst" "$local_dst"
            return 0
        fi
        rm -f "$tmp_dst"
    fi
    return 1
}

adb_pull_root_dir() {
    local remote_dir="$1"
    local local_dir="$2"
    mkdir -p "$local_dir"
    if adb shell "su -c 'test -d \"$remote_dir\"'" >/dev/null 2>&1; then
        if adb exec-out "su -c 'tar -cf - -C \"$remote_dir\" . 2>/dev/null'" | tar -xf - -C "$local_dir"; then
            return 0
        fi
        return 1
    elif adb shell "test -d \"$remote_dir\"" >/dev/null 2>&1; then
        if adb exec-out "tar -cf - -C \"$remote_dir\" . 2>/dev/null" | tar -xf - -C "$local_dir"; then
            return 0
        fi
        return 1
    fi
    return 1
}

run_from_adb() {
    command -v adb >/dev/null 2>&1 || { echo "ERROR: adb not found in PATH" >&2; exit 1; }
    echo "=== Extracting Xiaomi Pad 8 (yupei) firmware via ADB -> $OUT_DIR ==="
    mkdir -p \
        "$OUT_DIR/stock-dt" \
        "$OUT_DIR/qcom/sm8735/yupei" \
        "$OUT_DIR/qcom" \
        "$OUT_DIR/qca" \
        "$OUT_DIR/ath12k/WCN7750/hw1.0" \
        "$OUT_DIR/novatek/yupei" \
        "$OUT_DIR/nanosic/yupei" \
        "$OUT_DIR/si-in/yupei" \
        "$OUT_DIR/thp-cfg" \
        "$OUT_DIR/sensors/odm_etc_sensors" \
        "$OUT_DIR/sensors/vendor_etc_sensors" \
        "$OUT_DIR/sensors/persist_sensors_registry"

    # Verify device codename is yupei
    local dev_name
    dev_name="$(adb shell getprop ro.product.device | tr -d '\r\n')"
    if [ "$dev_name" != "yupei" ]; then
        echo "ERROR: Connected ADB device reports ro.product.device='$dev_name' (expected 'yupei')." >&2
        echo "       Refusing to extract wrong-device firmware (do not confuse Pad 8 with Pad 8 Pro 'piano')." >&2
        exit 1
    fi

    local slot_suffix
    slot_suffix="$(adb shell getprop ro.boot.slot_suffix | tr -d '\r\n')"
    case "$slot_suffix" in
        _a|_b) ;;
        "")    slot_suffix="_a" ;;
        *)
            echo "  [WARN] Unexpected ro.boot.slot_suffix='$slot_suffix'; defaulting to _a" >&2
            slot_suffix="_a"
            ;;
    esac
    echo "[1/7] Dumping active-slot stock dtbo${slot_suffix} and vendor_boot${slot_suffix} partitions..."
    adb_pull_root_file "/dev/block/by-name/dtbo${slot_suffix}" "$OUT_DIR/stock-dt/dtbo_a.img" || \
        echo "  [WARN] Failed to dump dtbo${slot_suffix} (root required)" >&2
    adb_pull_root_file "/dev/block/by-name/vendor_boot${slot_suffix}" "$OUT_DIR/stock-dt/vendor_boot_a.img" || \
        echo "  [WARN] Failed to dump vendor_boot${slot_suffix} (root required)" >&2
    extract_dtbs_from_images "$OUT_DIR/stock-dt"

    echo "[2/7] Pulling ADSP, WPSS, GPU ZAP, VPU, and WCN7750 Wi-Fi firmware from /vendor/firmware_mnt/image..."
    local tmp_modem="$OUT_DIR/.tmp-modem"
    mkdir -p "$tmp_modem"
    adb exec-out "su -c 'cd /vendor/firmware_mnt/image && tar -cf - adsp.* adsp_dtb.* adspr.jsn adsps.jsn adspua.jsn battmgr.jsn wpss.* gen80000_zap.* vpu30_2v.* regdb_xiaomi.bin bd_p82.elf phy_ucode.elf aux_ucode.elf qdss_trace_config_perf_v1.cfg 2>/dev/null'" \
        | tar -xf - -C "$OUT_DIR/qcom/sm8735/yupei" || true
    rm -rf "$tmp_modem"

    # Pull GPU SQE/AQE/GMU + fallback ZAP/VPU from /vendor/firmware
    for f in gen80000_aqe.fw gen80000_sqe.fw gen80600_gmu.bin; do
        adb_pull_root_file "/vendor/firmware/$f" "$OUT_DIR/qcom/$f" || \
            adb_pull_root_file "/vendor/firmware_mnt/image/$f" "$OUT_DIR/qcom/$f" || \
            echo "  [WARN] Missing $f" >&2
    done
    for f in gen80000_zap.mbn vpu30_2v.mbn; do
        if [ ! -f "$OUT_DIR/qcom/sm8735/yupei/$f" ]; then
            adb_pull_root_file "/vendor/firmware/$f" "$OUT_DIR/qcom/sm8735/yupei/$f" || \
                echo "  [WARN] Missing $f" >&2
        fi
    done
    map_wcn7750_wifi_files "$OUT_DIR"

    echo "[3/7] Pulling WCN7750 Bluetooth firmware from /vendor/bt_firmware/image..."
    for f in ornbtfw10.mbn ornbtfw10.tlv ornnv10.bin; do
        adb_pull_root_file "/vendor/bt_firmware/image/$f" "$OUT_DIR/qca/$f" || \
            echo "  [WARN] Missing Bluetooth firmware $f" >&2
    done

    echo "[4/7] Pulling Novatek NT36532E touch firmware & THP configs..."
    for f in novatek_nt36532_yupei_fw_csot.bin novatek_nt36532_yupei_fw_boe.bin; do
        adb_pull_root_file "/odm/firmware/$f" "$OUT_DIR/novatek/yupei/$f" || \
            adb_pull_root_file "/vendor/firmware/$f" "$OUT_DIR/novatek/yupei/$f" || true
    done
    for f in yupei_nova_csot_thp_config.ini yupei_nova_boe_thp_config.ini; do
        adb_pull_root_file "/odm/etc/$f" "$OUT_DIR/thp-cfg/$f" || \
            adb_pull_root_file "/vendor/etc/$f" "$OUT_DIR/thp-cfg/$f" || \
            adb_pull_root_file "/odm/firmware/$f" "$OUT_DIR/thp-cfg/$f" || true
    done
    maybe_extract_thp_calibration "$OUT_DIR"

    echo "[5/7] Pulling Nanosic WN8030 keyboard MCU & SI-IN SIA9187 speaker firmware..."
    adb_pull_root_file "/odm/firmware/MCU_Upgrade.bin" "$OUT_DIR/nanosic/yupei/MCU_Upgrade.bin" || \
        adb_pull_root_file "/vendor/firmware/MCU_Upgrade.bin" "$OUT_DIR/nanosic/yupei/MCU_Upgrade.bin" || \
        echo "  [WARN] Missing MCU_Upgrade.bin" >&2
    adb_pull_root_file "/odm/firmware/sipa.bin" "$OUT_DIR/si-in/yupei/sipa.bin" || \
        adb_pull_root_file "/vendor/firmware/sipa.bin" "$OUT_DIR/si-in/yupei/sipa.bin" || \
        echo "  [WARN] Missing sipa.bin" >&2

    echo "[6/7] Pulling ADSP sensor configs & device persist sensor registry..."
    adb_pull_root_dir "/odm/etc/sensors" "$OUT_DIR/sensors/odm_etc_sensors" || \
        echo "  [WARN] Failed to pull /odm/etc/sensors" >&2
    adb_pull_root_dir "/vendor/etc/sensors" "$OUT_DIR/sensors/vendor_etc_sensors" || \
        echo "  [WARN] Failed to pull /vendor/etc/sensors" >&2
    adb_pull_root_dir "/mnt/vendor/persist/sensors/registry" "$OUT_DIR/sensors/persist_sensors_registry" || \
        echo "  [WARN] Failed to pull /mnt/vendor/persist/sensors/registry (root required)" >&2

    echo "[7/7] Running verification..."
    verify_firmware "$OUT_DIR"
}

extract_vfat_image() {
    local img="$1"
    local dst="$2"
    mkdir -p "$dst"
    if command -v 7z >/dev/null 2>&1; then
        7z x -y -o"$dst" "$img" >/dev/null
    elif command -v mcopy >/dev/null 2>&1; then
        mcopy -s -n -i "$img" ::/* "$dst/"
    else
        local mnt rc=0
        mnt="$(mktemp -d)"
        if sudo mount -o ro,loop "$img" "$mnt"; then
            cp -a "$mnt/." "$dst/" || rc=$?
            sudo umount "$mnt" || true
        else
            rc=$?
        fi
        rmdir "$mnt" 2>/dev/null || true
        return "$rc"
    fi
}

run_from_fastboot_rom() {
    local rom_dir="$1"
    local vendor_dir="$2"
    local odm_dir="$3"

    if [ -d "$rom_dir/images" ]; then
        rom_dir="$rom_dir/images"
    fi
    if [ ! -d "$rom_dir" ]; then
        echo "ERROR: Fastboot ROM directory not found: $rom_dir" >&2
        exit 1
    fi

    echo "=== Extracting Xiaomi Pad 8 (yupei) firmware from Fastboot ROM: $rom_dir -> $OUT_DIR ==="
    mkdir -p \
        "$OUT_DIR/stock-dt" \
        "$OUT_DIR/qcom/sm8735/yupei" \
        "$OUT_DIR/qcom" \
        "$OUT_DIR/qca" \
        "$OUT_DIR/ath12k/WCN7750/hw1.0" \
        "$OUT_DIR/novatek/yupei" \
        "$OUT_DIR/nanosic/yupei" \
        "$OUT_DIR/si-in/yupei" \
        "$OUT_DIR/thp-cfg" \
        "$OUT_DIR/sensors/odm_etc_sensors" \
        "$OUT_DIR/sensors/vendor_etc_sensors"

    echo "[1/5] Extracting stock DTBO and vendor_boot base DTB..."
    if [ -f "$rom_dir/dtbo.img" ]; then
        cp -f "$rom_dir/dtbo.img" "$OUT_DIR/stock-dt/dtbo_a.img"
    else
        echo "  [WARN] dtbo.img not found in $rom_dir" >&2
    fi
    if [ -f "$rom_dir/vendor_boot.img" ]; then
        cp -f "$rom_dir/vendor_boot.img" "$OUT_DIR/stock-dt/vendor_boot_a.img"
    else
        echo "  [WARN] vendor_boot.img not found in $rom_dir" >&2
    fi
    extract_dtbs_from_images "$OUT_DIR/stock-dt"

    echo "[2/5] Extracting NON-HLOS.bin (ADSP, WPSS, WCN7750 Wi-Fi, GPU ZAP, VPU)..."
    if [ -f "$rom_dir/NON-HLOS.bin" ]; then
        local tmp_nh
        tmp_nh="$(mktemp -d)"
        extract_vfat_image "$rom_dir/NON-HLOS.bin" "$tmp_nh"
        local img_root="$tmp_nh/image"
        [ -d "$img_root" ] || img_root="$tmp_nh"
        shopt -s nullglob
        for f in \
            "$img_root"/adsp.mdt "$img_root"/adsp.b* \
            "$img_root"/adsp_dtb.mdt "$img_root"/adsp_dtb.b* \
            "$img_root"/adspr.jsn "$img_root"/adsps.jsn "$img_root"/adspua.jsn "$img_root"/battmgr.jsn \
            "$img_root"/wpss.mdt "$img_root"/wpss.b* "$img_root"/wpss.qdb \
            "$img_root"/gen80000_zap.mbn "$img_root"/vpu30_2v.mbn \
            "$img_root"/regdb_xiaomi.bin "$img_root"/bd_p82.elf \
            "$img_root"/phy_ucode.elf "$img_root"/aux_ucode.elf \
            "$img_root"/qdss_trace_config_perf_v1.cfg; do
            cp -f "$f" "$OUT_DIR/qcom/sm8735/yupei/"
        done
        shopt -u nullglob
        rm -rf "$tmp_nh"
        map_wcn7750_wifi_files "$OUT_DIR"
    else
        echo "  [WARN] NON-HLOS.bin not found in $rom_dir" >&2
    fi

    echo "[3/5] Extracting BTFM.bin (WCN7750 Bluetooth firmware)..."
    if [ -f "$rom_dir/BTFM.bin" ]; then
        local tmp_bt
        tmp_bt="$(mktemp -d)"
        extract_vfat_image "$rom_dir/BTFM.bin" "$tmp_bt"
        local bt_root="$tmp_bt/image"
        [ -d "$bt_root" ] || bt_root="$tmp_bt"
        for f in ornbtfw10.mbn ornbtfw10.tlv ornnv10.bin; do
            if [ -f "$bt_root/$f" ]; then
                cp -f "$bt_root/$f" "$OUT_DIR/qca/$f"
            fi
        done
        rm -rf "$tmp_bt"
    else
        echo "  [WARN] BTFM.bin not found in $rom_dir" >&2
    fi

    echo "[4/5] Copying vendor/ and odm/ firmware & sensor configs (if unpacked)..."
    [ -z "$vendor_dir" ] && [ -d "$rom_dir/vendor" ] && vendor_dir="$rom_dir/vendor"
    [ -z "$odm_dir" ] && [ -d "$rom_dir/odm" ] && odm_dir="$rom_dir/odm"

    if [ -n "$vendor_dir" ] && [ -d "$vendor_dir" ]; then
        for f in gen80000_aqe.fw gen80000_sqe.fw gen80600_gmu.bin; do
            [ -f "$vendor_dir/firmware/$f" ] && cp -f "$vendor_dir/firmware/$f" "$OUT_DIR/qcom/$f"
        done
        for f in gen80000_zap.mbn vpu30_2v.mbn; do
            [ ! -f "$OUT_DIR/qcom/sm8735/yupei/$f" ] && [ -f "$vendor_dir/firmware/$f" ] && \
                cp -f "$vendor_dir/firmware/$f" "$OUT_DIR/qcom/sm8735/yupei/$f"
        done
        [ -d "$vendor_dir/etc/sensors" ] && cp -a "$vendor_dir/etc/sensors/." "$OUT_DIR/sensors/vendor_etc_sensors/"
    else
        echo "  [NOTE] Unpacked vendor/ directory not provided."
        echo "         To extract vendor & odm from super.img:"
        echo "           simg2img $rom_dir/super.img super.raw.img"
        echo "           lpunpack super.raw.img super_parts/"
        echo "           (mount or extract vendor_a.img & odm_a.img via erofs/ext4)"
        echo "         Then re-run with --vendor-dir <vendor_mnt> --odm-dir <odm_mnt>."
    fi

    if [ -n "$odm_dir" ] && [ -d "$odm_dir" ]; then
        for f in novatek_nt36532_yupei_fw_csot.bin novatek_nt36532_yupei_fw_boe.bin; do
            [ -f "$odm_dir/firmware/$f" ] && cp -f "$odm_dir/firmware/$f" "$OUT_DIR/novatek/yupei/$f"
        done
        [ -f "$odm_dir/firmware/MCU_Upgrade.bin" ] && cp -f "$odm_dir/firmware/MCU_Upgrade.bin" "$OUT_DIR/nanosic/yupei/MCU_Upgrade.bin"
        [ -f "$odm_dir/firmware/sipa.bin" ] && cp -f "$odm_dir/firmware/sipa.bin" "$OUT_DIR/si-in/yupei/sipa.bin"
        for f in yupei_nova_csot_thp_config.ini yupei_nova_boe_thp_config.ini; do
            if [ -f "$odm_dir/etc/$f" ]; then
                cp -f "$odm_dir/etc/$f" "$OUT_DIR/thp-cfg/$f"
            elif [ -f "$odm_dir/firmware/$f" ]; then
                cp -f "$odm_dir/firmware/$f" "$OUT_DIR/thp-cfg/$f"
            fi
        done
        [ -d "$odm_dir/etc/sensors" ] && cp -a "$odm_dir/etc/sensors/." "$OUT_DIR/sensors/odm_etc_sensors/"
        maybe_extract_thp_calibration "$OUT_DIR"
    fi

    echo "[5/5] Running verification..."
    verify_firmware "$OUT_DIR"
}

verify_firmware() {
    local dir="$1"
    local missing=0
    local opt_missing=0

    check_file() {
        local rel="$1"
        local label="$2"
        if [ -f "$dir/$rel" ] && [ -s "$dir/$rel" ]; then
            printf "  [PASS] %-48s (%s)\n" "$rel" "$label"
        else
            printf "  [MISSING] %-45s (%s)\n" "$rel" "$label"
            missing=$((missing + 1))
        fi
    }

    check_opt_file() {
        local rel="$1"
        local label="$2"
        if [ -f "$dir/$rel" ] && [ -s "$dir/$rel" ]; then
            printf "  [PASS] %-48s (%s)\n" "$rel" "$label"
        else
            printf "  [OPT]  %-48s (%s)\n" "$rel" "$label"
            opt_missing=$((opt_missing + 1))
        fi
    }

    check_dir_nonempty() {
        local rel="$1"
        local label="$2"
        local optional="${3:-0}"
        if [ -d "$dir/$rel" ] && [ -n "$(find "$dir/$rel" -type f -print -quit 2>/dev/null)" ]; then
            printf "  [PASS] %-48s (%s)\n" "$rel/" "$label"
        elif [ "$optional" = "1" ]; then
            printf "  [OPT]  %-48s (%s)\n" "$rel/" "$label"
            opt_missing=$((opt_missing + 1))
        else
            printf "  [MISSING] %-45s (%s)\n" "$rel/" "$label"
            missing=$((missing + 1))
        fi
    }

    echo "=== Verifying Xiaomi Pad 8 (yupei) Firmware Tree: $dir ==="
    if [ "${MODE:-}" = "verify" ] && [ -d "$dir/stock-dt" ] && \
       { [ ! -s "$dir/stock-dt/stock-base.dtb" ] || [ ! -s "$dir/stock-dt/yupei-dtbo.dtbo" ]; } && \
       { [ -s "$dir/stock-dt/dtbo_a.img" ] || [ -s "$dir/stock-dt/vendor_boot_a.img" ]; }; then
        echo "--- Attempting to extract missing stock DTB/DTBO from saved images ---"
        extract_dtbs_from_images "$dir/stock-dt"
    fi
    echo "--- Stock Device Tree (for prepare-boot-dtb-yupei.py) ---"
    check_file "stock-dt/stock-base.dtb" "Stock SM8735 base DTB"
    check_file "stock-dt/yupei-dtbo.dtbo" "Stock yupei board DTBO"

    echo "--- ADSP & PD Service Maps (Audio / Battery / USB-PD / Sensors) ---"
    check_file "qcom/sm8735/yupei/adsp.mdt" "ADSP MDT header"
    check_file "qcom/sm8735/yupei/adsp.b00" "ADSP split segments (adsp.b00..b52)"
    check_file "qcom/sm8735/yupei/adsp_dtb.mdt" "ADSP DTB MDT header"
    check_file "qcom/sm8735/yupei/adsp_dtb.b00" "ADSP DTB split segments"
    check_file "qcom/sm8735/yupei/adspr.jsn" "ADSP root PD JSON"
    check_file "qcom/sm8735/yupei/adsps.jsn" "ADSP sensor PD JSON"
    check_file "qcom/sm8735/yupei/adspua.jsn" "ADSP user audio PD JSON"
    check_file "qcom/sm8735/yupei/battmgr.jsn" "ADSP battery manager PD JSON"

    echo "--- GPU (Adreno 825) & VPU (Iris 3.3) ---"
    check_file "qcom/gen80000_aqe.fw" "Adreno Gen8 AQE firmware"
    check_file "qcom/gen80000_sqe.fw" "Adreno Gen8 SQE firmware"
    check_file "qcom/gen80600_gmu.bin" "Adreno 825 GMU firmware"
    check_file "qcom/sm8735/yupei/gen80000_zap.mbn" "Adreno Gen8 ZAP shader"
    check_file "qcom/sm8735/yupei/vpu30_2v.mbn" "Iris VPU 3.3 firmware"

    echo "--- Wireless (WCN7750 Wi-Fi 7 + Bluetooth + WPSS) ---"
    check_file "qcom/sm8735/yupei/wpss.mdt" "WPSS MDT header"
    check_file "qcom/sm8735/yupei/wpss.b00" "WPSS split segments"
    check_file "ath12k/WCN7750/hw1.0/regdb.bin" "WCN7750 regulatory DB (regdb_xiaomi.bin)"
    check_file "ath12k/WCN7750/hw1.0/board.bin" "WCN7750 board data (bd_p82.elf)"
    check_file "ath12k/WCN7750/hw1.0/m3.bin" "WCN7750 PHY ucode (phy_ucode.elf)"
    check_file "ath12k/WCN7750/hw1.0/aux_ucode.bin" "WCN7750 AUX ucode (aux_ucode.elf)"
    check_file "ath12k/WCN7750/hw1.0/qdss.cfg" "WCN7750 QDSS config"
    check_file "qca/ornbtfw10.mbn" "WCN7750 BT firmware MBN"
    check_file "qca/ornbtfw10.tlv" "WCN7750 BT firmware TLV"
    check_file "qca/ornnv10.bin" "WCN7750 BT NVM config"

    echo "--- Touch (NT36532E), Keyboard (WN8030), Speakers (SIA9187) ---"
    local has_touch_fw=0 has_touch_cal=0
    for panel in csot boe; do
        if [ -f "$dir/novatek/yupei/novatek_nt36532_yupei_fw_${panel}.bin" ] && [ -s "$dir/novatek/yupei/novatek_nt36532_yupei_fw_${panel}.bin" ]; then
            printf "  [PASS] %-48s (NT36532E %s touch firmware)\n" "novatek/yupei/novatek_nt36532_yupei_fw_${panel}.bin" "${panel^^}"
            has_touch_fw=1
        fi
        if [ -f "$dir/thp-cfg/yupei-${panel}-calibration.json" ] && [ -s "$dir/thp-cfg/yupei-${panel}-calibration.json" ]; then
            printf "  [PASS] %-48s (Private %s THP electrode calibration JSON)\n" "thp-cfg/yupei-${panel}-calibration.json" "${panel^^}"
            has_touch_cal=1
        fi
    done
    if [ "$has_touch_fw" -eq 0 ]; then
        printf "  [MISSING] %-45s (Need CSOT or BOE NT36532E touch firmware)\n" "novatek/yupei/novatek_nt36532_yupei_fw_{csot,boe}.bin"
        missing=$((missing + 1))
    fi
    if [ "$has_touch_cal" -eq 0 ]; then
        printf "  [MISSING] %-45s (Need CSOT or BOE THP calibration JSON)\n" "thp-cfg/yupei-{csot,boe}-calibration.json"
        missing=$((missing + 1))
    fi
    check_file "nanosic/yupei/MCU_Upgrade.bin" "Nanosic WN8030 keyboard MCU firmware"
    check_file "si-in/yupei/sipa.bin" "SI-IN SIA9187 quad-amp firmware"

    echo "--- ADSP SSC Sensors ---"
    check_dir_nonempty "sensors/odm_etc_sensors" "ODM sensor configs (/odm/etc/sensors)" 0
    check_dir_nonempty "sensors/vendor_etc_sensors" "Vendor sensor configs (/vendor/etc/sensors)" 0
    check_dir_nonempty "sensors/persist_sensors_registry" "Device persist registry (optional, recommended)" 1

    echo "================================================================"
    if [ "$missing" -eq 0 ]; then
        echo "VERIFY RESULT: PASS (0 required files missing, $opt_missing optional items absent)"
        return 0
    else
        echo "VERIFY RESULT: FAIL ($missing required file(s) missing, $opt_missing optional items absent)"
        return 1
    fi
}

MODE=""
ROM_DIR=""
VENDOR_DIR=""
ODM_DIR=""

while [ $# -gt 0 ]; do
    case "$1" in
        --from-adb)
            MODE="adb"
            shift
            ;;
        --from-fastboot-rom)
            MODE="rom"
            ROM_DIR="${2:?Missing <rom_dir> argument}"
            shift 2
            ;;
        --verify)
            MODE="verify"
            if [ $# -ge 2 ] && [[ "$2" != --* ]]; then
                OUT_DIR="$2"
                shift 2
            else
                shift
            fi
            ;;
        --out)
            OUT_DIR="${2:?Missing --out argument}"
            shift 2
            ;;
        --vendor-dir)
            VENDOR_DIR="${2:?Missing --vendor-dir argument}"
            shift 2
            ;;
        --odm-dir)
            ODM_DIR="${2:?Missing --odm-dir argument}"
            shift 2
            ;;
        --ref-repo)
            REF_REPO="${2:?Missing --ref-repo argument}"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "$MODE" in
    adb)    run_from_adb ;;
    rom)    run_from_fastboot_rom "$ROM_DIR" "$VENDOR_DIR" "$ODM_DIR" ;;
    verify) verify_firmware "$OUT_DIR" ;;
    *)
        usage >&2
        exit 2
        ;;
esac
