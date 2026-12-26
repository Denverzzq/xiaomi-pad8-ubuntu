# 小米平板 8（`yupei` / SM8735P）主线 Linux + Ubuntu 26.04 移植工程规划与进度总览

> **文档状态**：✅ 已同步至 **Stage 6C-1 原生双摄像头实机验收基线**（在 Stage 6B Skyward 双系统持久化落盘全栈基础上，已完成 `camcc-sm8735`/`cambistmclkcc-sm8735` + Titan 975 CAMSS + 前置 OV08D10 / 后置 OV13B10 + CN3927V 对焦马达 + `libcamera 0.7.0` SoftISP / PipeWire 实机点亮与收尾）  
> **目标机型**：小米平板 8（`yupei` / P82，型号 `25097RP43C`，SoC **Qualcomm SM8735P / TunaP**，`msm-id=0x2b6`，`soc_id=694`，`miboard-id=0xa`）  
> **当前代码基线**：`~/yupei-work/linux-yupei` 分支 `yupei/stage6`（commit `3e320ab21`，内核 `Linux 7.4-rc2-yupei+`，含 Stage 6B 持久化 UFS / LPASS 修复、Stage 6C-1 全套摄像头驱动及 WCN7750 冷启动射频校准满速修复）  
> **安全红线**：纯 RAM 验证阶段（Stage 1–6A）全程保持 `sm8735-xiaomi-yupei.dts` 中 `ufs@1d84000` 为 `disabled`；Stage 6B 持久化双系统通过独立 `sm8735-xiaomi-yupei-persistent.dts` 启用 UFS，在完成全 6 LUN GPT + 21 分区双端 SHA-256 离线备份后，仅通过 Skyward 刷入 `recovery_a` 并对单 A 槽 3 分区（`boot_a`/`init_boot_a`/`vendor_boot_a`）执行原子轮换，**全程零改写 GPT、`_b` 槽、`dtbo`、`vbmeta`、`super` 与 `persist`**。

### 工程文档导航目录

| 文档 | 覆盖范围与定位 | 当前状态 |
|---|---|---|
| [yupei-hardware-baseline.md](yupei-hardware-baseline.md) | 硬件基线总表、Pad 8 vs 8 Pro 差异对照、MMIO 地址速查、保留内存与 UFS 分区契约 | ✅ 已核验同步 |
| [stage1-bringup-spec.md](stage1-bringup-spec.md) | Stage 1 最小主线内核点亮（GCC/TCSRCC/TLMM/RPMh/USB2 NCM/`simpledrm`）与首启验收 | ✅ 已实机验收 |
| [stage2-3a-peripherals-display-spec.md](stage2-3a-peripherals-display-spec.md) | Stage 2a/2b 外设、UFS 只读诊断、纯 RAM Ubuntu 26.04 桌面（SVE 排障）+ Stage 3a 原生双 DSI 144 Hz 显示 | ✅ 已实机验收 |
| [stage3b-adsp-power-sensors-spec.md](stage3b-adsp-power-sensors-spec.md) | Stage 3b ADSP、PMIC GLINK/UCSI、4nm QMP v6 USB3/DP PHY、`xiaomi_qbg` 单电芯遥测与 FastRPC | ✅ 内核已验收 |
| [stage4-gpu-video-spec.md](stage4-gpu-video-spec.md) | Stage 4a Adreno 825 GPU / GMU 修复 / Iris VPU 3.3 + Stage 4b Mesa 26.2.6 与 144 Hz 硬件桌面 | ✅ 已实机验收 |
| [stage5-connectivity-audio-power-spec.md](stage5-connectivity-audio-power-spec.md) | Stage 5a 蓝牙与 WPSS/Wi-Fi、5b AudioReach/DMIC/4× SIA9187、5c `bq25960` 45W 快充与 `s2idle` | ✅ 5a/5b/5c 已实机验收 |
| [stage5a+6-wifi-peripherals-dualboot-spec.md](stage5a+6-wifi-peripherals-dualboot-spec.md) | Stage 5a+ 集成式 WCN7750 `ath12k` Hybrid-AHB Wi-Fi + Stage 6A 红外/笔充/SSC 传感器/Wi-Fi+BT 共存实机验收 + Stage 6B 备选 GPT 拆分方案 | ✅ 5a+ 与 6A 已实机验收 |
| [stage6b-skyward-dualboot-spec.md](stage6b-skyward-dualboot-spec.md) | **Stage 6B 主方案**：Skyward 路线 1（不动 GPT + 单 A 槽 3 分区轮换 + `userdata` Pinned Extents / `/skyward/map`）完整工程规格与实机排障 | ✅ 6B-1~6B-4 全部实机验收 |
| [stage6c-camera-spec.md](stage6c-camera-spec.md) | **Stage 6C-1 原生双摄像头**：`camcc`/`cambistmclkcc` + Titan 975 CAMSS + OV08D10/OV13B10（`0x10`）/CN3927V + `libcamera` SoftISP / PipeWire | ✅ 6C-1 已实机验收 |

---

### 当前工程进度总览

| 阶段 | 状态 | 分支 / Commit | 实机验收摘要与文档 |
|---|---|---|---|
| **Stage 0** | ✅ 已完成 | — | WSL2 交叉编译工具链、原厂 `TunaP` DTB / `OS4.0.12.0` DTBO 解包与 Gunyah 隔离脚本 `work/tools/prepare-boot-dtb-yupei.py` 就绪 |
| **Stage 1** | ✅ 已实机验收 | `yupei/stage1` (`2e1606a92`) | 纯 RAM 点亮 Linux 7.4-rc2：GCC/TCSRCC/TLMM/RPMh/USB2 NCM/`simpledrm` + `ramoops` 通路跑通（[stage1-bringup-spec.md](stage1-bringup-spec.md)） |
| **Stage 2a** | ✅ 已实机验收 | `yupei/stage2` (`7b9863977`) | `icc-sm8735`、`pmxr2230`、SMMU/ITS、海力士 UFS 4.0 MCQ（专用 DTS 只读探盘通过）、QUPv3 Wrapper 1、双 KTZ8866 背光、NT36532E 触控、WN8030 键盘、物理按键/霍尔开关（[stage2-3a-peripherals-display-spec.md](stage2-3a-peripherals-display-spec.md)） |
| **Stage 2b** | ✅ 已实机验收 | 同 `yupei/stage2` + RAM Overlay | 纯 RAM 验证 NT36532E THP 固件与 WN8030 HID 键盘/触控板，并首次以纯 RAM HTTP 拉起 Ubuntu 26.04 GNOME 桌面；定位并绕过 SM8735P 无 SVE/SVE2 引发的 LLVM `SIGILL`（`libyupei-llvm-generic.so`）（[stage2-3a-peripherals-display-spec.md](stage2-3a-peripherals-display-spec.md)） |
| **Stage 3a** | ✅ 已实机验收 | `yupei/stage3` (`e11cd4705`) | `dispcc-sm8735` + DPU 12.3（`0xc0030000`）+ 4nm 双 DSI PHY v5.2（修复 `restore_slave_pll` 镜像从 PLL 与 `CMN_CTRL_5=0x07`）+ CSOT 3200×2136 @ 90/120/144 Hz 原生显示（[stage2-3a-peripherals-display-spec.md](stage2-3a-peripherals-display-spec.md)） |
| **Stage 3b** | ✅ 内核已验收 | `yupei/stage3` (`4f14e7b2a`) | ADSP + `qcom_pd_mapper` + `pmic_glink`/UCSI/正反插（`GPIO122`）+ `fsa4480` + 4nm QMP v6 USB3/DP PHY + `xiaomi_qbg` 单电芯双 Owner（`0x8009`+`0x800a`）电量/USB 遥测 + FastRPC `/dev/fastrpc-adsp-secure`（[stage3b-adsp-power-sensors-spec.md](stage3b-adsp-power-sensors-spec.md)） |
| **Stage 4a** | ✅ 内核已验收 | `yupei/stage4` (`b8d26f2d1`) | Adreno 825 GPU（`gpucc-sm8735` + `gxclkctl` + `a8xx_catalog` + 根治空 `gmxc.lvl`/GMU 投票表等 3 处缺陷，3 轮休眠唤醒 + `CP_NOP` + 11 档 DVFS 零报错）与 Iris VPU 3.3 2-pipe 硬编解码（`videocc-sm8735` + `/dev/video0..1`）（[stage4-gpu-video-spec.md](stage4-gpu-video-spec.md)） |
| **Stage 4b** | ✅ 已实机验收 | 同 `yupei/stage4` + Mesa 26.2.6 | 无 LLVM 交叉构建 Mesa 26.2.6 + `yupei-adreno825.patch`；实机通过 GLES 3.2（`egl-smoke` + 4000 上下文压测）、Vulkan 1.4.354 Turnip（`vk-smoke`）、144 Hz 原生 GNOME Wayland 硬件合成（零 `libLLVM`）、GStreamer 6 路 V4L2 硬编解码枚举；定位并修复 `/tmp/.X11-unix` 属主坑（[stage4-gpu-video-spec.md](stage4-gpu-video-spec.md)） |
| **Stage 5a** | ✅ 已实机验收 | `yupei/stage5` (`cc596a6a8`) | 共享 `gpi_dma2`/`qupv3_2` 底座 + `pm8550vs@6` + `QCA_WCN7750`（`ornbtfw10.mbn` + `ornnv10.bin` 3 Mbps 零报错，BT 6.0 / `0x8441`，3 秒 BLE 扫描收 297 广播 / 42 设备）+ `remoteproc_wpss` `running`（122 ms 零 crash，QRTR 枚举 `WLFW 0x45` 且 `IND_REGISTER` 成功）（[stage5-connectivity-audio-power-spec.md](stage5-connectivity-audio-power-spec.md)） |
| **Stage 5b** | ✅ 已实机验收 | `yupei/stage5` (`79250f6be`) | ADSP AudioReach（`q6apm`/`q6prm`/`lpass_tlmm`/`lpass_vamacro`）+ 3 对 LPI DMIC（AP `gpio152` 使能）实录通过 + 离线解包 `sipa.bin`/`Mi_acdb_cal.acdb` + 硅片标定 `snd-soc-sia91xx.c` 四重硬保护（`0x14=0x2bc8` / `0x19=0x2448` / `0x1b` `0.0625 dB/步` 默认 `-14.75 dB` 硬顶 `-12.75 dB`）+ `PRIMARY_TDM_RX_0` 4 声道低电平声学闭环（SNR `+59.6 dB`、4 路独立隔离 `+29.5..+50.9 dB`、0 故障中断、5 轮全双工零 XRUN）（[stage5-connectivity-audio-power-spec.md](stage5-connectivity-audio-power-spec.md)） |
| **Stage 5c** | ✅ 已实机验收 | `yupei/stage5` (`e84c7cb36`) | PSCI OSI 层次电源域（`cpu_pd0..7` + `cluster_pd` + `apps_rsc`）+ `/dev/rtc0` + `pmic_pwrkey`/`pmic_resin`/`SW_LID`（`EV_ACT_DEASSERTED`）+ `panel` follower + `xiaomi_qbg.c` 白名单控制面（默认 100% / 可选 80% / `inhibit-charge` / 9V PD & PPS 协同）+ TI `bq25960@65`（`DEV_INFO=0x00`，全保护寄存器 100% 匹配原厂 DTBO、单电池零污染、硬件看门狗 + `GPIO190` 急停 + PM `.prepare()` 停泵）+ 含/去 `clk_ignore_unused pd_ignore_unused` 均 2/2 轮 `s2idle` 零告警闭环；同步固化 `prepare-ubuntu-yupei` `/tmp/.X11-unix` 权限（[stage5-connectivity-audio-power-spec.md](stage5-connectivity-audio-power-spec.md)） |
| **Stage 5a+** | ✅ 已实机验收 | `yupei/stage6` (`3e320ab21`) | 集成式 WCN7750 `ath12k` Hybrid-AHB 驱动 + `wifi@17110040` DTS（`RPMH_RF_CLK1` + `wcn_sw_ctrl` + `GICD_SETSPI_NSR` `ep_base_data=800` + 512 KiB 窗口 + QMI `DEVICE_INFO`/`QDSS`/`FW_INIT_DONE` + 冷启动射频校准 `0x003e` → `0x0021` + 射频供电轨复位 + `iw reg set` 国家码下发）；实测 5 GHz 发射功率从 `8 dBm` 升至 `21 dBm`、网关 0% 丢包（`5.7 ms`）、`HE-MCS 8–11 (2x2)` 实测下载 `25.1 MB/s (~201 Mbps)`，0 WPSS crash / 0 SMMU fault（[stage5a+6-wifi-peripherals-dualboot-spec.md](stage5a+6-wifi-peripherals-dualboot-spec.md)） |
| **Stage 6A** | ✅ 已实机验收 | `yupei/stage6` (`c82e4371b`) | 红外发射（`spi10@888000` `ir-spi`，`/dev/lirc0` 38 kHz NEC 发送 OK）+ 手写笔无线充（`i2c8@880000` `sc96231@38` `firmware 0x7`，与 `gpio-keys` 共享 `GPIO134` 零冲突）+ WCN7750 Wi-Fi+BT 并发共存（`gpio80` `wcn_sw_ctrl` HOG 修复，`hci0` + `wlan0` 同启零错误）+ ADSP SSC 传感器 ARM64 `.deb`（`yupei-sensors` + `yupei-iio-sensor-proxy`）及纯 RAM 实测 4 传感器实时出数（`lsm6dso` 加速度/陀螺仪 + `qmc6308` 磁力计 + `stk3bcx` 光感，核准 `ACCEL_MOUNT_MATRIX`，0 ADSP crash / 0 SMMU fault）（[stage5a+6-wifi-peripherals-dualboot-spec.md](stage5a+6-wifi-peripherals-dualboot-spec.md)） |
| **Stage 6B** | ✅ 已实机验收 | `yupei/stage6` (`39a38344e`) | **Skyward 路线 1 双系统持久化落盘**：全 6 LUN GPT + 21 分区离线备份 + `recovery_a` 刷入 Skyward（3 分区轮换 + AVB footer 保留）+ 100 GiB Ubuntu 26.04 原生冷启 + 模块化内核 + 根治 SM8735P LPASS 下电 ADSP watchdog（`CLK_IS_CRITICAL`，冷启与 `s2idle` 唤醒后声卡/扬声器/麦克风全在线）+ 关机提速/电源键休眠/GDM 防亮度自跳/固定 MAC 固化（[stage6b-skyward-dualboot-spec.md](stage6b-skyward-dualboot-spec.md)） |
| **Stage 6C-1** | ✅ 已实机验收 | `yupei/stage6` (`b24a962f1`) | **原生双摄像头**：`camcc-sm8735` + `cambistmclkcc-sm8735` + Titan 975 CAMSS + CCI 上拉修复 + 前置 OV08D10（`0x10`）/ 后置 OV13B10（`0x10`）+ CN3927V 对焦马达；双摄 MIPI RAW10 抓图 0 SMMU fault，`libcamera 0.7.0` SoftISP + `system_heap` + PipeWire / GNOME Snapshot 实机可用（[stage6c-camera-spec.md](stage6c-camera-spec.md)） |
| **Stage 6C-2** | ⏸️ 待推进 | — | GunyahVM / Waydroid 进阶生态 |

---

## 一、上游主线支持现状与核心风险评估（Stage 4b 验收后实况）

| 模块 | 上游 Linux 7.4-rc2 / Mesa 实况 | 当前状态与风险评估 |
|---|---|---|
| **SM8735P SoC 基础层**（`gcc`/`tcsrcc`/`pinctrl`/`rpmh`/`icc`/`pmxr2230`/UFS） | 上游尚未合入；基于 `LineageOS/android_kernel_qcom_sm8750` `tuna` GPL 源按主线风格独立移植 | ✅ **已攻克（Stage 1–2a 实机通过）** |
| **原生双 DSI DSC 显示（4nm PHY v5.2 + DPU 12.3 + CSOT 144 Hz）** | 主线 `dsi_phy_7nm.c` 漏放 4nm v5.2 从 PLL 镜像与 `CMN_CTRL_5=0x07`；已合入修复与 `dispcc-sm8735` / `dpu_12_3_sm8735.h` | ✅ **已攻克（Stage 3a / 4b 144 Hz 实机通过）** |
| **触控 + 手写笔（NT36532E）& 磁吸键盘（WN8030）& 双 KTZ8866 背光** | 复用 8 Pro 驱动框架，换用 `yupei` 固件、引脚与本机标定 | ✅ **已攻克（Stage 2a–4b 实机通过）** |
| **ADSP + USB-C（4nm QMP v6 + `GPIO122` + `fsa4480`）+ 单电芯电池遥测** | `yupei` ADSP 不响应通用 `qcom_battmgr`；已落位独立只读驱动 `xiaomi_qbg.c`（双 Owner `0x8009`+`0x800a`）与 `sm8650_usb3dpphy_cfg` | ✅ **内核已攻克（Stage 3b 实机通过）**；SSC 传感器用户态待 Stage 6 打包 |
| **Adreno 825 GPU & Iris VPU 3.3 硬编解码** | 7.4-rc2 缺 `0x44030000` 目录项且 `a6xx_gmu.c` 未判空 `gmxc.lvl`；Mesa 26.2.6 未收录 A825；已补全内核 3 处 GMU 修复、Iris 2-pipe 支持及 Mesa `yupei-adreno825.patch` | ✅ **已攻克（Stage 4a/4b 实机零报错通过）** |
| **蓝牙（WCN7750-BT / `ornbtfw10`）** | 7.4-rc2 原生无 `QCA_WCN7750`；已在 `btqca`/`hci_qca` 补齐 `QCA_WCN7750`（`ornbtfw10.mbn` + `ornnv10.bin`）与 `qupv3_2`/`uart14`/`pm8550vs@6` DTS | ✅ **已攻克（Stage 5a 实机通过：BT 6.0 / 3 秒扫 42 BLE 设备）** |
| **Wi-Fi（集成式 WCN7750 + WPSS + Hybrid-AHB）** | 上游 `ath12k` 原生无移动端 Hybrid-AHB 支持；已独立实现 `ATH12K_HW_WCN7750_HW10` 传输层、QMI `DEVICE_INFO`/QDSS 下发与主线 `ddr_range` `ei_array` 修复 | ✅ **已攻克（Stage 5a+ 实机通过：`phy0`/`wlan0` 注册 + 实测扫描 13 AP，0 WPSS crash / 0 SMMU fault）** |
| **音频（ADSP AudioReach + DMIC + 4 × SIA9187 功放）** | 无外置 Codec；DMIC 需 AP `gpio152` 使能；已新增带四重防烧喇叭硬保护的 `snd-soc-sia91xx.c`、`sc8280xp.c`（`xiaomi,yupei-sndcard`、`PRIMARY_TDM_RX_0`）与 `Xiaomi-Pad-8.m4` / UCM2 | ✅ **已攻克（Stage 5b 实机通过：3 对 DMIC + 4 声道闭环 SNR `+59.6 dB` / 0 故障中断）** |
| **TI `bq25960` 45W 快充与 `s2idle` 深度休眠** | 已补齐 `cluster_pd`/`apps_rsc`、`pmk8550_rtc`、唤醒源、`xiaomi_qbg.c` 白名单控制面（默认 100%/可选 80% + 9V PD/PPS 协同）及修补 `bq25980_charger.c` 全部缺陷（实机 `0x65` `DEV_INFO=0x00`，`0x3f` NACK 未挂载） | ✅ **已攻克（Stage 5c 实机通过：全栈 2 轮 `s2idle` 零告警、含/去 `clk_ignore_unused` 均稳定）**；待人工配合复核拔线深度掉电与 45W PPS 实充功率 |
| **摄像头（OV13B10 + CN3927V / OV08D10）与红外/笔充** | 已完成 `camcc-sm8735`、`cambistmclkcc-sm8735`、Titan 975 CAMSS（`qcom,sm8735-camss`）及双摄 `0x10` 实机调通，接入 `libcamera 0.7.0` SoftISP + PipeWire | ✅ **已攻克（Stage 6A + 6C-1 实机通过）** |

---

## 二、主机开发环境与目录规划

沿用 8 Pro 项目的解耦实践：内核与 Mesa 交叉编译均在 **WSL2 Ubuntu（ext4 文件系统 `~/yupei-work/`）** 完成，工程文档、离线工具与各阶段验收产物（补丁、日志、RAM 镜像）归档至 Windows 工作区 `<REPO_ROOT>/`：

- `docs/`：全阶段工程基线、技术规格与排障记录（**严格脱敏，零隐私信息**）。
- `patches/` 与 `tools/`：各阶段可复现补丁（`yupei-stage*.patch`、`yupei-adreno825.patch`）、交叉构建脚本与实机验收日志。
- `<WORKDIR>/firmware/`（**严格不入库**）：从本机与原厂包只读提取的 ADSP/GPU/VPU/触控/键盘/蓝牙/WPSS/传感器私有固件与本机标定文件。
- `~/yupei-work/linux-yupei`：基于 `yzddmr6/linux-sm8750`（Linux `7.4-rc2`，commit `e87020348`）按阶段维护的清洁提交树（`yupei/stage1` → `yupei/stage2` → `yupei/stage3` → `yupei/stage4` → `yupei/stage5`）。

---

## 三、分阶段移植路线图与已落地架构（Stage 0 → Stage 6）

### Stage 0：离线工程准备与 DTBO 隔离验证（✅ 已完成）
- 配齐 WSL2 ARM64 交叉编译链、`dtc`、`python3-libfdt`、AOSP `mkbootimg`、`ufdt_apply_overlay` 与 BusyBox ARM64 静态二进制。
- 从原厂 `vendor_boot.img` 解出 `TunaP`（`0x2b6`）Base DTB，从 `OS4.0.12.0` 与历史 `20261030` 分别解出 DTBO 并建立对照清单。
- 落地 [tools/prepare-boot-dtb-yupei.py](../tools/prepare-boot-dtb-yupei.py)，完成离线 DTBO 隔离与 `arch_timer` 导出校验。

### Stage 1：首次点亮主线 Linux（✅ 已实机验收，`yupei/stage1` @ `2e1606a92`）
- 新增 `gcc-sm8735.c`、`tcsrcc-sm8735.c`、`pinctrl-sm8735.c`、`clk-rpmh` / `rpmhpd` 适配及最小版 `sm8735.dtsi` / `sm8735-xiaomi-yupei.dts`。
- 以 `fastboot boot` 纯 RAM 启动 `boot-yupei-ram-os4.0.12.0.img`，锁定实机 A 槽匹配 `OS4.0.12.0`（145 fixups）DTBO，成功通过 USB 2.0 NCM `telnet 192.168.88.2 2323` 获取 root shell，`simpledrmdrmfb`（3200×2136）与 `ramoops@a3500000` 均正常。详见 [stage1-bringup-spec.md](stage1-bringup-spec.md)。

### Stage 2（2a + 2b）：核心外设、UFS 只读探盘与纯 RAM Ubuntu 26.04 首启（✅ 已实机验收，`yupei/stage2` @ `7b9863977`）
> **策略演进说明**：为坚持“功能成熟前零触碰 UFS”的安全原则，Stage 2 改为**全程纯 RAM 推进**，将持久化分区拆分与 A 槽刷写推迟至 Stage 6。
- **Stage 2a（内核外设与只读探盘）**：新增 `icc-sm8735.c`、`pmxr2230` RPMh 稳压器、`apps_smmu` / GIC ITS、`qupv3_1`（双 KTZ8866 背光、NT36532E SPI 触控、WN8030 I2C 键盘）与 `gpio-keys`；通过独立诊断 DTS `sm8735-xiaomi-yupei-ufs-ro-diag.dts` 只读验通海力士 UFS 4.0 MCQ（`HN8T171EJKX151`），主板级 DTS 继续保持 UFS 禁用。
- **Stage 2b（外设固件与纯 RAM GNOME 桌面）**：实机验证 `novatek_nt36532_yupei_fw_csot.bin` + `yupei-thp-finger` 首帧 158 ms 与 WN8030 键盘/触控板（`15D9:00A3`）；经 USB NCM HTTP 纯 RAM 挂载 Ubuntu 26.04 LTS SquashFS 首进 GNOME 桌面；**攻克关键坑点**：SM8735P（`MIDR 0x410fd811`）在 Gunyah 下无 `sve`/`sve2` 导致 `llvmpipe` 触发 `SIGILL`，通过 `LD_PRELOAD` `libyupei-llvm-generic.so` 稳定绕过。详见 [stage2-3a-peripherals-display-spec.md](stage2-3a-peripherals-display-spec.md)。

### Stage 3（3a + 3b）：原生 144 Hz 双 DSI 显示、ADSP、USB-C 与单电芯电池遥测（✅ 内核已实机验收，`yupei/stage3` @ `4f14e7b2a`）
- **Stage 3a（`e11cd4705`）**：移植 `dispcc-sm8735.c`、DPU 12.3（`dpu_12_3_sm8735.h`）、`ubwc_config.c` 与 4nm DSI PHY v5.2（`dsi_phy_4nm_8735_cfgs`）；根治双 DSI 黑屏缺陷——在 `dsi_phy_7nm.c` 中放开 `restore_slave_pll` 条件使 4nm v5.2 执行从 PHY PLL 镜像与 `CMN_CTRL_5=0x07`；在 `panel-novatek-nt36532.c` 新增 `xiaomi,yupei-nt36532`（CSOT `rate_b2_first=true`），实机点亮 3200×2136 @ 90/120/144 Hz 原生 `msm-kmsdrmfb`。详见 [stage2-3a-peripherals-display-spec.md](stage2-3a-peripherals-display-spec.md)。
- **Stage 3b（`4f14e7b2a`）**：跑通 `remoteproc_adsp`（`0x3000000`）、`ipcc@406000`、`qcom_pd_mapper`（实例 74）、`fsa4480@42`、**4nm QMP v6** USB3/DP PHY（`sm8650_usb3dpphy_cfg`，`0x3000`）与 `TLMM GPIO122` Type-C 正反插检测；实机证实 ADSP 不响应通用 `qcom_battmgr`，独立实现只读驱动 `xiaomi_qbg.c`（双 Owner `0x8009` QBG + `0x800a` MCA USB）完整接管单电芯 `P82_9200mah_45w` 与 USB 电源遥测；打通 FastRPC `/dev/fastrpc-adsp-secure` 及 6 路 SMMU `compute-cb@3..8`（0 Fault）。详见 [stage3b-adsp-power-sensors-spec.md](stage3b-adsp-power-sensors-spec.md)。

### Stage 4（4a + 4b）：Adreno 825 GPU 硬件加速、Iris VPU 3.3 与 144 Hz 硬件桌面（✅ 已实机验收，`yupei/stage4` @ `b8d26f2d1`）
- **Stage 4a（内核侧 `b8d26f2d1`）**：新增 `gpucc-sm8735.c`、`gxclkctl` 匹配、`videocc-sm8735.c`、Adreno 825（`0x44030000`，2 Slices / 4 CCU / `2432 KiB` GMEM / 11 档 `264–1150 MHz`）与 Iris VPU 3.3（2-pipe `vpu30_2v.mbn`）；**根治 SM8735P 二次唤醒超时死锁**——诊断出 `cmd-db` 中 `gmxc.lvl` 为 16 项全零占位表导致 `gx_arc_votes` 静默全零，在 `a6xx_gmu.c` 合入 3 处修复（判空回退 `mx.lvl`、检查 `pwrlevels_probe` 返回值、修正 `dep_votes` 高 18 位掩码 `0x3ffffU << 14`），实机通过 3 轮冷启/休眠/唤醒 + `CP_NOP` + DVFS 与 `/dev/video0..1` `STREAMON OK`。
- **Stage 4b（用户态 Mesa 26.2.6）**：以 `-Dllvm=disabled` 交叉构建 Mesa 26.2.6 并合入回移补丁 `yupei-adreno825.patch`（含 `QCTDD10982019` 与 `a8xx_vpc_cache_med`），实机纯 RAM 验收通过 OpenGL ES 3.2（`egl-smoke` + 4000 上下文压测）、Vulkan 1.4.354 Turnip（`vk-smoke`）、144 Hz 原生 GNOME Wayland 硬件合成（零 `libLLVM` 映射）及 GStreamer 6 路 V4L2 硬编解码枚举；同步定位并固化 Ubuntu 26.04 首次向导 `/tmp/.X11-unix` 属主坑（`root:root 1777`）。详见 [stage4-gpu-video-spec.md](stage4-gpu-video-spec.md)。

### Stage 5：三大硬件差异专项攻关（✅ Stage 5a / 5a+ / 5b / 5c 全部实机验收通过）
详细寄存器、引脚、保护阈值、实机验收记录与分步方案见 [stage5-connectivity-audio-power-spec.md](stage5-connectivity-audio-power-spec.md)：
1. **Stage 5a（✅ 已实机验收，`yupei/stage5` @ `cc596a6a8`）**：落位共享 `gpi_dma2`/`qupv3_2` 底座、`pm8550vs@6` 及 5 路物理供电轨，补齐 `btqca`/`hci_qca` `QCA_WCN7750`（`ornbtfw10.mbn` + `ornnv10.bin`）并实机通过 BT 6.0 / 3 秒 BLE 扫描（297 广播 / 42 设备）；同步拉起 `remoteproc_wpss`（`running` 零 crash）并经 QRTR 枚举 `WLFW (0x45)` 完成 QMI `IND_REGISTER` 探活。
2. **Stage 5b（✅ 已实机验收，`yupei/stage5` @ `79250f6be`）**：打通 ADSP AudioReach（`q6apm`/`q6prm`/`lpass_tlmm`/`lpass_vamacro`）与 3 对 LPI DMIC（AP `tlmm gpio152` 使能）纯录音；离线解包 `sipa.bin` / `Mi_acdb_cal.acdb` 并结合硅片标定精确锁定 4 通道 TDM 槽位（`0x15`）、Receiver `-6 dB` 模式（`0x14`）、Boost 封顶（`0x18`/`0x19`/`0x1c`）与 `0.0625 dB/步` 硬件数字音量（`0x1b`）；合入带四重防烧喇叭保护的 `snd-soc-sia91xx.c`、`xiaomi,yupei-sndcard` 与 `Xiaomi-Pad-8-tplg.bin` / UCM2 / PipeWire 配置，实机通过 4 声道及单声道低电平闭环声学验证与 5 轮全双工稳定性测试（0 故障中断、0 XRUN）。
3. **Stage 5c（✅ 已实机验收，`yupei/stage5` @ `e84c7cb36`）**：补齐 PSCI OSI 层次电源域（`cpu_pd0..7` + `cluster_pd` + `apps_rsc`）、`/dev/rtc0` 与全套唤醒源（`pmic_pwrkey`/`pmic_resin`/霍尔 `GPIO134` `EV_ACT_DEASSERTED`/`panel` follower）；在 `xiaomi_qbg.c` 实现严格白名单写接口（默认 100% 充满 / 可选 80% 电池保护 / `inhibit-charge` / 9V PD & PPS 协同，绝不关 JEITA）；修补 `bq25980_charger.c` 全部缺陷并在 `i2c11` 仅挂载 `bq25960@65`（实机 `DEV_INFO=0x00`、`0x3f` NACK、全保护寄存器 100% 吻合 Pad 8 DTBO、单一电池零污染、PM `.prepare()` 根治休眠竞态），含/去 `clk_ignore_unused pd_ignore_unused` 均 2/2 轮 `s2idle` 零告警闭环，同步固化 `prepare-ubuntu-yupei` `/tmp/.X11-unix` 权限。
4. **Stage 5a+（✅ 已实机验收，`yupei/stage5-wifi` @ `cb90805f7`）**：新增 `wifi@17110040` DTS（`05c2b8adf`）与 `ath12k` 集成式 WCN7750 Hybrid-AHB 驱动（`cb90805f7`，8 文件 +898/-29 行），攻克 `qdss_trace_config_perf_v1.cfg`（`0x0044`）触发 `FW_INIT_DONE_IND`、`HOST_CAP` `ddr_range` `ei_array` 缺陷、`GICD_SETSPI_NSR` `ep_base_data=800` 与 512 KiB 窗口映射，纯 RAM 全通过 Level 1–3（`phy0`/`wlan0` 注册 + 实测扫描 13 AP，0 WPSS crash / 0 SMMU fault）。详见 [stage5a+6-wifi-peripherals-dualboot-spec.md](stage5a+6-wifi-peripherals-dualboot-spec.md)。

### Stage 6：双系统持久化落盘与进阶生态完善（6A / 6B / 6C-1 已实机验收，6C-2 待推进）
- **Stage 6A（✅ 已实机验收，`yupei/stage6` @ `c82e4371b`）**：完成红外发射（`ir-spi@888000`）、手写笔无线充（`sc96231@880000`）、WCN7750 Wi-Fi+BT 并发共存及 ADSP SSC 传感器（`yupei-sensors` + `yupei-iio-sensor-proxy`）纯 RAM 实机验收（详见 [stage5a+6-wifi-peripherals-dualboot-spec.md](stage5a+6-wifi-peripherals-dualboot-spec.md)）。
- **Stage 6B（✅ 已实机验收，`yupei/stage6` @ `39a38344e`）**：完成全量 6 LUN GPT + 21 分区双端 SHA-256 备份，采用 **Skyward 路线 1（零 GPT 修改 + 单 A 槽 3 分区轮换 + `userdata` Pinned Extents / `/skyward/map`）** 落盘 100 GiB Ubuntu 26.04 ARM64 桌面；攻克 SM8735P Boot Image v4 AVB 校验、模块化固件加载与 LPASS 下电 ADSP watchdog（`CLK_IS_CRITICAL`），实现冷启与 `s2idle` 休眠唤醒全栈稳定运行（详见 [stage6b-skyward-dualboot-spec.md](stage6b-skyward-dualboot-spec.md)）。
- **Stage 6C-1（✅ 已实机验收，`yupei/stage6` @ `b24a962f1`）**：完成 `camcc-sm8735`、`cambistmclkcc-sm8735`、`qcom,sm8735-camss`（Titan 975）与前后双摄（OV08D10 / OV13B10 真实地址 `0x10` + CN3927V 对焦马达）移植，通过内建 `CONFIG_DMABUF_HEAPS_SYSTEM=y` + `libcamera 0.7.0` SoftISP + PipeWire 在 GNOME Snapshot 实机可用（详见 [stage6c-camera-spec.md](stage6c-camera-spec.md)）。
- **Stage 6C-2（⏸️ 待推进）**：GunyahVM / Waydroid 等进阶应用生态。

---

## 四、当前已验证基线、核心工程经验沉淀与下一阶段入口

### 4.1 关键工程经验沉淀（防踩坑速查）
1. **绝不套用 8 Pro（`piano` / SM8750P）参数**：SM8735P 在 4nm 工艺 IP 上与 SM8650 更接近——DSI PHY 为 4nm v5.2、USB3/DP PHY 为 4nm QMP v6（`0x3000`）、GPU/VPU 时钟为 `LUCID_OLE`、VPU 为 2-pipe 3.3、ADSP 基址为 `0x3000000`、IPCC 为 `0x406000`、`adreno_smmu` 中断普遍偏移 `-1`，任何外设接入都必须以 `tunap-base-0x2b6.dts` 与 `yupei-dtbo-os4.0.12.0.dts` 为唯一硬件真值源。
2. **SM8735P `cmd-db` 占位表陷阱**：AOP `cmd-db` 中的 `gmxc.lvl` 是 16 项全零占位，代码必须校验非零 ARC 长度而非仅判存在，避免产生静默全零电压投票。
3. **ARMv9.2 无 SVE/SVE2 陷阱**：SM8735P 在 Gunyah 下屏蔽了 SVE/SVE2，任何带 LLVM JIT 的用户态组件（如旧版 `llvmpipe`）可能按 `MIDR 0x410fd811` 误生成 SVE 指令而 `SIGILL`；本机 Mesa 26.2.6 已以 `-Dllvm=disabled` 构建彻底解耦，后续引入其他 JIT 运行时仍需留意。
4. **纯 RAM 与持久化镜像的 `/tmp/.X11-unix` 属主坑**：所有 Ubuntu 26.04 根镜像与 RAM Overlay 必须通过 `/etc/tmpfiles.d/x11-yupei.conf` 预确保 `/tmp/.X11-unix` 为 `1777 root:root`，否则 `gnome-initial-setup`（UID `60578`）交接给新建用户时会因 XWayland 权限校验失败而退回空白向导会话。
5. **纯 RAM 零写入纪律**：在 Stage 5 全部完成前，主板级 DTS `sm8735-xiaomi-yupei.dts` 始终保持 `&ufs_mem_hc` / `&ufs_mem_phy` 禁用，每次实机测试均确认 `UFS_DISABLED_CONFIRMED`。

### 4.2 当前里程碑与后续入口
- **Stage 6C-1 原生双摄像头规格与排障实录**：**[stage6c-camera-spec.md](stage6c-camera-spec.md)**（✅ 已实机验收通过）。
- **Stage 6B 落盘规格与排障实录**：**[stage6b-skyward-dualboot-spec.md](stage6b-skyward-dualboot-spec.md)**（✅ 6B-1~6B-4 全部实机验收通过）。
- **Stage 5a+ / 6A 验收与 6B 备选 GPT 方案**：**[stage5a+6-wifi-peripherals-dualboot-spec.md](stage5a+6-wifi-peripherals-dualboot-spec.md)**。
- 实施进度：Stage 1–5 + Stage 5a+ Wi-Fi + Stage 6A + Stage 6B 双系统持久化落盘 + **Stage 6C-1 原生双摄像头**已全部实机验收通过；下一阶段按需推进 **Stage 6C-2（Waydroid / GunyahVM 生态完善与日常体验打磨）**。
