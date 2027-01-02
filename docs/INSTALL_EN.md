# Xiaomi Pad 8 (`yupei`) Ubuntu 26.04 Dual-Boot Installation Guide

<p align="center">
  <a href="INSTALL.md">简体中文</a> | <strong>English</strong> · <a href="../README_EN.md">Back to README</a>
</p>

This guide walks through installing **HyperOS + native Ubuntu 26.04 LTS dual-boot** on Xiaomi Pad 8 using the **prebuilt open-source Release archives**. No Linux kernel, Mesa, or C++ cross-compilation is required, and **neither the GPT partition table nor your Android data is erased**.

> [!WARNING]
> **Read Before Installing**
> 1. **Xiaomi Pad 8 (`yupei` / `25097RP43C` / SM8735P) ONLY.** Never flash onto Xiaomi Pad 8 Pro (`piano` / SM8750P).
> 2. An unlocked bootloader is required (root access is recommended for single-command firmware & `dtbo_a` extraction).
> 3. Always back up stock `recovery_a`, `boot_a`, `init_boot_a`, `vendor_boot_a`, `misc`, `metadata`, and personal data before flashing.

---

## 1. Prerequisites

1. **Linux Host** (Ubuntu 24.04 or WSL2 Ubuntu 24.04 on ext4 with at least `25 GiB` free space — no cross-compiler or manual AOSP downloads needed; `mkbootimg.py`, `avbtool.py`, `ufdt_apply_overlay`, and static `busybox-aarch64` are bundled inside `userspace-tools`):
   ```bash
   sudo apt-get update
   sudo apt-get install -y python3 python3-libfdt lz4 openssl p7zip-full squashfs-tools e2fsprogs libglib2.0-bin qemu-user-static adb fastboot unzip
   ```
   *(On non-systemd WSL2, if `chroot` reports `Exec format error`, register `qemu-aarch64` once via `sudo tee /proc/sys/fs/binfmt_misc/register < /usr/lib/binfmt.d/qemu-aarch64.conf`.)*
2. **Download the Release Open-Source Kit** into `./work/release/`:
   - `yupei-ubuntu-v1.0.4-kernel-modules.tar.gz`
   - `yupei-ubuntu-v1.0.4-mesa-26.2.6-arm64.tar.gz`
   - `yupei-ubuntu-v1.0.4-userspace-tools.tar.gz`
   - `SHA256SUMS.assets`
3. **Download Skyward Recovery** from [Denverzzq/skyward-pad8-main Releases](https://github.com/Denverzzq/skyward-pad8-main/releases/tag/v0.6.1): `skyward-v0.6.1-yupei-OS4.0.12.0.XPZCNXM.zip` (verify against `SHA256SUMS`).
4. **Download official Ubuntu 26.04 ARM64 Desktop ISO**: `ubuntu-26.04-desktop-arm64.iso` (pass the ISO directly; the script extracts and merges desktop layers automatically).

---

## 2. Extract Proprietary Firmware & Stock DTBO From Your Own Tablet

> To respect proprietary licensing and support multiple HyperOS builds cleanly, proprietary firmware is not included in the Release and is extracted locally from your device:

```bash
git clone https://github.com/Denverzzq/xiaomi-pad8-ubuntu.git
cd xiaomi-pad8-ubuntu

# Recommended: rooted HyperOS tablet connected via USB Debugging
./tools/extract-firmware.sh --from-adb --out ./work/firmware
./tools/extract-firmware.sh --verify ./work/firmware
```

*(Alternatively use `--from-fastboot-rom` with an official fastboot ROM; see `./tools/extract-firmware.sh --help`.)*

---

## 3. Assemble the Skyward-Flashable Package Locally (~3 min)

`pack-from-release.sh` verifies `SHA256SUMS.assets`, isolates your exact stock DTBO, generates a local 4096-bit RSA AVB key, signs the Boot Image v4 trio, and assembles `ubuntu-26.04-yupei-skyward.zip`:

```bash
./tools/pack-from-release.sh \
  --release-dir ./work/release \
  --firmware-dir ./work/firmware \
  --ubuntu-iso /path/to/ubuntu-26.04-desktop-arm64.iso
```

Output: `./work/out/skyward/ubuntu-26.04-yupei-skyward.zip`.

---

## 4. Flash Skyward Recovery & Install Dual-Boot

1. **Flash Skyward Recovery** in Fastboot mode:
   ```bash
   unzip skyward-v0.6.1-yupei-OS4.0.12.0.XPZCNXM.zip
   fastboot flash recovery_a skyward-v0.6.1-yupei-OS4.0.12.0.XPZCNXM.img
   fastboot reboot recovery
   ```
2. **Install Ubuntu 26.04 in Skyward**:
   - Decrypt `userdata` with your HyperOS lockscreen PIN/passcode.
   - Enable **Advanced → ADB** and push the package:
     ```bash
     adb push ./work/out/skyward/ubuntu-26.04-yupei-skyward.zip /sdcard/Download/
     ```
   - Tap **Install** in Skyward, select `/sdcard/Download/ubuntu-26.04-yupei-skyward.zip`, choose rootfs size (minimum `32 GiB`, recommended `64–100 GiB`), and wait for verification to complete.
3. **Boot Ubuntu 26.04**:
   - Open **Dual Boot** on Skyward's home screen and boot **Ubuntu 26.04**.
   - First boot automatically resizes the root filesystem and launches GNOME initial setup.
4. **Switch Back to HyperOS Anytime**:
   - Double-click **Switch to HyperOS** on the desktop, or run `sudo yupei-switch-os android` (or `sudo yupei-switch-android`; run `sudo yupei-reboot-skyward` to enter Skyward).
   - Once verified, you can delete `/sdcard/Download/ubuntu-26.04-yupei-skyward.zip` inside HyperOS to reclaim ~`3.7 GiB`.
