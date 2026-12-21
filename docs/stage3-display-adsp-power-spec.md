# Stage 3 ：原生双 DSI 显示、ADSP、USB-C、电源遥测与传感器通道

> [!IMPORTANT]
> **适用机型**：小米平板 8（`yupei` / P82，Qualcomm SM8735P / `TunaP`，`msm-id=0x2b6` / `soc_id=694`，`miboard-id=0xa`）——**严禁与 Pad 8 Pro（`piano`，SM8750P）混淆**。  
> **阶段状态**：✅ Stage 3a 与 Stage 3b 内核侧已全部完成纯内存全栈实机验收（内核分支 `yupei/stage3`）。  
> **安全红线**：本阶段全部实机验证均严格通过 `fastboot boot` **纯内存（RAM）启动**完成，**零分区写入、UFS 保持 `disabled`**，私有固件与传感器标定资产均保存在仓库之外。

---

## 1. 阶段交付与实机验收总览

### 1.1 内核提交与补丁归档（分支 `yupei/stage3`）

| 子阶段 | Commit | 核心内容 | 补丁产物 |
|---|---|---|---|
| **Stage 3a** | `e11cd4705` | `dispcc-sm8735`、DPU 12.3、4nm 双 DSI PHY v5.2 从链路修复（`dsi_pll_v7_2_program_slave` + `CMN_CTRL_5=0x07`）、NT36532 原生双 DSI DSC 显示 | `yupei-stage3a-kernel.patch`（104 KB） |
| **Stage 3b** | `4f14e7b2a` | ADSP、IPC、`pmic_glink` / UCSI / `fsa4480`、4nm QMP v6 USB3-DP Combo PHY、新增 `xiaomi_qbg` 单电芯电量/USB 遥测驱动、ADSP FastRPC | `yupei-stage3b-kernel.patch`（38 KB） |

### 1.2 全栈共存实机验收结果

在同一纯 RAM 镜像中，Stage 3a 原生 `3200×2136` 显示与 Stage 3b 全部子系统已合并验证通过，且 `devices_deferred` **为空**：

| 子系统 | 关键驱动 / DTS 节点 | 实机验证结果 |
|---|---|---|
| **原生双 DSI DSC 显示** | `dispcc-sm8735` + DPU 12.3 + 4nm DSI PHY v5.2 + NT36532 | ✅ `card1-DSI-1: connected`、`fb0: msm-kmsdrmfb (3200,2136)`、`vblank 144 Hz`、`underrun: 0`；`PHY0/PHY1 CLK_CFG0=0x51`、`PHY0 CMN_CTRL_5=0x07`、`DSI0_LANE_STATUS=0x1F0F`、`DSI1_LANE_STATUS=0x1F00`、`DSI0/DSI1 CLK_STATUS=0x008047C3`；肉眼确认左右半屏无缝拼接、控制台文字清晰 |
| **背光与输入共存** | 双 KTZ8866 + NT36532E + WN8030 | ✅ `ktz8866-backlight=1390`、触控 `/dev/nvt-thp-spi0.0`、磁吸键盘 `/dev/hidraw0` 全部正常工作 |
| **ADSP 远端处理器** | `remoteproc@3000000`（`qcom,sm8735-adsp-pas`）+ `qcom_pd_mapper` | ✅ `remoteproc0: name=adsp state=running fw=qcom/sm8735/yupei/adsp.mdt`；`qcom_pd_mapper` 实例号 `74`；`PDR: msm/adsp/charger_pd state=0x1fffffff` |
| **IPC 基础链路** | `ipcc@406000`、`aoss_qmp@c300000`、`smp2p-adsp`、`qcom_smd_qrtr` | ✅ GLINK 边缘全部通道就绪：`IPCRTR`、`PMIC_RTR_ADSP_APPS`、`fastrpcglink-apps-dsp`、`glink_ssr` |
| **USB-C / UCSI / 正反插** | `pmic-glink`（`xiaomi,yupei-pmic-glink`）+ `ucsi_glink` + `TLMM GPIO122` | ✅ `/sys/class/typec/port0` 与 `port0-partner` 正常注册：`data_role=[device]`、`power_role=[sink]`、`orientation=reverse`、`usb_capability=[usb3]`、`PD 3.0 / Type-C 1.3` |
| **SBU 模拟开关** | `i2c3@a8c000` + `fsa4480@42`（`fcs,fsa4480`） | ✅ `i2c 1-0042: name=fsa4480 driver=fsa4480`，探针正常无报错 |
| **4nm QMP USB3/DP PHY & DWC3** | `usb_1_qmpphy@88e8000`（`sm8650_usb3dpphy_cfg`，`0x3000`）+ `usb_1@a600000` | ✅ `phy-88e8000.phy.2` / `.3` 绑定正常；`udc a600000.usb: state=configured max_speed=super-speed`，`usb_role=device`，USB NCM 稳定恢复与通信 |
| **电池与 USB 电源遥测** | `drivers/power/supply/xiaomi_qbg.c`（`0x8009` + `0x800a`） | ✅ `xiaomi-qbg-battery`（`P82_9200mah_45w`）：电量 `77%`、电压 `4.135 V`、电流 `-543 mA`、温度 `21.0 °C`、剩余 `6978 mAh`、满充 `9019 mAh`、设计 `9238 mAh`、循环 `50`；`xiaomi-mca-usb`：`ONLINE=1`、`VBUS=5.179 V`、`IBUS=353 mA`、`USB_TYPE=[SDP]` |
| **ADSP FastRPC & SMMU** | `fastrpc` + `compute-cb@3..8` + `adsp_heap_mem`（12 MiB） | ✅ `/dev/fastrpc-adsp-secure`（`10, 261`）创建成功；`compute-cb@3..8` 挂入独立 `apps_smmu` `iommu_group 4..9`，`/sys/devices/soc0/soc_id = 694`，**零 SMMU Context Fault** |
| **SSC 传感器私有资产** | 本地私有目录（严禁入库） | ✅ 已提取并校验 3 套目录：`odm_etc_sensors`（71 文件，含匹配 `soc_id=694` 的 `sm8735_default_sensors.json`）、`vendor_etc_sensors`（7 文件）、`persist_sensors_registry`（213 文件） |

---

## 2. SM8735P（`yupei`）与 SM8750P（`piano`）的关键硬件差异

以下差异均已对照原厂基线 DTB / DTBO 并经本阶段实机验证证实，不可直接套用 Pad 8 Pro（SM8750P）参数：

| 项目 | Pad 8 Pro（`piano`，SM8750P） | Pad 8（`yupei`，SM8735P） |
|---|---|---|
| **DSI PHY 硬件代际** | 3nm DSI PHY v7.2 | **4nm DSI PHY v5.2**（`dsi_phy_4nm_8735_cfgs`，需在 `dsi_phy_7nm.c` 中放开从链路分频与主 PHY 时钟输出配置） |
| **ADSP QDSP6SS 基址** | `0x06800000` | **`0x03000000`**（`size 0x10000`） |
| **IPCC 基址** | `0x00408000` | **`0x00406000`**（`size 0x1000`，`GIC_SPI 229`） |
| **`adspslpi_mem`** | SM8750 布局 | **`0x9a300000`**，大小 **`0x05380000`（83.5 MiB）**（由 DTBO `fragment@29` 覆写基线 DTB 的 `0x4080000`） |
| **`q6_adsp_dtb_mem`** | SM8750 布局 | **`0x99d80000`**，大小 **`0x00080000`（512 KiB）** |
| **QMP USB3-DP Combo PHY 代际** | 3nm QMP v8（`sm8750_usb3dpphy_cfg`，`qmp_combo_offsets_v8`，`reg size 0x4000`，`dp_serdes=0x3000`） | **4nm QMP v6**（`sm8650_usb3dpphy_cfg`，`qmp_combo_offsets_v3`，`reg size 0x3000`，`txa=0x1200` / `rxa=0x1400` / `pcs=0x1c00` / `pcs_usb=0x1f00` / `dp_serdes=0x2000`） |
| **Type-C 方向引脚（`orientation-gpios`）** | `TLMM GPIO61` | **`TLMM GPIO122`**（`usb_orientation_default`：`function = "gpio"; bias-pull-down; output-disable;`；不可复用给 `usb_1_qmpphy` 的 `usb0_phy_ps`） |
| **电池电量计与充电架构** | 双外置 I2C `BQ27Z561` + `SC8541` 电荷泵 + `xiaomi_mca`（`owner 0x800a`） | **无外置电量计**：单电池 `P82_9200mah_45w` 使用 PM7550BA **QBG**（运行于 ADSP `charger_pd`），通过 `0x8009` 读电量计、通过 `0x800a` 读 MCA USB；外置 TI `bq25960`（`i2c11` `0x65`/`0x3f`）留待 Stage 5 |
| **USB3 速率上限** | 10 Gbps / 5 Gbps | DTBO `fragment@34` 明确限定 **`maximum-speed = "super-speed"`**（5 Gbps） |

---

## 3. Stage 3a：原生双 DSI DSC 显示移植（`msm-kms`）

### 3.1 为什么必须从 `simpledrm` 切换至原生 `msm-kms`
Stage 1 / Stage 2b 使用的 `simpledrm` 只是向引导程序（ABL/UEFI）遗留在物理内存 `0xfc800000` 的开机帧缓冲盲写像素，Linux 内核本身并未接管高通显示硬件，因此存在三项根本局限：
- **无法息屏亮屏与休眠唤醒**：关闭屏幕后 Linux 无法重新初始化双 DSI 链路与面板，导致黑屏无法唤醒。
- **无法切换刷新率**：锁死在开机默认模式，无法切换 90 / 120 / 144 Hz。
- **无法对接硬件加速与外接显示**：`simpledrm` 仅提供单一软件帧缓冲，无法承接 Stage 4 的 Adreno 825 GPU 硬件合成及后续 USB-C DisplayPort Alt Mode 外接显示器。

原生 `msm-kms` 栈（`dispcc-sm8735` + DPU 12.3 `dpu_12_3_sm8735.h` + 4nm 双 DSI PHY v5.2 + 华星光电 CSOT `p82_42_02_0a` NT36532 面板驱动）让内核完整接管显示时钟、电源域、双路 DSI DSC 压缩流、面板复位与初始化序列，是日用显示与 GPU 加速的前置基石。

### 3.2 4nm DSI PHY v5.2 双链路黑屏根因与修复
在早期 Stage 3a 调试中，虽然内核 `sysfs` / `debugfs` 均报告正常（`card1-DSI-1: connected`、`vblank 144 Hz`、`underrun: 0`），但物理屏幕表现为**背光常亮、画面全黑**。通过抓取 Stage 2a 正常引导态与 Stage 3a 黑屏态的 DSI PHY0/PHY1、DSI0/DSI1、DSC、INTF、CTL 与 PingPong 寄存器并逐项比对，最终在 `drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c` 定位到两处同源缺陷（原逻辑仅对 3nm `V7_2` 生效，遗漏了 4nm `v5.2`）：

1. **从链路分频配置缺失**：`dsi_pll_v7_2_program_slave` 未覆盖 4nm PHY v5.2，导致主从 PHY 分频不一致。修复后 `PHY0_CLK_CFG0 = 0x51` 与 `PHY1_CLK_CFG0 = 0x51` 完全对齐。
2. **主 PHY 未向从 PHY 输出时钟**：`PHY0_CMN_CTRL_5`（`0xae951b0`）在 4nm v5.2 上默认保持 `0x04`，因仅判断 `V7_2` 而未写入 `0x07`，导致 `DSI1_LANE_STATUS` 卡死在 `0x1F10`（`CLKLN_STOPSTATE`）。写入 `0x07` 开启主 PHY 对从链路 PHY1 的时钟输出后，`DSI1_LANE_STATUS` 立即恢复为 `0x1F00`（与 `DSI0_LANE_STATUS = 0x1F0F` 双路同步进入高速传输），`DSI0/DSI1 CLK_STATUS` 均锁定为 `0x008047C3`，原生 `3200×2136` 左右半屏无缝点亮。

> [!TIP]
> **显示验收与测试脚本避坑提示**
> 1. **以肉眼可见画面为最终验收标准**：双 DSI 面板在从链路未锁定时，DPU 侧依然可能持续输出 144 Hz VSync 且 `underrun = 0`，切勿仅凭 `debugfs`/`sysfs` 状态判定显示正常。
> 2. **避免使用 BusyBox `awk` 构造 `/dev/fb0` 彩条二进制流**：BusyBox `awk` 字符串遇到 `\x00`（NUL 字节）会立即截断，导致含 `\x00` 的 BGRA 像素（如红 `\x00\x00\xff\xff`、绿 `\x00\xff\x00\xff`、蓝 `\xff\x00\x00\xff`）丢失字节或退化为全 `0xff` 白色块。编写帧缓冲测试图时应使用 Python 或纯二进制工具生成像素数据。

---

## 4. Stage 3b：ADSP 与基础 IPC 架构

### 4.1 `reserved-memory` 内存布局（`sm8735.dtsi`）
完整保留原厂安全与子系统区段，并新增 FastRPC 远端堆：
- `smem_mem: memory@81d00000`：`0x00200000`，`compatible = "qcom,smem"`，`hwlocks = <&tcsr_mutex 3>`，`no-map`
- `adsp_mhi_mem: memory@82380000`：`0x00020000`，`no-map`
- `global_sync_mem: memory@82600000`：`0x00100000`，`no-map`
- `q6_adsp_dtb_mem: memory@99d80000`：`0x00080000`，`no-map`
- `adspslpi_mem: memory@9a300000`：`0x05380000`，`no-map`
- `llcc_lpi_mem: memory@ff800000`：`0x00600000`，`no-map`
- `adsp_heap_mem: adsp-heap-region`：`compatible = "shared-dma-pool"`，`alloc-ranges = <0x0 0x0 0x0 0xffffffff>`，`alignment = <0x0 0x400000>`，`size = <0x0 0xc00000>`（12 MiB），`no-map`

### 4.2 前置 IPC 节点
- **IPCC（`mailbox@406000`）**：`compatible = "qcom,sm8735-ipcc", "qcom,ipcc"`，`reg = <0x0 0x00406000 0x0 0x1000>`，`interrupts = <GIC_SPI 229 IRQ_TYPE_LEVEL_HIGH>`。
- **AOSS QMP（`power-controller@c300000`）**：`compatible = "qcom,sm8735-aoss-qmp", "qcom,aoss-qmp"`，`reg = <0x0 0x0c300000 0x0 0x400>`，绑定 `IPCC_CLIENT_AOP` 信号 `IPCC_MPROC_SIGNAL_GLINK_QMP`。
- **SMP2P ADSP（`smp2p-adsp`）**：`qcom,smem = <443>, <429>`，`qcom,local-pid = <0>`，`qcom,remote-pid = <2>`，绑定 `IPCC_CLIENT_LPASS` 的 `IPCC_MPROC_SIGNAL_SMP2P`。

### 4.3 `remoteproc_adsp`（`remoteproc@3000000`）与 `qcom_pd_mapper`
- **驱动匹配**：在 `drivers/remoteproc/qcom_q6v5_pas.c` 新增 `{ .compatible = "qcom,sm8735-adsp-pas", .data = &sm8550_adsp_resource }`（`pas_id=1`、`dtb_pas_id=0x24`、`lite_pas_id=0x1f`、`ssctl_id=0x14`、`crash_reason_smem=423`）。
- **固件清单**（从 `NON-HLOS.bin` 提取，私有存放于 `qcom/sm8735/yupei/`，严禁入库）：
  - `adsp.mdt` + `adsp.b00..b52`（51 个分段，无 `b26` / `b51`）
  - `adsp_dtb.mdt` + `adsp_dtb.b00..b02`
  - `adspr.jsn`、`adsps.jsn`、`adspua.jsn`、`battmgr.jsn`（`qmi_instance_id = 74` / `0x4a`）
- **PD Mapper**：在 `drivers/soc/qcom/qcom_pd_mapper.c` 新增 `qcom,sm8735`、`qcom,tuna`、`xiaomi,yupei`（均映射 `sm8550_domains`，实例号 `74`），保证无论 ABL 覆写前后的根 `compatible` 都能正常匹配。

---

## 5. Stage 3b：USB-C、PHY 勘误与 `xiaomi_qbg` 电源遥测

### 5.1 `fsa4480`（`i2c3@a8c000`）
- 总线资源：`GIC_SPI 356`、`GCC_QUPV3_WRAP1_S3_CLK`、`gpi_dma1` 通道 3，引脚 `gpio60` / `gpio61` 复用 `qup1_se3_l0` / `l1`。
- 节点定义：`fsa4480@42`（`compatible = "fcs,fsa4480"`，`mode-switch`，`orientation-switch`，端点 `fsa4480_sbu_mux -> &pmic_glink_con_sbu`）。

### 5.2 4nm QMP v6 USB3-DP Combo PHY 勘误与 DWC3 配置
对照原厂 `tunap-base-0x2b6.dts` 的 `ssphy@88e8000`（`reg = <0x88e8000 0x3000>`，初始化序列与 `sm8550_usb3_*_tbl` 逐字节一致，DP 基址 `0x88ea000..0x88eaa00`）证实：SM8735P 使用的是 **4nm QMP v6**（`sm8650_usb3dpphy_cfg` / `qmp_combo_offsets_v3`），而非 Pad 8 Pro 的 3nm QMP v8（`sm8750_usb3dpphy_cfg`，`0x4000`）。

核心配置如下：
- **PHY 驱动与节点**：在 `drivers/phy/qualcomm/phy-qcom-qmp-combo.c` 注册 `{ .compatible = "qcom,sm8735-qmp-usb3-dp-phy", .data = &sm8650_usb3dpphy_cfg }`；`sm8735.dtsi` 配置 `reg = <0x0 0x088e8000 0x0 0x3000>`，时钟 `aux` / `ref`（`TCSR_USB3_CLKREF_EN`）/ `com_aux` / `usb3_pipe`，复位 `GCC_USB3_PHY_PRIM_BCR`（`phy`）+ `GCC_USB3_DP_PHY_PRIM_BCR`（`common`），供电 `L3B (0.88V)` + `L4B (1.2V)`，并将 `&gcc` 第 6 槽时钟 `usb3_phy_wrapper_gcc_usb30_pipe_clk` 连向 `<&usb_1_qmpphy QMP_USB43DP_USB3_PIPE_CLK>`。
- **DWC3（`&usb_1`）**：配置 `dr_mode = "otg"`、`maximum-speed = "super-speed"`、`usb-role-switch`、`role-switch-default-mode = "peripheral"`，并补齐 LPM/U1/U2 quirks（`snps,dis-u1-entry-quirk`、`snps,dis-u2-entry-quirk`、`snps,is-utmi-l1-suspend`、`snps,usb2-lpm-disable`、`snps,resume-hs-terminations`、`tx-fifo-resize`）。
- **Type-C 正反插检测**：`pmic-glink` 绑定 `orientation-gpios = <&tlmm 122 GPIO_ACTIVE_HIGH>` 与 `pinctrl-0 = <&usb_orientation_default>`（`gpio122` 配置为普通 GPIO 输入），避免了 `usb0_phy_ps` 抢占与 `qcom_battmgr` 协议冲突导致的 USB NCM 断联。

### 5.3 小米双 Owner 电源遥测驱动（`drivers/power/supply/xiaomi_qbg.c`）
实机直接挂载上游 `qcom_battmgr` 会触发 `invalid payload length for 0x0 request: 268` 与热区超时 `-110`，证实 `yupei` 的 ADSP `charger_pd` 运行的是小米 MCA 固件栈（与 DTBO `fragment@24` 启用 `mca_adsp_glink` 一致），而非标准 Qualcomm BattMgr。

为此，我们在 `drivers/soc/qcom/pmic_glink.c` 中新增 `PMIC_GLINK_CLIENT_XIAOMI_QBG` 与 `xiaomi,yupei-pmic-glink`，并实现独立精简只读驱动 `drivers/power/supply/xiaomi_qbg.c`（`CONFIG_BATTERY_XIAOMI_QBG`），**与 Pad 8 Pro 的 `xiaomi_mca.c` 完全隔离**，避免误触发双 `BQ27Z561` / `SC8541` / MiPPS 写入路径。

双 Owner 线协议均通过 `PMIC_RTR_ADSP_APPS` 通信（固定 276 B 请求 / 280 B 应答）：
- **`PMIC_GLINK_OWNER_XIAOMI_QBG = 0x8009`（`32777`）** —— PM7550BA QBG 单电芯电量计：
  - `0`：RSOC（`%`）
  - `1`：电压（`mV` → 换算为 `uV`）
  - `2`：电流（`uA`，原厂放电为正，驱动取反以适配 Linux `power_supply` ABI 放电为负）
  - `3`：温度（`0.1 °C`）
  - `4`：循环次数
  - `5`：满充容量 `FCC`（`uAh`）
  - `6`：剩余电量 `RM`（`uAh`）
  - `12`：设计容量 `DC`（`mAh` → 换算为 `uAh`）
- **`PMIC_GLINK_OWNER_BATTMGR = 0x800a`（`32778`）** —— MCA USB 充电器遥测：
  - `0x2001`：充电状态
  - `0x2005`：充电电流限值（`mA`）
  - `0x2008`：输入电流限值 `ICL`（`mA`）
  - `0x20001`：`USB_ONLINE`
  - `0x20002`：`VBUS`（`uV`）
  - `0x20004`：`IBUS`（`uA`）
  - `0x2000c`：`USB_REAL_TYPE`

---

## 6. Stage 3b：ADSP FastRPC 与 SSC 传感器通道

### 6.1 FastRPC DTS 与 SMMU 映射
在 `remoteproc_adsp` 的 `glink-edge` 下完整接入 FastRPC（核对 `tunap-base-0x2b6.dts`）：
- 核心属性：`compatible = "qcom,fastrpc"`、`qcom,glink-channels = "fastrpcglink-apps-dsp"`、`label = "adsp"`、`memory-region = <&adsp_heap_mem>`、`qcom,vmids = <QCOM_SCM_VMID_LPASS QCOM_SCM_VMID_ADSP_HEAP>`（`0x16`, `0x25`）。
- 6 个 `compute-cb@3..8`（全部开启 `dma-coherent`）：
  - `compute-cb@3`：`apps_smmu 0x1003 0x80`, `0x1043 0x20` → `iommu_group 4`
  - `compute-cb@4`：`apps_smmu 0x1004 0x80`, `0x1044 0x20` → `iommu_group 5`
  - `compute-cb@5`：`apps_smmu 0x1005 0x80`, `0x1045 0x20` → `iommu_group 6`
  - `compute-cb@6`：`apps_smmu 0x1006 0x80`, `0x1046 0x20` → `iommu_group 7`
  - `compute-cb@7`：`apps_smmu 0x1007 0x40`, `0x1067 0x0`, `0x1087 0x0` → `iommu_group 8`
  - `compute-cb@8`：`apps_smmu 0x1008 0x80`, `0x1048 0x20` → `iommu_group 9`
- 启用 `CONFIG_QCOM_FASTRPC=y` 与 `CONFIG_QCOM_SOCINFO=y` 后，实机顺利创建 `/dev/fastrpc-adsp-secure`（`10, 261`），`/sys/devices/soc0/soc_id = 694`，全程 **0 SMMU Context Fault**。

### 6.2 SSC 传感器私有配置与用户态接入计划
以下从本机原厂 Android 只读提取的私有配置已本地归档（**严禁提交至 git**）：
- `odm_etc_sensors/config/`（71 文件）：含 `sm8735_default_sensors.json`（匹配 `soc_id = 694`）、`sm8735_lsm6dso_0.json`（加速度/陀螺仪）、`sm8735_qmc6308_0.json`（磁力计）、`sm8735_stk3bcx_0.json`（光感/接近）、`sm8735_sx937x_0.json`（SAR）与 `json.lst`。
- `vendor_etc_sensors/`（7 文件）：含 `sns_reg_config`、`hals.conf`。
- `persist_sensors_registry/`（213 文件）：本机标定与注册表数据。

进入 Ubuntu 26.04 rootfs 集成阶段后，将复用 8 Pro 的 `hexagonrpcd`（带 7 个补丁）+ `libssc` + 打补丁的 `iio-sensor-proxy`，按 `stage-sensor-registry.py` 方式部署本机配置，并通过 `monitor-sensor` 验证自动旋转与环境光调光。

---

## 7. 后续阶段关注项

1. **USB-C SuperSpeed 5 Gbps 与 DP Alt Mode 实测**：本次测试受限于线缆与主机端口协商在 `high-speed`（驱动已就绪 `max_speed=super-speed` 与 `usb_capability=[usb3]`），待进入完整 Ubuntu 后使用 USB 3.2 Gen1+ 线缆及 Type-C 扩展坞实测 5 Gbps 外设传输与 DisplayPort 外接显示器（DP 控制器节点随显示管线补齐）。
2. **45W 快充与限流写入**：当前 `xiaomi_qbg` 严格只读（连接 PC SDP 时默认 `ICL=100 mA`），安全无副作用；Stage 5 接入 TI `bq25960`（`i2c11` `0x65`/`0x3f`）时再补齐写接口与 80% 充电保护。
3. **传感器用户态闭环**：内核侧 ADSP + `qcom_pd_mapper` + `socinfo`（`694`）+ FastRPC + 6 路 SMMU `compute-cb` 已 100% 就绪，用户态服务链留待 Ubuntu 26.04 rootfs 阶段打包验收。
