# Stage 2 与 Stage 3a 技术规格与实机验收：外设总线、纯 RAM Ubuntu 桌面与原生 144 Hz 显示

> **文档状态**：✅ **Stage 2a、Stage 2b 与 Stage 3a 均已实机纯 RAM 验收通过**  
> **对应分支与提交**：
> - Stage 2a / 2b：`yupei/stage2`（commit `7b9863977`，补丁 `work/stage2-out/yupei-stage2a-kernel.patch`）
> - Stage 3a：`yupei/stage3` 中间提交 `e11cd4705`（补丁 `work/stage3-out/yupei-stage3a-kernel.patch`）  
> **目标机型**：小米平板 8（`yupei` / P82，型号 `25097RP43C`，SM8735P / TunaP，`msm-id=0x2b6`，`miboard-id=0xa`）  
> **关联文档**：[硬件基线总表](yupei-hardware-baseline.md) · [总移植规划](yupei-porting-plan.md) · [上一阶段：Stage 1](stage1-bringup-spec.md) · [下一阶段：Stage 3b](stage3b-adsp-power-sensors-spec.md)

---

## 一、Stage 2a：SoC 总线、UFS 只读探盘与核心输入/背光外设（`7b9863977`）

### 1.1 安全推进策略
在功能与稳定性成熟前，严格坚持 **零写入 UFS** 红线：
- 主板级设备树 `sm8735-xiaomi-yupei.dts` 始终保持 `&ufs_mem_hc` / `&ufs_mem_phy` 为 `disabled`；
- 仅新增独立只读诊断设备树 `sm8735-xiaomi-yupei-ufs-ro-diag.dts` 与配置 `yupei-stage2-ro.config`，专门用于监督下的纯内存 UFS 只读探盘验证，验完即切回 UFS 禁用的日常 RAM 调试流。

### 1.2 内核改动清单（共 11 个文件）

| 模块 | 新增/修改文件 | 核心硬件与配置细节 |
|---|---|---|
| **Interconnect 总线带宽** | `drivers/interconnect/qcom/sm8735.c` + `qcom,sm8735-rpmh.h` | 独立移植 SM8735 全套 BCM / NoC 节点（2373 行），为 UFS、DPU、GPU 与 ADSP 提供准确带宽投票 |
| **PMIC 稳压器** | `drivers/regulator/qcom-rpmh-regulator.c` | 新增 `qcom,pmxr2230-rpmh-regulators`（`pmxr2230_vreg_data`：`smps1..3` + `ldo1..23`），并在板级 DTS 配置 `vreg_l2b..l23b` 与 `pm8550vs_f` `l1f`/`l3f` |
| **SMMU、GIC ITS 与 UFS** | `sm8735.dtsi` + `sm8735-xiaomi-yupei-ufs-ro-diag.dts` | 接入 `apps_smmu@15000000`、`ufs_mem_hc@1d84000`（UFS 4.0 MCQ）与 PHY |
| **QUPv3 Wrapper 1 与外设** | `sm8735.dtsi` + `sm8735-xiaomi-yupei.dts` | 启用 `gpi_dma1`、`qupv3_1@ac0000`：`i2c2@a88000`（副 KTZ8866 `@0x11`）、`i2c6@a98000`（主 KTZ8866 `@0x11`，`HWEN=TLMM GPIO26`）、`spi4@a90000`（Novatek NT36532E，IRQ `GPIO78`，`lcd-id` `GPIO27`）、`i2c5@a94000`（Nanosic WN8030 `@0x4c`，`status=GPIO169`，`data/IRQ=GPIO170`，`reset=GPIO189`，`sleep=GPIO126`） |
| **物理按键与霍尔开关** | `sm8735-xiaomi-yupei.dts` | `gpio-keys` 接入 `pmxr2230` GPIO6（`KEY_VOLUMEUP`）、`TLMM GPIO134`（`SW_LID` 霍尔盖板）、`TLMM GPIO46`（`SW_TABLET_MODE`） |

### 1.3 Stage 2a 实机验收汇总（`work/stage2-out/stage2-ufs-ro-niobe-capture.txt`）
- **UFS 4.0 只读探盘**：`ufshcd-qcom 1d84000.ufs` 正常枚举海力士 **`HN8T171EJKX151`** 全部 LUN（`0:0:0:0..5` 及保留 LUN），无 I/O 报错与掉盘，全程只读未执行任何写操作。
- **双 KTZ8866 背光**：`/sys/class/backlight/ktz8866-backlight` 注册成功（`max_brightness=2047`），实测动态调节 `1390 → 600 → 1390` 屏幕亮度平滑响应。

---

## 二、Stage 2b：触控/键盘固件验证与纯 RAM Ubuntu 26.04 首启（含 SVE 排障）

### 2.1 输入外设实机验收（`work/stage2b-out/stage2b-input-capture.txt`）
- **Novatek NT36532E 触控**：自动识别 `lcd-id 0 (csot)` 并加载 `novatek/yupei/novatek_nt36532_yupei_fw_csot.bin`；运行用户态守护 `yupei-thp-finger` + 本机标定 `yupei-csot-calibration.json`，`reset-to-REK 128 ms`、`first-frame 158 ms`、`first-frame-to-NORMAL_RUN 0 ms`，注册虚拟触摸屏 `width=32000 height=21360`（0 stalls / 0 invalid）。
- **Nanosic WN8030 磁吸键盘**：加载 `nanosic/yupei/MCU_Upgrade.bin`，正常注册 I2C HID 设备 `0018:15D9:00A3`（`Xiaomi Keyboard`、`Xiaomi Keyboard Mouse` 触控板、`/dev/hidraw0`）及 `Xiaomi Keyboard Tablet Mode`。

### 2.2 纯 RAM Ubuntu 26.04 首启与 SM8735P 无 SVE/SVE2 排障闭环
- **启动架构**：镜像 `work/stage2b-out/boot-yupei-stage2b-ubuntu-ram.img` 经 USB NCM HTTP 拉取 Ubuntu 26.04 LTS（`Resolute Raccoon`）SquashFS 并叠加纯内存可写层，全程零接触 UFS，顺利进入 `systemd` + `gdm3` + GNOME Shell 桌面（验收日志：`work/stage2b-out/stage2b-ubuntu-ram-capture.txt`）。
- **核心排障记录（LLVM `SIGILL`）**：
  - **故障现象**：早期在 `simpledrm` + `llvmpipe` 软件渲染下启动 GNOME，`gnome-shell` 反复触发 `SIGILL`（`status=4/ILL`）无法进入桌面。
  - **实机根因**：查阅 `/proc/cpuinfo`（`work/stage2b-out/gnome-sigill-diag.txt`），SM8735P 核心 `MIDR` 暴露为 `0x410fd811`（ARMv9.2 Cortex-A720），但运行态 `Features` 中**不存在 `sve` / `sve2`**（被硬件/Gunyah EL2 屏蔽）。Ubuntu 26.04 自带的 LLVM 按 `MIDR` 将本机识别为 `cortex-a720` 并默认生成 SVE/SVE2 向量指令，执行时立即触发非法指令异常。
  - **解决方案与后续演进**：
    1. **Stage 2b–3b 软件渲染阶段**：通过 `gdm.service.d/50-yupei-llvmpipe.conf` 以 `LD_PRELOAD` 加载 `/usr/local/libexec/piano/libyupei-llvm-generic.so` 垫片，强制 LLVM 回退至 `generic` 目标架构，彻底消除 `SIGILL`，使 GNOME Shell 稳定运行；
    2. **Stage 4b 硬件渲染阶段**：启用 Adreno 825 硬件加速并以 `-Dllvm=disabled` 交叉构建 Mesa 26.2.6 后，`gnome-shell` 进程不再映射 `libLLVM`，彻底摆脱 `llvmpipe` 与 SVE 兼容限制（但系统内其他引入 LLVM JIT 的第三方程序仍需留意本机无 SVE/SVE2 特性）。

---

## 三、Stage 3a：原生双 DSI DSC 144 Hz 显示管线（`e11cd4705`）

### 3.1 内核移植清单（共 17 个文件）
1. **显示时钟控制器**：新增 `include/dt-bindings/clock/qcom,sm8735-dispcc.h` 与 `drivers/clk/qcom/dispcc-sm8735.c`（2120 行）。
2. **DPU 12.3 与 MDSS/SMMU/UBWC**：
   - 新增 `drivers/gpu/drm/msm/disp/dpu1/catalog/dpu_12_3_sm8735.h`（硬件修订 `0xc0030000`），接入 `dpu_hw_catalog.c`、`dpu_kms.c` 与 `msm_mdss.c`；
   - 在 `drivers/iommu/arm/arm-smmu/arm-smmu-qcom.c` 与 `drivers/soc/qcom/ubwc_config.c` 中注册 `qcom,sm8735` / `qcom,tunap`（UBWC 5.0，`hbb = 16`）。
3. **4nm DSI PHY v5.2**：在 `drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c` 新增 `dsi_phy_4nm_8735_cfgs`（`io_start = { 0xae95000, 0xae97000 }`，`quirks = DSI_PHY_7NM_QUIRK_V5_2`，`restore_slave_pll = true`）。
4. **面板驱动**：在 `drivers/gpu/drm/panel/panel-novatek-nt36532.c` 新增 `xiaomi,yupei-nt36532`，支持两款二供面板：
   - ID Low：华星光电 **`p82 42-02-0a (CSOT)`**（`esd_cfg = 0x20`，**`rate_b2_first = true`**，3200×2136 @ 90/120/144 Hz）；
   - ID High：京东方 **`p82 35-02-0b (BOE)`**（`esd_cfg = 0x00`）。
5. **设备树配置**：在 `sm8735.dtsi` 补齐 `mdss@ae00000`、`mdss_mdp@ae01000`、`mdss_dsi0/1`、`mdss_dsi0/1_phy`；在 `sm8735-xiaomi-yupei.dts` 启用双 DSI 同步模式（`qcom,dual-dsi-mode`、`qcom,master-dsi`、`qcom,sync-dual-dsi`），填入原厂板级 D-PHY 时序 `qcom,phy-timings` 与 `qcom,phy-hstx-strength = <0xff>`，并绑定 `panel_vsp`（`GPIO10`）/`panel_vsn`（`GPIO11`）/`reset`（`GPIO14`）/`backlight`。

### 3.2 核心排障闭环：4nm 双 DSI PHY v5.2 初期黑屏根因与修复
- **故障现象**：Stage 3a 初版镜像能成功探测 `msm_dpu` 与 `p82 42-02-0a (CSOT)`，但接管显示后屏幕黑屏。
- **寄存器比对诊断**：通过纯内存 `devmem` 对比原厂亮屏态（`work/stage3-out/regs-boot-working.txt`）与主线黑屏态（`work/stage3-out/regs-stage3a-black.txt`），锁定两处寄存器差异：
  1. 主 PHY（`PHY0 @ 0xae95000`）未开启向从 PHY（`PHY1 @ 0xae97000`）输出参考时钟的使能位（`REG_DSI_7nm_PHY_CMN_CTRL_5 @ 0xae951b0` 未写入 `0x07`）；
  2. 从 PHY 未同步写入主 PLL 的镜像配置（`dsi_pll_v7_2_program_slave()` 仅被 `DSI_PHY_7NM_QUIRK_V7_2` 触发，漏掉了同样采用双 PHY 绑定且声明 `restore_slave_pll = true` 的 4nm v5.2）。
- **核心修复**（`drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c`）：
  - 在 `dsi_pll_7nm_vco_prepare()` 与 `dsi_7nm_set_usecase()` 两处将条件由仅判断 `DSI_PHY_7NM_QUIRK_V7_2` 扩展为 `(quirks & DSI_PHY_7NM_QUIRK_V7_2) || restore_slave_pll`。

### 3.3 Stage 3a 实机验收汇总（`work/stage3-out/stage3a-fix1-capture.txt` & `stage3-ubuntu-ram-capture.txt`）

| 验收项目 | 实测值 | 状态 |
|---|---|---|
| **DRM / 帧缓冲** | `dpu hardware revision: 0xc0030000`；`card1-DSI-1: connected`（3200×2136 @ 90/120/144 Hz）；`fb0: msm-kmsdrmfb (3200,2136)` | ✅ 通过 |
| **关键 PHY/DSI 寄存器** | `PHY0/PHY1 CLK_CFG0 = 0x51`；`PHY0 CMN_CTRL_5 = 0x07`；`DSI0/DSI1 CLK_STATUS = 0x008047C3`；`DSI0/DSI1 CTRL = 0x1F3` | ✅ 通过 |
| **视觉与背光验证** | 写入红/绿/蓝/白彩条至 `/dev/fb0` 左右半屏无缝同步清晰显示；`ktz8866-backlight` 实测平滑调光至 `1800/2047`；纯 RAM Ubuntu 26.04 GNOME 桌面在原生 `msm-kmsdrmfb` 下正常渲染显示 | ✅ 通过 |
