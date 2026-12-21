# Stage 3b 工程蓝图与实机验证报告 —— 小米平板 8（`yupei` / SM8735P / TunaP）

> **文档状态**：✅ **内核侧已实机纯 RAM 验收通过**（用户态 SSC 传感器服务留待 Stage 6 持久化根系统打包）  
> **对应分支与提交**：`yupei/stage3`（commit `4f14e7b2a`，补丁 `work/stage3-out/yupei-stage3b-kernel.patch`）  
> **适用机型**：小米平板 8（`yupei` / P82，型号 `25097RP43C`，SM8735P / TunaP，`msm-id=0x2b6` / `soc_id=694`，`miboard-id=0xa`）——**严禁与 Pad 8 Pro（`piano`，SM8750P）混淆**。  
> **范围**：ADSP（`remoteproc_adsp`）+ `pmic_glink` / UCSI / `fsa4480` / USB-C SuperSpeed & DP Alt Mode / 电池与 USB 遥测（`xiaomi_qbg`）+ ADSP FastRPC 与 SSC 传感器通道准备。  
> **关联文档**：[硬件基线总表](yupei-hardware-baseline.md) · [总移植规划](yupei-porting-plan.md) · [上一阶段：Stage 2/3a](stage2-3a-peripherals-display-spec.md) · [下一阶段：Stage 4](stage4-gpu-video-spec.md)  
> **离线与实机基线**：对照 `work/stock-dt/tunap-base-0x2b6.dts`、`work/stock-dt/yupei-dtbo-os4.0.12.0.dts`、`NON-HLOS.bin` 固件、Stage 3a 原生双 DSI DSC 显示基线（commit `e11cd4705`），并在实机上通过纯内存 `fastboot boot` 完成全栈验证（零分区写入、UFS 保持禁用）。

---

## 0. Stage 3b 实机验收总览（已全部通过）

在 Stage 3a 原生 3200×2136 双 DSI DSC 显示（`msm-kmsdrmfb`）同时工作的前提下，Stage 3b 全部内核子系统已在实机纯 RAM 诊断会话中完成合并验证（捕获日志：`work/stage3-out/stage3b2-usb-power-capture.txt`、`work/stage3-out/stage3b3-fastrpc-sensors-capture.txt`）：

| 子系统 | 关键驱动 / DTS 节点 | 实机验证结果 |
|---|---|---|
| **ADSP 远端处理器** | `remoteproc@3000000` (`qcom,sm8735-adsp-pas`) + `qcom_pd_mapper` | ✅ `remoteproc0: name=adsp state=running fw=qcom/sm8735/yupei/adsp.mdt`；`PDR: msm/adsp/charger_pd state=0x1fffffff` |
| **IPC 基础链路** | `ipcc@406000`、`aoss_qmp@c300000`、`smp2p-adsp`、`qcom_smd_qrtr` | ✅ GLINK 边缘全部通道就绪（`IPCRTR`、`PMIC_RTR_ADSP_APPS`、`fastrpcglink-apps-dsp`、`glink_ssr`） |
| **USB-C / UCSI / 正反插** | `pmic-glink` (`xiaomi,yupei-pmic-glink`) + `ucsi_glink` + `orientation-gpios` (`TLMM GPIO122`) | ✅ `/sys/class/typec/port0` 与 `port0-partner` 正常注册；`data_role=[device]`、`power_role=[sink]`、`orientation=reverse`、`usb_capability=[usb3]`、`PD 3.0 / Type-C 1.3` |
| **SBU 模拟开关** | `i2c3@a8c000` + `fsa4480@42` (`fcs,fsa4480`) | ✅ `i2c 1-0042: name=fsa4480 driver=fsa4480`，无报错 |
| **4nm QMP USB3/DP Combo PHY & DWC3 OTG** | `usb_1_qmpphy@88e8000`（`sm8650_usb3dpphy_cfg`，`0x3000`）+ `usb_1@a600000` | ✅ `phy-88e8000.phy.2` / `.3` 绑定正常；`udc a600000.usb: state=configured max_speed=super-speed`，`usb_role=device`，USB NCM 稳定恢复与通信 |
| **电池与 USB 电源遥测** | `drivers/power/supply/xiaomi_qbg.c`（`PMIC_GLINK_OWNER_XIAOMI_QBG=0x8009` + `PMIC_GLINK_OWNER_BATTMGR=0x800a`） | ✅ `xiaomi-qbg-battery`（`P82_9200mah_45w`）：电量 `77%`、电压 `4.135 V`、电流 `-543 mA`、温度 `21.0 °C`、剩余 `6978 mAh`、满充 `9019 mAh`、设计 `9238 mAh`、循环 `50`；`xiaomi-mca-usb`：`ONLINE=1`、`VBUS=5.179 V`、`IBUS=353 mA`、`USB_TYPE=[SDP]` |
| **ADSP FastRPC 与 SMMU** | `fastrpc` + `compute-cb@3..8` + `adsp_heap_mem`（12 MiB） | ✅ `/dev/fastrpc-adsp-secure`（`10, 261`）创建成功；`compute-cb@3..8` 全部挂入独立 `apps_smmu` `iommu_group 4..9`，**零 SMMU Context Fault** |
| **SSC 传感器私有配置资产** | 本地私有目录 `work/private-firmware/sensors/`（严禁入库） | ✅ 已提取并校验完整 3 套目录：`odm_etc_sensors`（71 文件，含 `sm8735_default_sensors.json` 明确匹配 `soc_id=694` 及 `lsm6dso`/`qmc6308`/`stk3bcx`）、`vendor_etc_sensors`（7 文件）、`persist_sensors_registry`（213 文件） |
| **Stage 3a 原生双 DSI 显示共存** | `dispcc-sm8735` + DPU 12.3 + 4nm DSI PHY v5.2 + NT36532 | ✅ `card1-DSI-1: connected`、`fb0: msm-kmsdrmfb (3200,2136)`、`PHY0/PHY1 CLK_CFG0=0x51`、`PHY0 CMN_CTRL_5=0x07`、`DSI0/DSI1 CLK_STATUS=0x008047C3`、`ktz8866-backlight=1390`、触控 `/dev/nvt-thp-spi0.0` 与键盘 `/dev/hidraw0` 均正常；`devices_deferred` **为空** |

---

## 1. SM8735P（`yupei`）与 SM8750P（`piano`）的关键硬件差异（已实机证实）

| 项目 | Pad 8 Pro（`piano`，SM8750P） | Pad 8（`yupei`，SM8735P） |
|---|---|---|
| ADSP QDSP6SS 基址 | `0x06800000` | **`0x03000000`**（`size 0x10000`） |
| IPCC 基址 | `0x00408000` | **`0x00406000`**（`size 0x1000`，`GIC_SPI 229`） |
| `adspslpi_mem` | SM8750 布局 | **`0x9a300000`**，大小 **`0x05380000`（83.5 MiB）**（由 DTBO `fragment@29` 覆写基线 DTB 的 `0x4080000`） |
| `q6_adsp_dtb_mem` | SM8750 布局 | **`0x99d80000`**，大小 **`0x00080000`（512 KiB）** |
| **QMP USB3-DP Combo PHY 硬件代际** | 3nm QMP v8（`sm8750_usb3dpphy_cfg`，`qmp_combo_offsets_v8`，`reg size 0x4000`，`dp_serdes=0x3000`） | **4nm QMP v6（`sm8650_usb3dpphy_cfg`，`qmp_combo_offsets_v3`，`reg size 0x3000`，`txa=0x1200`/`rxa=0x1400`/`pcs=0x1c00`/`pcs_usb=0x1f00`/`dp_serdes=0x2000`）** —— 核对 `tunap-base-0x2b6.dts` 寄存器序列与 `sm8550_usb3_*_tbl` 逐字节一致 |
| Type-C 方向检测引脚（`orientation-gpios`） | `TLMM GPIO61` | **`TLMM GPIO122`**（`usb_orientation_default`：`function = "gpio"; bias-pull-down; output-disable;`；不可将其复用给 `usb_1_qmpphy` 的 `usb0_phy_ps`） |
| 电池电量计与充电架构 | 双外置 I2C `BQ27Z561` + `SC8541` 电荷泵 + `xiaomi_mca`（`owner 0x800a`） | **无外置电量计** —— 单电池 `P82_9200mah_45w` 使用 PM7550BA **QBG**（运行于 ADSP `charger_pd` 内），通过 **`PMIC_GLINK_OWNER_XIAOMI_QBG = 0x8009`** 读取电量计属性，通过 **`PMIC_GLINK_OWNER_BATTMGR = 0x800a`** 读取 MCA USB 充电器属性；外置单电荷泵 TI `bq25960@65`（`i2c11`，`0x3f` 为辅助/隐藏页占位严禁盲写）留待 Stage 5c 快充阶段 |
| USB3 速率上限 | 10 Gbps / 5 Gbps | DTBO `fragment@34` 明确限定 **`maximum-speed = "super-speed"`**（5 Gbps） |

---

## 2. ADSP（`remoteproc_adsp`）与基础 IPC 架构

### 2.1 `reserved-memory` 内存布局（`sm8735.dtsi`）
已完整保留原厂全部安全/子系统区段，并新增 FastRPC 远端堆：
- `smem_mem: memory@81d00000`（`0x00200000`，`compatible = "qcom,smem"`，`hwlocks = <&tcsr_mutex 3>`，`no-map`）
- `adsp_mhi_mem: memory@82380000`（`0x00020000`，`no-map`）
- `global_sync_mem: memory@82600000`（`0x00100000`，`no-map`）
- `q6_adsp_dtb_mem: memory@99d80000`（`0x00080000`，`no-map`）
- `adspslpi_mem: memory@9a300000`（`0x05380000`，`no-map`）
- `llcc_lpi_mem: memory@ff800000`（`0x00600000`，`no-map`）
- `adsp_heap_mem: adsp-heap-region`（`compatible = "shared-dma-pool"`，`alloc-ranges = <0x0 0x0 0x0 0xffffffff>`，`alignment = <0x0 0x400000>`，`size = <0x0 0xc00000>` / 12 MiB，`no-map`）

### 2.2 前置 IPC 节点（`sm8735.dtsi`）
1. **IPCC（`mailbox@406000`）**：`compatible = "qcom,sm8735-ipcc", "qcom,ipcc"`，`reg = <0x0 0x00406000 0x0 0x1000>`，`interrupts = <GIC_SPI 229 IRQ_TYPE_LEVEL_HIGH>`。
2. **AOSS QMP（`power-controller@c300000`）**：`compatible = "qcom,sm8735-aoss-qmp", "qcom,aoss-qmp"`，`reg = <0x0 0x0c300000 0x0 0x400>`，绑定 `IPCC_CLIENT_AOP` 信号 `IPCC_MPROC_SIGNAL_GLINK_QMP`。
3. **SMP2P ADSP（`smp2p-adsp`）**：`qcom,smem = <443>, <429>`，`qcom,local-pid = <0>`，`qcom,remote-pid = <2>`，绑定 `IPCC_CLIENT_LPASS` 的 `IPCC_MPROC_SIGNAL_SMP2P`。

### 2.3 `remoteproc_adsp`（`remoteproc@3000000`）与固件/PD Mapper
- 驱动匹配：`drivers/remoteproc/qcom_q6v5_pas.c` 新增 `{ .compatible = "qcom,sm8735-adsp-pas", .data = &sm8550_adsp_resource }`（`pas_id=1`，`dtb_pas_id=0x24`，`lite_pas_id=0x1f`，`ssctl_id=0x14`，`crash_reason_smem=423`）。
- 板级 DTS：`firmware-name = "qcom/sm8735/yupei/adsp.mdt", "qcom/sm8735/yupei/adsp_dtb.mdt"`。
- 固件来源（从 `NON-HLOS.bin` 提取，仅存放在私有目录 `work/private-firmware/qcom/sm8735/yupei/`，不入库）：
  - `adsp.mdt` + `adsp.b00..b52`（51 个分段，无 `b26`/`b51`）
  - `adsp_dtb.mdt` + `adsp_dtb.b00..b02`
  - `adspr.jsn`、`adsps.jsn`、`adspua.jsn`、`battmgr.jsn`（`qmi_instance_id = 74` / `0x4a`）
- PD Mapper：`drivers/soc/qcom/qcom_pd_mapper.c` 新增 `qcom,sm8735`、`qcom,tuna`、`xiaomi,yupei`（均映射 `sm8550_domains`，实例号 `74`），确保无论 ABL 覆写前后的根 `compatible` 都能匹配成功。

---

## 3. `pmic_glink` + UCSI + `fsa4480` + USB-C & 电池遥测（`xiaomi_qbg`）

### 3.1 `fsa4480`（`i2c3@a8c000`）
- `i2c3@a8c000`（`GIC_SPI 356`、`GCC_QUPV3_WRAP1_S3_CLK`、`gpi_dma1` 通道 3，引脚 `gpio60`/`gpio61` 复用 `qup1_se3_l0`/`l1`）。
- `fsa4480@42`（`compatible = "fcs,fsa4480"`，`mode-switch`，`orientation-switch`，端点 `fsa4480_sbu_mux -> &pmic_glink_con_sbu`）。注意：Pad 8 无外置 WCD/WSA 音频 Codec，`fsa4480` 仅承担 SBU / DP Alt Mode 切换，不支持被动模拟 USB-C 耳机。

### 3.2 4nm QMP USB3-DP Combo PHY（`usb_1_qmpphy@88e8000`）与 DWC3（`usb_1@a600000`）
- **关键勘误（已实机验证）**：早期 WIP 曾误将 SM8735 映射到 `sm8750_usb3dpphy_cfg`（3nm QMP v8，`0x4000`）。核对原厂 `tunap-base-0x2b6.dts` 的 `ssphy@88e8000`（`reg = <0x88e8000 0x3000>`，初始化序列偏移 `0x1000`/`0x1200`/`0x1400`/`0x1c00`/`0x1f00`，DP 基址 `0x88ea000..0x88eaa00`）后，确认 SM8735 采用与 SM8650 同源的 **4nm QMP v6（`sm8650_usb3dpphy_cfg` / `qmp_combo_offsets_v3`）**。
- 在 `drivers/phy/qualcomm/phy-qcom-qmp-combo.c` 注册 `{ .compatible = "qcom,sm8735-qmp-usb3-dp-phy", .data = &sm8650_usb3dpphy_cfg }`；`sm8735.dtsi` 对应配置 `reg = <0x0 0x088e8000 0x0 0x3000>`，时钟 `aux`/`ref`(`TCSR_USB3_CLKREF_EN`)/`com_aux`/`usb3_pipe`，复位 `GCC_USB3_PHY_PRIM_BCR`（`phy`）+ `GCC_USB3_DP_PHY_PRIM_BCR`（`common`），供电 `L3B (0.88V)` + `L4B (1.2V)`，并将 `&gcc` 第 6 槽时钟 `usb3_phy_wrapper_gcc_usb30_pipe_clk` 连向 `<&usb_1_qmpphy QMP_USB43DP_USB3_PIPE_CLK>`。
- `&usb_1` 启用 `dr_mode = "otg"`、`maximum-speed = "super-speed"`、`usb-role-switch`、`role-switch-default-mode = "peripheral"`，并补齐与 `sm8750.dtsi` 对齐的 DWC3 LPM/U1/U2 quirks（`snps,dis-u1-entry-quirk`、`snps,dis-u2-entry-quirk`、`snps,is-utmi-l1-suspend`、`snps,usb2-lpm-disable`、`snps,resume-hs-terminations`、`tx-fifo-resize`）。
- **Type-C 方向引脚**：`pmic-glink` 节点绑定 `orientation-gpios = <&tlmm 122 GPIO_ACTIVE_HIGH>` 与 `pinctrl-0 = <&usb_orientation_default>`（`gpio122` 配置为普通 GPIO 输入），使 `ucsi_glink` 准确读取硬件 CC 方向（实机成功读出 `orientation = reverse`），同时避免了早期 `usb0_phy_ps` 抢占与 `qcom_battmgr` 协议冲突导致的 USB NCM 断联。

### 3.3 小米 ADSP QBG + MCA 双 Owner 电源遥测驱动（`drivers/power/supply/xiaomi_qbg.c`）
- **实机验证结论**：直接挂载上游 `qcom_battmgr` 会触发 `invalid payload length for 0x0 request: 268` 与热区超时 `-110`，证明 `yupei` ADSP `charger_pd` 不实现标准 Qualcomm BattMgr 协议，而是运行小米 MCA 固件栈（与 DTBO `fragment@24` 启用 `mca_adsp_glink` 一致）。
- **双 Owner 线协议**（均为固定 276 B 请求 / 280 B 应答，基于 `PMIC_RTR_ADSP_APPS`）：
  - **`PMIC_GLINK_OWNER_XIAOMI_QBG = 0x8009`（`32777`）**：PM7550BA QBG 单电芯电量计遥测：
    - `0` = RSOC（`%`）、`1` = 电压（`mV` → 换算 `uV`）、`2` = 电流（`uA`，原厂放电为正，驱动取反适配 Linux `power_supply` ABI 放电为负）、`3` = 温度（`0.1 °C`）、`4` = 循环次数、`5` = 满充容量 `FCC`（`uAh`）、`6` = 剩余电量 `RM`（`uAh`）、`12` = 设计容量 `DC`（`mAh` → 换算 `uAh`）。
  - **`PMIC_GLINK_OWNER_BATTMGR = 0x800a`（`32778`）**：MCA USB 充电器遥测：
    - `0x2001` = 充电状态、`0x2005` = 充电电流限值（`mA`）、`0x2008` = 输入电流限值 `ICL`（`mA`）、`0x20001` = `USB_ONLINE`、`0x20002` = `VBUS`（`uV`）、`0x20004` = `IBUS`（`uA`）、`0x2000c` = `USB_REAL_TYPE`。
- **架构解耦**：在 `drivers/soc/qcom/pmic_glink.c` 中新增 `PMIC_GLINK_CLIENT_XIAOMI_QBG` 与 `xiaomi,yupei-pmic-glink` 匹配项，新增精简只读驱动 `drivers/power/supply/xiaomi_qbg.c`（`CONFIG_BATTERY_XIAOMI_QBG`），**完全不触碰 Pad 8 Pro（`piano`）的 `xiaomi_mca.c`（避免触发双 BQ27Z561 / SC8541 / MiPPS 写入路径）**。外置单电荷泵 TI `bq25960@65`（`i2c11`，`0x3f` 仅为辅助/隐藏页占位严禁盲写）45W 快充策略按规划留在 Stage 5c 实现。

---

## 4. ADSP FastRPC 与 SSC 传感器通道

### 4.1 FastRPC DTS 与 SMMU 实机验证
在 `remoteproc_adsp` 的 `glink-edge` 下完整接入 FastRPC（严格核对 `tunap-base-0x2b6.dts` 第 3280–3352 行）：
- `compatible = "qcom,fastrpc"`、`qcom,glink-channels = "fastrpcglink-apps-dsp"`、`label = "adsp"`、`memory-region = <&adsp_heap_mem>`、`qcom,vmids = <QCOM_SCM_VMID_LPASS QCOM_SCM_VMID_ADSP_HEAP>`（`0x16`, `0x25`）。
- 6 个 `compute-cb@3..8`（全部开启 `dma-coherent`）：
  - `compute-cb@3`：`apps_smmu 0x1003 0x80`, `0x1043 0x20` → `iommu_group 4`
  - `compute-cb@4`：`apps_smmu 0x1004 0x80`, `0x1044 0x20` → `iommu_group 5`
  - `compute-cb@5`：`apps_smmu 0x1005 0x80`, `0x1045 0x20` → `iommu_group 6`
  - `compute-cb@6`：`apps_smmu 0x1006 0x80`, `0x1046 0x20` → `iommu_group 7`
  - `compute-cb@7`：`apps_smmu 0x1007 0x40`, `0x1067 0x0`, `0x1087 0x0` → `iommu_group 8`
  - `compute-cb@8`：`apps_smmu 0x1008 0x80`, `0x1048 0x20` → `iommu_group 9`
- 启用 `CONFIG_QCOM_FASTRPC=y` 与 `CONFIG_QCOM_SOCINFO=y` 后，实机顺利创建 `/dev/fastrpc-adsp-secure`（主次设备号 `10, 261`），`/sys/devices/soc0/soc_id = 694`，全程 **0 SMMU Context Fault**。

### 4.2 传感器静态配置与用户态接入说明（留待 Ubuntu Rootfs 集成阶段）
- 已从本机原厂 Android 只读提取并妥善存放于私有目录 `work/private-firmware/sensors/`（**绝不提交到 git**）：
  - `odm_etc_sensors/config/`（71 个文件）：确认包含 `sm8735_default_sensors.json`（匹配 `soc_id = 694`）、`sm8735_lsm6dso_0.json`（加速度/陀螺仪）、`sm8735_qmc6308_0.json`（磁力计）、`sm8735_stk3bcx_0.json`（光感/接近）、`sm8735_sx937x_0.json`（SAR）与 `json.lst`；
  - `vendor_etc_sensors/`（7 个文件，含 `sns_reg_config`、`hals.conf`）；
  - `persist_sensors_registry/`（213 个本机标定与注册表文件）。
- 用户态后续步骤（Ubuntu 26.04 rootfs 阶段）：复用 8 Pro 的 `hexagonrpcd`（带 7 个补丁）+ `libssc` + 打补丁的 `iio-sensor-proxy`，将本机私有 `odm/vendor/persist` 传感器配置按 `stage-sensor-registry.py` 方式部署到 rootfs，并运行 `monitor-sensor` 验证自动旋转与环境光亮度调节。

---

## 5. 后续阶段关注项与遗留说明

1. **USB-C SuperSpeed 5 Gbps 实测**：本次实机测试线缆/主机端口协商在 `high-speed`（`udc max_speed=super-speed`，`typec usb_capability=[usb3]`，`phy-88e8000` 4nm QMP v6 探针正常）。待进入 Ubuntu 完整系统后，建议用 USB 3.2 Gen1+ 数据线或 Type-C 扩展坞实测 5 Gbps 外设传输与 DisplayPort Alt Mode 外接显示器（DP 控制器节点随显示管线进一步补齐）。
2. **USB 充电限流（ICL/FCC）与 45W 快充**：当前 `xiaomi_qbg` 仅做只读遥测，不改写 ADSP 充电参数（连接 PC SDP 时默认 `ICL=100 mA`），安全无副作用。Stage 5c 接入 TI `bq25960@65`（`i2c11`，修补主线驱动 4 处缺陷，严禁盲写 `0x3f`）与可控白名单写接口，策略默认 **100% 正常充满** 并提供 **可选 80% 电池保护开关**。
3. **传感器用户态闭环**：内核侧 ADSP + `qcom_pd_mapper` + `socinfo`（`694`）+ FastRPC `/dev/fastrpc-adsp-secure` + 6 路 SMMU `compute-cb` 已 100% 就绪，用户态 `hexagonrpcd` / `libssc` / `iio-sensor-proxy` 计划在 Stage 6 持久化 Ubuntu 26.04 rootfs 集成阶段打包验收。
