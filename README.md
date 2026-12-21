# xiaomi-pad8-ubuntu

> [!IMPORTANT] 
> - 测试机型：Xiaomi Pad 8 12+256G HyperOS 4.0.12.0。
> - 解锁BL及root自行解决。
> - 代码及工程文档在项目完成后一并提交，目前只更新项目进度。

> [!TIP]
> docs应当是给AI读的，人类不适合阅读。后续会撰写适合人类阅读的文档。
---

# Xiaomi Pad 8 (`yupei` / P82) Mainline Linux

小米平板 8（`yupei` / Qualcomm SM8735P `TunaP`，骁龙 8s Gen 4）主线 Linux 内核（**Linux 7.4-rc2**）与 Ubuntu 26.04 ARM64 移植项目。
> [!WARNING]
>  **安全声明与设备警示**
> - 本项目仅适用于 **小米平板 8（`yupei` / SM8735P，`msm-id=0x2b6`，`miboard-id=0xa`）**，**严禁**与小米平板 8 Pro（`piano` / SM8750P）的镜像或 DTB 混用。
> - 目前 Stage 1–3b 的全部实机验证均通过 **`fastboot boot` 纯内存（RAM）启动**完成，**不写入 UFS、不修改分区表、不触碰 `dtbo` / `vbmeta` / A/B 槽位**。
> - 本仓库**目前不包含**任何私有固件、原厂分区转储、设备标定数据（如传感器 persist registry）或个人隐私信息。



---

## 当前进度总览

| 阶段 | 状态 | 核心进展 |
|---|---|---|
| **Stage 0** | ✅ 已完成 | 工具链搭建、原厂 DTB/DTBO 解包与 Gunyah 安全隔离脚本 `prepare-boot-dtb-yupei.py` 就绪 |
| **Stage 1** | ✅ 已实机验收 | 纯 RAM 启动 Linux 7.4-rc2，`gcc`/`tcsrcc`/`tlmm`/`rpmh`/USB 2.0 NCM/`simpledrm`/`ramoops` 通路跑通 |
| **Stage 2a** | ✅ 已实机验收 | `icc-sm8735`、`pmxr2230`、SMMU/ITS、UFS 4.0（只读）、QUPv3、双 KTZ8866 背光、NT36532E 触控、WN8030 键盘、物理按键 |
| **Stage 3a** | ✅ 已实机验收 | `dispcc-sm8735` + DPU 12.3 + 4nm 双 DSI PHY v5.2 + 华星光电 CSOT **3200×2136 144 Hz** 原生显示 |
| **Stage 3b** | ✅ 内核侧已实机验收 | ADSP + `qcom_pd_mapper` + `pmic_glink`/UCSI/正反插（`GPIO122`）+ `fsa4480` + 4nm QMP v6 USB3/DP PHY + `xiaomi_qbg` 单电芯电量/USB 遥测 + FastRPC |
| **Stage 4** | 🚧 设计完成 / 待实测 | Adreno 825 GPU（`gpucc-sm8735` + `drm/msm` + Mesa 26.2+/26.3）与 Iris VPU 3.3（2-pipe）视频编解码离线设计已完成 |
| **Stage 5** | ⏳ 待开展 | 集成式 WCN7750 Wi-Fi/BT、4× SIA9187 Smart PA 功放、TI `bq25960` 45W 快充与深度待机 |
| **Stage 6** | ⏳ 待开展 | 摄像头（OV13B10 / OV08D10）、红外发射、手写笔无线充、Ubuntu 完整生态与双系统工具链 |

---

## 硬件适配状态

| 子系统 | 硬件规格 / 关键标识 | 当前状态 | 备注 |
|---|---|---|---|
| **SoC** | Qualcomm SM8735P (`TunaP`, `soc_id=694`) | ✅ 正常运行 | 基于 `yzddmr6/linux-sm8750` (7.4-rc2) 移植 `sm8735` 平台层 |
| **显示面板** | CSOT 双 DSI DSC (`3200×2136`, 90/120/144 Hz) | ✅ 原生点亮 | `dispcc-sm8735` + DPU 12.3 + 4nm DSI PHY v5.2 |
| **背光** | 双 KTZ8866 (`a88000` / `a98000` `@0x11`) | ✅ 正常运行 | 与 Pad 8 Pro 复用 |
| **触控与手写笔** | Novatek NT36532E (`a90000.spi`, `spi4.0`) | ✅ 正常运行 | 已创建 `/dev/nvt-thp-spi0.0` |
| **磁吸键盘** | Nanosic WN8030 (`a94000.i2c`, `@0x4c`) | ✅ 正常运行 | 已创建 `/dev/hidraw0` |
| **存储 (UFS)** | SK hynix UFS 4.0 (`HN8T171EJKX151`, `1d84000`) | 🟡 只读验证通过 | 当前纯 RAM 调试镜像保持 `disabled` 以防误写 |
| **ADSP / FastRPC** | `remoteproc@3000000` + `compute-cb@3..8` | ✅ 正常运行 | `/dev/fastrpc-adsp-secure` 就绪，零 SMMU Context Fault |
| **USB-C / UCSI** | DWC3 + 4nm QMP v6 (`88e8000`) + `fsa4480` + `GPIO122` | ✅ 正常运行 | 支持正反插检测、PD 3.0 与 `super-speed` 5 Gbps 协商能力 |
| **电池与电源遥测** | `P82_9200mah_45w` (PM7550BA QBG) | ✅ 只读遥测 | 独立驱动 `xiaomi_qbg`（双 Owner：`0x8009` QBG + `0x800a` MCA USB） |
| **传感器 (SSC)** | `lsm6dso` / `qmc6308` / `stk3bcx` (经 ADSP) | 🟡 内核侧就绪 | 私有配置已提取，待 Ubuntu rootfs 阶段接入 `hexagonrpcd` + `libssc` |
| **GPU** | Adreno 825 (`gen8_6_0`, `0x44030000`) | 🚧 Stage 4a 进行中 | 2 Slices / 4 CCU，2432 KiB GMEM；上游 Mesa `main` (26.3-devel) 已合入支持 |
| **视频编解码** | Iris 3.3 / VPU 3.3 (`aa00000`, 2-pipe) | 🚧 Stage 4a 进行中 | 对应 `videocc-sm8735` 与 `vpu30_2v.mbn` |
| **Wi-Fi / BT** | 集成式 WCN7750 (`wpss`) / `ornbtfw10` | ⏳ Stage 5 | 非 PCIe 架构，开发期使用 USB NCM 联网 |
| **扬声器功放** | 4× SIA9187 (`89c000.i2c`, `0x6c..0x6f`) | ⏳ Stage 5 | 实机锁定非 `fs19xx`，需独立适配 `sia91xx` 驱动 |
| **快充芯片** | TI `bq25960` (`88c000.i2c`, `0x65`/`0x3f`) | ⏳ Stage 5 | 45W 电荷泵快充与限流策略待接入 |

---

## 与 Pad 8 Pro (`piano` / SM8750P) 的关键差异

移植过程中已通过原厂 DTB/DTBO 与实机测试核验以下架构差异，避免直接照搬 `sm8750` 参数：

- **GPU / 视频**：Adreno 825 (`gen8_6_0`, 4nm `LUCID_OLE` PLL) 与 VPU 3.3 2-pipe，不同于 8 Pro 的 Adreno 830 (`gen8_0_0`, 3nm) 与 VPU 3.5 4-pipe。
- **USB3/DP Combo PHY**：SM8735 为 **4nm QMP v6**（`sm8650_usb3dpphy_cfg`，`reg size 0x3000`），Type-C 方向引脚为 **`TLMM GPIO122`**（而非 8 Pro 的 3nm QMP v8 与 `GPIO61`）。
- **电池与功放**：单电芯 PM7550BA QBG（走 `xiaomi_qbg` 双 Owner GLINK 协议，不触发 `piano` 的 `xiaomi_mca` 写入路径）+ 4× SIA9187 功放（而非双 BQ27Z561 + SC8541 + 4× FS19xx）。
- **无线架构**：集成式 WCN7750（`remoteproc-wpss` + AHB/SNOC，无 PCIe），不同于 8 Pro 的 PCIe WCN7860。
- **内存与基址**：ADSP `0x03000000`、IPCC `0x00406000`、`adspslpi_mem` 为 `0x9a300000`（83.5 MiB）。

---


## 仓库目录与私有资产说明

请将以下从平板或原厂线刷包中提取的私有文件**严格保存在本仓库之外**，切勿提交：
- 原厂 `NON-HLOS.bin` / `BTFM.bin` 解包固件（如 `adsp.*`、`gen80000_zap.mbn`、`vpu30_2v.mbn`、`wpss.*` 等）
- 本机完整分区备份与 GPT 备份
- `persist/sensors/registry` 等包含本机标定、MAC 或序列号的数据

## 致谢与参考

- [yzddmr6/linux-sm8750](https://github.com/yzddmr6/linux-sm8750) — Linux 7.4-rc2 基线与外设补丁参考
- 小米平板 8 Pro (`piano`) 主线移植项目 (`xiaomipad-8pro-mainline`) — 工具链、DTBO 隔离方案及共用外设参考
- `LineageOS/android_kernel_qcom_sm8750` 与 `MiCode/Xiaomi_Kernel_OpenSource` (`yupei-w-oss`) — SM8735 (`Tuna`) 寄存器与平台驱动 GPL 参考

