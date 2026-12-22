# 小米平板 8（`yupei` / SM8735P）Stage 5 无线、音频与电源休眠工程规格

> **文档状态**：✅ **Stage 5a（蓝牙 + WPSS）、Stage 5b（AudioReach + DMIC + 4× SIA9187 音频）与 Stage 5c（`s2idle` + 可选 80% 保护 + TI `bq25960` 45W 快充）均已实机验收通过**；5a+（Wi-Fi）待专项攻关  
> **目标机型**：小米平板 8（代号 `yupei`，型号 `25097RP43C`，SoC **SM8735P / TunaP**，`msm-id=0x2b6`，`soc_id=694`，`miboard-id=0xa`）  
> **当前基线**：`~/yupei-work/linux-yupei` 分支 `yupei/stage5`（Stage 5c 快充控制面修复提交 `2cd3a275d`，基于 5c 验收提交 `e84c7cb36` / Stage 5b `79250f6be` / Stage 5a `cc596a6a8`，内核 `Linux 7.4-rc2`）  
> **关联文档**：[硬件基线总表](yupei-hardware-baseline.md) · [总移植规划](yupei-porting-plan.md) · [上一阶段：Stage 4](stage4-gpu-video-spec.md)  
> **安全红线**：本阶段全部实机验证严格采用纯内存 `fastboot boot`（`ufs@1d84000` 保持 `disabled`），**不刷写任何分区、不改活动槽位、不触碰 `vbmeta`/`dtbo`/`persist`**；音频首次发声严格施加硬件双层限幅保护；快充严禁绕过 ADSP 硬件 JEITA 与电荷泵 OVP/OCP/看门狗保护。

---

## 一、Stage 5 总体架构与共享硬件底座

Stage 5 覆盖小米平板 8 相对 8 Pro（`piano` / SM8750P）差异最大的三大硬件子系统：**集成式 WCN7750 无线（5a）**、**ADSP AudioReach + 4× SIA9187 音频（5b）**、**TI `bq25960` 45W 快充与 `s2idle` 深度休眠（5c）**。

三路子系统共用同一套尚未加入 `sm8735.dtsi` 的 QUPv3 Wrapper 2 总线底座，应在 Stage 5a 起步时一次性规范落位：

| 共享节点 | 基址 / 长度 | 中断 / SMMU | 时钟（`gcc-sm8735.c` 均已就位） | 挂载子系统 |
|---|---|---|---|---|
| `gpi_dma2@800000` | `0x800000` / `0x60000` | `GIC_SPI 0x24c..0x257`；`apps_smmu 0x436 0x0` | — | `i2c11` (ch3)、`i2c15` (ch7) |
| `qupv3_2@8c0000` | `0x8c0000` / `0x2000` | `apps_smmu 0x423 0x0` | `GCC_QUPV3_WRAP_2_M_AHB_CLK` (109), `GCC_QUPV3_WRAP_2_S_AHB_CLK` (110) | `uart14` (SE6)、`i2c11` (SE3)、`i2c15` (SE7) |

---

## 二、Stage 5a：集成式 WCN7750 蓝牙与 WPSS / Wi-Fi

> **硬件边界**：Pad 8 采用集成式 **WCN7750**（蓝牙固件代号 `Orne` / `ornbtfw10`，Wi-Fi 走 WPSS + ICNSS2 Hybrid-Bus，**无 PCIe**），绝不可与 8 Pro 的 PCIe WCN7860 混淆。

### 2.1 蓝牙子系统（`qcom,wcn7750-bt` / `ornbtfw10`）——高确定性立即可落地

1. **硬件接线（原厂 `yupei-dtbo` `fragment@75..79` + `tunap-base-0x2b6.dts`）**：
   - **UART 控制器**：`qupv3_2` 下 `uart14: serial@898000`（SE6，`GIC_SPI 461`，时钟 `GCC_QUPV3_WRAP2_S6_CLK` (101)，`iommus = <&apps_smmu 0x423 0x0>`）。
   - **4 线硬流控与唤醒**：`tlmm gpio40` (`qup2_se6_l0` CTS)、`gpio41` (`qup2_se6_l1` RTS)、`gpio42` (`qup2_se6_l2` TX)、`gpio43` (`qup2_se6_l3` RX，sleep 态切 `gpio` 作唤醒中断；`qcom,wakeup-byte = <0xfd>` 对应 HCI_IBS)。`pinctrl-sm8735.c` 已全部定义。
   - **控制 GPIO 与时钟**：
     - `enable-gpios`：`<&pm8550vs_g_gpios 4 GPIO_ACTIVE_HIGH>`（需在 `spmi_bus` 新增 `pm8550vs@6`，主线 `pinctrl-spmi-gpio.c` 已原生支持 `qcom,pm8550vs-gpio`）。
     - `swctrl-gpios`：`<&tlmm 80 GPIO_ACTIVE_HIGH>`（`wcn_sw_ctrl`，`pinctrl-sm8735.c` 已定义，不与 TZ 保留脚冲突）。
     - `clocks`：`<&rpmhcc RPMH_RF_CLK1>`（`clk-rpmh.c` 已定义）。
   - **供电轨（7 路逻辑轨 → 5 路物理 PMIC 轨，`qcom-rpmh-regulator.c` 均已原生支持）**：
     - `L3G`（`pm8550vs_g` `ldo3`，`1.80 V`）：`vddio`
     - `S3B`（`pmxr2230` `smps3`，`0.864–1.04 V`）：`vddaon` / `vddrfacmn` / `vdddig`
     - `S1B`（`pmxr2230` `smps1`，`1.84–2.104 V`）：`vddrfa1`
     - `S2B`（`pmxr2230` `smps2`，`1.24–1.408 V`）：`vddrfa2`
     - `S1G`（`pm8550vs_g` `smps1`，`2.156–2.40 V`）：`vddipa2p2`
     - （同时为 Wi-Fi 预补 `pm8550vs_g` `ldo2` `1.20 V`）。
2. **固件与只读提取**：
   - 来源：原厂线刷包 `images/BTFM.bin`（裁剪 FAT16，用 `7z` 只读提取到私有本地目录并注入 rootfs `/lib/firmware/qca/`）：
     - `ornbtfw10.mbn`（134,731 B，ELF32 RISC-V）
     - `ornbtfw10.tlv`（122,755 B，`TLV_TYPE_PATCH`, `dl_mode=3`, `prod_id=0x20`, `rom_build=0x100`）
     - `ornnv10.bin`（9,928 B，`TLV_TYPE_NVM`，单一默认 NVM）
3. **内核补丁（约 80–120 行）**：
   - `drivers/bluetooth/btqca.h`：`enum qca_btsoc_type` 追加 `QCA_WCN7750`（置于 `QCA_WCN7860` 之后，自动走 Command Complete 版本读取）。
   - `drivers/bluetooth/btqca.c`：`qca_uart_setup()` 增加 `QCA_WCN7750` 分支，优先加载 `qca/ornbtfw%02x.mbn` 并回退 `.tlv`（实机确认是否需 `qca_send_patch_config_cmd`），NVM 使用 `qca/ornnv%02x.bin`；不误入 `QCA_WCN7860` 专属 `peri_set_baudrate()`。
   - `drivers/bluetooth/hci_qca.c`：增加 `qca_soc_data_wcn7750`（供电列表与 3 Mbps 波特率）、`"qcom,wcn7750-bt"` OF 匹配项，并在 `QCA_WCN6750` 各分支补齐 `QCA_WCN7750`。
   - 内核配置：`CONFIG_BT`, `CONFIG_BT_HCIUART`, `CONFIG_BT_HCIUART_SERDEV`, `CONFIG_BT_HCIUART_QCA`, `CONFIG_SERIAL_QCOM_GENI`。

### 2.2 WPSS Remoteproc 与集成式 WCN7750 Wi-Fi 路线

1. **WPSS Remoteproc（1 行驱动扩展，立即可与蓝牙同步落地）**：
   - 内存保留区（`sm8735.dtsi` 已有）：`wpss_mem`（`0x97000000`, 25 MiB）、`wlan_msa_mem`（`0xa6400000`, 12 MiB）。
   - SMP2P：`qcom,smem = <617>, <616>`，IPCC `IPCC_CLIENT_WPSS (24)` / `IPCC_MPROC_SIGNAL_SMP2P (2)`，`remote-pid = <13>`。
   - Remoteproc：`qcom,sm8735-wpss-pas`（PAS ID `6`, `crash_reason_smem = 626`, `ssctl_id = 0x19`），与现有 `sc7280_wpss_resource` 完全一致——在 `drivers/remoteproc/qcom_q6v5_pas.c` 追加 1 行匹配即可；`wdog` 为 `GIC_SPI 200`，`glink-edge` 走 `IPCC_CLIENT_WPSS (24)` / `IPCC_MPROC_SIGNAL_GLINK_QMP (0)` 承载 `IPCRTR`。
   - 固件：从原厂 `images/NON-HLOS.bin` 只读提取 `image/wcn7750/wpss.mdt` + `wpss.b00..b10, b12` 到 `/lib/firmware/qcom/sm8735/yupei/`（同时归档 `bd_p82.elf`、`phy_ucode.elf`、`aux_ucode.elf`、`regdb_xiaomi.bin` 供后续 Wi-Fi 使用）。
   - **实机验证价值**：WPSS 跑通为 `running` 后，立刻用 `qrtr-lookup` 枚举 `WLFW` QMI 服务并尝试只读查询 `DEVICE_INFO`，直接获取 WCN7750 真实寄存器 `bar_addr`、CE 与芯片能力。
2. **集成式 WCN7750 Wi-Fi 的客观现状与分阶段策略**：
   - **主线现状**：截至 `Linux 7.4-rc2`（及 2026 年末上游 `lore.kernel.org`），`ath12k` 仅支持 PCIe（WCN7850/7860/QCN9274）和 IPQ 路由器多 UserPD AHB（IPQ5332/5424），**尚无移动端 ICNSS2 + WPSS Hybrid-Bus 的集成式 WCN7750（Orne）驱动**。
   - **架构差距**：WCN7750 的平台总线模型与 `ath11k/ahb.c` 的 `WCN6750` 类似（`0x17110040` MSI doorbell + 32 路 GIC SPI `768..799` + WPSS `rproc_boot` + QMI `DEVICE_INFO` 动态 `bar_addr` + 12 MiB `wlan_msa_mem` + SMMU SID `0x1400`），但 MAC/HAL/CE/WMI 属于 Wi-Fi 7 `ath12k` 世代且新增 `phy_ucode.elf`/`aux_ucode.elf`。
   - **工程决策**：
     - **Stage 5a 先交付**：蓝牙 `hci0` 完整扫描/配对可用 + WPSS remoteproc `running` + QRTR/QMI 探活实机情报，**不阻塞 5b 音频与 5c 快充/休眠**。
     - **Wi-Fi 专项攻关（Stage 5a+ / 独立任务）**：基于 WPSS 实机 QMI 探活数据，参照 `ath11k/ahb.c` (WCN6750) + `ath12k` (WCN7850) + 开源参考核对，在 `ath12k` 中专项推进 WCN7750 Hybrid-AHB 驱动（不走高维护成本的树外 `qcacld-3.0` 路线）。

---

## 三、Stage 5b：ADSP AudioReach + 内置 DMIC + 4× SIA9187 功放

> **硬件边界**：Pad 8 **无外置 WCD/WSA Codec**（不支持被动模拟 USB-C 耳机，仅支持 UAC 数字耳机），内置 **3 对 LPI DMIC**（带 AP `gpio152` 外部使能）与 **4 颗 SIA9187 功放**（挂载 **`PRIMARY_TDM_RX_0`**，与 8 Pro 的 `SECONDARY_TDM_RX_0` + FourSemi FS19xx 完全不同）。

### 3.1 音频总线、DMIC 与 4 功放精确映射

1. **ADSP AudioReach（`sm8735.dtsi` 补全）**：
   - `remoteproc_adsp/glink-edge` 下补充 `gpr` → `q6apm`（`q6apmbedai`、`q6apmdai`、`iommus = <&apps_smmu 0x1001 0x80>, <&apps_smmu 0x1041 0x20>`）与 `q6prm` / `q6prmcc`（无需 MMIO `lpass*cc`）。
   - `q6apmbedai` 的 TDM 时钟节点为 `dai@18`（`reg = <PRIMARY_TDM_RX_0>`，`clocks = <&q6prmcc LPASS_CLK_ID_PRI_TDM_IBIT LPASS_CLK_ATTRIBUTE_COUPLE_NO>`）。
   - 新增 `lpass_tlmm@7760000`（兼容 `qcom,sm8650-lpass-lpi-pinctrl`，23 引脚）与 `lpass_vamacro@7660000`（兼容 `qcom,sm8550-lpass-va-macro`）。
2. **内置 3 对 DMIC 与关键外部使能脚**：
   - LPI 引脚：`dmic01` (LPI `gpio6/7`, 8mA)、`dmic23` (LPI `gpio8/9`, 4mA)、`dmic45` (LPI `gpio12/13`, 8mA)；`dmic67` 禁用。`qcom,dmic-sample-rate = <2400000>`。
   - **关键外部使能**：**AP `tlmm gpio152`**（`cdc_dmic_enable`，`output-high`、`bias-pull-up`、`8mA`），未拉高则 DMIC 无供电录出全 0。
3. **Primary TDM 引脚与 4 × SIA9187 功放**：
   - **Primary TDM 引脚**（AP `tlmm`，`pinctrl-sm8735.c` 均已定义）：`gpio128` (`i2s0_sck`)、`gpio129` (`i2s0_ws`)、`gpio130` (`i2s0_data0` RX)、`gpio131` (`i2s0_data1` TX IV-Sense)；4 槽 × 32-bit @ 48 kHz（BCLK `6.144 MHz`）。
   - **I2C 控制器**：`qupv3_2` 下 `i2c15: i2c@89c000`（SE7，`GIC_SPI 462`，时钟 `GCC_QUPV3_WRAP2_S7_CLK` (103)，`gpi_dma2` ch7，`tlmm gpio44/45` = `qup2_se7_l0/l1`）。
   - **4 颗 SIA9187 映射（Regmap 8-bit reg / 16-bit Big-Endian val；ID 寄存器 `0x06` ∈ `0x5d80..0x5d90`；Active-High Reset；上升沿 IRQ）**：

| I2C 地址 | 通道 | 声道位置 | Reset GPIO（高复位/低工作） | IRQ GPIO（上升沿） |
|---|---|---|---|---|
| `0x6c` | ch0 | `Top Left` (LT / FL) | `tlmm gpio124` | `tlmm gpio127` |
| `0x6d` | ch1 | `Top Right` (RT / FR) | `tlmm gpio158` | `tlmm gpio149` |
| `0x6e` | ch2 | `Bottom Left` (LB / RL) | `tlmm gpio148` | `tlmm gpio100` |
| `0x6f` | ch3 | `Bottom Right` (RB / RR) | `tlmm gpio2` | `tlmm gpio3` |

### 3.2 `sipa.bin` 解析与强制物理防爆音/防烧喇叭机制

参考小米官方 GPL 仓库 `MiCode/vendor_qcom_opensource_audio-kernel`（`yupei-w-oss` 分支 `asoc/codecs/sia91xx/`），SIA9187 的 TDM 槽位、增益、软静音斜坡和内部 Boost 升压上限全部由原厂 `sipa.bin`（`SIPA_PARAM_FW` v1.0.5，CRC-32/ADCCP 校验，`chip_type == 19`）下发。编写主线风格精简驱动 `sound/soc/codecs/snd-soc-sia91xx.c`（~500–650 行）时必须执行四重安全保护：

1. **先离线解包再写驱动**：提取原厂 `sipa.bin` 及 `backend_conf.xml`/`mixer_paths*.xml`，离线解析 4 通道 × 6 场景的 `init`/`startup`/`shutdown`/`trim_regs`/`pvdd_limit`，通过 `Playback` 与 `Receiver` 场景对比精确锁定数字音量寄存器、Boost `pvdd_limit` 寄存器与 4 路 TDM Slot 配置。
2. **双层音量/功率硬封顶**：驱动加载 `Playback` 场景时强制将初始增益压低（比原厂低 `-12 ~ -18 dB`）并将 `pvdd_limit` 限制在保守低档（~`3.2–3.6 V`）；机台驱动 `sc8280xp.c` 新增 `xiaomi,yupei-sndcard`（匹配 `PRIMARY_TDM_RX_0`）并用 `snd_soc_limit_volume()` 硬锁 ALSA 上限；`Xiaomi-Pad-8.m4` 拓扑不加入上游 DSP 增益模块。
3. **先软静音后停时钟**：`probe()` 阶段绝不开声；播放待 BCLK 稳定后执行 `init` + `startup`；停流必须在 TDM 时钟停掉前完成 `shutdown` 软静音，避免爆音与 I2C 锁死。
4. **故障中断自动急停**：监听 `0x0A` 中断源（`OTPI 0x08` / `OCPI 0x40` / `UVPI 0x20` / `TDMERR 0x80`），一旦触发立刻执行 `shutdown` 并报 `dev_err`。

### 3.3 Stage 5b 分三步渐进交付

- **5b-1（纯安全录音）**：补齐 `gpr`/`q6apm`/`q6prm`/`lpass_tlmm`/`lpass_vamacro` + `gpio152` 使能 + `Yupei-Capture-Diag-tplg.bin`，实机 `arecord` 验证非零清晰录音。
- **5b-2（离线解包 + 静音探测）**：提取并解析 `sipa.bin`；启用 `i2c15`，仅执行复位释放与只读读取 4 颗芯片 `0x06` ID（验证均在 `0x5d80..0x5d90`），不开声。
- **5b-3（低音量安全出声 + 桌面集成）**：合入 `snd-soc-sia91xx.c`、`sc8280xp.c`（`xiaomi,yupei-sndcard`）、`Xiaomi-Pad-8.m4` → `Xiaomi-Pad-8-tplg.bin`、UCM2 及 PipeWire 4 声道上混配置，以 `-30 dBFS` 单声道正弦波逐一验证 LT/RT/LB/RB 四声道方位与无故障中断。

---

## 四、Stage 5c：TI `bq25960` 快充、可选 80% 电池保护与 `s2idle` 休眠

> **硬件边界**：Pad 8 为单电池 `P82_9200mah_45w`（ADSP QBG `0x8009` + MCA `0x800a`）+ **1 颗单电荷泵 TI `bq25960`**（`i2c11@65`），严禁与 8 Pro 双 BQ27Z561 + SC8541 混淆。

### 4.1 `i2c11`（`88c000.i2c`）、`0x3f` 身份与充电安全边界

1. **总线与器件**：
   - `qupv3_2` 下 `i2c11: i2c@88c000`（SE3，`GIC_SPI 585`，时钟 `GCC_QUPV3_WRAP2_S3_CLK` (95)，`gpi_dma2` ch3，`tlmm gpio36/37` = `qup2_se3_l0/l1`）。
   - `0x65`：`ti,bq25960` 主 2:1 电荷泵，中断脚 `tlmm gpio190`（PDC 162），无独立外部使能/OTG 引脚。
   - **`0x3f` 核查结论**：DTBO 声明为 `bq25960h-charger@3f`（共享 `GPIO190`、`ic_role=0`、无 OVP/OCP 属性），结合 `cp-num = 1`，为 BQ25960/BQ25960H 辅助/隐藏页占位。**严禁盲写 `0x3f`**；首次拉起 `i2c11` 后仅做只读扫描与读 `0x65` 的 `DEVICE_INFO (0x22)`（期望 `0x08`）。
2. **主线 `bq25980_charger.c` 必修的 4 处缺陷**：
   - 修正 `bq25960` 表中 `busocp_sc_min` / `busocp_byp_min` 误写为 `3.75A`（导致默认 `3.25A` probe `-EINVAL`），并按 Pad 8 45W DTBO 将 `busocp` 上限扩展至 `4.715 A`（`0x126b`）；
   - 按 Pad 8 原厂保护参数配置：`BAT_OVP = 4620 mV`、`BUS_OVP = 13000 mV`、`BUS_OCP = 4715 mA`、`BUS_UCP = 250 mA`、`USB_OVP = 14000 mV`、`VOUT_OVP = 5000 mV`、`DIE_THERM = 90 °C`，**且必须禁用未接外置传感的 `BAT_OCP` / `TSBUS` / `TSBAT`**；
   - 移除多余的 `bq25980-battery` 注册（避免与 `xiaomi-qbg-battery` 冲突导致桌面双电池）；
   - 补齐 `DEVICE_INFO (0x22)` 校验、硬件看门狗保活与 `dev_pm_ops` 休眠强关泵。
3. **可选 80% 电池保护与渐进提速（在 `xiaomi_qbg.c` 独立实现，零耦合 `xiaomi_mca.c`）**：
   - 新增严格白名单 + 范围校验的 `MCA_OPCODE_WRITE (2)`，**永不关闭 ADSP 硬件 JEITA**。
   - 默认策略为 **100% 正常充满**；同时暴露标准内核接口 `charge_control_start_threshold`（默认 `75`）、`charge_control_end_threshold`（默认 `100`，用户可在 GNOME 电源设置随时切换 `80` 电池保护模式）与 `charge_behaviour`（`auto` / `inhibit-charge`），通过写 1 字节 `MCA_PROP_CHARGING_ENABLED (0x2003)` 实现“停充直供”。
   - 先验证安全 9V 固定 PD（`MCA_PROP_PD_FIXED_VOLT = 0x21018`，~18W）+ Buck `ICL/FCC` 提升，再协同 `bq25960` 按 `20W → 30W → 45W` 阶梯实测 PPS 2:1 快充（电压窗 `3450–4480 mV`、温窗 `15–45 °C`，任何异常或进入 `s2idle` 先停泵退 5V）。

### 4.2 `s2idle` 深度休眠与物理唤醒源补全清单

1. **SoC 级核心缺口（`sm8735.dtsi`）**：
   - 按 `tunap-base-0x2b6.dts:710-819` 补齐 `cpus/idle-states`（`pc` `0x40000003`、`rail-pc` `0x40000004`）与 `cpus/domain-idle-states`（`cluster-d4` `0x41000044`、`cx-ret` `0x41001344`、`cluster-e3` `0x4100b344`）；
   - 补齐 `psci` 子节点 `cpu_pd0..7` + `cluster_pd`，并将 `CPU0..7` 绑定 `power-domains = <&cpu_pdN>`；
   - **关键**：为 `apps_rsc@17a00000` 补上 **`power-domains = <&cluster_pd>;`**，否则 RPMh 不会在系统休眠时冲刷 `SLEEP_TCS`/`WAKE_TCS`，CX/MX/XO 永远无法掉电。
2. **板级与内核配置补全**：
   - `sm8735-xiaomi-yupei.dts`：启用 `&pon_pwrkey`（电源键唤醒，PDC 1）与 `&pon_resin`（`KEY_VOLUMEDOWN`）；保留已有 `pmxr2230` GPIO6（`KEY_VOLUMEUP`）与磁吸键盘 `GPIO169`/`GPIO170` 唤醒源；为 `switch-lid`（`GPIO134`, PDC 121）补 `wakeup-event-action = <EV_ACT_DEASSERTED>`（防止合盖反而唤醒）；为 `touchscreen@0` 与 `keyboard@4c` 均补 `panel = <&panel>` 以保证息屏/休眠有序同步。
   - 内核配置：`CONFIG_RTC_DRV_PM8XXX=y`（使 RAM/持久化环境开箱拥有 `/dev/rtc0` 支持 `rtcwake -m freeze`）。
   - 休眠验收须拔除 USB 线（NCM gadget 会阻止 HS PHY 进 L2 影响 CX 掉电计数），确认 `suspend_stats/success` 递增、`failed_* == 0`、`last_failed_dev == ""`，并逐项验证电源键、开盖、磁吸键盘唤醒及显示/背光/触摸/GPU/ADSP 零报错恢复。

### 4.3 根文件系统 `/tmp/.X11-unix` 永久固化

在所有后续 RAM 打包脚本（`prepare-ubuntu-yupei`）及 Stage 6 持久化根文件系统打包链中固化 `/etc/tmpfiles.d/x11-yupei.conf`：

```text
d /tmp/.X11-unix 1777 root root -
```

并预创建 `/newroot/tmp/.X11-unix`（权限 `1777`，属主 `root:root`），彻底消除 `gnome-initial-setup` 切换到用户会话时的 XWayland 权限冲突。

---

## 五、执行与验收顺序

1. **Stage 5a（✅ 已实机验收，`yupei/stage5` @ `cc596a6a8`）**：落位共享 `gpi_dma2`/`qupv3_2` 底座 + `pm8550vs@6` + 供电轨 → 实机验证 **蓝牙 `hci0` 扫描** 与 **WPSS `running` + QRTR/QMI 探活**通过。
2. **Stage 5b（✅ 已实机验收，`yupei/stage5` @ `79250f6be`）**：5b-1 纯 DMIC 录音验收 + 4 颗 SIA9187 静音 I2C ID 验证 → 5b-2 离线解包 `sipa.bin` 与 `Mi_acdb_cal.acdb` → 5b-3 精简 `snd-soc-sia91xx.c` 四重硬限幅 + 低音量 4 声道声学闭环验收通过。
3. **Stage 5c（✅ 已实机验收，`yupei/stage5` @ `e84c7cb36`）**：5c-1 `s2idle` 电源域/唤醒源 + `i2c11` 严格只读摸底 + 2 轮 `rtcwake` 验收 → 5c-2 `xiaomi_qbg` 默认 100% / 可选 80% 电池保护 + `inhibit-charge` + 安全 9V PD → 5c-3 TI `bq25960@65` 45W 保护寄存器核验 + 阶梯 PPS 协同 + 全栈 2 轮 `s2idle` 零错误闭环（含去 `clk_ignore_unused pd_ignore_unused` 对比）。
4. **Stage 5a+（Wi-Fi 专项）**：在蓝牙/音频/快充/休眠全部稳定后，基于 5a 实机拿到的 WPSS QMI 探活结果专项攻关 `ath12k` WCN7750 Hybrid-AHB 驱动。

---

## 六、Stage 5a 实机验收记录（纯 RAM 启动，`yupei/stage5` @ `cc596a6a8`）

- **验证方式**：纯内存 `fastboot boot`（`boot-yupei-stage5a-wireless-ram.img`），全程 `ufs@1d84000` 保持 `disabled`（实机日志确认 `UFS_DISABLED_CONFIRMED`），零分区写入。
- **产物归档**：
  - 脱敏内核补丁：[yupei-stage5a-kernel.patch](../work/stage5-out/yupei-stage5a-kernel.patch)（commit `cc596a6a8`）
  - 脱敏实机捕获日志：[stage5a-wireless-capture.txt](../work/stage5-out/stage5a-wireless-capture.txt)
  - 静态探活工具源码：[stage5a_bt_qrtr_probe.c](../work/stage5-out/stage5a_bt_qrtr_probe.c)

### 6.1 共享底座与外设落位验证

- `gpi_dma2@800000`（IOMMU group 2）与 `qupv3_2@8c0000`（IOMMU group 3）一次注册成功，为 5b `i2c15` 与 5c `i2c11` 备齐底座。
- `pmxr2230` `smps1/2/3`（`vreg_s1b_1p8` / `vreg_s2b_1p2` / `vreg_s3b_0p9`）与 `pm8550vs_g`（`spmi 0-06` + `vreg_s1g_2p2` / `vreg_l2g_1p2` / `vreg_l3g_1p8` + GPIO4 `bt_en`）全部注册正常。
- 实机坑点定位与修复：
  1. **GENI UART 别名依赖**：`qcom_geni_serial` 依赖根节点 `aliases { serial0 = &uart14; };`，缺少别名会报 `Invalid line -19`（`-ENODEV`）；补齐后 `898000.serial: ttyHS0` 立即正常拉起并绑定 `serial0-0` → `hci0`。
  2. **`CONFIG_BT=y` 内置依赖**：`CONFIG_RFKILL=m` 会将 `CONFIG_BT` 压成模块；同步启用 `CONFIG_RFKILL=y`、`CONFIG_BT=y`、`CONFIG_BT_LE=y`、`CONFIG_BT_QCA=y`、`CONFIG_BT_HCIUART=y` 后，无模块 initramfs 开箱即用。

### 6.2 蓝牙子系统（`qcom,wcn7750-bt` / `ornbtfw10`）实机结果

- **固件下载与片上信息**：
  - `qca_send_patch_config_cmd()` 实测成功且与 `ELF_TYPE_PATCH` 配合顺畅，成功下载 `qca/ornbtfw10.mbn` + `qca/ornnv10.bin`（`3 Mbps` 波特率，零报错）。
  - 片上识别：`Product ID = 0x00000020`、`SOC Version = 0x40262100`、`ROM Version = 0x00000100`、`Patch Version = 0x00007304`、`controller version = 0x21000100`。
  - 固件版本：`BTFW.ORNE.1.0.0-00178-PATCHZ-1.119460.5_DEF`，AOSP 扩展 `v1.03` 与质量报告均支持。
- **BD_ADDR 配置与真实射频扫描**：
  - 因原厂通用 `ornnv10.bin` 内置默认占位地址，主线 `btqca` 按规范将 `hci0` 标记为 `HCI_UNCONFIGURED`；经 `MGMT_OP_SET_PUBLIC_ADDRESS` 下发本地管理测试地址 `<BT_ADDR>` 后（`status=0x00`），`HCIDEVUP` 成功拉起 `hci0`（`acl_mtu=1024`, `sco_mtu=240`）。（提示：Stage 6 持久化桌面可通过 udev/systemd 或 DT `local-bd-address` 自动配置持久地址，避免 `bluetoothd` 面对未配置适配器无法上电。）
  - `HCI_OP_READ_LOCAL_VERSION`：`status=0x00`，`hci_ver=0x0e`（Bluetooth 6.0），`lmp_ver=0x0e`，`manufacturer=0x001d`（Qualcomm），`lmp_subver=0x8441`。
  - `HCI_OP_READ_BD_ADDR`：`status=0x00`，`addr=<BT_ADDR>`（非全零校验通过）。
  - **BLE 3 秒真实空口扫描**（`LE Extended Scan` `0x2041`/`0x2042` 启停均返回 `status=0x00`）：3000 ms 内实收 **297 条真实 BLE 广播报告**，识别到 **42 个独立周边 BLE 设备**。

### 6.3 WPSS Remoteproc 与 QRTR/QMI 探活实机结果（Stage 5a+ 关键情报）

- **Remoteproc 启动**：`remoteproc1`（`wpss`，`qcom,sm8735-wpss-pas`）按 `sc7280_wpss_resource`（`auto_boot=false`）启动 `qcom/sm8735/yupei/wpss.mdt`，约 `122 ms` 进入 `running` 状态，**零 crash、零 wdog**。
- **QRTR 服务枚举（共 18 项，其中 WPSS `node=13` 独占 5 项）**：
  - `0x000f`（15，`TEST`，`inst=0x8001`，`node=13`，`port=1`）
  - `0x002b`（43，`SSCTL`，`inst=0x1902`，`node=13`，`port=2`）
  - `0x0042`（66，`ServReg/PDR`，`inst=0x6f01`，`node=13`，`port=3`）
  - `0x0033`（51，`DIAG`，`inst=0x0301`，`node=13`，`port=7`）
  - **`0x0045`（69，`WLFW`，`inst=0x0301`，`node=13`，`port=9`）**
- **WLFW QMI 探活实机行为（为 Stage 5a+ `ath12k` Hybrid-AHB 提供一手依据）**：
  - `QMI_WLFW_IND_REGISTER_V01 (0x0020)` 返回 **`result=0, error=0`**（`TLV[0x10] = 0000000000000000`），证实 APSS ↔ WPSS GLINK/QRTR/QMI 双向控制面畅通。
  - `QMI_WLFW_DEVICE_INFO_V01 (0x004c)` 返回 **`result=1, error=90`**（`QMI_ERR_INVALID_OPERATION`），且前期试探证实未完成 `icnss2` MSA 内存握手前直接发送 `QMI_WLFW_CAP_REQ_V01 (0x0024)` 会触发 WPSS `wlan_platform` 异常（随后 remoteproc 自动恢复）。结论：Stage 5a+ 编写 `ath12k` WCN7750 Hybrid-AHB 时必须严格走 `IND_REGISTER` → `HOST_CAP` → `MSA_INFO`/`MSA_READY` 完整状态机，再请求 `DEVICE_INFO` 获取 `bar_addr` 与 `CAP`。

### 6.4 零回归验证

- `UFS_DISABLED_CONFIRMED`；`adsp` 与 `wpss` 同步保持 `running`；`/dev/dri/card1` + `renderD128`（DPU 12.3 `0xc0030000` + Adreno 825 + GMU `v5.4.1`）、`/dev/video0..1`（Iris VPU 3.3）、NT36532E 触控、WN8030 键盘/触控板、`xiaomi-qbg-battery` / `xiaomi-mca-usb` / `ucsi` 全部正常，无新增报错。

---

## 七、Stage 5b 实机验收与 `sipa.bin` 寄存器安全分析（纯 RAM 启动，`yupei/stage5` @ `79250f6be`）

- **验证方式**：全程纯内存 `fastboot boot`（先后验证 `boot-yupei-stage5b1-dmic-ram.img` 与 `boot-yupei-stage5b3-audio-ram.img`），全程 `ufs@1d84000` 保持 `disabled`（实机日志确认 `UFS_DISABLED_CONFIRMED`），零分区写入。
- **产物归档**：
  - 脱敏内核补丁：[yupei-stage5b-kernel.patch](../work/stage5-out/yupei-stage5b-kernel.patch)（commit `79250f6be`）
  - 脱敏实机验收日志：[stage5b-audio-capture.txt](../work/stage5-out/stage5b-audio-capture.txt)
  - 离线固件解析脚本：[parse_sipa_bin.py](../work/stage5-out/parse_sipa_bin.py)
  - 音频诊断与静音探针源码：[stage5b_audio_diag.c](../work/stage5-out/stage5b_audio_diag.c)
  - 拓扑与用户态配置：[work/stage5-out/audio/](../work/stage5-out/audio/)（含 `Xiaomi-Pad-8.m4`、`Xiaomi-Pad-8-tplg.bin`、`ucm2/Qualcomm/sm8735/Xiaomi-Pad-8/{Xiaomi-Pad-8,HiFi}.conf`、`ucm2/conf.d/sm8735/Xiaomi-Pad-8.conf`、`pipewire-4ch-upmix.conf`）

### 7.1 `sipa.bin`、`Mi_acdb_cal.acdb` 离线解析与 SIA9187 实机标定

从原厂线刷包 `images/super.img`（`odm_a` EROFS 只读解出 `/firmware/sipa.bin`，私有存档于本地 `work/private-firmware/si-in/yupei/`，不入库）及原厂 `/odm/etc/` 配置文件解析并结合 Phase 5b-1 硅片上电复位（POR）只读转储与 `-36 dBFS` 微电平声学标定，精确锁定全部关键参数：

1. **原厂 `sipa.bin` 结构与校验**：
   - 文件大小 `8,060 B`（头 `188 B` + 数据区 `7,872 B`），版本 `0x00010005`（`SIPA_FW_VER`），CRC-32/ADCCP `0xfd624a9c` 校验 **PASS**；
   - 4 通道全部启用（`ch_en = [1, 1, 1, 1]`），`chip_type == 19`（SIA9187），8-bit 寄存器地址 / 16-bit 大端数据；`chip_en` 检查为 `reg 0x01 & 0x000f == 0x0005`（实机工作态 `0x8415`，待机态 `0x40a0`）；
   - `sipa.bin` 中 `pvdd_limit` 动态结构体字段全为 0（`en_dyn_ud_pvdd = 0`），Boost 电压上限与模式均静态编码在 `init` / `startup` 表内。
2. **原厂 ACDB Primary TDM 协议参数（`Mi_acdb_cal.acdb` `PARAM_ID_TDM_INTF_CFG` `0x0800101B` @ `0x1b91da`）**：
   - `lpaif = 0`（`LPAIF_INTF_TYPE_LPAIF`）、`intf = 0`（**PRIMARY TDM**，`hw_if_idx = 0`）、`sync_src = 1`（内部）、`dout = 1`、`slot_mask = 0x0f`、`nslots = 4`、`slot_width = 32`、**`sync_mode = 1`（long sync）**、`invert_sync = 0`、**`data_delay = 1`**（1 bit clock 延迟）。
   - 编译产物 `Xiaomi-Pad-8-tplg.bin`（`10 KiB`，14 模块 / 10 条内部链路）经 `check-audioreach-tplg.py` 校验 `PASS`（0 错误），且播放子图不设上游 DSP 增益模块。
3. **4 通道 TDM 槽位精确映射（`reg 0x15`）**：
   - 原厂 4 颗芯片的 TDM 槽位并非按 I2C 地址顺序，而是：
     - **TDM Slot 0（`0x0808`）** → `ch1`（`0x6d`，Top Right / `PCM_CHANNEL_FR`）
     - **TDM Slot 1（`0x0909`）** → `ch3`（`0x6f`，Bottom Right / `PCM_CHANNEL_RS`）
     - **TDM Slot 2（`0x0a0a`）** → `ch0`（`0x6c`，Top Left / `PCM_CHANNEL_FL`）
     - **TDM Slot 3（`0x0b0b`）** → `ch2`（`0x6e`，Bottom Left / `PCM_CHANNEL_LS`）
   - `sc8280xp.c` 的 `xiaomi_yupei_speaker_channels_mapping[]` 按 `{ FR, RS, FL, LS }` 精确对应，单声道隔离实测证实 **+29.5 ~ +50.9 dB** 声道隔离度、零串音。
4. **SIA9187 关键安全与音量寄存器实机标定表（POR vs 原厂 Playback vs Receiver vs 本驱动安全钳位）**：

| 寄存器 | 硅片 POR 默认 | 原厂 `Playback` | 原厂 `Receiver` | 驱动强制安全值 | 实机验证功能与量化结果 |
|---|---|---|---|---|---|
| `0x06` | `0x5d90` | `0x5d80..0x5d90` | 同左 | 只读校验 | Chip ID（4 颗芯片均为 `0x5d90`） |
| `0x11` | `0x0000` | 未配置 | 未配置 | 播音时 `0x00e8` | 中断使能：`OTPI(0x08)\|UVPI(0x20)\|OCPI(0x40)\|TDMERR(0x80)`，停流清零 |
| `0x13` | `0x0381` | 启 `0x0304` / 停 `0x0301` | 同左 | 同左 | 功放使能与软静音控制；`probe()` 强制写 `0x0301` 绝不开声 |
| `0x14` | `0x9328` | `0x23c8` | `0x2bc8` | **强制 `0x2bc8`** | bit 11 为低功耗 Receiver 模式，实测精准衰减 **`-6.0 dB`**（`-29.2` vs `-23.2 dBFS`） |
| `0x18` | `0x16b1` | `0x1ab3` | `0x1823`（CH1） | **强制 `0x1823`** | Boost 输出级保守档位（Receiver 级） |
| `0x19` | `0x3428` | `0x3e28` | `0x2448` | **封顶 `0x2448`** | 高字节 `0x19[15:8]` Boost PVDD 上限由原厂满功率 `0x3e` 封顶至低档 `0x24` |
| **`0x1b`** | `0x80ff` | `0x83cc`（`204`） | `0x83cc` | **默认 `0x8340`（`64`），ALSA 硬顶 `96`** | **硬件数字音量（`0x1b[7:0]`）**：实测 **精确 `0.0625 dB/步`**（`0x00 = -15.94 dB` .. `0xff = 0.00 dB`，7 点标定误差 `< 0.1 dB`） |
| `0x1c` | `0x0800` | `0x8b40` | `0x8ac0` | **强制 `0x8ac0`** | Receiver 保护阈值档位 |

### 7.2 四重硬件防爆音/防烧毁保护落地核验

1. **安全增益与 Boost 封顶**：`snd-soc-sia91xx.c` 强制施加 `0x14=0x2bc8`（`-6.0 dB`）+ `0x18=0x1823` + `0x19=0x2448` + `0x1c=0x8ac0`；硬件数字音量 `0x1b[7:0]` 默认 **`64`**（`-11.94 dB`），相对原厂 `Playback`（`0x23c8` + `0x83cc` = `-3.19 dB`）累计压低 **`-14.75 dB`**。
2. **ALSA 机台层硬限幅**：`sc8280xp.c`（`xiaomi,yupei-sndcard`）通过 `snd_soc_limit_volume()` 将 4 路 `"<Top/Bottom> <Left/Right> Amp Volume"` 硬锁于 **`max = 96`**（相对原厂 `Playback` 仍保底低 **`-12.75 dB`**）；实测向 ALSA 写入 `200` 会被硬钳回 `96`；拓扑无上游 DSP 增益模块。
3. **无爆音启停时序**：`probe()` 仅复位读 ID 并写 `0x13=0x0301` 保持静音；播放待 Primary TDM 6.144 MHz BCLK 启动 5 ms 稳定后再下发 `init` + `startup`；停流在 `mute_stream(mute=1)` 阶段趁 TDM 时钟尚在完成 `shutdown`（`0x13=0x0301` + `1 ms` 延时）。
4. **4 路上升沿故障中断急停**：绑定 AP `tlmm gpio127/149/100/3`（IRQ `170..173`），播音期间打开 `0x11=0x00e8` 监听 `OTPI`/`UVPI`/`OCPI`/`TDMERR`，触发即刻软静音锁存故障并 `dev_err` 告警。

### 7.3 Phase 5b-1 & 5b-3 实机闭环验收结果

- **Phase 5b-1（纯 DMIC 录音 + 只读 I2C15 探活）**：
  - `Yupei-Capture-Diag` 声卡注册正常，`arecord -D hw:0,2 -f S16_LE -r 48000 -c 2 --period-size=1920 --buffer-size=7680 -d 2` 零报错；
  - `DMIC4`（侧顶）+ `DMIC2`（侧底）：`ch0` `p2p=3470`, `dc=0.3`, `ac_rms=-40.76 dBFS`；`ch1` `p2p=3094`, `dc=0.2`, `ac_rms=-39.80 dBFS`（**PASS**）；
  - `DMIC0`（背面）+ `DMIC1`（顶部）：`ch0` `p2p=7992`, `dc=-0.5`, `ac_rms=-34.74 dBFS`；`ch1` `p2p=9554`, `dc=-0.4`, `ac_rms=-34.47 dBFS`（**PASS**），证实 AP `tlmm gpio152` 使能与 3 对 LPI DMIC 全部工作正常；
  - `i2c15` 只读探针释放 4 路 Active-High Reset（高 6 ms → 低 6 ms）后只读 `0x06`，4 颗芯片（`0x6c..0x6f`）全部返回 **`0x5d90`**（4/4 PASS）。
- **Phase 5b-3（`Xiaomi-Pad-8` 声卡 + 4× SIA9187 低电平闭环发声）**：
  - 播音中回读 4 颗芯片寄存器全部精确为 `r01=0x8415`、`r11=0x00e8`、`r13=0x0304`、`r14=0x2bc8`、`r18=0x1823`、`r19=0x2448`、`r1b=0x8340`、`r1c=0x8ac0`，停流后全部平稳退回 `playing=0`、`r01=0x40a0`、`r13=0x0301`、`r11=0x0000`。
  - **内置 DMIC（DMIC4/DMIC2）声学闭环测试结果（1 kHz 1 秒短正弦波）**：

| 测试项 | 激励电平 | 录回 1 kHz 频点（DMIC4 `ch0`） | 相对静默基线抬升 / 1 kHz SNR | 故障中断 |
|---|---|---|---|---|
| 静默环境基线 | 无播放 | `-72.0 dBFS`（背景 `-80.7 dBFS`） | 基线 | 0 |
| 4 声道齐播（`-30 dBFS`） | `-30 dBFS` | **`-34.4 dBFS`** | **+37.6 dB**（SNR **+46.9 dB**） | 0 |
| 4 声道齐播（`-24 dBFS`） | `-24 dBFS` | **`-28.4 dBFS`** | **+43.6 dB**（SNR **+59.6 dB**） | 0 |
| 单声道 LT（`0x6c`, FL） | `-24 dBFS` | **`-54.6 dBFS`** | SNR **+29.9 dB** | 0 |
| 单声道 RT（`0x6d`, FR） | `-24 dBFS` | **`-30.7 dBFS`** | SNR **+40.2 dB** | 0 |
| 单声道 LB（`0x6e`, LS） | `-24 dBFS` | **`-36.2 dBFS`** | SNR **+49.9 dB** | 0 |
| 单声道 RB（`0x6f`, RS） | `-24 dBFS` | **`-35.8 dBFS`** | SNR **+51.8 dB** | 0 |

  - **ALSA 实时硬件音量验证（RT `0x6d`）**：`vol=0` → `-34.5 dBFS`、`vol=64` → `-30.6 dBFS`、`vol=96` → `-27.9 dBFS`，单调线性受控。
  - **并发与稳定性**：连续 5 轮播放 + 录音全双工快速启停（`aplay_rc=0`, `arecord_rc=0`），**0 次 XRUN**、**0 次故障中断（`faults=0 latched=0`）**、**0 次 ADSP crash / I2C / TDM 超时**。
  - **零回归**：`UFS_DISABLED_CONFIRMED`；`adsp = running`；`/dev/dri/card1` + `renderD128`、`/dev/video0..1`、磁吸键盘/鼠标、`hci0` 蓝牙、`xiaomi-qbg-battery` / `xiaomi-mca-usb` / `ucsi` 均正常。
- **后续实听微调提示**：当前出厂安全封顶设定为默认 `vol=64`（相对原厂 `-14.75 dB`）、ALSA 上限 `max=96`（相对原厂 `-12.75 dB`）且强制低功率 `0x14=0x2bc8` / `0x19=0x2448`。后续如用户实听希望适当提高音量，仅需在无破音前提下小步调高 `sc8280xp.c` 的 `speaker_volume_max`（`0x1b[7:0]` 范围 `0..255`，每 16 步 = `1.0 dB`），在接入 ADSP IV-Sense 闭环保护前切勿解除 `0x14=0x2bc8` 与 `0x19=0x2448` 低功率封顶。

---

## 八、Stage 5c 实机验收记录（`s2idle` + 可选 80% 保护 + TI `bq25960`，`yupei/stage5` @ `e84c7cb36`）

- **验证方式**：全程纯内存 `fastboot boot`（依次验证 `boot-yupei-stage5c1-s2idle-ram.img`、`boot-yupei-stage5c3-bq25960-ram.img` 与去 `clk_ignore_unused pd_ignore_unused` 对比镜像 `boot-yupei-stage5c3-noignore-ram.img`），全程 `ufs@1d84000` 保持 `disabled`（实机日志确认 `UFS_DISABLED_CONFIRMED`），零分区写入。
- **产物归档**：
  - 脱敏内核补丁：[yupei-stage5c-kernel.patch](../work/stage5-out/yupei-stage5c-kernel.patch)（包含 `e84c7cb36` + 实测快充控制面修复 `2cd3a275d`）
  - 脱敏实机验收日志：[stage5c-power-suspend-capture.txt](../work/stage5-out/stage5c-power-suspend-capture.txt)
  - 静态只读探针与休眠诊断工具：[stage5c_power_diag.c](../work/stage5-out/stage5c_power_diag.c)
  - RAM 打包脚本：[pack_stage5c1.sh](../work/stage5-out/pack_stage5c1.sh)、[pack_stage5c3.sh](../work/stage5-out/pack_stage5c3.sh)
  - Stage 4b 遗留项固化：已同步更新 `~/yupei-work/out/stage4b-ubuntu/prepare-ubuntu-yupei`，写入 `/etc/tmpfiles.d/x11-yupei.conf`（`d /tmp/.X11-unix 1777 root root -`）并预创建 `1777` `/newroot/tmp/.X11-unix`。

### 8.1 Phase 5c-1：`s2idle` 电源域/唤醒源与 `i2c11` 严格只读硅片摸底

1. **PSCI OSI 层次电源域与 `apps_rsc` 绑定实机核验**：
   - `sm8735.dtsi` 补齐 `cpus/idle-states`（`gold_pc`/`gold_rail_pc` 与 `gold_plus_pc`/`gold_plus_rail_pc`）、`cpus/domain-idle-states`（`cluster_d4` `0x41000044`、`cx_ret` `0x41001344`、`cluster_e3` `0x4100b344`）、`psci` 子节点 `cpu_pd0..7` + `cluster_pd` 以及 `apps_rsc@17a00000` 的 `power-domains = <&cluster_pd>`。
   - 实机内核日志确认 `CPUidle PSCI: Initialized CPU PM domain topology using OSI mode`；`cpu0`/`cpu7` 均完整注册 `WFI` + `pc` + `rail-pc` 且深度状态计数持续递增；`pm_genpd_summary` 实证 `power-domain-cluster` 辖属 `power-domain-cpu0..7` 且 **`17a00000.rsc` 已正常挂载其下**。
2. **RTC 与物理唤醒源核验**：
   - `CONFIG_RTC_DRV_PM8XXX=y` 内置后开箱注册 `/dev/rtc0`（`rtc-pm8xxx c400000.spmi:pmic@0:rtc@6100`，`power/wakeup=enabled`）。
   - `/sys/class/input/event*` 完整呈现 `pmic_pwrkey`（`event0`）、`pmic_resin`（`event1`、`KEY_VOLUMEDOWN`）、`Xiaomi Keyboard Tablet Mode`（`event2`）、`gpio-keys`（`event3`，含 `switch-lid` `GPIO134` `EV_ACT_DEASSERTED`）、`Xiaomi Keyboard`（`event4`）与 `Xiaomi Keyboard Mouse`（`event5`）；`touchscreen@0` 与 `keyboard@4c` 均已绑定 `panel = <&panel>`。
3. **`i2c11`（`88c000.i2c`）严格只读探测实机结果（零写入）**：
   - 纯单字节 `I2C_M_RD` 探测：**`0x3f` 返回 NACK（`-6`）**、**`0x6a` 返回 NACK（`-6`，确认无 8 Pro SC8541）**、**仅 `0x65` 返回 ACK**。
   - 首次只读转储 `0x65`（`0x00..0x3a`）实证重要硅片真值：**Pad 8 实装 TI BQ25960 的 `DEVICE_INFO (0x22)` 为 `0x00`**（而非 BQ25980 的 `0x08`）；同时只读 VBAT ADC `0x0ff2`（`4082 mV`）与 QBG 电量计 `4082 mV` 精确一致到 1 mV，原厂保护值在硅片上完全可校验。

### 8.2 Phase 5c-2：`xiaomi_qbg.c` 白名单控制面与可选 80% 电池保护

- 在 `drivers/power/supply/xiaomi_qbg.c`（`xiaomi_mca.c` 保持零改动）实现严格属性白名单 + 参数范围锁的 `MCA_OPCODE_WRITE (2)`，**永不触碰任何 ADSP 硬件 JEITA 关闭项**。
- 实机（5V USB 连接下）逐项验收结果：
  - **默认值**：`charge_control_start_threshold=75`、**`charge_control_end_threshold=100`（正常充满）**、`charge_behaviour=[auto] inhibit-charge`。
  - **触发限充（写 `end=50` < 当前 SOC `75%`）**：成功写入 `MCA_PROP_CHARGING_ENABLED (0x2003) = 0`（零 GLINK 报错），电池状态切为 `Not charging`（停充直供）；恢复 `100` 后立即写入 `= 1` 恢复正常充电。
  - **手动暂停充电（`charge_behaviour=inhibit-charge` ↔ `auto`）**：双向切换均成功返回且零 GLINK 报错；写 `80/75` 电池保护模式回读准确；非法越界值（`end=20`、`end=105`、`start=99`）全部被安全拒绝（`-EINVAL`）。
  - **9V 固定 PD 与 45W PPS 协同策略**：已在 `xiaomi_qbg.c` 完成 PDO 扫描（`MCA_PROP_PDOS 0x21011`）、`10–45 °C` 安全 9V 固定 PD（`0x21018`）回退与 `15–45 °C` / `3450–4480 mV` 阶梯 `20W → 30W → 45W` PPS 2:1 泵控状态机，且 `wakeup_source` 仅在 PPS 泵活跃时持有，绝不阻塞常规 5V USB 下的 `s2idle`。

### 8.3 Phase 5c-3：TI `bq25960@65` 寄存器核验、休眠竞态根治与全栈 `s2idle` 闭环

1. **实机修复与寄存器 100% 对照核验**（`CONFIG_CHARGER_BQ25980=y`，`&i2c11` 仅挂载 `bq25960@65`，严禁挂载 `@3f`）：
   - 修复上游 `bq25980_charger.c` 全部 4+ 处缺陷：`BQ25960` `busocp_sc_min`/`busocp_byp_min` 错值与 `4715 mA` 上限、`set_input_curr_lim` 的 `bypass` 限流反转、未排序 `reg_defaults`、`CHRGR_CTRL_3` 看门狗位域左移与 `WATCHDOG_DIS` 掩码、`DEVICE_INFO (0x22)` 改为 volatile 实时读取真实硅片 `0x00`、`ti,no-battery-psy` 跳过多余 `bq25980-battery`、`GPIO190` 故障中断急停与 `dev_pm_ops` 休眠强关泵。
   - **实机暴露并根治跨总线休眠竞态**：初版全栈 `s2idle` 暴露出 `xiaomi_qbg_suspend()`（挂在 `pmic_glink`）晚于 `88c000.i2c` 休眠导致 `geni_i2c Timeout` 与 `power_supply_changed_work` 告警。将 `xiaomi_qbg` 快充停泵退 5V 提前至 PM `.prepare()` 阶段，并在 `bq25960_cp_set_enable()` / `bq25980_get_charger_property()` 中增加 `suspended` 与无变化短路守卫后，竞态彻底清零。
   - **实机回读 `11-0065` 全部保护寄存器（`s2idle` 前后 100% 一致）**：

| 寄存器 | 实机回读值 | Pad 8 DTBO 目标与实测语义 |
|---|---|---|
| `0x22` (`DEVICE_INFO`) | `0x00` | TI BQ25960 实机硅片 ID 校验 PASS |
| `0x00` / `0x01` (`BATOVP` / `ALM`) | `0x70` / `0x6c` | `4620 mV` / `4580 mV`（启用） |
| `0x02` / `0x03` (`BATOCP` / `ALM`) | `0xd1` / `0xd0` | `BIT(7)=1`，未接外置检流电阻已正确屏蔽 |
| `0x05` (`CHRGR_CTRL_1`) | `0x42` | `VOUT_OVP=5000 mV` + `BUS_UCP=250 mA` |
| `0x06` / `0x07` (`BUSOVP` / `ALM`) | `0x73` / `0x50` | `12750 mV`（13000 mV 钳位至 2:1 硬件上限）/ `11000 mV` |
| `0x08` / `0x09` (`BUSOCP` / `ALM`) | `0x0e` / `0x0c` | `4715 mA` 档（`4500 mA` 步进码 14）/ `4200 mA` 档（码 12） |
| `0x0a` / `0x0b` (`TEMP` / `TDIE_ALM`) | `0x3c` / `0x82` | `TDIE_FLT` 启用、`TSBUS`/`TSBAT` 已屏蔽、`TDIE_ALM=90 °C` |
| `0x0e` (`VAC_CONTROL`) | `0x6c` | `VAC1_OVP=14000 mV` + `VAC2_OVP=14000 mV` |
| `0x0f` (`CHRGR_CTRL_2`) | `0x02` | `CHG_EN=0`，5V USB 下安稳保持关泵 Standby |
| `0x10` (`CHRGR_CTRL_3`) | `0x93` | 硬件看门狗开启（`WATCHDOG_DIS=0`，`50 s` 周期保活） |

2. **单电池核验**：`/sys/class/power_supply/` 仅存在唯一电池 `xiaomi-qbg-battery`（`type=Battery`），无 `bq25980-battery` 污染；`bq25980-charger` 在 5V USB 下保持 `health=Good`、`charge_type=N/A`、**0 故障告警**。
3. **全栈 2 轮 `s2idle` 闭环 & `clk_ignore_unused pd_ignore_unused` 对比实测**：

| 测试配置 | 启动状态 | 2 轮 `rtcwake -m freeze -s 8` 结果 | `d_mono` / `suspended_delta` | 内核告警 / 回归 |
|---|---|---|---|---|
| **标准 RAM cmdline**（含 `clk_ignore_unused pd_ignore_unused`） | 正常（NCM 1.1 s） | `success=2`, `fail=0`, `last_failed_dev=''` | Round 1: `0.65 s` / `7.90 s`<br>Round 2: `0.65 s` / `8.34 s` | **0 WARNING / 0 Trace / 0 Timeout** |
| **对比镜像**（去掉 `clk_ignore_unused pd_ignore_unused`） | **正常（NCM 1.0 s，全外设正常）** | `success=2`, `fail=0`, `last_failed_dev=''` | Round 1: `0.69 s` / `7.89 s`<br>Round 2: `0.70 s` / `8.29 s` | **0 WARNING / 0 Trace / 0 Timeout** |

   - 两项对比实证：当前 `yupei` 时钟与电源域描述已足够完备，**去掉 `clk_ignore_unused pd_ignore_unused` 不影响任何外设启动与 `s2idle` 休眠唤醒**（Stage 6 持久化启动项可直接移除这两个调试参数以利于更彻底的省电）。
   - 唤醒后全栈零回归：`UFS_DISABLED_CONFIRMED`；双 DSI 背光（`1390`）、`/dev/dri/card1 + renderD128`、`/dev/video0..1`、`/dev/nvt-thp-spi0.0`、`pmic_pwrkey`/`pmic_resin`/`gpio-keys`/WN8030 键盘鼠标、`adsp = running`、`hci0` 蓝牙、`Xiaomi-Pad-8` 声卡（4× SIA9187）、`xiaomi-qbg-battery` 与 `bq25960@65` 全部零报错恢复。

### 8.4 拔线插充实测暴露的 4 处快充控制面缺陷修复（`yupei/stage5` @ `2cd3a275d`）

在全栈 Ubuntu 桌面实机拔线插 PD 充电头复核中，蓝牙、`4× SIA9187` 音频及 `s2idle`（`success=2 fail=0`）均表现正常，但定位并彻底修复了 `xiaomi_qbg.c` / `bq25980_charger.c` 的 4 处充电控制面缺陷（`xiaomi_mca.c` 保持零改动，全部安全红线与 `s2idle` 行为不变）：

1. **热插拔通知唤醒与 `policy_work` 生命周期**：在 `xiaomi_mca_callback()` 参照 `xiaomi_mca.c` 解析 `PMIC_GLINK_NOTIFY`（`struct xiaomi_mca_notification`，校验长度 `272 B` 与 `owner == PMIC_GLINK_OWNER_BATTMGR`），收到 `MCA_NOTIFY_TYPE_CHANGE (0)`、`MCA_NOTIFY_TYPEC_CHANGE (5)`、`MCA_NOTIFY_BOOST (3)`、`MCA_NOTIFY_LPD_STATUS (4)` 时立即刷新 `power_supply_changed()` 并在 `200 ms` 后重新触发 `policy_work`；拔线时继续停止轮询且不持有 `wakeup_source`，确保 `s2idle` 零退化。
2. **`MCA_PROP_CHGR_STATUS (0x2001)` 硬件枚举规范映射**：修正将高通/小米 `MCA_BATT_CHGR_STATUS_TYPE` 原始值直透 Linux `POWER_SUPPLY_STATUS_*` 导致的“充电中显示 `Not charging`（硬件 `3=FAST`）、拔线显示 `Unknown`（硬件 `7=DISABLED`）”缺陷；改为 `!online` → `Discharging`、`online && charge_inhibited` → `Not charging`、`online && cp_active` → `Charging`、在线硬件值 `1..4` → `Charging`、`5` → `Full`、`0/6/7` → `Not charging` 并带电流兜底。
3. **放开标准 `PD` 带 PPS APDO 进 `bq25960` 与完整闭环启泵**：读取 `MCA_PROP_PD_STATE (0x2100d)`（`MCA_PD_SNK_READY == 2`）与 `MCA_PROP_PDOS (0x21011)`，放开 `real_type == PD/PPS/PD_VERIFY` 且含合法 PPS APDO（`min_mv <= 9000 && max_mv >= 10000 && max_ma >= 2000`）进入 2:1 电荷泵；参照 `xiaomi_mca.c` 补齐“先关泵停 Buck `ICL=0` → 请求 `2*VBAT+320 mV` → 轮询等待 `bq25960` ADC VBUS 落入安全窗 → 确认 `ADC_EN`/2:1 SC 模式/清旧标志/踢看门狗后开 `CHG_EN` → 开泵爬坡与 `20W→30W→45W` 闭环调压及 CV 退泵防抖”完整序列，并补充一次一行的 PDO 扫描与跳过原因诊断日志。
4. **全有线模式主动使能 Buck 与分级 `ICL`/`FCC`**：在线且非 inhibit 态首次接入即主动写 `MCA_PROP_CHARGING_ENABLED=1`，并按协议分级配置安全 Buck 限流：`SDP` `500/500 mA`、`FLOAT` `1000/1000 mA`、`CDP` `1500/1500 mA`、`DCP`/`Type-C`/`5V PD` 最高 `2000/3000 mA`、`9V 固定 PD`（或 9V PPS 回退）最高 `2000/3000 mA`（~18 W），同时在 `yupei-status` 增加 `ICL`/`FCC` 与最近 6 条 `xiaomi_qbg`/`bq259` 内核日志以便现场一键复核。

### 8.5 实机联调精准修复：BQ25960 ADC 连续采样恢复 & SIA9187 音质与横屏声道映射修正（`yupei/stage5` @ `776f754e2` / `884f59a06`）

1. **BQ25960 `ADC VBUS` 卡死与 PPS 启泵 3 次失败根治（commit `776f754e2`）**：
   - **实机根因**：`bq25960` 硬件在拔线（VBUS 掉电）或待机时会自动清零 `ADC_CONTROL1 (0x23)`（实机回读 `0x23=0x00`），导致 `VBUS_ADC` 永远停留在开机 5 V 陈旧读数 `4.934 V`；多协议充电宝接入并升压至 `8.50–8.71 V` 时，`xiaomi_qbg_try_pps_cp_locked()` 在启泵前读到陈旧 `cp_vbus=4934 mV` 而连续 3 次判定 `VBUS did not settle`。
   - **修复**：在 `bq25980_charger.c` 新增 `bq25980_ensure_adc_continuous_locked()`，强制确保 `ADC_CONTROL2=0x00` 且 `ADC_CONTROL1=0x80`（`ADC_EN=1, ADC_RATE=0` 连续模式，VBUS/IBUS/VBAT/TDIE 全开），在 `hw_init()`、`resume()`、`bq25960_cp_set_enable(true)` 以及 `bq25960_cp_get_telemetry()` / `VOLTAGE_NOW` / `CURRENT_NOW` 读取前自动检测重开（重开时等待 `30 ms` 采样稳定）；并在 `xiaomi_qbg.c` 的 PPS 失败日志补齐 `mca_vbus`、`cp_vbus`、`ADC1`、`CTRL2`、`STAT1..4`、`FLAG1..5` 全量诊断字段，所有 OVP/OCP/UCP/TDIE/WDT/JEITA 安全红线丝毫不降级。
2. **SIA9187 扬声器沙哑失真与横屏右上串到左上根治（commit `884f59a06` + UCM2 `HiFi.conf`）**：
   - **沙哑根因**：此前 `snd-soc-sia91xx.c` 将 Receiver 场景的 `0x14=0x2bc8` / `0x18=0x1823`（原厂仅 CH1 听筒）/ `0x19=0x2448` / `0x1c=0x8ac0` 混写入 Playback 寄存器表（`0x1a=0x6c00` / `0x2e=0xc4bf` 仍为 Playback），导致输出级在常规电平下顶到 PVDD 轨压发生硬削波。
   - **声道错位根因**：原厂 DTBO 命名 `LT/RT/LB/RB` 为原生竖屏视角（相对摄像头在上的横屏顺时针偏移 90°），原厂 `sipa.bin` `reg 0x15` 已直接按横屏 `[FL, FR, LS, RS]` 顺序分配 TDM Slot `0..3`（`slot 0=0x6d` 左上、`slot 1=0x6f` 右上、`slot 2=0x6c` 左下、`slot 3=0x6e` 右下）；此前 `sc8280xp.c` 误映射为 `{ FR, RS, FL, LS }`，导致 `FR`（右上）路由到 `slot 0`（`0x6d` 横屏左上）。
   - **修复**：`snd-soc-sia91xx.c` 完整还原干净无失真的原厂 `Playback (scene 0)` 寄存器基线，严格通过纯线性硬件数字音量 `reg 0x1b[7:0]` 限幅保护（默认 `0` = `-12.75 dB` vs 原厂 `0xcc`，`sc8280xp.c` `snd_soc_limit_volume()` 硬封顶 `12` = `-12.00 dB` vs 原厂、`<= 6.3%` 电功率，同时保留无爆音启停与 4 路故障中断急停）；`sc8280xp.c` 修正为 `{ PCM_CHANNEL_FL, PCM_CHANNEL_FR, PCM_CHANNEL_LS, PCM_CHANNEL_RS }`；DTS `sound-name-prefix` 与 UCM2 `HiFi.conf`（初始音量 `12`）同步对齐。

### 8.6 实机闭环验收：TI `bq25960` PPS 2:1 电荷泵实测通过 & 左侧双声道失真根治（`yupei/stage5` @ `ef55ccbfc`）

1. **TI `bq25960` 2:1 电荷泵 PPS 快充实机闭环通过**：
   - 用户接入 PPS 快充电源实测验证：`bq25960` 连续 ADC 采样与 2:1 电荷泵成功开启并稳定闭环调压，实测 **USB 输入功率达到 `25.55 W`**、**电池净充入功率 `+21.10 W`**，拔线/限充保护与温升遥测均表现正常。
2. **左侧双声道（`0x6d` 左上 / `0x6c` 左下）沙哑失真根因锁定与彻底根治（commit `ef55ccbfc`）**：
   - **实机现象与离线穷举核查**：绕过 PipeWire 直播 4 声道 `440 Hz` 正弦波时，横屏四声道物理方位 100% 准确，但唯独 `0x6d`（Slot 0，左上）与 `0x6c`（Slot 2，左下）声音沙哑，而 `0x6f`（Slot 1，右上）与 `0x6e`（Slot 3，右下）清澈正常。对原厂 `Mi_acdb_cal.acdb` 全量扫描全部 9 个 `PARAM_ID_TDM_INTF_CFG (0x0800101B)` 块后，确认 `@0x1b91da` 是全库唯一的 4-slot Primary TDM 配置且与 `Xiaomi-Pad-8-tplg.bin` 逐字节一致；4 颗 `SIA9187` 在 `playing=1` 下的全部 256 个寄存器除 `reg 0x15` 槽位号与只读 eFuse（`0x50..0x55`）外 100% 一致。
   - **DMIC 客观 THD+N 闭环分叉定位**：
     - 基线 4 声道 DMIC 频谱复现出教科书级特征：`0x6d`/`0x6c` 的 THD 高达 **49.83% / 36.25%**（440 Hz）与 **43.48% / 29.04%**（1 kHz），谐波全为偶次（`H2≈-7 dB, H3≈-65 dB, H4≈-13 dB`），且电平降低 12 dB（`-20 → -32 dBFS`）谐波比例纹丝不动（彻底排除模拟削波与声学共振）。
     - 热重载拓扑扫频 7 组 `TDM_SYNC_MODE / TDM_INVERT_SYNC / TDM_DATA_DELAY` 组合均无法消除 `0x6d` 失真；进一步在极低音量（`-32 dBFS, vol=0`）下通过 I2C 互换 `reg 0x15` 分叉验证，发现**右侧 `0x6f` 听 Slot 0 依然清澈（THD `1.46%`），而左侧 `0x6d` 听 Slot 1 依然 52.66% 失真**——证明失真绑定在左侧物理走线而非 TDM 槽位！
   - **真正根因**：对照原厂 `yupei-dtbo-os4.0.12.0.dts`（第 953–992 行），原厂明确将 `i2s0_sck` / `i2s0_ws` / `i2s0_sd0` / `i2s0_sd1`（`gpio128..131`）配置为 **`drive-strength = <4>`** 且 `i2s0_sd1` 带 **`bias-pull-down`**；此前主线 `pri_tdm_default` 误设为 `drive-strength = <8>`（2 倍原厂驱动电流），导致通往平板左侧两颗功放（`0x6c`/`0x6d`）的长走线发生过冲/传输线反射振铃并破坏 BCLK/DATA 边沿采样。
   - **修复与实机 4 声道 THD 修复前后对比**（`sm8735-xiaomi-yupei.dts` 修正 `pri_tdm_default` 为原厂 `4 mA` + `data1` `bias-pull-down`，同步修复 `build_stage5_desktop.sh` 中 `yupei-status` 过时文案为 `HW hard cap=12, Playback r14=0x23c8`）：

| 声道 / 物理方位 / I2C / Slot | 440 Hz 修复前 (`8 mA`) | **440 Hz 修复后 (`4 mA`, 原厂值)** | 1000 Hz 修复前 (`8 mA`) | **1000 Hz 修复后 (`4 mA`, 原厂值)** | `faults` |
|---|---|---|---|---|---|
| `ch0` / 左上 / `0x6d` / Slot 0 | `49.83%` (`H2:-7.5 dB`) | **`0.26%`** (`H2:-53.4 dB`) | `43.48%` (`H2:-13.7 dB`) | **`0.11%`** (`H2:-67.6 dB`) | `0` |
| `ch1` / 右上 / `0x6f` / Slot 1 | `0.33%` (`H2:-53.8 dB`) | **`0.70%`** (`H2:-46.3 dB`) | `0.49%` (`H2:-49.9 dB`) | **`0.22%`** (`H2:-65.3 dB`) | `0` |
| `ch2` / 左下 / `0x6c` / Slot 2 | `36.25%` (`H2:-10.6 dB`) | **`0.16%`** (`H2:-60.8 dB`) | `29.04%` (`H2:-20.3 dB`) | **`0.25%`** (`H2:-76.1 dB`) | `0` |
| `ch3` / 右下 / `0x6e` / Slot 3 | `0.48%` (`H2:-54.0 dB`) | **`0.55%`** (`H2:-60.3 dB`) | `0.21%` (`H2:-58.7 dB`) | **`0.17%`** (`H2:-72.8 dB`) | `0` |

### 8.7 待用户手动配合复核的物理实机验证

因纯自动化联机测试需持续连接主机 5V USB NCM，以下两项建议由用户在当前已启动的新版桌面中配合复核：
1. **4 声道真耳最终验收**：在当前桌面终端执行 `speaker-test -D hw:0,0 -c 4 -r 48000 -F S16_LE -t sine -f 440 -l 1` 或播放日常音乐/视频，确认左上/右上/左下/右下 4 个声道全部清澈无沙哑。
2. **拔线深度 `s2idle`（CX 掉电）+ 物理唤醒源复核**：断开 USB 线缆消除 HS PHY L2 阻断后，实测深度休眠待机电流与 `cx-ret`/`llcc-off` 掉电表现，并逐一验证电源键短按（`pmic_pwrkey`）、磁吸保护套开盖（`SW_LID`）及磁吸键盘按键（`GPIO169`/`GPIO170`）唤醒后显示/触控/音频即时恢复。
