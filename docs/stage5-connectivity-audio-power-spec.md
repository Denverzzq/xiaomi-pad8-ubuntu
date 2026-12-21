# 小米平板 8（`yupei` / SM8735P）Stage 5 无线、音频与电源休眠工程规格

> **文档状态**：🔄 **三路硬件调研完成，待从干净基线切出 `yupei/stage5` 启动实施**  
> **目标机型**：小米平板 8（代号 `yupei`，型号 `25097RP43C`，SoC **SM8735P / TunaP**，`msm-id=0x2b6`，`soc_id=694`，`miboard-id=0xa`）  
> **起点基线**：当前仓库干净位于 `yupei/stage4`（Stage 4a 零错误提交 `b8d26f2d1`，内核 `Linux 7.4-rc2`），启动 Stage 5a 编码时由此切出 `yupei/stage5` 分支  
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

1. **Stage 5a（当前先跑）**：创建 `yupei/stage5` 分支 → 落位共享 `gpi_dma2`/`qupv3_2` 底座 + `pm8550vs@6` + 供电轨 → 实机验证 **蓝牙 `hci0` 扫描** 与 **WPSS `running` + QRTR/QMI 探活**。
2. **Stage 5b**：5b-1 纯 DMIC 录音验收 → 5b-2 提取解析 `sipa.bin` + 4 颗 SIA9187 静音 I2C ID 验证 → 5b-3 精简 `snd-soc-sia91xx.c` + 低音量 4 声道安全发声验收。
3. **Stage 5c**：5c-1 `s2idle` 电源域/唤醒源 + `i2c11` 只读探测 + `rtcwake` 与物理唤醒验收 → 5c-2 `xiaomi_qbg` 可选 80% 电池保护 + 9V PD → 5c-3 `bq25960` 阶梯快充实机验收。
4. **Stage 5a+（Wi-Fi 专项）**：在蓝牙/音频/快充/休眠全部稳定后，基于 5a 实机拿到的 WPSS QMI 探活结果专项攻关 `ath12k` WCN7750 Hybrid-AHB 驱动。
