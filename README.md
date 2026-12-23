# xiaomi-pad8-ubuntu

小米平板 8（`yupei` / P82，型号 `25097RP43C`，Qualcomm SM8735P `TunaP` / 骁龙 8s Gen 4）

主线 Linux 内核（**Linux 7.4-rc2**）与 **Ubuntu 26.04 LTS ARM64** 移植项目。

> [!WARNING]
> **安全声明与设备警示**
> - 本项目仅适用于 **小米平板 8（`yupei` / SM8735P，`msm-id=0x2b6`，`miboard-id=0xa`）**，**严禁**与小米平板 8 Pro（`piano` / SM8750P）的镜像、内核或 DTB 混用。
> - 目前 **Stage 1–5** 的全部实机验证均通过 **`fastboot boot` 纯内存（RAM）启动**完成（主板级 DTS 保持 `ufs@1d84000` 为 `disabled`），**不写入 UFS、不修改分区表、不触碰 `dtbo` / `vbmeta` / A/B 槽位**。
> - 本仓库**不包含**任何私有固件、原厂分区转储、设备标定数据（如传感器 `persist` registry）或个人隐私信息。

> [!IMPORTANT]
> - 测试机型：Xiaomi Pad 8 12+256G，HyperOS `OS4.0.12.0.XPZCNXM`。
> - 解锁 BL 及 Root 请自行解决。
> - 代码、补丁与工程文档将按阶段整理后推送，当前仓库持续同步项目进度与硬件基线。
> - 目前归档部分补丁

> [!TIP]
> `docs/` 下的工程规格文档主要面向开发与 AI 协作上下文，不适合作为新手上手教程阅读；待 Stage 6 双系统方案稳定后，会单独撰写面向用户的安装与使用指南。

---

## 当前进度总览

| 阶段 | 状态 | 核心进展 |
|---|---|---|
| **Stage 0** | ✅ 已完成 | 工具链搭建、原厂 `TunaP` DTB / `OS4.0.12.0` DTBO 解包与 Gunyah 隔离脚本 `prepare-boot-dtb-yupei.py` 就绪 |
| **Stage 1** | ✅ 已实机验收 | 纯 RAM 点亮 Linux 7.4-rc2：`gcc`/`tcsrcc`/`tlmm`/`rpmh`/USB 2.0 NCM/`simpledrm`/`ramoops` 通路跑通 |
| **Stage 2a** | ✅ 已实机验收 | `icc-sm8735`、`pmxr2230`、SMMU/ITS、海力士 UFS 4.0（专用只读诊断探盘通过）、QUPv3、双 KTZ8866 背光、NT36532E 触控、WN8030 键盘、物理按键/霍尔开关 |
| **Stage 2b** | ✅ 已实机验收 | NT36532E THP 触控与 WN8030 键盘/触控板实机验通；纯 RAM 首次进入 Ubuntu 26.04 GNOME 桌面，并定位绕过 SM8735P 无 SVE/SVE2 引发的 LLVM `SIGILL` |
| **Stage 3a** | ✅ 已实机验收 | `dispcc-sm8735` + DPU 12.3 + 4nm 双 DSI PHY v5.2（修复从 PLL 镜像与 `CMN_CTRL_5`）+ 华星光电 CSOT **3200×2136 144 Hz** 原生显示 |
| **Stage 3b** | ✅ 内核侧已实机验收 | ADSP + `qcom_pd_mapper` + `pmic_glink`/UCSI/正反插（`GPIO122`）+ `fsa4480` + 4nm QMP v6 USB3/DP PHY + `xiaomi_qbg` 单电芯电量/USB 遥测 + FastRPC |
| **Stage 4a** | ✅ 内核侧已实机验收 | Adreno 825 GPU（`gpucc-sm8735` + 根治 `cmd-db` 空 `gmxc.lvl` 导致的 GMU 二次唤醒超时，11 档 `264–1150 MHz` DVFS 零报错）与 Iris VPU 3.3（2-pipe）硬编解码 |
| **Stage 4b** | ✅ 已实机验收 | 交叉构建无 LLVM 的 Mesa 26.2.6 + Adreno 825 回移补丁；实机通过 GLES 3.2、Vulkan 1.4.354 Turnip、**144 Hz 原生 GNOME Wayland 硬件合成**及 GStreamer 6 路 V4L2 硬编解码枚举 |
| **Stage 5a** | ✅ 已实机验收 | 共享 `gpi_dma2`/`qupv3_2` 底座 + `pm8550vs@6` + `QCA_WCN7750` 蓝牙（BT 6.0，3 秒 BLE 扫描 42 设备）+ `remoteproc_wpss` 探活与 QRTR `WLFW` 枚举 |
| **Stage 5a+** | ✅ 已实机验收 | 集成式 WCN7750 `ath12k` Hybrid-AHB 驱动与 `wifi@17110040` DTS；实机通过 `phy0`/`wlan0` 注册与三频段扫描（发现 13 个真实 AP，0 WPSS crash / 0 SMMU fault） |
| **Stage 5b** | ✅ 已实机验收 | ADSP AudioReach + 3 对 LPI DMIC（AP `gpio152` 使能）+ 4× SIA9187 扬声器功放（`PRIMARY_TDM_RX_0`，四重硬件限幅保护，4 声道闭环 SNR `+59.6 dB`，0 XRUN） |
| **Stage 5c** | ✅ 已实机验收 | PSCI OSI `s2idle` 深度休眠（含/去 `clk_ignore_unused` 均 2/2 轮零告警）、霍尔/按键唤醒、`xiaomi_qbg` 白名单控制面（默认 100% / 可选 80% 保护）+ TI `bq25960` 电荷泵快充 |
| **Stage 6** | ⏳ 待开展 | 双系统持久化落盘与切换工具链（单 A 槽轮转）、SSC 传感器用户态、摄像头（OV13B10 / OV08D10）、红外发射、手写笔无线充及完整 Ubuntu 生态 |

---

## 硬件适配状态

| 子系统 | 硬件规格 / 关键标识 | 当前状态 | 备注 |
|---|---|---|---|
| **SoC** | Qualcomm SM8735P（`TunaP`，`soc_id=694`） | ✅ 正常运行 | 基于 `yzddmr6/linux-sm8750`（7.4-rc2）移植 `sm8735` 平台层 |
| **显示面板** | 华星光电 CSOT 双 DSI DSC（`3200×2136`，90/120/144 Hz） | ✅ 原生点亮 | `dispcc-sm8735` + DPU 12.3 + 4nm DSI PHY v5.2，已跑通 144 Hz Wayland |
| **背光** | 双 KTZ8866（`a88000` / `a98000` `@0x11`） | ✅ 正常运行 | 复用 Pad 8 Pro 驱动，平滑调光正常 |
| **GPU** | Adreno 825（`gen8_6_0`，`0x44030000`） | ✅ 硬件加速就绪 | 2 Slices / 4 CCU / 2432 KiB GMEM；Mesa 26.2.6 Freedreno（GLES 3.2）& Turnip（Vulkan 1.4.354）均已实机通过 |
| **视频编解码** | Iris 3.3 / VPU 3.3（`aa00000`，2-pipe） | ✅ 正常运行 | `videocc-sm8735` + `vpu30_2v.mbn`；支持 H.264/HEVC/VP9/AV1 硬解与 H.264/HEVC 硬编 |
| **触控与手写笔** | Novatek NT36532E（`a90000.spi`，`spi4.0`） | ✅ 正常运行 | `/dev/nvt-thp-spi0.0` 与用户态 `yupei-thp-finger` 实机验收通过 |
| **磁吸键盘** | Nanosic WN8030（`a94000.i2c`，`@0x4c`） | ✅ 正常运行 | I2C HID 键盘与触控板（`15D9:00A3`）工作正常 |
| **存储（UFS）** | SK hynix UFS 4.0（`HN8T171EJKX151`，`1d84000`） | 🟡 只读验证通过 | 纯 RAM 阶段主板级 DTS 保持 `disabled` 以防误写 |
| **ADSP / FastRPC** | `remoteproc@3000000` + `compute-cb@3..8` | ✅ 正常运行 | `/dev/fastrpc-adsp-secure` 就绪，零 SMMU Context Fault |
| **USB-C / UCSI** | DWC3 + 4nm QMP v6（`88e8000`）+ `fsa4480` + `GPIO122` | ✅ 正常运行 | 支持正反插检测、PD 3.0 与 5 Gbps 协商能力；`fsa4480` 仅用于 SBU/DP（不支持被动模拟耳机） |
| **电池与电源管理** | `P82_9200mah_45w`（PM7550BA QBG） | ✅ 遥测与控制就绪 | 独立驱动 `xiaomi_qbg`（ADSP 双 Owner `0x8009` + `0x800a`），支持默认 100% / 可选 80% 充电保护与 PD/PPS 协同 |
| **快充与休眠** | 单电荷泵 TI `bq25960`（`88c000.i2c@65`）+ `s2idle` | ✅ Stage 5c 通过 | 2:1 电荷泵 PPS 快充（`0x3f` 为辅助占位页严禁盲写）与 PSCI OSI `cluster_pd` 深度待机 |
| **蓝牙** | WCN7750-BT（`uart14@898000` / `ornbtfw10`） | ✅ Stage 5a 通过 | `QCA_WCN7750` 驱动 + `pm8550vs@6` 供电，BT 6.0 / BLE 扫描正常 |
| **Wi-Fi** | 集成式 WCN7750（`wpss` + `ath12k` Hybrid-AHB） | ✅ Stage 5a+ 通过 | `wifi@17110040` DTS + Hybrid-AHB 传输层，`wlan0` 已跑通三频段扫描 |
| **音频（扬声器 / 麦克风）** | 3 对 LPI DMIC + 4× SIA9187（`PRIMARY_TDM_RX_0`） | ✅ Stage 5b 通过 | 适配 `snd-soc-sia91xx` 与四重防烧限幅，配套 UCM2 / PipeWire 4ch 配置 |
| **传感器（SSC）** | `lsm6dso` / `qmc6308` / `stk3bcx` / `sx937x`（经 ADSP） | 🟡 内核侧就绪 | 私有配置已提取，待 Stage 6 持久化根系统接入 `hexagonrpcd` + `libssc` |
| **摄像头 / 红外 / 笔充** | 后 OV13B10 / 前 OV08D10、`ir-spi`、`sc96231` | ⏳ Stage 6 | 归入生态完善阶段 |

---

## 与 Pad 8 Pro（`piano` / SM8750P）的关键差异

移植过程中已通过原厂 DTB/DTBO 与实机测试核验以下架构差异，避免直接照搬 `sm8750` 参数：

- **CPU 指令集（SVE 屏蔽）**：SM8735P（`MIDR 0x410fd811`）在 Gunyah 运行态屏蔽了 `sve`/`sve2`，带 LLVM JIT 的用户态组件（如旧版 `llvmpipe`）可能触发 `SIGILL`；本机 Mesa 26.2.6 采用 `-Dllvm=disabled` 构建以彻底规避。
- **显示 PHY 与面板**：SM8735 为 **4nm DSI PHY v5.2**（需放开主从 PLL 镜像与 `CMN_CTRL_5=0x07`，CSOT 面板需 `rate_b2_first`），不同于 8 Pro 的 3nm DSI PHY v7.2。
- **GPU / 视频**：Adreno 825（`gen8_6_0`，2 Slices / 4 CCU / `2432 KiB` GMEM，4nm `LUCID_OLE` PLL，`cmd-db` 含 16 项全零占位 `gmxc.lvl` 需回退 `mx.lvl`）与 Iris VPU 3.3（2-pipe、单 `AXI0`），不同于 8 Pro 的 Adreno 830（3nm，3 Slices）与 VPU 3.5（4-pipe）。
- **USB3/DP Combo PHY**：SM8735 为 **4nm QMP v6**（`sm8650_usb3dpphy_cfg`，`reg size 0x3000`），Type-C 方向引脚为 **`TLMM GPIO122`**（而非 8 Pro 的 3nm QMP v8 与 `GPIO61`）。
- **电池与快充**：单电芯 PM7550BA QBG（走 `xiaomi_qbg` 双 Owner GLINK 协议，与 `piano` 的 `xiaomi_mca` 完全解耦）+ 单电荷泵 TI `bq25960`（`@0x65`），而非 8 Pro 的双 BQ27Z561 + SC8541。
- **音频架构**：无外置 WCD/WSA Codec，采用 3 对 LPI DMIC（需 AP `tlmm gpio152` 使能）+ 4 颗 **SIA9187**（挂 `PRIMARY_TDM_RX_0`），不同于 8 Pro 的 4 颗 **FS19xx**（`SECONDARY_TDM_RX_0`）。
- **无线架构**：集成式 WCN7750（`remoteproc-wpss` + `ath12k` Hybrid-AHB，无 PCIe），不同于 8 Pro 的 PCIe WCN7860。
- **内存与基址**：ADSP `0x03000000`、IPCC `0x00406000`、`adspslpi_mem` 为 `0x9a300000`（83.5 MiB）。

---

## 工程文档与仓库规划

以下工程文档与开源资产将随阶段整理逐步入库（大体积镜像与预编译包将通过 GitHub Releases 分发，不直接提交至 Git 历史）：

- **工程文档（`docs/`）**：
  - `yupei-hardware-baseline.md` — 硬件基线总表、MMIO 地址速查、保留内存与 UFS 分区契约
  - `yupei-porting-plan.md` — 分阶段移植规划与关键工程经验沉淀
  - `stage1-bringup-spec.md` — Stage 1 最小主线内核点亮规格
  - `stage2-3a-peripherals-display-spec.md` — Stage 2a/2b 外设与桌面 + Stage 3a 原生 144 Hz 显示
  - `stage3b-adsp-power-sensors-spec.md` — Stage 3b ADSP、USB-C、`xiaomi_qbg` 与 FastRPC
  - `stage4-gpu-video-spec.md` — Stage 4a Adreno 825 / Iris VPU 3.3 + Stage 4b Mesa 26.2.6
  - `stage5-connectivity-audio-power-spec.md` — Stage 5a 蓝牙与 WPSS、5b 音频与 SIA9187、5c 快充与 `s2idle`
  - `stage5a+6-wifi-peripherals-dualboot-spec.md` — Stage 5a+ WCN7750 Wi-Fi 验收与 Stage 6 双系统落盘规格
- **源码与配置（计划结构）**：`patches/`（各阶段内核补丁与 `yupei-adreno825.patch`）、`scripts/`（`prepare-boot-dtb-yupei.py`、构建打包与诊断脚本）、`configs/audio/`（UCM2 / PipeWire 4ch / topology 源文件）。

---

## 私有资产与合规说明

请将以下从平板或原厂线刷包中提取的私有文件**严格保存在本仓库之外**，切勿提交：

- 原厂 `NON-HLOS.bin` / `BTFM.bin` 解包固件（如 `adsp.*`、`gen80000_zap.mbn`、`vpu30_2v.mbn`、`wpss.*`、`ornbtfw10.*`、触控/键盘/功放私有固件等）
- 本机完整分区备份、基带与 GPT 备份
- `persist/sensors/registry` 等包含本机标定、MAC 或序列号的数据
- 小米官方线刷包、原始 `dtbo.img` / 反编译设备树与第三方解锁工具

---

## 致谢与参考

- [yzddmr6/linux-sm8750](https://github.com/yzddmr6/linux-sm8750) — Linux 7.4-rc2 基线与外设补丁参考
- 小米平板 8 Pro（`piano`）主线移植项目（`xiaomipad-8pro-mainline`）— 工具链、DTBO 隔离方案及共用外设参考
- `LineageOS/android_kernel_qcom_sm8750` 与 `MiCode/Xiaomi_Kernel_OpenSource`（`yupei-w-oss`）— SM8735（`Tuna`）寄存器与平台驱动 GPL 参考
