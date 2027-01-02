# Xiaomi Pad 8 (`yupei` / SM8735P) — 主线 Linux 7.4 + 原生 Ubuntu 26.04 LTS 双系统

<p align="center">
  <strong>简体中文</strong> | <a href="README_EN.md">English</a>
</p>

本仓库提供 **小米平板 8（型号 `25097RP43C`，代号 `yupei` / P82，SoC Qualcomm SM8735P / 骁龙 8s Gen 4）** 移植 **主线 Linux `7.4-rc2` + 原生 Ubuntu 26.04 LTS ARM64 GNOME 桌面** 的全部开源补丁、构建脚本、固件提取工具与全阶段工程文档，并通过 **[Skyward Recovery](https://github.com/Denverzzq/skyward-pad8-main)** 实现 **零改写 GPT 分区表的 HyperOS ↔ Ubuntu 原生双系统一键互切**。

> **⚠️ 版权与构建原则（Clean-Room）**
> - 本仓库**不包含任何小米/高通闭源固件、原厂分区镜像、本机标定文件或个人 AVB 签名私钥**。
> - 所有构建脚本均在用户本地机器上拉取上游开源代码、应用本仓库补丁、通过 `tools/extract-firmware.sh` 从**用户自己的平板或官方 HyperOS 线刷包**提取专有固件，并在本地自动生成专属 AVB 4096-bit RSA 签名密钥完成构建。
> - **切勿将小米平板 8（`yupei` / SM8735P，4nm IP）与小米平板 8 Pro（`piano` / SM8750P，3nm IP）混用**——两者在 DSI PHY、USB3/DP PHY、GPU、VPU、Wi-Fi/BT 架构、音频功放、电荷泵与摄像头上均存在根本差异。

> **⚠️ 风险提示**：刷机与双系统操作需要已解锁 Bootloader，操作前请务必备份全分区与重要数据。作者不对任何设备变砖、数据丢失或保修失效承担责任。

---

## 一、硬件支持矩阵（全栈实机验收）

| 子系统 | 硬件规格（`yupei` / SM8735P） | 状态 | 备注 |
|---|---|---|---|
| **双系统持久化** | 海力士 UFS 4.0 MCQ + Skyward（不动 GPT） | ✅ 实机通过 | 单 A 槽 3 分区原子轮换 + `userdata` Pinned Extents（`100 GiB` Ubuntu + 原生 HyperOS 互切） |
| **原生显示** | 4nm DSI PHY v5.2 + DPU 12.3 + CSOT 3200×2136 | ✅ 实机通过 | 原生 **90 / 120 / 144 Hz** 双 DSI DSC（支持双 KTZ8866 背光） |
| **GPU 硬件加速** | Adreno 825（`gen8_6_0`, 264–1150 MHz） | ✅ 实机通过 | Mesa 26.2.6 无 LLVM 构建，OpenGL ES 3.2（Freedreno）+ Vulkan 1.4（Turnip） |
| **视频硬编解码** | Iris VPU 3.3（2-pipe） | ✅ 实机通过 | V4L2 硬解 H.264 / HEVC / VP9 / AV1 与硬编 H.264 / HEVC |
| **触控与手写笔** | Novatek NT36532E（SPI THP） | ✅ 实机通过 | `yupei-thp-finger` 用户态守护，支持多点触控与官方手写笔无线充（`sc96231`） |
| **磁吸键盘** | Nanosic WN8030（I2C HID `15D9:00A3`） | ✅ 实机通过 | 键盘、触控板与霍尔合盖（`SW_LID`）均正常 |
| **Wi-Fi 7 & 蓝牙 6.0** | 集成式 WCN7750（WPSS + `ath12k` Hybrid-AHB + `ornbtfw10`） | ✅ 实机通过 | 支持冷启动射频校准（`21 dBm`、5 GHz 实测 `~201 Mbps` / 0 丢包）与 BT 并发共存，内置固定本地 MAC 服务 |
| **音频系统** | ADSP AudioReach + 4× SIA9187 + 3 对 LPI DMIC | ✅ 实机通过 | 四重防烧喇叭硬件限幅（`-12 dB` 硬顶），休眠唤醒后声卡/麦克风常驻不断连 |
| **电源与深度休眠** | `xiaomi_qbg` 单电芯 + TI `bq25960` 45W 快充 + `s2idle` | ✅ 实机通过 | 支持默认 100% / 可选 80% 充电保护、电源键与合盖 `s2idle` 休眠唤醒 |
| **传感器与红外** | ADSP SSC（`lsm6dso`/`qmc6308`/`stk3bcx`）+ `ir-spi` | ✅ 实机通过 | `hexagonrpcd` + `libssc` + `iio-sensor-proxy` 自动旋转/光感、38 kHz 红外发射 |
| **原生双摄像头** | Titan 975 CAMSS + 前 OV08D10 / 后 OV13B10 + CN3927V | ✅ 实机通过 | 真实 I2C 地址 `0x10`，`libcamera 0.7.0` SoftISP + 内建 `dma_heap` + PipeWire / GNOME 相机可用 |
| **USB-C** | DWC3 + 4nm QMP v6 PHY + `GPIO122` 正反插 + `fsa4480` | ✅ 实机通过 | 支持 USB 3.0 5 Gbps、PD/PPS 与 Type-C 数字音频（无被动模拟耳机） |

---

## 二、仓库目录结构

```text
xiaomi-pad8-ubuntu/
├── README.md                        # 本文件（中文）
├── README_EN.md                     # 英文说明（English）
├── LICENSE                          # MIT + 各子目录上游开源协议声明
├── configs/
│   └── yupei-persistent.config      # SM8735P 持久化全栈内核增量配置
├── patches/
│   ├── kernel/0001..0034-*.patch    # 34 个连续清洁内核补丁（基于 yzddmr6/linux-sm8750 @ e87020348）
│   ├── mesa/0001-yupei-adreno825.patch
│   └── skyward/                     # Skyward AVB Footer 保留补丁与 devices/yupei.toml
├── audio/                           # ALSA AudioReach 拓扑源码 (Xiaomi-Pad-8.m4)、UCM2 与 PipeWire 4ch 配置
├── userspace/
│   ├── initramfs/init               # Skyward /skyward/map 挂载与 fail-closed BCB 恢复脚本
│   ├── yupei-thp-finger/            # NT36532E THP 触控守护 C++ 源码与 Makefile
│   ├── libyupei-llvm-generic/       # 规避 SM8735P 无 SVE 触发 LLVM SIGILL 的 LD_PRELOAD 垫片源码
│   ├── sensors/                     # ADSP SSC 传感器 ARM64 .deb 构建脚本
│   └── scripts/                     # yupei-switch-os、yupei-status、yupei-bt-address
├── tools/
│   ├── extract-firmware.sh          # 从本机（root ADB）或官方线刷包提取闭源固件与原厂 DTBO
│   ├── build-kernel.sh              # 一键拉取内核、打 34 个补丁、编译并本地 AVB 签名打包三镜像
│   ├── build-mesa.sh                # 无 LLVM 交叉编译 Mesa 26.2.6 (Adreno 825)
│   ├── build-ubuntu-skyward.sh      # 组装 Ubuntu 26.04 ARM64 根文件系统与 Skyward 可刷入 ZIP
│   ├── prepare-boot-dtb-yupei.py    # DTBO 离线隔离与 Gunyah arch_timer 导出工具
│   └── add-unsigned-avb-footer.py   # 无签名 AVB 1.0 Footer 附加工具
└── docs/                            # Stage 0 – Stage 6C 全阶段 10 篇工程技术规格与排障实录
```

---

> **快捷入口**：[快速安装指南（使用 Release 预编译开源套件）](docs/INSTALL.md) · [Skyward Recovery v0.6.1 下载](https://github.com/Denverzzq/skyward-pad8-main/releases/tag/v0.6.1) · [全阶段工程文档](docs/yupei-porting-plan.md)

## 三、从零构建与安装指南（在自己机器上编译）

> **快速路径（推荐，免交叉编译）**：下载本仓库 [Releases](https://github.com/Denverzzq/xiaomi-pad8-ubuntu/releases) 中的预编译开源套件，配合 `tools/extract-firmware.sh` + `tools/pack-from-release.sh` 约 3 分钟即可完成本地打包，详见 **[docs/INSTALL.md](docs/INSTALL.md)**。下方为完全从源码交叉编译步骤。

> **宿主机要求**：Linux x86_64（推荐 Ubuntu 24.04 / WSL2 Ubuntu 24.04，ext4 分区预留至少 `40 GiB` 可用空间）。

### 步骤 0：安装宿主机编译依赖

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

此外还需要准备 AOSP `mkbootimg.py`、`avbtool.py`、`ufdt_apply_overlay`（来自 `libufdt`）及静态版 `busybox-aarch64`（可通过环境变量或 `--help` 参数指定路径）。

### 步骤 1：从你自己的平板提取闭源固件与原厂 DTBO

> **重要**：小米平板 8 的 `dtbo_a` 必须与你平板当前运行的 HyperOS 版本严格一致，因此必须从你自己的设备（或对应版本的官方线刷包）提取。

- **方式 A（推荐，平板已解锁并 Root，运行 HyperOS）**：
  ```bash
  ./tools/extract-firmware.sh --from-adb --out ./work/firmware
  ./tools/extract-firmware.sh --verify ./work/firmware
  ```
- **方式 B（从官方 HyperOS 线刷包提取，需先解包 `super.img` 得到 `vendor`/`odm` 目录）**：
  ```bash
  ./tools/extract-firmware.sh --from-fastboot-rom /path/to/yupei_images_xxx \
    --vendor-dir /path/to/vendor --odm-dir /path/to/odm --out ./work/firmware
  ./tools/extract-firmware.sh --verify ./work/firmware
  ```

### 步骤 2：构建主线内核与 AVB 签名三镜像

脚本会自动克隆 `yzddmr6/linux-sm8750`（基线 commit `e87020348`）、应用全部 34 个补丁、交叉编译内核与模块、隔离原厂 DTBO，并在 `./work/keys/avb-signing.pem` **本地自动生成**一把 4096-bit RSA 密钥完成 Boot Image v4 AVB 签名：

```bash
./tools/build-kernel.sh --workdir ./work --firmware-dir ./work/firmware
```

### 步骤 3：交叉编译 Mesa 26.2.6（Adreno 825 无 LLVM）与传感器包

```bash
# 1) 交叉构建 Mesa 26.2.6 (Freedreno GLES 3.2 + Turnip Vulkan 1.4)
./tools/build-mesa.sh --workdir ./work

# 2) 构建 ADSP SSC 传感器 ARM64 .deb 包
python3 userspace/sensors/build-sensors-debs-yupei.py --workdir ./work
```

### 步骤 4：打包 Skyward 可刷入的 Ubuntu 26.04 镜像

先下载官方 `ubuntu-26.04-desktop-arm64.iso` 并准备好合并后的桌面 `squashfs`（详见脚本 `--help`），然后运行：

```bash
./tools/build-ubuntu-skyward.sh \
  --workdir ./work \
  --firmware-dir ./work/firmware \
  --squashfs /path/to/ubuntu-desktop.squashfs
```

产物位于 `./work/out/skyward/ubuntu-26.04-yupei-skyward.zip`。

### 步骤 5：刷入 Skyward Recovery 并安装双系统

1. 从 [Denverzzq/skyward-pad8-main](https://github.com/Denverzzq/skyward-pad8-main) 构建 `yupei` 专用 Skyward Recovery 镜像（已包含 `devices/yupei.toml` 与 `init_boot` AVB Footer 保留补丁）。
2. 完整备份本机分区（尤其是 `boot_a`/`init_boot_a`/`vendor_boot_a`/`recovery_a`），通过 `fastboot flash recovery_a skyward-yupei-recovery.img` 刷入 Recovery。
3. 进入 Skyward Recovery，输入锁屏密码解密 `userdata`，将 `ubuntu-26.04-yupei-skyward.zip` 推送至 `/sdcard/Download/`，在 Skyward 界面中执行安装（分配根分区容量如 `100 GiB`）并选择 **Ubuntu 26.04** 启动。
4. 进入 Ubuntu 桌面后，可通过桌面图标 **Switch to HyperOS**（或终端 `sudo yupei-switch-os android` / `sudo yupei-switch-android` / `sudo yupei-reboot-skyward`）随时一键切回原生 HyperOS。

---

## 四、使用小贴士

- **硬件状态自检**：在 Ubuntu 终端运行 `sudo yupei-status` 可一键查看电池、快充电荷泵、`s2idle` 计数、蓝牙与四扬声器状态。
- **终端输入法焦点提示**：Ubuntu 26.04 默认的 GTK4 终端 `ptyxis` 在 Wayland + IBus 中文输入法下偶发失焦无法打字，推荐安装经典终端：
  ```bash
  sudo apt-get install -y gnome-terminal
  sudo update-alternatives --set x-terminal-emulator /usr/bin/gnome-terminal.wrapper
  ```
- **浏览器崩溃提示**：若 Snap 版 Firefox 在部分视频网站闪退，建议换装 Mozilla 官方 APT 源的 `.deb` 版 Firefox。

---

## 五、全阶段工程文档导航

全部技术细节、寄存器实测数据与排障实录均归档于 `docs/`：

| 文档 | 内容简介 |
|---|---|
| [docs/yupei-porting-plan.md](docs/yupei-porting-plan.md) | 总体移植路线图、全阶段进度总览与防踩坑汇总 |
| [docs/yupei-hardware-baseline.md](docs/yupei-hardware-baseline.md) | Pad 8 vs Pad 8 Pro 硬件对照、MMIO 速查、保留内存与分区契约 |
| [docs/stage1-bringup-spec.md](docs/stage1-bringup-spec.md) | Stage 1 首次点亮主线 Linux 7.4（GCC/TCSRCC/TLMM/RPMh/DTBO 隔离） |
| [docs/stage2-3a-peripherals-display-spec.md](docs/stage2-3a-peripherals-display-spec.md) | Stage 2a/2b 外设与无 SVE SIGILL 绕过 + Stage 3a 原生双 DSI 144 Hz 显示 |
| [docs/stage3b-adsp-power-sensors-spec.md](docs/stage3b-adsp-power-sensors-spec.md) | Stage 3b ADSP、4nm QMP v6 USB3/DP PHY、`xiaomi_qbg` 单电芯遥测与 FastRPC |
| [docs/stage4-gpu-video-spec.md](docs/stage4-gpu-video-spec.md) | Stage 4a/4b Adreno 825 GPU（`gmxc.lvl` 修复 + Mesa 26.2.6）与 Iris VPU 3.3 |
| [docs/stage5-connectivity-audio-power-spec.md](docs/stage5-connectivity-audio-power-spec.md) | Stage 5a 蓝牙/WPSS、5b 4× SIA9187 音频与 DMIC、5c 45W 快充与 `s2idle` |
| [docs/stage5a+6-wifi-peripherals-dualboot-spec.md](docs/stage5a+6-wifi-peripherals-dualboot-spec.md) | Stage 5a+ 集成式 WCN7750 `ath12k` Hybrid-AHB Wi-Fi 与 Stage 6A 红外/笔充/SSC 传感器 |
| [docs/stage6b-skyward-dualboot-spec.md](docs/stage6b-skyward-dualboot-spec.md) | Stage 6B Skyward 零改写 GPT 双系统落盘、Boot v4 AVB 与 LPASS 音频 watchdog 根治 |
| [docs/stage6c-camera-spec.md](docs/stage6c-camera-spec.md) | Stage 6C-1 Titan 975 CAMSS、双摄 `0x10` 定址与 `libcamera` SoftISP 接入 |

---

## 六、开源协议与致谢

- 本仓库原创脚本、工具、用户态配置与文档以 **MIT License** 开源，详见 [LICENSE](LICENSE)。
- `patches/kernel/` 遵循 **GPL-2.0-only**；`patches/mesa/` 遵循 **MIT**；`patches/skyward/` 遵循上游 Skyward 的 **AGPL-3.0-only**。
- 衷心感谢以下上游开源项目与社区先驱的工作：
  - [yzddmr6/linux-sm8750](https://github.com/yzddmr6/linux-sm8750) & [xiaomipad-8pro-mainline](https://github.com/yzddmr6/xiaomipad-8pro-mainline)
  - [Skyward Recovery](https://github.com/Denverzzq/skyward-pad8-main) 及上游 Skyward 项目
  - Linux Kernel、Mesa (Freedreno / Turnip)、libcamera、PipeWire 与 PostmarketOS / AARCH64 社区
