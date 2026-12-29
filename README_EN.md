# Xiaomi Pad 8 (`yupei` / SM8735P) — Mainline Linux 7.4 + Native Ubuntu 26.04 LTS Dual-Boot

<p align="center">
  <a href="README.md">简体中文</a> | <strong>English</strong>
</p>

This repository contains the clean-room kernel patch series, Mesa backport patch, Skyward Recovery adaptation patches, build scripts, firmware extraction helper, and full engineering documentation to run **mainline Linux `7.4-rc2` + native Ubuntu 26.04 LTS ARM64 GNOME Desktop** on **Xiaomi Pad 8** (`25097RP43C`, codename `yupei` / P82, SoC **Qualcomm SM8735P / Snapdragon 8s Gen 4**), dual-booting alongside stock HyperOS via **[Skyward Recovery](https://github.com/Denverzzq/skyward-pad8-main)** **without modifying the GPT partition table**.

> **⚠️ Clean-Room & Licensing Policy**
> - **No proprietary firmware, stock partition images, device-specific calibration files, or private AVB signing keys are distributed in this repository.**
> - Every component is built on your own machine from upstream open-source repositories + the patches in this repo. Proprietary firmware and your exact stock DTBO are extracted from **your own tablet or official HyperOS fastboot ROM** using `tools/extract-firmware.sh`, and a local 4096-bit RSA AVB signing key is generated automatically on your host.
> - **Do NOT confuse Xiaomi Pad 8 (`yupei` / SM8735P, 4nm IP) with Xiaomi Pad 8 Pro (`piano` / SM8750P, 3nm IP).** Their DSI PHY, USB3/DP PHY, GPU, VPU, Wi-Fi/BT bus architecture, speaker amplifiers, charge pump, and cameras are fundamentally different.

> **⚠️ Disclaimer**: Unlocking the bootloader and installing a dual-boot OS carry inherent risk. Always back up all partitions and personal data before proceeding. Use at your own risk.

---

## 1. Hardware Support Matrix (Verified on Real Hardware)

| Subsystem | Hardware (`yupei` / SM8735P) | Status | Notes |
|---|---|---|---|
| **Dual-Boot Storage** | SK Hynix UFS 4.0 MCQ + Skyward (No GPT edits) | ✅ Working | Single-slot A 3-partition rotation + `userdata` pinned extents (`100 GiB` Ubuntu ↔ HyperOS one-click switching) |
| **Display & Backlight** | 4nm DSI PHY v5.2 + DPU 12.3 + CSOT 3200×2136 | ✅ Working | Native **90 / 120 / 144 Hz** Dual-DSI DSC + Dual KTZ8866 backlight |
| **GPU Acceleration** | Adreno 825 (`gen8_6_0`, 264–1150 MHz) | ✅ Working | LLVM-free Mesa 26.2.6: OpenGL ES 3.2 (Freedreno) + Vulkan 1.4 (Turnip) |
| **Video Codec (VPU)** | Iris VPU 3.3 (2-pipe) | ✅ Working | V4L2 hardware decode (H.264/HEVC/VP9/AV1) & encode (H.264/HEVC) |
| **Touchscreen & Stylus** | Novatek NT36532E (SPI THP) | ✅ Working | `yupei-thp-finger` userspace daemon + `sc96231` wireless pen charger |
| **Magnetic Keyboard** | Nanosic WN8030 (I2C HID `15D9:00A3`) | ✅ Working | Keyboard, multi-touch touchpad, and Hall lid switch (`SW_LID`) |
| **Wi-Fi 7 & BT 6.0** | Integrated WCN7750 (WPSS + `ath12k` Hybrid-AHB + `ornbtfw10`) | ✅ Working | Cold-boot RF calibration (`21 dBm`, `~201 Mbps` 5 GHz / 0% loss), concurrent Wi-Fi + BT coexistence, persistent local MAC |
| **Audio** | ADSP AudioReach + 4× SIA9187 + 3× LPI DMIC pairs | ✅ Working | Hardware speaker protection (`-12 dB` cap); survives `s2idle` suspend/resume cleanly |
| **Power & Suspend** | `xiaomi_qbg` single-cell + TI `bq25960` 45W CP + `s2idle` | ✅ Working | Optional 80% charge cap (default 100%), power-button & lid `s2idle` suspend/resume |
| **Sensors & IR** | ADSP SSC (`lsm6dso`/`qmc6308`/`stk3bcx`) + `ir-spi` | ✅ Working | `hexagonrpcd` + `libssc` + `iio-sensor-proxy` auto-rotation/ALS, 38 kHz IR TX |
| **Dual Cameras** | Titan 975 CAMSS + Front OV08D10 / Rear OV13B10 + CN3927V | ✅ Working | Real I2C addr `0x10`, `libcamera 0.7.0` SoftISP + built-in `dma_heap` + PipeWire / GNOME Snapshot |
| **USB-C** | DWC3 + 4nm QMP v6 PHY + `GPIO122` orientation + `fsa4480` | ✅ Working | USB 3.0 5 Gbps, PD/PPS, USB digital audio (no passive analog headset) |

---

## 2. Repository Layout

```text
xiaomi-pad8-ubuntu/
├── README.md                        # Chinese README
├── README_EN.md                     # This file
├── LICENSE                          # MIT + per-component upstream license summary
├── configs/
│   └── yupei-persistent.config      # Persistent kernel config fragment for SM8735P
├── patches/
│   ├── kernel/0001..0026-*.patch    # 26 clean commits on top of yzddmr6/linux-sm8750 @ e87020348
│   ├── mesa/0001-yupei-adreno825.patch
│   └── skyward/                     # Skyward AVB footer preservation patch & devices/yupei.toml
├── audio/                           # ALSA AudioReach topology source (Xiaomi-Pad-8.m4), UCM2 & PipeWire 4ch config
├── userspace/
│   ├── initramfs/init               # Skyward /skyward/map mount & fail-closed BCB recovery script
│   ├── yupei-thp-finger/            # NT36532E THP touch daemon C++ source & Makefile
│   ├── libyupei-llvm-generic/       # LD_PRELOAD shim avoiding LLVM SVE SIGILL on SM8735P
│   ├── sensors/                     # ARM64 .deb builder for ADSP SSC sensors
│   └── scripts/                     # yupei-switch-os, yupei-status, yupei-bt-address
├── tools/
│   ├── extract-firmware.sh          # Extracts proprietary firmware & stock DTBO from your device/ROM
│   ├── build-kernel.sh              # Clones kernel, applies 26 patches, builds & AVB-signs boot/init_boot/vendor_boot
│   ├── build-mesa.sh                # Cross-builds LLVM-free Mesa 26.2.6 for Adreno 825
│   ├── build-ubuntu-skyward.sh      # Assembles Ubuntu 26.04 ARM64 rootfs & Skyward flashable ZIP
│   ├── prepare-boot-dtb-yupei.py    # Offline DTBO isolation & Gunyah arch_timer exporter
│   └── add-unsigned-avb-footer.py   # Unsigned AVB 1.0 footer helper
└── docs/                            # 10 detailed engineering specs (Chinese, Stage 0 – Stage 6C)
```

---

> **Quick Links**: [Fast Installation Guide (Prebuilt Open-Source Release Kit)](docs/INSTALL_EN.md) · [Skyward Recovery v0.6.1](https://github.com/Denverzzq/skyward-pad8-main/releases/tag/v0.6.1) · [Engineering Docs](docs/yupei-porting-plan.md)

## 3. Build From Source & Install Guide

> **Fast Path (Recommended — No Cross-Compiler Needed)**: Download the prebuilt open-source Release archives from [Releases](https://github.com/Denverzzq/xiaomi-pad8-ubuntu/releases) and run `tools/extract-firmware.sh` + `tools/pack-from-release.sh` (~3 min). See **[docs/INSTALL_EN.md](docs/INSTALL_EN.md)**. Below are the full from-source cross-compilation steps.

> **Host Requirements**: Linux x86_64 (Ubuntu 24.04 or WSL2 Ubuntu 24.04 on ext4 with at least `40 GiB` free space).

### Step 0: Install Host Dependencies

```bash
sudo apt-get update
sudo apt-get install -y \
  git bc bison flex libssl-dev libelf-dev dwarves cpio lz4 zstd \
  gcc-aarch64-linux-gnu g++-aarch64-linux-gnu binutils-aarch64-linux-gnu \
  device-tree-compiler python3 python3-libfdt python3-pip python3-mako python3-yaml \
  ninja-build pkg-config libwayland-bin patchelf libglib2.0-bin libglib2.0-dev-bin \
  protobuf-c-compiler p7zip-full \
  squashfs-tools e2fsprogs alsa-utils m4 nlohmann-json3-dev \
  qemu-user-static adb fastboot openssl curl wget unzip
```

You also need AOSP `mkbootimg.py`, `avbtool.py`, `ufdt_apply_overlay` (from `libufdt`), and a static `busybox-aarch64` binary (configurable via environment variables or script flags — see `--help`).

### Step 1: Extract Proprietary Firmware & Stock DTBO From Your Own Device

> **Critical**: The isolated boot DTB must match the exact HyperOS `dtbo_a` currently installed on your tablet.

- **Option A (Recommended — rooted Xiaomi Pad 8 running HyperOS over ADB)**:
  ```bash
  ./tools/extract-firmware.sh --from-adb --out ./work/firmware
  ./tools/extract-firmware.sh --verify ./work/firmware
  ```
- **Option B (From an official HyperOS fastboot ROM after unpacking `super.img` into `vendor` & `odm`)**:
  ```bash
  ./tools/extract-firmware.sh --from-fastboot-rom /path/to/yupei_images_xxx \
    --vendor-dir /path/to/vendor --odm-dir /path/to/odm --out ./work/firmware
  ./tools/extract-firmware.sh --verify ./work/firmware
  ```

### Step 2: Build Kernel & AVB-Signed Boot Images

Clones `yzddmr6/linux-sm8750` at `e87020348`, applies all 26 patches cleanly via `git am`, builds `Image` + DTB + modules, runs DTBO isolation, auto-generates a local 4096-bit RSA key at `./work/keys/avb-signing.pem`, and produces AVB-signed Boot Image v4 `boot.img`, `init_boot.img`, and `vendor_boot.img`:

```bash
./tools/build-kernel.sh --workdir ./work --firmware-dir ./work/firmware
```

### Step 3: Cross-Build Mesa 26.2.6 (Adreno 825) & Sensor Packages

```bash
./tools/build-mesa.sh --workdir ./work
python3 userspace/sensors/build-sensors-debs-yupei.py --workdir ./work
```

### Step 4: Build the Skyward-Flashable Ubuntu 26.04 Package

Prepare the official `ubuntu-26.04-desktop-arm64` desktop squashfs (see `--help`), then run:

```bash
./tools/build-ubuntu-skyward.sh \
  --workdir ./work \
  --firmware-dir ./work/firmware \
  --squashfs /path/to/ubuntu-desktop.squashfs
```

The output package is written to `./work/out/skyward/ubuntu-26.04-yupei-skyward.zip`.

### Step 5: Flash Skyward Recovery & Install Dual-Boot

1. Build Skyward Recovery for `yupei` from [Denverzzq/skyward-pad8-main](https://github.com/Denverzzq/skyward-pad8-main) (includes `devices/yupei.toml` and AVB footer preservation).
2. Back up your stock partitions (`boot_a`, `init_boot_a`, `vendor_boot_a`, `recovery_a`), then flash `fastboot flash recovery_a skyward-yupei-recovery.img`.
3. Boot into Skyward Recovery, decrypt `userdata` with your lockscreen passcode, push `ubuntu-26.04-yupei-skyward.zip` to `/sdcard/Download/`, install Ubuntu (e.g., `100 GiB` rootfs), and boot **Ubuntu 26.04**.
4. Use the desktop **Switch to HyperOS** shortcut (or `sudo yupei-switch-os android` / `sudo yupei-switch-android` / `sudo yupei-reboot-skyward`) anytime to switch seamlessly between Ubuntu and HyperOS.

---

## 4. Tips & Known Quirks

- **Live hardware diagnostics**: Run `sudo yupei-status` inside Ubuntu to inspect battery, charge pump, `s2idle` stats, Bluetooth, and quad-speaker amp registers.
- **Terminal focus quirk with IBus on Wayland**: Ubuntu 26.04's default GTK4 terminal (`ptyxis`) can occasionally lose input focus with IBus CJK input methods; installing classic `gnome-terminal` avoids this cleanly:
  ```bash
  sudo apt-get install -y gnome-terminal
  sudo update-alternatives --set x-terminal-emulator /usr/bin/gnome-terminal.wrapper
  ```
- **Firefox**: If the Snap Firefox crashes on certain video sites, install the official Mozilla APT `.deb` package instead.

---

## 5. Engineering Documentation (`docs/`, Chinese)

Full register-level hardware baselines, bring-up logs, and root-cause analyses across all stages are archived in [`docs/`](docs/yupei-porting-plan.md):
- [Porting Plan & Progress](docs/yupei-porting-plan.md) · [Hardware Baseline](docs/yupei-hardware-baseline.md)
- [Stage 1 Bring-Up](docs/stage1-bringup-spec.md) · [Stage 2/3a Peripherals & 144 Hz Display](docs/stage2-3a-peripherals-display-spec.md) · [Stage 3b ADSP/USB/Battery](docs/stage3b-adsp-power-sensors-spec.md)
- [Stage 4 Adreno 825 GPU & Iris VPU](docs/stage4-gpu-video-spec.md) · [Stage 5 BT/Audio/45W CP/s2idle](docs/stage5-connectivity-audio-power-spec.md) · [Stage 5a+/6A WCN7750 Wi-Fi & Sensors](docs/stage5a+6-wifi-peripherals-dualboot-spec.md)
- [Stage 6B Skyward Dual-Boot](docs/stage6b-skyward-dualboot-spec.md) · [Stage 6C-1 Native Dual Cameras](docs/stage6c-camera-spec.md)

---

## 6. License & Credits

- Original scripts, tools, configs, and documentation in this repository are licensed under the **MIT License** (see [LICENSE](LICENSE)).
- `patches/kernel/` is licensed under **GPL-2.0-only**; `patches/mesa/` under **MIT**; `patches/skyward/` under **AGPL-3.0-only** (matching upstream Skyward).
- Credits & upstream foundations:
  - [yzddmr6/linux-sm8750](https://github.com/yzddmr6/linux-sm8750) & [xiaomipad-8pro-mainline](https://github.com/yzddmr6/xiaomipad-8pro-mainline)
  - [Skyward Recovery](https://github.com/Denverzzq/skyward-pad8-main) & upstream Skyward authors
  - Linux Kernel, Mesa (Freedreno / Turnip), libcamera, PipeWire, and the Qualcomm mainline community
