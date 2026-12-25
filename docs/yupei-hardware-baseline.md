# 小米平板 8（`yupei` / P82）主线 Linux 移植硬件基线与启动契约文档

> **文档状态**：✅ 已完成全链路实机交叉核验（基于 Stage 0–4b 实机运行态验证 + Stage 5 三路硬件调研 + 原厂固件静态解析）  
> **对应代码基线**：内核分支 `yupei/stage4`（commit `b8d26f2d1`，基于 Linux `7.4-rc2`）  
> **关联文档**：[总移植规划](yupei-porting-plan.md) · [Stage 1 规格](stage1-bringup-spec.md) · [Stage 2/3a 规格](stage2-3a-peripherals-display-spec.md) · [Stage 3b 规格](stage3b-adsp-power-sensors-spec.md) · [Stage 4 规格](stage4-gpu-video-spec.md) · [Stage 5 规格](stage5-connectivity-audio-power-spec.md)  
> **参考项目**：[xiaomipad-8pro-mainline](https://github.com/yzddmr6/xiaomipad-8pro-mainline)（小米平板 8 Pro / `piano` / SM8750P —— **硬件架构多处不同，严禁混淆**）

---

## 1. 平台与身份标识

| 字段 | 实测确认值 | 验证来源 |
|---|---|---|
| 产品型号 | **`25097RP43C`**（小米平板 8 / Xiaomi Pad 8） | 实机规格与原厂固件 |
| 设备代号 / 项目代号 | **`yupei`** / **`P82`** | `misc.txt`、DTBO、`partition_ext_p82.xml` |
| SoC 平台 | **Qualcomm SM8735P（`TunaP`，骁龙 8s Gen 4）** | `vendor_boot.img` DTB[2] + Stage 1–4 实机确认 |
| CPU 微架构与特性 | 8 核 ARMv9.2（1× Cortex-X4 + 7× Cortex-A720，`MIDR 0x410fd811`）；运行态 **无 `sve`/`sve2`**（EL2/硬件屏蔽） | Stage 1/2b 实机 `/proc/cpuinfo` |
| SoC ID | `soc_id = 694`（`qcom,msm-id = <0x2b6 0x10000>`） | `/sys/devices/soc0/soc_id` + Base DTB |
| 高通软件基线 | `Snapdragon_Premium_High_2024.SPF.1.0` | 原厂 `about.html` |
| 基础 DTB `compatible` | `qcom,tunap`（同包亦含 `qcom,tuna` `0x28f` / `0x2a9`） | `vendor_boot.img` DTB[2] |
| 主线根身份覆写 | `model = "Xiaomi Pad 8"`；`compatible = "xiaomi,yupei", "qcom,sm8735"`（经 `CONFIG_QCOM_ABL_ROOT_IDENTITY` 恢复） | Stage 1–4 实机 `/proc/device-tree` |
| `qcom,board-id` | Base DTB: `<0x0 0x0>`；DTBO: `<0x8 0x0>` | `vendor_boot.img` & DTBO |
| `xiaomi,miboard-id` | `<0xa 0x0>` | `dtbo.img`（OS4.0.12.0） |
| `qcom,pmic-id` | `<0x0 0x0 0x0 0x0 0x57 0x0 0x0 0x4c>`（`pmic-id-size = 8`） | `dtbo.img` |
| Boot 镜像头版本 | Android Boot Image **v4**（`vendor_boot` 页大小 4096，含 `bootconfig`）；纯 RAM 调试镜像采用 v2 | `vendor_boot.img` + Stage 1–4 实机验证 |

---

## 2. 硬件子系统完整清点（Pad 8 `yupei` vs. Pad 8 Pro `piano`）

> 状态标记说明：**[实机跑通]** 表示已在主线 Linux 7.4-rc2 实机验收通过；**[实机/调研实锤]** 表示已通过原厂固件静态解析、DTB/DTBO 审计及（或）实机探测锁定准确硬件参数与驱动路径。

| 子系统 | Pad 8 Pro（`piano`，SM8750P） | Pad 8（`yupei` 本机实锤基线） | 关键总线 / MMIO / 引脚 / 固件明细 | 当前状态 |
|---|---|---|---|---|
| **SoC 核心** | SM8750P（`Pakala`，3nm） | **SM8735P（`TunaP`，4nm）** | `msm-id=0x2b6`、`soc_id=694`、`miboard-id=0xa`；`gcc`/`tcsrcc`/`pinctrl`/`rpmh`/`icc`/`apps_smmu` 均已独立移植 | ✅ [实机跑通] Stage 1–2a |
| **显示管线与面板** | 3nm DSI PHY v7.2 + DPU + 3200×2136 双 DSI DSC | **4nm DSI PHY v5.2 + DPU 12.3（`0xc0030000`）+ 华星光电 CSOT `p82_42_02_0a` 3200×2136 @ 90/120/144 Hz** | `mdss_mdp@ae00000`、`dsi0@ae94000`/`dsi1@ae96000`、`phy0@ae95000`/`phy1@ae97000`；主从绑定需开启 `restore_slave_pll` 镜像从 PLL 与 `CMN_CTRL_5=0x07`；面板 `xiaomi,yupei-nt36532`（CSOT `rate_b2_first=true`；DTBO 另含二供 BOE `p82_35_02_0b`） | ✅ [实机跑通] Stage 3a / 4b（原生 144 Hz） |
| **背光 IC** | 双 KTZ8866 | **双 KTZ8866**（`kinetic,ktz8866`） | 主背光 `i2c6@a98000` `@0x11`（`HWEN=TLMM GPIO26`）+ 副背光 `i2c2@a88000` `@0x11`（`kinetic,secondary`）；实测 `max_brightness=2047` | ✅ [实机跑通] Stage 2a–4b |
| **GPU** | Adreno 830（`gen8_0_0`，`0x44050001`，3 Slices / 6 CCU / 12 MiB GMEM） | **Adreno 825（`gen8_6_0`，`0x44030000`，2 Slices / 4 CCU / `2432 KiB` GMEM）** | `gpu@3d00000`、`gxclkctl@3d64000`、`gmu@3d6c000`、`gpucc@3d90000`（4nm `LUCID_OLE`）、`adreno_smmu@3da0000`；11 档实测 OPP `264–1150 MHz`（Bin 0/242 上限 `1150 MHz`，Bin 1/216 上限 `1025 MHz`）；`cmd-db` 含 16 项全零占位 `gmxc.lvl`，需回退 `mx.lvl`；固件 `gen80600_gmu.bin`、`gen80000_{sqe,aqe}.fw`、`gen80000_zap.mbn` | ✅ [实机跑通] Stage 4a（内核）+ 4b（Mesa 26.2.6 GLES 3.2 & Vulkan 1.4） |
| **视频编解码（VPU）** | Iris VPU 3.5（4-pipe，`vpu35_4v.mbn`，带 `freerun` / `AXI1`） | **Iris VPU 3.3（2-pipe，`vpu30_2v.mbn`，单 `AXI0`、无 `freerun`）** | `iris@aa00000`（`GIC_SPI 174`）+ `videocc@aaf0000`（4nm `LUCID_OLE` PLL0）；保留内存 `video_mem@95f00000`（8 MiB）；支持 H.264/HEVC/VP9/AV1 硬解（`/dev/video0`）与 H.264/HEVC 硬编（`/dev/video1`） | ✅ [实机跑通] Stage 4a / 4b |
| **触摸屏 + 手写笔** | Novatek NT36532E（SPI THP） | **Novatek NT36532E（SPI THP）** | `spi4@a90000`（max `19.2 MHz`，IRQ `TLMM GPIO78`，`lcd-id` `TLMM GPIO27`）；固件 `novatek/yupei/novatek_nt36532_yupei_fw_csot.bin`；支持手写笔与 `yupei-thp-finger` 用户态守护 | ✅ [实机跑通] Stage 2a–4b |
| **磁吸键盘** | Nanosic WN8030（`0x4c`） | **Nanosic WN8030**（`nanosic,wn8030-piano`） | `i2c5@a94000` `@0x4c`（1 MHz）；`status=GPIO169`、`data/IRQ=GPIO170`、`reset=GPIO189`、`sleep=GPIO126`；固件 `nanosic/yupei/MCU_Upgrade.bin`；HID `15D9:00A3`（键盘+触控板） | ✅ [实机跑通] Stage 2a–4b |
| **USB-C / PHY / 模拟开关** | DWC3 + 3nm QMP v8 Combo PHY | **DWC3 + 4nm QMP v6 USB3/DP Combo PHY + `GPIO122` 方向 + `fsa4480@42`** | `usb_1@a600000`（DTBO 限速 `super-speed` 5 Gbps）；`usb_1_qmpphy@88e8000` 为 **4nm QMP v6**（`sm8650_usb3dpphy_cfg`，`reg size 0x3000`，非 8 Pro 的 3nm v8）；`TLMM GPIO122` 作 Type-C `orientation-gpios`；`i2c3@a8c000` 挂载 `fsa4480@42`（**仅负责 SBU / DP Alt Mode 切换，无被动模拟耳机能力**） | ✅ [实机跑通] Stage 3b |
| **电池与快充** | 双 TI `BQ27Z561` + `SC8541` 电荷泵 + `xiaomi_mca` | **单电芯 `P82_9200mah_45w`（ADSP QBG 双 Owner）+ 单电荷泵 TI `bq25960@65`** | 电量/USB 遥测走 ADSP PMIC GLINK 双 Owner（`0x8009` QBG + `0x800a` MCA USB，由独立驱动 `xiaomi_qbg.c` 接管，不响应标准 `qcom_battmgr`）；`i2c11@88c000` 挂 `ti,bq25960@65`（中断 `TLMM GPIO190`，45W 2:1 电荷泵）；**`11-003f`（`bq25960h`）为辅助/隐藏页占位，并非独立芯片，严禁盲写**（同总线二供 `sc8541@6a` 已排除） | ✅ 遥测 Stage 3b 已通 / 🔄 45W 快充待 Stage 5c |
| **音频（扬声器与麦克风）** | 4 × FourSemi FS19xx（`SECONDARY_TDM_RX_0`） | **无外置 WCD/WSA Codec；3 对 LPI DMIC（含 AP `tlmm gpio152` 使能）+ 4 × SIA9187（`PRIMARY_TDM_RX_0`）** | `lpass_tlmm@7760000` + `lpass_vamacro@7660000`（DMIC01/23/45 + **AP `tlmm gpio152` 外部使能**）；4 颗 SIA9187 挂 `i2c15@89c000` 地址 `0x6c/0x6d/0x6e/0x6f`（LT/RT/LB/RB），Active-High Reset `124/158/148/2`，上升沿 IRQ `127/149/100/3`，挂 **`PRIMARY_TDM_RX_0`**（`gpio128..131`），固件 `sipa.bin`（二供 `fs19xx@34..37` 已排除）；仅支持 UAC 数字耳机 | 🔄 [实机/调研实锤] 待 Stage 5b |
| **蓝牙** | WCN7860-BT（`gngbtfw20`） | **WCN7750-BT（`qcom,wcn7750-bt`，`Orne`）** | `uart14@898000`（SE6，4 线硬流控 `gpio40..43`，`GIC_SPI 461`）+ `enable-gpios` `pm8550vs@6` GPIO4 + `swctrl-gpios` `tlmm 80` + 5 路物理供电轨（`L3G`/`S3B`/`S1B`/`S2B`/`S1G`）+ `RPMH_RF_CLK1`；固件 `BTFM.bin` 内 `ornbtfw10.{mbn,tlv}`、`ornnv10.bin` | 🔄 [实机/调研实锤] 待 Stage 5a |
| **Wi-Fi** | PCIe **WCN7860**（`ath12k_pci`） | **集成式 WCN7750（WPSS + ICNSS2 Hybrid-Bus，无 PCIe）** | `pcie@1c00000` 为 `disabled`；`remoteproc-wpss@9700000`（PAS ID `6`，SMP2P `617/616`，`wdog GIC_SPI 200`）+ 32 路 GIC SPI `768..799` + SMMU SID `0x1400` + `wlan_msa_mem`（12 MiB）；固件 `NON-HLOS.bin` 内 `wpss.{mdt,b00..b10,b12}` + `bd_p82.elf` + `phy_ucode.elf`/`aux_ucode.elf` | 🔄 [实机/调研实锤] WPSS 待 Stage 5a / Wi-Fi 待 Stage 5a+ |
| **传感器（SSC）** | ADSP SSC（`hexagonrpcd` + `libssc`） | **ADSP SSC**（`lsm6dso` 加/陀螺、`qmc6308` 磁力、`stk3bcx` 光感/接近、`sx937x` SAR） | 内核侧 ADSP + `qcom_pd_mapper`（实例 `74`）+ FastRPC `/dev/fastrpc-adsp-secure` + 6 路 SMMU `compute-cb@3..8` 已就绪；私有配置 `odm/vendor/persist` 已只读提取备份 | ✅ 内核 Stage 3b 已通 / 🔄 用户态待 Stage 6 |
| **存储（UFS）** | 铠侠 UFS | **海力士 UFS 4.0 MCQ**（`HN8T171EJKX151`） | `ufshc@1d84000`（`qcom,ufshc`）；Stage 2a 专用诊断 DTS 只读探盘通过；纯 RAM 阶段主板级 DTS 保持 `disabled` | ✅ [只读实机跑通] Stage 2a |
| **休眠与唤醒源** | PMK8550 PON + 霍尔 + 键盘 | **PMK8550 `pon`（电源/音量减）+ `pmxr2230` GPIO6（音量加）+ 霍尔 `GPIO134` + 磁吸键盘 `GPIO169`** | `s2idle` 需补齐 `cpus/idle-states`、`domain-idle-states`、`cluster_pd` 与 `apps_rsc` `power-domains = <&cluster_pd>`；`switch-lid`（`GPIO134`，PDC 121）必须设 `wakeup-event-action = <EV_ACT_DEASSERTED>` 防止合盖误唤醒 | 🔄 [调研实锤] 待 Stage 5c |
| **摄像头** | 后 S5KJN1 / 前 OV32D40 | **后 OV13B10（`0x10` + `CN3927V@0x0c`）/ 前 OV08D10（`0x10`）** | `camcc@ade0000` + `cambistmclkcc@1760000` + Titan 975 CAMSS（`isp@ac86000`）；`cam_cci1@ac7c000`（后摄 4-lane→`csiphy3` + 马达）与 `cam_cci0@ac7b000`（前摄 2-lane→`csiphy4`），均需 `bias-pull-up`；`libcamera 0.7.0` SoftISP + `/dev/dma_heap/system` | ✅ [实机跑通] Stage 6C-1 |
| **红外 / 笔充** | `ir-spi` | **`ir-spi` + `sc96231` 手写笔无线充** | `ir-spi@0` 挂 `qupv3_se10_spi`（`888000.spi`）；`sc96231@0x38` 挂 `qupv3_se8_i2c`（`880000.i2c`） | ⏳ 待 Stage 6 |

---

## 3. 核心外设 MMIO 地址速查表（`SM8735P / TunaP`）

用于编写与审计 `sm8735.dtsi` / `sm8735-xiaomi-yupei.dts` 及排查内核日志：

| 模块 / 符号名 | 设备树路径 / MMIO 基址 | 关键中断 / 归属 / 挂接外设 |
|---|---|---|
| `gcc` | `/soc@0/clock-controller@100000` | SM8735 全局时钟与复位控制器 |
| `ipcc` | `/soc@0/mailbox@406000` | `GIC_SPI 229`（注意区别于 SM8750 的 `0x408000`） |
| `gpi_dma2` | `/soc@0/dma-controller@800000` | `GIC_SPI 0x24c..0x257`，SMMU `0x436`（服务 `qupv3_2`） |
| `qupv3_2` | `/soc@0/geniqup@8c0000` | SMMU `0x423`（承载 `i2c8`/`spi10`/`i2c11`/`uart14`/`i2c15`） |
| `i2c8` (`qupv3_se8_i2c`) | `geniqup@8c0000/i2c@880000` | SC96231 手写笔无线充（`0x38`） |
| `spi10` (`qupv3_se10_spi`) | `geniqup@8c0000/spi@888000` | `ir-spi` 红外发射（`spi10.0`） |
| `i2c11` (`qupv3_se11_i2c`) | `geniqup@8c0000/i2c@88c000` | TI `bq25960`（`0x65`，中断 `GPIO190`；`0x3f` 为辅助占位页严禁盲写） |
| `uart14` (`qupv3_se14_uart`) | `geniqup@8c0000/serial@898000` | `GIC_SPI 461`，WCN7750-BT 蓝牙 4 线 UART（`gpio40..43`） |
| `i2c15` (`qupv3_se15_i2c`) | `geniqup@8c0000/i2c@89c000` | `GIC_SPI 462`，4 × SIA9187 扬声器功放（`0x6c..0x6f`） |
| `qupv3_1` | `/soc@0/geniqup@ac0000` | 承载 `i2c2`/`i2c3`/`spi4`/`i2c5`/`i2c6` |
| `i2c2` (`qupv3_se2_i2c`) | `geniqup@ac0000/i2c@a88000` | KTZ8866 副背光（`0x11`） |
| `i2c3` (`qupv3_se3_i2c`) | `geniqup@ac0000/i2c@a8c000` | FSA4480 USB-C SBU 开关（`0x42`） |
| `spi4` (`qupv3_se4_spi`) | `geniqup@ac0000/spi@a90000` | Novatek NT36532E 触控 + 手写笔（`spi4.0`） |
| `i2c5` (`qupv3_se5_i2c`) | `geniqup@ac0000/i2c@a94000` | Nanosic WN8030 磁吸键盘（`0x4c`） |
| `i2c6` (`qupv3_se6_i2c`) | `geniqup@ac0000/i2c@a98000` | KTZ8866 主背光（`0x11`，`HWEN=GPIO26`） |
| `ufs_mem_hc` | `/soc@0/ufs@1d84000` | 海力士 UFS 4.0 MCQ 存储控制器 |
| `remoteproc_adsp` | `/soc@0/remoteproc@3000000` | ADSP QDSP6SS（注意区别于 SM8750 的 `0x6800000`） |
| `gpu` / `gxclkctl` / `gmu` / `gpucc` / `adreno_smmu` | `0x3d00000` / `0x3d64000` / `0x3d6c000` / `0x3d90000` / `0x3da0000` | Adreno 825 GPU 子系统全套 MMIO |
| `lpass_vamacro` / `lpass_tlmm` | `0x7660000` / `0x7760000` | ADSP AudioReach VA DMIC 宏与 23 脚 LPI 引脚控制器 |
| `usb_1_hsphy` / `usb_1_qmpphy` | `0x88e3000` / `0x88e8000`（`0x3000`） | eUSB2 PHY + 4nm QMP v6 USB3/DP Combo PHY |
| `remoteproc_wpss` | `/soc@0/remoteproc@9700000` | WCN7750 WPSS 远端处理器（PAS ID `6`，`wdog GIC_SPI 200`） |
| `usb_1` (`dwc3`) | `/soc@0/usb@a600000` | USB-C DRD / OTG 5 Gbps / NCM 调试 |
| `iris` / `videocc` | `0xaa00000` / `0xaaf0000` | Iris VPU 3.3 硬编解码（`GIC_SPI 174`）与视频时钟控制器 |
| `mdss` / `mdp` / `dsi0,1` / `phy0,1` | `0xae00000` / `0xae01000` / `0xae94000,0xae96000` / `0xae95000,0xae97000` | DPU 12.3 + 双 DSI + 4nm DSI PHY v5.2 显示子系统 |
| `pdc` / `aoss_qmp` / `spmi_bus` | `0xb220000` / `0xc300000` / `0xc42d000` | PDC 中断、AOSS QMP 功耗通道、SPMI PMIC 仲裁器 |
| `tlmm` / `apps_smmu` | `0xf000000` / `0x15000000` | 192 脚主 TLMM 与主 `arm,smmu-500` |
| `intc` (GIC-v3) / `apps_rsc` | `0x17100000` / `0x17a00000` | GICv3 中断控制器与 RPMh APPS RSC |
| `qfprom` | `/soc@0/efuse@221c8000` | `gpu_speed_bin@138`（9 bit）等芯片熔丝 |

---

## 4. 启动契约、保留内存布局与分区表

### 4.1 ABL + Gunyah + DTBO 隔离契约

1. **Gunyah 契约与离线隔离**：实机 `/sys/firmware/fdt` 确认 Gunyah 运行时向 `/soc/timer` 注入 `always-on`，且原厂 DTBO 的 `/__fixups__` 中不含 `arch_timer`。项目已落地 [tools/prepare-boot-dtb-yupei.py](../tools/prepare-boot-dtb-yupei.py)，将原厂 DTBO 全部 `__fixups__` 重定向到 `status = "disabled"` 的隔离节点，同时显式导出 `arch_timer -> /timer`，经 `ufdt_apply_overlay` 离线验证 0 硬件节点污染，且已在 Stage 1–4b 全程实机稳定运行。
2. **⚠️ DTBO 版本一致性红线**：
   工作区存有两份不同 HyperOS 版本的 `yupei` DTBO：
   - **OS4.0.12.0 线刷包内** `yupei_images_OS4.0.12.0.XPZCNXM_17.0/images/dtbo.img`（已提取至 `work/stock-dt/yupei-dtbo-os4.0.12.0.dtbo`）：Entry[0] 大小 `637,542` 字节，SHA-256 前缀 `afda920a3562a8bc`，`/__fixups__` 共 **145** 个（含 `L15B`，不含 `L18B`/`adsp_loader`）。**本机 A 槽当前实测匹配此版本**。
   - **工作区根目录历史转储** `dtbo-yupei_20261030_1625.img`（`work/stock-dt/yupei-dtbo-20261030.dtbo`）：Entry[0] 大小 `618,379` 字节，SHA-256 前缀 `63d2b60acfbf5720`，`/__fixups__` 共 **146** 个。
   - **工程铁律**：生成主线启动 DTB 时，**必须使用平板当前活动槽位实际运行的 `dtbo_a` 转储**作为 `--stock-overlay` 输入；若日后升级 HyperOS，必须重新提取并重新打包 DTB。

### 4.2 关键物理保留内存布局（`reserved-memory`）

已从 `tunap-base-0x2b6.dts`、`yupei-dtbo-os4.0.12.0.dts` 及 Stage 1–4 实机 `dmesg` 逐项核验：

| 区域名称 | 起始物理地址 | 大小（Hex） | 大小（MiB） | 来源 / 用途 |
|---|---|---|---|---|
| `gunyah_hyp_region` | `0x80000000` | `0xe00000` | 14.0 | Base DTB / Gunyah Hypervisor |
| `aop_image_region` | `0x81c00000` | `0x60000` | 0.375 | Base DTB / AOP 固件 |
| `aop_cmd_db_region` | `0x81c60000` | `0x20000` | 0.125 | Base DTB / `qcom,cmd-db` |
| `smem_mem` | `0x81d00000` | `0x200000` | 2.0 | Base DTB / `qcom,smem`（`hwlocks = <&tcsr_mutex 3>`） |
| `adsp_mhi_mem` | `0x82380000` | `0x20000` | 0.125 | Base DTB / ADSP MHI |
| `global_sync_mem` | `0x82600000` | `0x100000` | 1.0 | Base DTB / 全局同步内存 |
| `gpu_microcode_mem` | `0x94e9a000` | `0x2000` | 0.008 | Base DTB / Adreno 825 ZAP 固件区 |
| `video_mem` | `0x95f00000` | `0x800000` | 8.0 | Base DTB / Iris VPU 3.3 固件区 |
| `wpss_region` | `0x97000000` | `0x1900000` | 25.0 | Base DTB / WCN7750 WPSS 子系统 |
| `cdsp_region` | `0x98900000` | `0x1400000` | 20.0 | Base DTB / CDSP |
| `q6_cdsp_dtb_region` | `0x99d00000` | `0x80000` | 0.5 | Base DTB / CDSP DTB |
| `q6_adsp_dtb_region` | `0x99d80000` | `0x80000` | 0.5 | Base DTB + DTBO / ADSP DTB |
| `adspslpi_region` | `0x9a300000` | `0x5380000` | **83.5** | **DTBO `fragment@29` 覆写**（Base DTB 原为 `0x4080000`） |
| `ramoops_region` | `0xa3500000` | `0x400000` | 4.0 | Base DTB / `pstore` 崩溃日志（`console 2 MiB + pmsg 2 MiB`） |
| `wlan_msa_region` | `0xa6400000` | `0xc00000` | 12.0 | Base DTB / WCN7750 WLAN MSA 共享内存 |
| `splash_region` | `0xfc800000` | `0x2b00000` | 43.0 | DTBO `fragment@122` / 开机帧缓冲（`simpledrm` 用） |
| `llcc_lpi_mem` | `0xff800000` | `0x600000` | 6.0 | Base DTB / LPI LLCC 共享区 |
| `adsp_heap_mem` | 动态分配（32-bit DMA 池） | `0xc00000` | 12.0 | Stage 3b 新增 / ADSP FastRPC 共享堆（4 MiB 对齐） |

### 4.3 关键 UFS 分区几何信息（`rawprogram0.xml` / `rawprogram4.xml`，4 KiB 扇区）

| LUN | 分区名 | 扇区数 | 大小 | 说明 |
|---|---|---|---|---|
| LUN0 | `super` | 3,407,872 | 13,312 MiB (13 GiB) | Android 动态分区（`system`/`vendor`/`odm` 等） |
| LUN0 | `userdata` | 动态至盘尾 | 剩余全部 | Stage 6 双系统方案下拆分 `userdata` + `linux_rootfs` + `linux_data` |
| LUN4 | `boot_a` / `boot_b` | 24,576 | **96.0 MiB** | A 槽三镜像组之一 |
| LUN4 | `init_boot_a` / `init_boot_b` | 2,048 | **8.0 MiB** | A 槽三镜像组之一（Android 侧含 KernelSU root 补丁） |
| LUN4 | `vendor_boot_a` / `vendor_boot_b` | 24,576 | **96.0 MiB** | A 槽三镜像组之一（含 DTB 与 initrd） |
| LUN4 | `dtbo_a` / `dtbo_b` | 6,144 | **24.0 MiB** | **严禁刷写**，通过 DTB 隔离兼容 |
| LUN4 | `vbmeta_a` / `vbmeta_b` | 32 | 128 KiB | **严禁刷写** |
| LUN4 | `modem_a` | 51,712 | 202.0 MiB | 对应 `NON-HLOS.bin`（含 ADSP/CDSP/WCN7750 固件） |
| LUN4 | `bluetooth_a` | 2,048 | 8.0 MiB | 对应 `BTFM.bin`（含 `ornbtfw10` 蓝牙固件） |
| LUN4 | `dsp_a` | 16,384 | 64.0 MiB | 对应 `dspso.bin` |

---

## 5. 移植复用边界与当前攻关划分总结

1. **已完成适配并实机跑通的核心能力（Stage 0–4b）**：
   - `fastboot boot` 纯 RAM 调试镜像、DTBO 隔离脚本 `prepare-boot-dtb-yupei.py`、USB NCM + `ramoops` 调试链；
   - SM8735P SoC 基础层（`gcc`/`tcsrcc`/`pinctrl`/`rpmh`/`icc`/`pmxr2230`/`apps_smmu`/UFS 4.0 只读）；
   - 共用外围器件适配：双 KTZ8866 背光、NT36532E SPI THP 触控、Nanosic WN8030 键盘、物理按键/霍尔开关；
   - 4nm DSI PHY v5.2 + DPU 12.3 + CSOT 3200×2136 144 Hz 原生双 DSI DSC 显示；
   - ADSP + `qcom_pd_mapper` + `pmic_glink`/UCSI/正反插（`GPIO122`）+ `fsa4480` + 4nm QMP v6 USB3/DP PHY + `xiaomi_qbg` 单电芯双 Owner 电量/USB 遥测 + FastRPC；
   - Adreno 825 GPU（含空 `gmxc.lvl` / GMU 三项修复 + Mesa 26.2.6 Freedreno/Turnip 硬件加速）+ Iris VPU 3.3 2-pipe 硬编解码。
2. **Stage 5 正在攻关的 `yupei` 专属差异硬件**：
   - **5a**：WCN7750-BT 蓝牙（`uart14` + `pm8550vs@6` + `ornbtfw10`）与 WPSS remoteproc 探活；**5a+**：集成式 WCN7750 Wi-Fi（`ath12k` Hybrid-Bus 专项）；
   - **5b**：ADSP AudioReach + 3 对 LPI DMIC（含 AP `gpio152` 使能）+ 4 × SIA9187 功放（`PRIMARY_TDM_RX_0` + `sipa.bin` 双层防爆音限幅）；
   - **5c**：`s2idle` 深度休眠（`cluster_pd` + `apps_rsc` 电源域 + 物理唤醒源）、`xiaomi_qbg` 可选 80% 电池保护（默认 100% 充满）与 TI `bq25960@65` 45W 阶梯快充（修补主线 `bq25980_charger.c` 4 处缺陷，严禁盲写 `0x3f`）。
3. **Stage 6 生态与双系统持久化收口**：
   - 复用 8 Pro A 槽 v4 三镜像组与双系统切换体系落盘 Ubuntu 26.04（含 `/tmp/.X11-unix` `tmpfiles.d` 固化、SSC 传感器用户态 `hexagonrpcd`/`libssc`）；
   - 摄像头（OV13B10 + CN3927V / OV08D10）、红外发射（`ir-spi`）、手写笔无线充（`sc96231`）、GunyahVM / Waydroid。
