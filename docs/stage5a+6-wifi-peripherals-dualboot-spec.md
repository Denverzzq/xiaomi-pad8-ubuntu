# 小米平板 8（`yupei` / SM8735P）Stage 5a+ Wi-Fi 与 Stage 6 外设及双系统工程规格

> **文档状态**：✅ **Stage 5a+ Wi-Fi 与 Stage 6A 进阶外设/传感器/WCN7750 Wi-Fi+BT 共存均已实机纯 RAM 验收通过**（`yupei/stage6` @ `c82e4371b`：WCN7750 Wi-Fi+BT 并发共存 + 红外 `ir-spi` + 笔无线充 `sc96231` + ADSP SSC 四传感器 `lsm6dso`/`qmc6308`/`stk3bcx` + ARM64 `.deb` 包全部通过，**准备进入 Stage 6B 双系统落盘**）  
> **内核基线**：`yupei/stage6` @ `c82e4371b`（基于 `yupei/stage5-wifi` @ `cb90805f7` / `yupei/stage5` @ `ef55ccbfc`）  
> **硬件边界**：仅适用于 **小米平板 8（`yupei`，型号 `25097RP43C`，SM8735P / `TunaP`）**，严禁与 Pad 8 Pro（`piano` / SM8750P）混淆。  
> **安全红线**：持久化落盘前必须完成全量分区 + 6 个 UFS LUN 的 GPT 双端 SHA-256 备份并经用户明确批准；绝不刷写 `dtbo`、`vbmeta`、`persist` 或任何 `_b` 槽分区。

---

## 一、Stage 5a+：集成式 WCN7750（`Peach`/`Orne`）Wi-Fi 技术蓝图

基于对原厂 `vendor_dlkm_a`（`icnss2.ko`、`qca_cld3_wcn7750.ko`）与 `Linux 7.4-rc2` `ath11k`/`ath12k` 的纯只读对照，集成式 WCN7750 的底层主线可行性**远高于前期预期**：

### 1.1 关键硬件对齐实证
- **HAL 寄存器 100% 对齐主线 `QCC2072`**：`qca_cld3_wcn7750.ko`（`hw_srng_table_7750`）中 REO/TCL/WBM/CE 全部 13/13 项寄存器偏移与主线 `ath12k/wifi7/hal_qcc2072.c`（`qcc2072_regs`）完全一致。
- **CE 配置逐字节对齐 `WCN7850`**：9 路 Copy Engine（`CE0..CE8`）配置与主线 `ath12k_wifi7_host_ce_config_wcn7850` / `target_ce_config_wlan_wcn7850` 逐字节相同。
- **无需 TZ/SCM 移交 MSA 内存**：`wlan_msa_mem`（`0xa6400000`, 12 MiB）由 XBL/TZ 预保留，`icnss2.ko` 不调用 `qcom_scm_assign_mem`（与 `ath11k` WCN6750 一致）；SMMU 为 `<&apps_smmu 0x1400 0x01>`（`dma-coherent`）。
- **32 路 GIC SPI 伪 MSI 与 WCN6750 一致**：Doorbell `0x17110040`，32 路 `GIC_SPI 768..799`（占用前 28 路：`CE` 10 路 `768..777` + `DP` 18 路 `778..795`）。
- **微码下发通道已在主线就绪**：`phy_ucode.elf` 复用 `QMI_WLANFW_M3_INFO_REQ_V01 (0x003c)`、`aux_ucode.elf` 使用 `QMI_WLANFW_AUX_UC_INFO_REQ_V01 (0x005a)`，两者在 `ath12k/qmi.c` 均已原生实现。

### 1.2 原厂完整 QMI `WLFW`（`0x45` / `inst 0x0301`）握手顺序
1. 拉起 5 路 PMIC 供电（`L2G`, `L3G`, `S2B`, `S1B`, `S3B`）与 `wlan-en-gpio`（`tlmm 35`）；
2. `IND_REGISTER (0x0020)` → （可选 `WLAN_HW_INIT_CFG 0x0058`）→ `HOST_CAP (0x0034)`；
3. `MSA_INFO (0x002d, 0xa6400000 / 12 MiB)` → `MSA_READY (0x002e)`；
4. **`CAP (0x0024)`**（必须在 `MSA_READY` 之后、`DEVICE_INFO` 之前）→ **`DEVICE_INFO (0x004c)`**（获取真实 `bar_addr` / `bar_size` 并 `ioremap`）；
5. 经 `BDF_DOWNLOAD (0x0025)` 分段下发 `bd_p82.elf`（ELF）与 `regdb_xiaomi.bin`（REGDB），经 `0x003c` 下发 `phy_ucode.elf`，经 `0x005a` 下发 `aux_ucode.elf`；
6. 等待 `FW_READY_IND` → `INI (0x002f)` → `WLAN_MODE (0x0022, MISSION)` → `WLAN_CFG (0x0023)`。

### 1.3 两步实施与 Step 1 实机验收战果
- **Step 1（✅ 实机完成，日志见 `work/stage5-out/stage5a-plus-wcn7750-qmi-capture.txt`）**：
  - 已在 `yupei/stage5-wifi` 分支落位 `wifi@17110040` DTS 节点（`sm8735.dtsi` + `sm8735-xiaomi-yupei.dts`），确认必须配置 **`clocks = <&rpmhcc RPMH_RF_CLK1>`**（76.8 MHz XO）、6 路 PMIC 供电（`L2G`/`L3G`/`S2B`/`S1B`/`S3B`/`S1G`）、`wlan-en-gpios = <&tlmm 35 GPIO_ACTIVE_HIGH>` 以及 `gpio80` 的 **`function = "wcn_sw_ctrl"`**（缺 XO 或 `wcn_sw_ctrl` 会导致 WPSS 报 `pcierc_core_init: EP not Powered up properly and SW_CTRL: 0`）。
  - 实机纯 RAM 跑通 QMI `WLFW`（`svc=0x45, ver=1, inst=3 -> QRTR 0x0301`）：`IND_REGISTER (0x0020)` → `HOST_CAP (0x0034)` → `CAP (0x0024)` → 收到 `FW_MEM_READY_IND (0x0037)` → `DEVICE_INFO (0x004C)` → `BDF_DOWNLOAD (0x0025)`（`regdb_xiaomi.bin` 4 段 + `bd_p82.elf` 21 段均 OK）→ `M3_INFO (0x003C)`（`phy_ucode.elf`, 283,276 B, 32-bit SMMU DMA OK）→ `AUX_UC_INFO (0x005A)`（`aux_ucode.elf`, 53,672 B, 32-bit SMMU DMA OK）。注：旧式 `MSA_INFO (0x002D)` 返回 `err=94 (NOT_SUPPORTED)`，WPSS 直接使用固定 `wlan_msa_mem`（`0xa6400000`, 12 MiB）并在 `CAP` 后主动上报 `FW_MEM_READY_IND (0x0037)`。
  - **实机拿到的精确硬件参数**：
    - `chip_id = 0x21`，`chip_family = 0x4`，`soc_id = 0x40262100`，`num_macs = 1`
    - `fw_version = 0x100affff`，`fw_build_timestamp = '2026-08-21 14:58'`
    - `fw_build_id = 'QC_IMAGE_VERSION_STRING=WLAN.ORN.1.0-01343-QCABORNSWPLZ-1.109770.44'`
    - **`bar_addr = 0x41e00000`**，**`bar_size = 0x200000`**（2 MiB 动态窗口）
  - **MMIO 只读验证通过（0 SError / 0 SMMU Fault）**：`devm_ioremap(0x41e00000, 0x200000)` 后 `readl(0x0)=0x00000100`、`readl(0x240)=0xab5a0771`、`readl(0x918)=0x00000000`。
  - **Step 1 遗留收尾项（已在 Step 2 根治）**：Step 1 中 `AUX_UC_INFO` 后未收到 `FW_INIT_DONE_IND (0x0038)` 的根因已查明——必须通过 `QMI_WLFW_QDSS_TRACE_CONFIG_DOWNLOAD_REQ_V01 (0x0044)` 下发原厂 `qdss_trace_config_perf_v1.cfg`（4,688 B），且 `HOST_CAP` 仅置位 `BIT(CNSS_AUX_UC_SUPPORT_V01)`（`0x40`，置位 `CNSS_QDSS_CFG_MISS_V01` 会触发 WPSS `wlan_platform` assert）并携带 `host_build_type=2`、`ddr_range` 及 MLO TLV。
- **Step 2（✅ 实机全三级验收通过，`yupei/stage5-wifi` @ `cb90805f7`，补丁见 `work/stage5-out/yupei-stage5a-plus-wifi-kernel.patch`，脱敏日志见 `work/stage5-out/stage5a-plus-wcn7750-ath12k-capture.txt`）**：
  - **驱动移植（8 文件，+898/-29 行）**：在 `drivers/net/wireless/ath/ath12k/` 实现集成式 `ATH12K_HW_WCN7750_HW10`（`"qcom,wcn7750-wifi"`）Hybrid-AHB 传输层与 QMI 状态机：
    - **Hybrid-AHB 传输层（`ahb.c`/`ahb.h`/`wifi7/ahb.c`）**：接入 WPSS `rproc` + 6 路供电 + `RPMH_RF_CLK1` + `wlan-en-gpios`；对 `0x17110040`（`GICD_SETSPI_NSR`）执行 `dma_map_resource()` 伪 MSI 映射，关键修正 `msi_ep_base_data = GIC_SPI(768) + 32 = 800`（CE 10 路 `800..809`，DP 18 路 `810..827`）；实现与 `qca_cld3_wcn7750.ko` `hal_get_window_address_7750` 对齐的 512 KiB 静态窗口映射（`0x00A00000→0x80000`、`0x01B80000→0x100000`、`0x00100000→0x180000`）。
    - **QMI 状态机与主线缺陷修复（`qmi.c`/`qmi.h`）**：支持 `inst=3` 与 `DEVICE_INFO (0x004C)` 动态 BAR（`0x41e00000` / 2 MiB）`ioremap`；修复主线 `ath12k/qmi.c` 中 `HOST_CAP` TLV `0x1F`（`ddr_range`）缺失 `.ei_array` 导致 `QMI_ERR_MALFORMED_MSG` 的缺陷；打通 `IND_REGISTER → HOST_CAP → CAP → FW_MEM_READY → DEVICE_INFO → REGDB → BDF → M3 → AUX_UC → QDSS → FW_INIT_DONE → INI → WLAN_CFG → WLAN_MODE(MISSION)`。
    - **硬件表（`core.h`/`wifi7/hal.c`/`wifi7/hw.c`）**：复用 `hal_qcc2072_ops`/`qcc2072_regs` 与 `wcn7850` CE/ring/WMI 配置，固件目录 `ath12k/WCN7750/hw1.0/{regdb.bin,board.bin,m3.bin,aux_ucode.bin,qdss.cfg}`。
  - **纯 RAM 实机三级验收战果（`ufs@1d84000` 保持 `disabled`，0 WPSS crash，0 SMMU fault，0 `ath12k` 告警）**：
    - **Level 1（✅ PASS）**：WPSS 正常拉起，完整 QMI 下发与 `FW_INIT_DONE_IND`、`INI`/`WLAN_CFG`/`WLAN_MODE(MISSION)` 及 CE/SRNG 初始化零报错；GICv3 SPI `800..803`（`ath12k_ce`）实测正常触发（`3 / 1 / 735 / 26` 次）。
    - **Level 2（✅ PASS）**：HTC Control/HTT Data/WMI 握手、`WMI_SERVICE_READY`/`EXT2`/`WMI_INIT`/`WMI_READY` 全通，成功注册 `mac80211` `phy0` 与 `wlan0`（支持 2.4 GHz / 5 GHz / 6 GHz 三频段）。
    - **Level 3（✅ PASS）**：`ip link set wlan0 up` + `nl80211` 三频段扫描实机发现周边真实 AP **13 个**（2.4 GHz：**6** 个，5 GHz：**7** 个，6 GHz：**0** 个；覆盖 6 个独立信道，RSSI `-85.0 dBm` 至 `-43.0 dBm`，均值 `-73.0 dBm`）。

---

## 二、Stage 6A：进阶外设分级与实机验收清单

| 外设 | 状态与验收结论 | 关键硬件参数与实机实测（`yupei`） | 归档产物 |
|---|---|---|---|
| **WCN7750 Wi-Fi + BT 并发共存** | ✅ **实机通过**（`yupei/stage6` @ `c82e4371b`） | 根治 `gpio80`（`wcn_sw_ctrl`）严格 pinmux 与 `hci_uart_qca` `swctrl-gpios` 冲突：将 `wcn_sw_ctrl_default`（`gpio80`, `function = "wcn_sw_ctrl"`, `bias-pull-down`）提升为 `&tlmm` 默认 HOG 状态（保证 WPSS/Wi-Fi 无论探测顺序均可见硬件 `wcn_sw_ctrl`），并从 `&bluetooth` 移除仅用于调试打印的可选 `swctrl-gpios`；纯 RAM 同次启动实测 `hci0`（`qca/ornbtfw10.mbn` + `ornnv10.bin`，`BTFW.ORNE.1.0.0-00178-PATCHZ-1.119460.5_DEF`）与 `wlan0`（`ath12k`）**并发在线**：`wlan0` UP 状态下 BLE 扫描发现 **179 台唯一设备 / 1,142 条广播**（RSSI `-109..-53 dBm`），`hci0` UP 状态下 Wi-Fi 两次扫描分别发现 **63 / 47 个真实 AP**（2.4/5 GHz），全程 **0 `SW_CTRL`/`pin-80` 错误、0 WPSS crash、0 SMMU fault** | `yupei-stage6a-wifi-bt-coex.patch`、`stage6a-wifi-bt-coex-capture.txt` |
| **红外发射（`ir-spi`）** | ✅ **实机通过**（`yupei/stage6` @ `675a24ded`） | `qupv3_2` 下 `spi10@888000`（`GIC_SPI 584`, `GCC_QUPV3_WRAP2_S2_CLK`, `gpio56..59`，空闲/休眠 `gpio57` `output-low`）挂载 `xiaomi,piano-ir-spi`（19.2 MHz）；实机注册 `/sys/class/rc/rc0` + `/dev/lirc0`（`FEATURES=0x302`），38 kHz / 40% 占空比 NEC 帧发送 `IR_TX_OK` 零报错 | `yupei-stage6a-kernel.patch` |
| **手写笔无线充（`sc96231`）** | ✅ **实机通过**（`yupei/stage6` @ `675a24ded`） | `i2c8@880000`（`GIC_SPI 373`, `GCC_QUPV3_WRAP2_S0_CLK`, `gpio0..1`）`@0x38` 挂载 `southchip,sc96231`；`pen_boost` 固定稳压器（`GPIO79`）、`enable=GPIO38`、`lp-enable=GPIO98`、`irq=GPIO29`、6 路笔 Hall（`28/135/167/157/137/168`）、护套 GPIO（`134` 与 `switch-lid` 经 `gpio-shared-proxy` 共享、`46` 归 `sc96231` 独占，移除 `gpio-keys` 冗余 `switch-table` 根治 Linux 7.4 `gpiolib-shared` 多索引查找冲突）；实机通过 I2C 握手读出 **`firmware 0x7`**，注册 `sc96231-pen` 与 `Xiaomi Piano Pen Dock`，与 `gpio-keys` 零冲突 | `yupei-stage6a-kernel.patch` |
| **ADSP SSC 传感器（自动旋屏/光感）** | ✅ **实机通过**（纯 RAM + ARM64 `.deb`） | 复用 8 Pro 固定上游源码与补丁适配 `build-sensors-debs-yupei.py`，产出 `yupei-sensors_0.1+20261225.1_arm64.deb`（含 71 ODM + 6 Vendor 静态配置，**不含私有 `persist` 标定**）与 `yupei-iio-sensor-proxy_3.9+yupei20261225.1_arm64.deb`；实机 `hexagonrpcd` 挂载 `/dev/fastrpc-adsp-secure` + 本机 `persist` 注册表，经 `ssccli` 实测全部 4 颗物理传感器实时出数：**加速度计 `lsm6dso`**（`X=+8.38, Y=-0.09, Z=+5.01 m/s²`，`|g|=9.76 m/s²`，横屏支架下 `+X` 重力经 `ACCEL_MOUNT_MATRIX="0, 1, 0; -1, 0, 0; 0, 0, 1"` 精确映射为 `-Y` 标准 `normal` 方向）、**陀螺仪 `lsm6dso`**（静置底噪 `~0.001..0.005 rad/s`）、**磁力计 `qmc6308`**（`X=+17.47, Y=-7.48, Z=+34.14 μT`，`|B|=39.1 μT`）、**环境光 `stk3bcx`**（`119–143 Lux`）；全程 **0 ADSP crash / 0 FastRPC 错误 / 0 SMMU fault** | `work/stage6-out/sensors/*.deb`、`stage6a-peripherals-sensors-capture.txt` |
| **摄像头（OV13B10 + OV08D10）** | ⏸️ **后置 Stage 6C**（高复杂度） | 后 `OV13B10`+`CN3927V`（`cci1`, `csiphy3`, `MCLK3=GPIO67`, `RST=GPIO184`）；前 `OV08D10`（`cci0`, `csiphy4`, `MCLK4=GPIO68`, `RST=GPIO123`），缺 `camcc-sm8735`/`qcom,sm8735-camss` | 独立后置 Stage 6C |

---

## 三、Stage 6B：Android / Ubuntu 26.04 双系统持久化落盘方案索引

> **⚠️ 主方案变更说明**：Stage 6B 已正式确立 **Skyward 路线 1（零 GPT 修改 + 单 A 槽 3 分区轮换 + `userdata` Pinned Extents / `/skyward/map`）** 为主实施方案，完整工程规格请直接参阅 **[stage6b-skyward-dualboot-spec.md](stage6b-skyward-dualboot-spec.md)**。以下原 8 Pro 式独立 GPT 分区拆分方案保留作为备选回退（Alternative Fallback）。

### 3.1 备选回退方案：独立 GPT 分区拆分改造清单

Pad 8 与 8 Pro 的 LUN4 启动三分区容量完全一致（`boot_a` 96 MiB / `init_boot_a` 8 MiB / `vendor_boot_a` 96 MiB，4096 B 扇区，Boot Image v4），若不采用 Skyward 路线 1 而回退至“单 A 槽轮转 + 独立 GPT 拆分 + Fail-Closed 强校验 + 维护 RAM 镜像”机制，需完成以下 7 处 `yupei` 专属改造：

1. **持久化内核与主板 DTS**：将 `sm8735-xiaomi-yupei.dts` 的 `&ufs_mem_hc` 切为 `status = "okay"`，确认 `CONFIG_SCSI_UFSHCD*`/`CONFIG_PHY_QCOM_QMP_UFS`/`CONFIG_NVMEM_SPMI_SDAM=m`/`CONFIG_NVMEM_REBOOT_MODE=m` 就绪。
2. **DTBO 隔离绑定**：使用 `prepare-boot-dtb-yupei.py` 绑定本机 A 槽 `OS4.0.12.0` `dtbo_a`（145 fixups）。
3. **启动打包工具适配（`build-persistent-boot.py`）**：蓝牙节点改校验 `qcom,wcn7750-bt`（支持小端 `local-bd-address` 注入）；取消 PCIe Wi-Fi 强校验（改为可选）；更新 `yupei.boot=persistent`。
4. **双端切换工具链身份适配**：`yupei-switch.py`（`product=yupei`）、`yupei_bootslot.py`（`qcom,sm8735-ufshc`、`xiaomi,yupei`、`/var/lib/yupei/switch`）、KernelSU 模块（`ro.product.device == yupei`，纯只读挂载 `linux_rootfs`）。
5. **标准化 `.deb` 包组装**：`linux-image-7.4.0-rc2-yupei`、`yupei-local-firmware`（86 固件）、`yupei-mesa`（Mesa 26.2.6）、`yupei-device-support`（切换器/THP/AudioReach+UCM2+PipeWire 4ch/`x11-yupei.conf`/`yupei-status`）、`yupei-sensors` + `yupei-iio-sensor-proxy`。
6. **60 GiB 稀疏根镜像（`build-rootfs-image.py`）**：主机名 `xiaomipad-8`，`PARTLABEL=linux_rootfs` / `linux_data`。
7. **落盘前置铁律（不可跳过）**：
   - Android root 下完成除 `userdata` 外全部分区 + 6 个 LUN 前后 34 块 GPT 的双端 SHA-256 备份，实测确认 `yupei` 本机 LUN0 `userdata` 确切分区条目号；
   - 离线 4096 B 扇区 loop 校验新 GPT；进 `boot-ram-maintenance.img` 先写备份 GPT 回读校验再写主 GPT 回读校验；
   - 刷完 `root.sparse.img` 后先用 `boot-ram-check.img`（不写 A 槽）试启完整持久化 Ubuntu，全部绿灯后再写 A 槽三镜像组。
