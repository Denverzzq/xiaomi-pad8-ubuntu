# 小米平板 8（`yupei` / SM8735P）主线 Linux + Ubuntu 26.04 移植规划

> [!IMPORTANT]
> **前置基线**：[硬件基线与启动契约](yupei-hardware-baseline.md)  
> **安全红线**：Stage 1–4 阶段的全部内核验证均严格通过 `fastboot boot` **纯内存启动**完成，**严禁写入 UFS、严禁修改分区表、严禁刷写 A/B 槽位、`dtbo` 或 `vbmeta`**。

---

## 1. 当前工程进度总览

| 阶段 | 状态 | 说明与文档 |
|---|---|---|
| **Stage 0** | ✅ 已完成 | 构建环境、原厂 DTB/DTBO 解包与 Gunyah 安全隔离脚本 `prepare-boot-dtb-yupei.py` 就绪 |
| **Stage 1** | ✅ 已实机验收 | 纯 RAM 启动 Linux 7.4-rc2，GCC/TCSRCC/TLMM/RPMh/USB2 NCM/`simpledrm` 通路跑通（commit `2e1606a92`，详见 [stage1-bringup-spec.md](stage1-bringup-spec.md)） |
| **Stage 2a** | ✅ 已实机验收 | `icc-sm8735`、`pmxr2230`、SMMU/ITS、UFS 4.0 MCQ（只读）、QUPv3、双 KTZ8866 背光、NT36532E 触控、WN8030 键盘、物理按键（commit `7b9863977`） |
| **Stage 3a** | ✅ 已实机验收 | `dispcc-sm8735` + DPU 12.3 + 4nm 双 DSI PHY v5.2（修复主从 PLL 镜像与 `CMN_CTRL_5=0x07`）+ 3200×2136 144 Hz 原生显示（commit `e11cd4705`） |
| **Stage 3b** | ✅ 内核侧已实机验收 | ADSP + `qcom_pd_mapper` + `pmic_glink`/UCSI/正反插（`GPIO122`）+ `fsa4480` + 4nm QMP v6 USB3/DP PHY + `xiaomi_qbg` 电量/USB 遥测 + FastRPC（详见 [stage3b-adsp-power-sensors-spec.md](stage3b-adsp-power-sensors-spec.md)） |
| **Stage 4** | 🚧 离线设计完成 | Adreno 825 GPU（`gpucc-sm8735` + `drm/msm` + Mesa 26.2+/26.3）与 Iris VPU 3.3 视频编解码（详见 [stage4-gpu-video-spec.md](stage4-gpu-video-spec.md)） |
| **Stage 5** | ⏳ 待开展 | 集成式 WCN7750 Wi-Fi/BT、4 × SIA9187 扬声器功放、TI `bq25960` 45W 快充与深度待机 |
| **Stage 6** | ⏳ 待开展 | 摄像头、红外发射、手写笔无线充、Ubuntu 26.04 双系统安装链与生态完善 |

---

## 2. 上游支持现状与风险评估

| 模块 | 上游 Linux / Mesa 现状 | 公开参考源码 | 风险等级与策略 |
|---|---|---|---|
| **SM8735 (`Tuna`) SoC 基础层**（`sm8735.dtsi`、`gcc`/`pinctrl`/`tcsrcc`/`icc`） | ❌ 尚未合入 `torvalds/linux` 主线 | `LineageOS/android_kernel_qcom_sm8750`（`sun` 树）与 `MiCode/Xiaomi_Kernel_OpenSource`（`yupei-w-oss`）均公开了 GPL 源码，含 `tuna` 全套时钟/引脚/总线驱动 | 🟡 **可控**：以 `yzddmr6/linux-sm8750`（Linux 7.4-rc2）为基线，按主线风格移植（已完成） |
| **PMIC 与 eUSB2 Repeater**（`pmk8550`/`pm8550vs`/`pm8550ve`/`pm7550ba`） | ✅ 主线已具备同代驱动（`spmi-pmic-arb`、`qcom-pmic-eusb2-repeater`、`pmk8350-rtc`、`pm8998-pon` 等） | `yupei` 原厂 DTB/DTBO + `sm8750` 主线 DTSI | 🟢 **低风险**（已完成） |
| **显示（`simpledrm` → 原生 DSI）** | ✅ 可复用 8 Pro 的 `NT36532` 面板驱动与 DSC 补丁，补齐 `dispcc-sm8735` 与 DPU 参数 | `linux-sm8750` + `dispcc-tuna.c` | 🟢 **低/中风险**（Stage 3a 已验收） |
| **GPU（Adreno 825 / `gen8-6-0` / `0x44030000`）** | ⚠️ 内核 7.4-rc2 `a8xx_catalog.c` 尚未收录 `0x44030000`；上游 Mesa `main`（26.3-devel）已正式合入 Adreno 825 支持 | `gpucc-tuna.c` + `linux-sm8750` Adreno 830 补丁 + Mesa `main` | 🟠 **中高风险**：前期以 `simpledrm`/`llvmpipe` 解耦，Stage 4 集中攻关 |
| **Wi-Fi（集成式 WCN7750 + WPSS）** | ❌ **主要难点**：走集成 WPSS + AHB/SNOC（无 PCIe），上游 `ath12k` 支持尚不成熟 | 主线 `ath11k`（WCN6750 WPSS）参考 + `ath12k` + `NON-HLOS.bin` 固件 | 🔴 **高风险**：开发期使用 USB NCM 联网，留待 Stage 5 独立攻坚 |
| **蓝牙（WCN7750-BT / `ornbtfw10`）** | 🟡 主线 `btqca`/`hci_qca` 已逐步合入 `ornbtfw` 系列标识，需验证 UART/供电/固件握手 | `BTFM.bin` + DTBO `fragment@77` | 🟡 **中等风险** |
| **触控 + 笔（NT36532E）& 键盘（WN8030）** | ✅ 8 Pro 已成熟验证（`nt36532e-thp` + `piano-thp-live` + `hid-nanosic` + 键盘 TEE 认证） | 直接复用 `xiaomipad-8pro-mainline` | 🟢 **低风险**（已完成基础驱动验证） |
| **扬声器功放（4 × SIA9187）** | ❌ 无主线驱动（聚芯微电子私有 Smart PA） | OEM GPL `sipa_driver` + 8 Pro AudioReach 拓扑与 UCM2 模板 | 🟠 **中高风险**：前期保持静音防烧喇叭，Stage 5 移植精简 I2C 驱动 |
| **电池与快充（`xiaomi_qbg` + TI `bq25960`）** | ✅ 电量/USB 遥测已通过独立驱动 `xiaomi_qbg` 跑通；电荷泵 `ti,bq25960` 已有主线驱动 `bq25980_charger.c`（`CONFIG_CHARGER_BQ25980`） | 本项目 `xiaomi_qbg.c` + 主线内核自带驱动 | 🟢 基础遥测已完成 / 🟡 45W 快充策略待 Stage 5 |

---

## 3. 开发环境与仓库职责划分

内核编译与镜像构建推荐在 **Linux x86_64** 环境中进行（Windows 主机可使用 **WSL2 Ubuntu 24.04 / 26.04**，内核源码务必放在 ext4 文件系统内以避免 NTFS 性能与大小写问题，建议预留 60–80 GB 空间）。

仓库与本地工作区职责边界如下：
- **文档与集成仓**：维护 `docs/` 工程基线与规范、`tools/` 打包脚本、`initramfs/`、`device/`、`packaging/` 与固件锁文件（不含任何序列号、MAC、标定或私有二进制）。
- **独立内核仓**：基于 `yzddmr6/linux-sm8750` 分支开发，承载 `sm8735` SoC 驱动、DTSI、`sm8735-xiaomi-yupei.dts` 与配置片段。
- **本地私有备份目录（严格置于仓库之外）**：存放本机完整分区备份、A 槽原厂三镜像组、`boot-profile.json`、`boot-signing.pem`、触控标定、`persist` 传感器注册表以及 MAC/BT 地址。

---

## 4. 分阶段移植路线图（Stage 0 → Stage 6）

### Stage 0：离线工程准备与基线搭建（✅ 已完成）
1. 在 Linux / WSL2 主机配齐交叉编译器（`gcc-aarch64-linux-gnu`、`g++-13-aarch64-linux-gnu`）、`dtc`（`fdtget`/`fdtput`）、`python3-libfdt`、AOSP `mkbootimg`、`avbtool.py`、`ufdt_apply_overlay` 与静态 BusyBox ARM64。
2. 拉取主线开发基线 `yzddmr6/linux-sm8750`（Linux `7.4-rc2`）与 GPL 寄存器参考源 `LineageOS/android_kernel_qcom_sm8750`。
3. 解包原厂 `vendor_boot.img` 与 `dtbo.img`，适配 `prepare-boot-dtb-yupei.py`（`xiaomi,yupei` / `xiaomi,miboard-id = <0xa 0x0>`），在主机离线通过 `ufdt_apply_overlay` 零污染校验。

### Stage 1：首次点亮主线 Linux（✅ 已实机验收）
不挂载 UFS、不刷写分区，通过 `fastboot boot boot-ram-diag.img` 在纯内存中启动最小内核：
- 移植 `gcc-sm8735.c`、`pinctrl-sm8735.c` 并扩展 `clk-rpmh.c` / `rpmhpd.c`；
- 编写最小版 `sm8735.dtsi` 与 `sm8735-xiaomi-yupei.dts`，配置 `reserved-memory`、`ramoops@a3500000`、`simple-framebuffer@fc800000` 及 USB 2.0 外设模式（`dr_mode = "peripheral"`、`maximum-speed = "high-speed"`）；
- 复用带 180 秒看门狗的 RAM 诊断 initramfs，通过 USB NCM 网卡登录 `telnet 192.168.88.2 2323` 获取完整 `dmesg` 与 `/dev/fb0`。

### Stage 2：UFS 验证、基础输入外设与双系统准备（Stage 2a ✅ 已验收 / 双系统集成待开展）
1. **SoC 与基础外设（Stage 2a 已完成）**：
   - 补齐 `tcsrcc-sm8735.c`、`icc-sm8735`、`apps_smmu@15000000`、`ufshc@1d84000`（纯 RAM 下只读验证）；
   - 启用 `qupv3_1` / `qupv3_2`，打通双 KTZ8866 背光（`a88000` / `a98000` `@0x11`）、Novatek NT36532E 触控（`a90000.spi`）、Nanosic WN8030 磁吸键盘（`a94000.i2c` `@0x4c`）及 PMK8550 物理按键（`pon` + `gpio-keys`）。
2. **Ubuntu 26.04 双系统安装（后续集成）**：
   - 适配 `build-persistent-boot.py`、`piano-boot-switch`、`piano-switch.py`、KernelSU 切换模块及维护 RAM 镜像（LUN4：`boot_a`=96M、`init_boot_a`=8M、`vendor_boot_a`=96M）；
   - 使用 `build-rootfs-image.py` 构建 `yupei` Ubuntu 26.04 ARM64 `root.sparse.img`；
   - **上机安装铁律**：完整备份所有非 `userdata` 分区与每个 LUN 的原始 GPT 并校验 SHA-256，先通过 v2 `boot-ram-check.img` 试启动新根分区，确认无误后再写入 A 槽三镜像组。

### Stage 3：原生 DSI 显示、ADSP、电源遥测与 USB-C（✅ 内核已实机验收）
1. **原生双 DSI DSC 显示（Stage 3a 已验收）**：
   - 移植 `dispcc-sm8735.c`，适配 DPU 12.3 与 4nm 双 DSI PHY v5.2；
   - 基于 DTBO `fragment@124` 完成华星 CSOT `p82_42_02_0a` 3200×2136 90/120/144 Hz 原生点亮。
2. **ADSP、USB-C 与电池遥测（Stage 3b 内核已验收）**：
   - 启用 `remoteproc-adsp` 与 `qcom_pd_mapper`（加载从 `NON-HLOS.bin` 提取的 `adsp.mdt` / `adsp.b*`）；
   - 接入 `xiaomi_qbg`（双 Owner `0x8009`/`0x800a`）+ `ucsi_glink` + `fsa4480`（`a8c000.i2c@42`）+ 4nm QMP v6 USB3/DP PHY（`88e8000`）+ `GPIO122` 正反插检测；
   - 完成 FastRPC `/dev/fastrpc-adsp-secure` 与 6 路 SMMU `compute-cb`，待 Ubuntu rootfs 阶段接入 `hexagonrpcd` + `libssc` + `iio-sensor-proxy` 实现自动旋转与光感调光。

### Stage 4：Adreno 825 GPU 硬件加速与 Iris 视频硬解（🚧 离线设计完成）
1. 移植 `gpucc-sm8735.c` 并复用 `gxclkctl-kaanapali.c` 匹配 `qcom,sm8735-gxclkctl`。
2. 在 `drm/msm` 中新增 Adreno 825（`0x44030000`、`gen80600_gmu.bin`、`gen80000_{sqe,aqe,zap}`、264–1150 MHz OPP 频表）。
3. 整合 Mesa 26.2.6 + 上游 Adreno 825 补丁（或追踪 Mesa 26.3），沿用宿主同名 `.deb` 方案接入系统库。
4. 移植 `videocc-sm8735.c` 并为 `qcom-iris` 新增 VPU 3.3（2-pipe）平台数据。

### Stage 5：无线、四扬声器与 45W 快充（⏳ 待开展）
1. **WCN7750 无线与蓝牙**：
   - 优先打通 `bt_tuna`（`hci_qca` + `BTFM.bin` 内 `ornbtfw10.tlv` / `ornnv10.bin`）；
   - 评估并移植 `remoteproc-wpss` + `ath12k` 对集成式 WCN7750（`wpss.mdt` / `bd_p82.elf`）的支持。
2. **音频（4 × SIA9187 功放 + DMIC 录音）**：
   - 复用 8 Pro 的 AudioReach VA DMIC 拓扑打通内置麦克风；
   - 基于 OEM GPL `sipa_driver` 编写精简主线风格 `snd-soc-sia91xx` 驱动（加载 `sipa.bin`，默认严格限制安全最大增益防烧喇叭），并编写 `Xiaomi-Pad-8.m4` 音频拓扑与 ALSA UCM2。
3. **45W 快充与待机**：
   - 启用主线 `CONFIG_CHARGER_BQ25980`（`ti,bq25960@65`）并适配限流策略与 80% 充电保护；
   - 调优 `suspend-to-idle` 深度休眠（CX 掉电与电源键/键盘/开盖唤醒）。

### Stage 6：外设与生态完善（⏳ 待开展）
- 摄像头（`camcc-sm8735` + OV13B10 / `CN3927V` / OV08D10 + `camerad`）
- 手写笔无线充电（`sc96231@880000`）
- GunyahVM 虚拟化与 Waydroid 硬件加速
- 发布流水线、自检工具 `yupei-check` 与本地签名 APT 源
