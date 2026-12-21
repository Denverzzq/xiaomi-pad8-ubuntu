# 小米平板 8（`yupei` / P82）主线 Linux 硬件基线与启动契约

> [!NOTE]
> 本文档基于**实机运行态采集**（`/proc/cmdline`、已绑定驱动、`dmesg`、`/sys/firmware/fdt`）与**原厂固件静态解析**（`OS4.0.12.0.XPZCNXM` 线刷包及实机 `dtbo` 分区转储）交叉核验而成，作为整个 `yupei` 移植工程的硬件真值参考。
> 参考项目：小米平板 8 Pro（`piano` / SM8750P）主线移植项目（`xiaomipad-8pro-mainline`）。

---

## 1. 平台与身份标识

| 字段 | 值 | 验证来源 |
|---|---|---|
| 设备代号 / 项目代号 | `yupei` / `P82` | `misc.txt`、DTBO、`partition_ext_p82.xml` |
| SoC 平台 | **Qualcomm SM8735P（`TunaP`，骁龙 8s Gen 4）** | `vendor_boot.img` DTB[2] + 实机确认 |
| 高通软件基线 | `Snapdragon_Premium_High_2024.SPF.1.0` | `about.html` |
| 基础 DTB `compatible` | `qcom,tunap`（同包亦含 `qcom,tuna` `0x28f` / `0x2a9`） | `vendor_boot.img` DTB[2] |
| `qcom,msm-id` | `<0x2b6 0x10000>`（`TunaP`） | `vendor_boot.img` DTB[2] & DTBO |
| `qcom,board-id` | Base DTB: `<0x0 0x0>`；DTBO: `<0x8 0x0>` | `vendor_boot.img` & DTBO |
| `xiaomi,miboard-id` | `<0xa 0x0>` | 原厂 `dtbo.img` & 实机 DTBO 转储 |
| `qcom,pmic-id` | `<0x0 0x0 0x0 0x0 0x57 0x0 0x0 0x4c>`（`pmic-id-size = 8`） | `dtbo.img` |
| Boot 镜像头版本 | Android Boot Image **v4**（`vendor_boot` `page_size=4096`，含 `bootconfig`） | `vendor_boot.img` |

---

## 2. 硬件子系统清点（Pad 8 `yupei` vs. Pad 8 Pro `piano`）

核验标记说明：
- **[静态+实机]**：已同时通过原厂固件/DTB/DTBO 解析与实机运行态确认。
- **[实机锁定二供]**：原厂 DTBO 同时声明了多套二供器件，已由本机运行态锁定实际装机型号。
- **[Stage 3b 勘误+验证]**：早期假设与实机存在差异，已通过 Stage 3b 纯 RAM 实机测试修正并跑通。

| 子系统 | Pad 8 Pro (`piano`) | Pad 8 (`yupei` 本机基线) | 核验状态 | 复用度 |
|---|---|---|---|---|
| **SoC** | SM8750P (`Pakala`) | **SM8735P (`TunaP`)** | [静态+实机] | ❌ 需独立适配 SoC 层与板级 DTS |
| **GPU** | Adreno 830 (`gen80000`) | **Adreno 825** (`qcom,adreno-gpu-gen8-6-0`) | [静态+实机] | ⚠️ 需新增 `msm` / Mesa 支持；前期走 `simpledrm` |
| **Wi-Fi** | PCIe WCN7860 (`ath12k_pci`) | **集成式 WCN7750** (`qcom,wcn7750` + `icnss2`) | [静态+实机] | ❌ 无 PCIe，需走 `ath12k` 集成 WPSS/AHB 路径 |
| **蓝牙** | WCN7860 (`gngbtfw20`) | **WCN7750-BT** (`qcom,wcn7750-bt`) | [静态+实机] | 🟡 可复用 `hci_qca` 框架，需适配 `ornbtfw10` |
| **屏幕面板** | 3200×2136 双 DSI DSC | **华星光电 CSOT** (`p82_42_02_0a_dualdsi_dsc_vid`) | [实机锁定二供] | ✅ 与 8 Pro CSOT 双 DSI DSC 同构 |
| **背光 IC** | 双 KTZ8866 | **双 KTZ8866** (`ktz,ktz8866`) | [静态+实机] | ✅ 直接复用 |
| **触控 + 笔** | Novatek NT36532E | **Novatek NT36532E** (`novatek,NVT-ts-spi`) | [静态+实机] | ✅ 基本直接复用（`nt36532e-thp` + `piano-thp-live`） |
| **磁吸键盘** | Nanosic WN8030 | **Nanosic WN8030** (`nanosic,803`) | [静态+实机] | ✅ 直接复用（含 `hid-nanosic` 与 TEE 认证） |
| **扬声器功放** | 4 × FourSemi FS19xx | **4 × SIA9187** (`si,sia91xx-i2c`) | [实机锁定二供] | ❌ 不能用 `fs19xx`，需适配 `sia91xx`；AudioReach/DMIC 可复用 |
| **电池与快充** | 双 TI BQ27Z561 + SC8541 | **单电芯 `P82_9200mah_45w`（PM7550BA QBG）+ TI `bq25960`** | [Stage 3b 勘误+验证] | 🟡 电量/USB 遥测已通过 `xiaomi_qbg` 跑通；45W 快充待 Stage 5 |
| **传感器** | ADSP SSC (`hexagonrpcd` + `libssc`) | **ADSP SSC** (`lsm6dso` / `qmc630x` / `stk3bcx`) | [静态+实机] | ✅ 架构复用，替换 `yupei` 静态配置与本机标定 |
| **摄像头** | 后 S5KJN1 / 前 OV32D40 | **后 OV13B10 (+ `CN3927V`) / 前 OV08D10** | [静态+实机] | 🟡 可参考 CAMSS 框架，传感器驱动不同 |
| **存储 (UFS)** | 铠侠 UFS | **海力士 UFS** (`HN8T171EJKX151`) | [静态+实机] | ✅ 直接复用主线 `ufshcd-qcom` |
| **USB-C** | DWC3 + 3nm QMP v8 | **DWC3 + 4nm QMP v6 Combo PHY + FSA4480** | [Stage 3b 勘误+验证] | ✅ 已通过 `sm8650_usb3dpphy_cfg` + `fsa4480` + `ucsi_glink` 跑通 |
| **红外 / 笔充** | `ir-spi` | **`ir-spi` + `sc96231` 手写笔无线充** | [静态+实机] | ✅ 可复用 / 按需启用 |

### 关键硬件细节与二供排除说明

- **GPU（Adreno 825）**：MMIO 基址 `0x3d00000`，`chipid=0x44030000`，频段 `264–1150 MHz`（bin0/2，bin1 上限 `1025 MHz`）。所需固件为 `gen80600_gmu.bin`、`gen80000_{sqe,aqe}.fw` 与 `gen80000_zap.mbn`。
- **无线（WCN7750）**：`pcie@1c00000` 为 `disabled`，改由 `remoteproc-wpss@9700000`（`qcom,tuna-wpss-pas`）驱动。`NON-HLOS.bin` 内含 `image/wcn7750/wpss.{mdt,b00..b12}` 与 `bd_p82.elf`（另含 `bd_p82gl.elf` / `bd_p82in.elf`）；`BTFM.bin` 内含 `image/ornbtfw10.{mbn,tlv,ver}` 与 `image/ornnv10.bin`。
- **显示面板**：`qcom,mdss_dsi_p82_42_02_0a_dualdsi_dsc_vid`（`panel_vendor=S`, `touch_vendor=4`），挂接于 `mdss_mdp@ae00000`，双 DSI 每路 `1600×2136` 合成 `3200×2136`，DTBO 含 `90/120/144 Hz` 时序（DTBO 另声明二供 `p82_35_02_0b`）。
- **触控与键盘**：NT36532E 挂载于 `spi4.0`（最高 `19.2 MHz`，PID `0x59DE`，固件 `novatek_nt36532_yupei_fw_csot.bin`）；WN8030 使用固件 `MCU_Upgrade.bin`，支持触控板 `pid_1260` / `pid_1294`。
- **扬声器功放**：4 颗 SIA9187（`si,si_pa_type="sia9187"`，固件 `sipa.bin`）挂载于 `qupv3_se15_i2c`（`0x6c(LT)/0x6d(RT)/0x6e(LB)/0x6f(RB)`）；同总线二供 `fs19xx@34..37` 已由实机排除。
- **电源与充电**：ADSP `charger_pd` 不响应标准 `qcom_battmgr`，基础电量与 USB 遥测走小米双 Owner PMIC GLINK（`0x8009` QBG + `0x800a` MCA USB），已由独立只读驱动 `xiaomi_qbg`（`xiaomi,yupei-pmic-glink`）与 `ucsi_glink` 跑通；电荷泵为 `ti,bq25960-master@0x65` 与 `ti,bq25960h-master@0x3f`（同总线二供 `sc8541@0x6a` 已排除）。
- **USB-C PHY**：DTBO 限速 `super-speed`（5 Gbps）；`ssphy@88e8000` 实机核验为 **4nm QMP v6**（`sm8650_usb3dpphy_cfg`，`reg size 0x3000`，非 8 Pro 的 3nm v8）；使用 `TLMM GPIO122` 作为 Type-C `orientation-gpios`。
- **摄像头**：`cam_cci1` 挂载 `cam-sensor0`（OV13B10）与 `actuator0`（`CN3927V` 对焦马达）；`cam_cci0` 挂载 `cam-sensor1`（OV08D10）。

---

## 3. 核心外设 MMIO 地址速查表

以下地址提取自 `TunaP` Base DTB，供编写 `sm8735-xiaomi-yupei.dts` 与排查内核日志使用：

| 符号名（Base DTB） | 设备树路径 / MMIO 地址 | 挂接外设 |
|---|---|---|
| `arch_timer` | `/soc/timer` | ARMv8 架构定时器（Gunyah 运行时注入 `always-on`） |
| `mdss_mdp` | `/soc/qcom,mdss_mdp@ae00000` | 显示子系统 DPU / DSI |
| `ufshc_mem` | `/soc/ufshc@1d84000` | UFS 控制器 |
| `usb0` | `/soc/ssusb@a600000`（`dwc3@a600000`） | USB-C DRD / OTG / NCM 调试 |
| `qupv3_se2_i2c` | `/soc/qcom,qupv3_1_geni_se@ac0000/i2c@a88000` | KTZ8866 背光 #1（`0x11`） |
| `qupv3_se3_i2c` | `/soc/qcom,qupv3_1_geni_se@ac0000/i2c@a8c000` | FSA4480 USB-C 开关（`0x42`） |
| `qupv3_se4_spi` | `/soc/qcom,qupv3_1_geni_se@ac0000/spi@a90000` | Novatek NT36532E 触控（`spi4.0`） |
| `qupv3_se5_i2c` | `/soc/qcom,qupv3_1_geni_se@ac0000/i2c@a94000` | Nanosic WN8030 磁吸键盘（`0x4c`） |
| `qupv3_se6_i2c` | `/soc/qcom,qupv3_1_geni_se@ac0000/i2c@a98000` | KTZ8866 背光 #2（`0x11`） |
| `qupv3_se8_i2c` | `/soc/qcom,qupv3_2_geni_se@8c0000/i2c@880000` | SC96231 手写笔无线充（`0x38`） |
| `qupv3_se10_spi` | `/soc/qcom,qupv3_2_geni_se@8c0000/spi@888000` | `ir-spi` 红外发射（`spi10.0`） |
| `qupv3_se11_i2c` | `/soc/qcom,qupv3_2_geni_se@8c0000/i2c@88c000` | TI `bq25960`（`0x65`）/ `bq25960h`（`0x3f`）快充电荷泵 |
| `qupv3_se15_i2c` | `/soc/qcom,qupv3_2_geni_se@8c0000/i2c@89c000` | 4 × SIA9187 扬声器功放（`0x6c..0x6f`） |

---

## 4. 启动契约、保留内存与分区几何

### 4.1 ABL + Gunyah + DTBO 隔离契约

实机 `/sys/firmware/fdt` 确认：Gunyah 运行时会向 `/soc/timer` 注入 `always-on`，且原厂 DTBO 的 `/__fixups__` 中**不含 `arch_timer`**。因此可以直接复用 8 Pro 的 `prepare-boot-dtb.py` 隔离机制：
- 将原厂 DTBO 的全部 `__fixups__` 重定向到 `status = "disabled"` 的隔离节点，阻止原厂 overlay 污染主线设备树；
- 显式导出 `arch_timer -> /timer`；
- 将脚本中的设备校验条件替换为 `xiaomi,yupei` 与 `xiaomi,miboard-id == [0xa, 0x0]`。

> [!WARNING]
> **DTBO 版本一致性红线**
> 不同 HyperOS 版本的 `dtbo` 符号表存在差异，例如：
> - **OS4.0.12.0 线刷包 `dtbo.img`**：Entry[0] 大小 `637,542` 字节，SHA-256 前缀 `afda920a3562a8bc`，`/__fixups__` 共 **145** 个（含 `L15B`，不含 `L18B`、`adsp_loader`）。
> - **另一实机转储版本**：Entry[0] 大小 `618,379` 字节，SHA-256 前缀 `63d2b60acfbf5720`，`/__fixups__` 共 **146** 个（含 `L18B`、`adsp_loader`，不含 `L15B`）。
>
> 生成启动 DTB 时，**必须使用平板当前 A 槽实际运行的 `dtbo_a` 转储**作为 `--stock-overlay` 输入。混用不同版本的 DTBO 会导致 ABL 叠加 overlay 时因符号缺失而无法启动。

### 4.2 关键物理保留内存布局（`reserved-memory`）

已从 `vendor_boot.img`（`TunaP` Base DTB）与 `dtbo.img` 逐字节核验，并与实机 `/sys/firmware/fdt` 一致：

| 区域名称 | 起始物理地址 | 大小（Hex） | 大小（MiB） | 来源 / 用途 |
|---|---|---|---|---|
| `gunyah_hyp_region` | `0x80000000` | `0xe00000` | 14.0 | Base DTB / Gunyah Hypervisor |
| `aop_image_region` | `0x81c00000` | `0x60000` | 0.375 | Base DTB / AOP 固件 |
| `aop_cmd_db_region` | `0x81c60000` | `0x20000` | 0.125 | Base DTB / `qcom,cmd-db` |
| `wpss_region` | `0x97000000` | `0x1900000` | 25.0 | Base DTB / WCN7750 WPSS 子系统 |
| `cdsp_region` | `0x98900000` | `0x1400000` | 20.0 | Base DTB / CDSP |
| `q6_cdsp_dtb_region` | `0x99d00000` | `0x80000` | 0.5 | Base DTB / CDSP DTB |
| `q6_adsp_dtb_region` | `0x99d80000` | `0x80000` | 0.5 | Base DTB + DTBO / ADSP DTB |
| `adspslpi_region` | `0x9a300000` | `0x5380000` | **83.5** | **DTBO `fragment@29` 覆写**（Base DTB 原为 `0x4080000`） |
| `ramoops_region` | `0xa3500000` | `0x400000` | 4.0 | Base DTB / `pstore` 崩溃日志调试 |
| `wlan_msa_region` | `0xa6400000` | `0xc00000` | 12.0 | Base DTB / WLAN MSA 共享内存 |
| `splash_region` | `0xfc800000` | `0x2b00000` | 43.0 | DTBO `fragment@122` / 开机帧缓冲（`simpledrm` 用） |

### 4.3 关键 UFS 分区几何信息（4 KiB 扇区）

来源：`rawprogram0.xml` 与 `rawprogram4.xml`。

| LUN | 分区名 | 扇区数 | 大小 | 说明 |
|---|---|---|---|---|
| LUN0 | `super` | 3,407,872 | 13,312 MiB (13 GiB) | Android 动态分区（`system`/`vendor`/`odm` 等） |
| LUN0 | `userdata` | 动态至盘尾 | 剩余全部 | 双系统方案下拆分为 `userdata` + `linux_rootfs` + `linux_data` |
| LUN4 | `boot_a` / `boot_b` | 24,576 | **96.0 MiB** | A 槽三镜像组之一 |
| LUN4 | `init_boot_a` / `init_boot_b` | 2,048 | **8.0 MiB** | A 槽三镜像组之一（Android 侧含 KernelSU root 补丁） |
| LUN4 | `vendor_boot_a` / `vendor_boot_b` | 24,576 | **96.0 MiB** | A 槽三镜像组之一（含 DTB 与 dracut initrd） |
| LUN4 | `dtbo_a` / `dtbo_b` | 6,144 | **24.0 MiB** | **严禁刷写**，通过 DTB 隔离兼容 |
| LUN4 | `vbmeta_a` / `vbmeta_b` | 32 | 128 KiB | **严禁刷写** |
| LUN4 | `modem_a` | 51,712 | 202.0 MiB | 对应 `NON-HLOS.bin`（含 ADSP/CDSP/WCN7750 固件） |
| LUN4 | `bluetooth_a` | 2,048 | 8.0 MiB | 对应 `BTFM.bin`（含 `ornbtfw10` 蓝牙固件） |
| LUN4 | `dsp_a` | 16,384 | 64.0 MiB | 对应 `dspso.bin` |

---

## 5. 移植复用边界

### 可直接沿用 8 Pro（`piano`）架构与工具链的部分
- `fastboot boot` 纯内存维护/调试机制（USB NCM + telnet + `ramoops` 日志采集）。
- DTBO 符号隔离流程（`prepare-boot-dtb.py` 适配 `yupei` 参数与实机 DTBO）。
- A 槽 v4 三镜像组打包与双系统切换方案（`build-persistent-boot.py`、`piano-boot-switch`、KernelSU 切换模块、Fastboot 恢复脚本）。
- Ubuntu 26.04 ARM64 根文件系统构建链、GNOME 桌面补丁与本地 APT 源机制。
- 共用外围器件：双 KTZ8866 背光、NT36532E SPI THP 触控（含 `piano-thp-live`）、Nanosic WN8030 键盘（含认证）、ADSP SSC 传感器框架、AudioReach/DMIC 音频管线、`fsa4480` + DWC3 USB-C、CSOT 双 DSI DSC 面板架构。

### 必须针对 `yupei` 独立适配的关键模块
- **SoC 平台层**：SM8735（`Tuna` / `TunaP`）主线内核驱动与 `sm8735-xiaomi-yupei.dts`。
- **无线子系统**：集成式 WCN7750 Wi-Fi（`ath12k` AHB/WPSS）与蓝牙（`ornbtfw10`）。
- **GPU**：Adreno 825（`gen8-6-0`）内核 `drm/msm` 与 Mesa 26.x 驱动。
- **音频功放**：4 × SIA9187（`sia91xx`）功放驱动与音频拓扑 / ALSA UCM2。
- **电源与快充**：`xiaomi_qbg` 双 Owner PMIC GLINK 遥测（`0x8009` + `0x800a`，Stage 3b 已跑通）+ TI `bq25960` 45W 电荷泵快充（Stage 5）。
- **摄像头**：OV13B10 + `CN3927V`（后置）与 OV08D10（前置）。
