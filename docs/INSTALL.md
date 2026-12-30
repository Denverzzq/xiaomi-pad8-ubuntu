# 小米平板 8（`yupei`）Ubuntu 26.04 双系统安装指南

<p align="center">
  <strong>简体中文</strong> | <a href="INSTALL_EN.md">English</a> · <a href="../README.md">返回 README</a>
</p>

本指南面向希望使用 **GitHub Release 预编译开源套件** 快速安装 **HyperOS + 原生 Ubuntu 26.04 LTS 双系统** 的用户。全程**无需编译 Linux 内核、Mesa 或 C++ 工具**，且**不修改 GPT 分区表、不清空 Android 数据**。

> [!WARNING]
> **安装前必读**
> 1. 仅适用于 **小米平板 8（`yupei` / 型号 `25097RP43C` / SM8735P）**，**严禁**用于小米平板 8 Pro（`piano` / SM8750P）。
> 2. 需已解锁 Bootloader（推荐已 Root 以便一键提取本机固件与 `dtbo_a`）。
> 3. 操作前请务必备份原厂 `recovery_a`、`boot_a`、`init_boot_a`、`vendor_boot_a`、`misc`、`metadata` 与个人重要数据。

---

## 一、准备文件与环境

1. **宿主机**：Ubuntu 24.04 / WSL2 Ubuntu 24.04（ext4 文件系统，预留至少 `25 GiB` 空间），安装打包基础工具（无需交叉编译器，也无需手动下载 AOSP `mkbootimg`/`avbtool`/`libufdt`/`busybox`，均已随开源套件提供）：
   ```bash
   sudo apt-get update
   sudo apt-get install -y python3 python3-libfdt lz4 openssl p7zip-full squashfs-tools e2fsprogs libglib2.0-bin qemu-user-static adb fastboot unzip
   ```
   *(若在未启用 `systemd` 的 WSL2 中遇到 `chroot` 报 `Exec format error`，可执行 `sudo tee /proc/sys/fs/binfmt_misc/register < /usr/lib/binfmt.d/qemu-aarch64.conf` 临时注册 `qemu-aarch64`。)*
2. **下载本项目最新 Release 开源套件**（放到 `./work/release/`）：
   - `yupei-ubuntu-v1.0.3-kernel-modules.tar.gz`
   - `yupei-ubuntu-v1.0.3-mesa-26.2.6-arm64.tar.gz`
   - `yupei-ubuntu-v1.0.3-userspace-tools.tar.gz`（已内含 `mkbootimg.py`、`avbtool.py`、`ufdt_apply_overlay`、静态 `busybox-aarch64` 与 `extract-thp-calibration.py`）
   - `SHA256SUMS.assets`
3. **下载 Skyward Recovery**：从 [Denverzzq/skyward-pad8-main Releases](https://github.com/Denverzzq/skyward-pad8-main/releases/tag/v0.6.1) 下载 `skyward-v0.6.1-yupei-OS4.0.12.0.XPZCNXM.zip` 并核对 `SHA256SUMS`。
4. **下载官方 Ubuntu 26.04 ARM64 桌面 ISO**：`ubuntu-26.04-desktop-arm64.iso`（直接传入 ISO 即可，脚本会自动提取并合并桌面层）。

---

## 二、提取你本机的闭源固件与原厂 DTBO

> 为遵守开源协议并兼容不同 HyperOS 小版本，本 Release 不包含小米/高通专有固件，需从你自己的平板提取：

```bash
git clone https://github.com/Denverzzq/xiaomi-pad8-ubuntu.git
cd xiaomi-pad8-ubuntu

# 方式 A（推荐）：平板开机在 HyperOS（已 Root + USB 调试），连上电脑运行
./tools/extract-firmware.sh --from-adb --out ./work/firmware
./tools/extract-firmware.sh --verify ./work/firmware
```

*(如无 Root，也可使用 `--from-fastboot-rom` 从官方线刷包提取，运行 `./tools/extract-firmware.sh --help` 查看详细用法。)*

---

## 三、3 分钟本地合成 Skyward 双系统刷机包

运行 `pack-from-release.sh`（自动校验 `SHA256SUMS.assets`、隔离你的原厂 DTBO、本地生成你专属的 AVB 签名密钥并组装 `ubuntu-26.04-yupei-skyward.zip`）：

```bash
./tools/pack-from-release.sh \
  --release-dir ./work/release \
  --firmware-dir ./work/firmware \
  --ubuntu-iso /path/to/ubuntu-26.04-desktop-arm64.iso
```

成功后在 `./work/out/skyward/ubuntu-26.04-yupei-skyward.zip` 生成最终刷机包。

---

## 四、刷入 Skyward Recovery 并安装双系统

1. **刷入 Skyward Recovery**（重启到 Fastboot 后执行）：
   ```bash
   unzip skyward-v0.6.1-yupei-OS4.0.12.0.XPZCNXM.zip
   fastboot flash recovery_a skyward-v0.6.1-yupei-OS4.0.12.0.XPZCNXM.img
   fastboot reboot recovery
   ```
2. **在 Skyward 界面安装 Ubuntu 26.04**：
   - 输入 HyperOS 锁屏密码解密 `userdata`；
   - 进入 **Advanced → ADB**，将刷机包推入平板存储：
     ```bash
     adb push ./work/out/skyward/ubuntu-26.04-yupei-skyward.zip /sdcard/Download/
     ```
   - 在 Skyward 首页点击 **安装 (Install)**，选择 `/sdcard/Download/ubuntu-26.04-yupei-skyward.zip`，按提示分配根分区大小（最低 `32 GiB`，建议 `64–100 GiB`），等待写入与校验完成。
3. **启动 Ubuntu 26.04**：
   - 返回 Skyward 首页 → **双系统 (Dual Boot)** → 选择 **Ubuntu 26.04** 并启动；
   - 首次开机自动扩容文件系统并进入桌面初始向导，完成后即可使用全栈硬件（144 Hz / GPU / 触控 / 键盘 / Wi-Fi 7 / 蓝牙 / 四扬声器 / 双摄 / `s2idle` 休眠）。
4. **一键切换回 HyperOS**：
   - 双击桌面 **Switch to HyperOS** 图标，或在终端执行 `sudo yupei-switch-os android`（或 `sudo yupei-switch-android`；执行 `sudo yupei-reboot-skyward` 返回 Skyward 菜单）。
   - 安装成功后，切回 HyperOS 可删除 `/sdcard/Download/ubuntu-26.04-yupei-skyward.zip` 释放约 `3.7 GiB` 空间。
