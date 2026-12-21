# 小米平板 8（`yupei` / SM8735P）Stage 4 工程规范：Adreno 825 GPU 与 Iris 视频编解码移植

> **文档状态**：✅ **Stage 4a（内核侧）与 Stage 4b（用户态 Mesa 26.2.6 Freedreno + Turnip + 144 Hz GNOME 硬件桌面）均已实机纯 RAM 验收通过**  
> **对应分支与提交**：`yupei/stage4`（commit `b8d26f2d1`，基于 `yupei/stage3` @ `4f14e7b2a`，内核 `Linux 7.4-rc2`）  
> **核心产物**：内核补丁 `work/stage4-out/yupei-stage4a-kernel.patch` · Mesa 补丁 `work/stage4-out/yupei-adreno825.patch`  
> **目标设备**：小米平板 8（`yupei` / P82，型号 `25097RP43C`，Qualcomm SM8735P / `TunaP`，`msm-id=0x2b6`，`soc_id=694`，`miboard-id=0xa`）  
> **关联文档**：[硬件基线总表](yupei-hardware-baseline.md) · [总移植规划](yupei-porting-plan.md) · [上一阶段：Stage 3b](stage3b-adsp-power-sensors-spec.md) · [下一阶段：Stage 5](stage5-connectivity-audio-power-spec.md)  
> **安全红线**：本阶段全程仅采用 `fastboot boot` 纯内存启动且保持 `ufs@1d84000` 为 `disabled`；**严禁写入 UFS、严禁触碰 `vbmeta`/`dtbo`/A/B 槽位，严禁向仓库提交私有固件或设备隐私数据**。

---

## 一、SM8735P（`TunaP`）GPU 与视频子系统硬件审计

所有寄存器基址、中断号、电源域、时钟源、OPP 频表与 SMMU Stream ID 均从本机原厂基线 DTB（`tunap-base-0x2b6.dts`）、原厂 DTBO（`yupei-dtbo-os4.0.12.0.dts`）以及高通官方 GPL 驱动参考（`gpucc-tuna.c`、`videocc-tuna.c`、`graphics-kernel/adreno-gpulist.h`、`video-driver/driver/platform/tuna/src/msm_vidc_tuna.c`）交叉核验确认。

### 1.1 Adreno 825（`gen8_6_0`）与 Adreno 830（Pad 8 Pro）核心差异对照

| 项目 | 小米平板 8 Pro（`piano` / SM8750P） | 小米平板 8（`yupei` / SM8735P） | 工程影响 |
|---|---|---|---|
| **GPU 型号与标识** | Adreno 830（`gen8_0_0`，`0x44050001`） | **Adreno 825**（`gen8_6_0`，`0x44030000`） | 主线 `a8xx_catalog.c` 7.4-rc2 尚未收录 `0x44030000`，需新增目录项 |
| **硬件架构代次** | `ADRENO_8XX_GEN1`（3nm，3 Slices，6 CCU） | **`ADRENO_8XX_GEN1`**（4nm，**2 Slices，4 CCU**） | `max_slices = 2`，复用 Gen1 保护表/上电恢复表，独立 `nonctxt` 表 |
| **片上 GMEM 容量** | `12 MiB`（`RB_GC_GMEM_PROTECT = 0x0c000000`） | **`2432 KiB`**（`SZ_2M + SZ_256K + SZ_128K`，`RB_GC_GMEM_PROTECT = 0x02600000`） | 必须精确配置，否则 GMEM 越界会触发 GPU/SMMU 故障 |
| **抢占上下文记录** | `13536 KiB` | **`3372 KiB`**（`ctxt_record_size = 3372 * SZ_1K`） | 按 `gen8_6_0` 实值配置 `preempt_record_size` |
| **GMU 芯片修订号** | `0x8000100` | **`0x8060000`**（`ADRENO_GMU_REV(ADRENO_REV_GEN8_6_0)`） | 写入 `REG_A8XX_GMU_GENERAL_10`，决定 GMU 固件自检与 HFI 行为 |
| **所需固件集** | `gen80000_{sqe,aqe,gmu,zap}` | `gen80000_sqe.fw`、`gen80000_aqe.fw`、**`gen80600_gmu.bin`**、`gen80000_zap.mbn` | GMU 固件专属于 `gen80600`，ZAP 放板级私有路径 `qcom/sm8735/yupei/gen80000_zap.mbn` |
| **GPUCC PLL 类型** | 3nm `TAYCAN_ELU` | **4nm `LUCID_OLE`**（`clk_alpha_pll_lucid_evo_ops`） | 不可复用 `gpucc-sm8750.c`，必须移植独立 `gpucc-sm8735.c` |
| **GX 供电域与 MX 轨** | `RPMHPD_GFX` + **`RPMHPD_GMXC`** + `GPU_CC_CX_GDSC` | `RPMHPD_GFX` + `GPU_CC_CX_GDSC`（`cmd-db` 中 `gmxc.lvl` 为 16 项全 `0` 占位表，副轨实际回退至 `mx.lvl`） | 必须修复 `a6xx_gmu_rpmh_votes_init()` 用 `a6xx_gmu_rpmh_read_arc()` 识别全 `0` 占位 `gmxc.lvl`，否则 `gx_arc_votes[]` 静默全 `0` 导致二次唤醒超时 |
| **`adreno_smmu` 中断号** | `GIC_SPI 674, 678..688, ...` | **`GIC_SPI 673, 677..687, 422, 476, 574..577, 659, 661, 664..666, 668..669, 699`** | 相比 SM8750 多数中断号偏移 `-1`，严禁直接抄写 `sm8750.dtsi` |
| **UBWC 配置** | `UBWC 5.0`（`hbb = 16`） | `UBWC 5.0`（`hbb = 16`，`qcom,ubwc-mode = <5>`） | 主线 `drivers/soc/qcom/ubwc_config.c` 已自带 `qcom,sm8735`/`qcom,tunap` 映射 |
| **视频子系统 VPU** | **VPU 3.5**（4-pipe，`vpu35_4v.mbn`，带 `freerun` 时钟与 `AXI1`） | **VPU 3.3 / Iris 3.3**（**2-pipe**，`vpu30_2v.mbn`，单 `AXI0`、无 `freerun`） | 架构对齐 SM8650（`iris_vpu33_ops`），独立移植 `videocc-sm8735.c`（`LUCID_OLE`）与 `sm8735_data` |

### 1.2 GPU 子系统寄存器、电源、时钟与保留内存明细

| 节点 | MMIO 物理地址 / 大小 | 关键资源与依赖 |
|---|---|---|
| `gpu: gpu@3d00000` | `0x03d00000`（`0x6d000`，含 `RSCC @ +0x50000`）<br>`0x03d9e000`（`0x2000`，`cx_mem`） | IRQ `GIC_SPI 300`；IOMMU `<&adreno_smmu 0 0>, <&adreno_smmu 1 0>`；ICC `MASTER_GFX3D -> SLAVE_EBI1`；`nvmem-cells = <&gpu_speed_bin>` |
| `gpu_zap_shader` | 保留内存 `gpu_microcode_mem@94e9a000`（`0x2000`） | `firmware-name = "qcom/sm8735/yupei/gen80000_zap.mbn"`（PAS ID = `GPU_PAS_ID`） |
| `gxclkctl: clock-controller@3d64000` | `0x03d64000`（`0x6000`，`GX_GDSCR` 位于 `+0x4024 = 0x03d68024`） | `compatible = "qcom,sm8735-gxclkctl"`；`power-domains = <&rpmhpd RPMHPD_GFX>, <&gpucc GPU_CC_CX_GDSC>` |
| `gmu: gmu@3d6c000` | `0x03d6c000`（`0x32000`，`mmio_offset = 0x6c000`） | IRQ `304 (hfi)` / `305 (gmu)`；时钟 `ahb`/`gmu`/`cxo`/`axi`/`memnoc`/`hub`；电源域 `cx`/`gx`；IOMMU `<&adreno_smmu 5 0>`；QMP `<&aoss_qmp>`；GMU OPP `500 MHz (LOW_SVS)` / `650 MHz (SVS)` |
| `gpucc: clock-controller@3d90000` | `0x03d90000`（`0x9800`） | `LUCID_OLE` PLL0（`l=0x34, alpha=0x1555, cal_l=0x44`）；父时钟 `bi_tcxo_div2`、`GCC_GPU_GPLL0_CPH_CLK_SRC`、`GCC_GPU_GPLL0_DIV_CPH_CLK_SRC`；`RPMHPD_MX` + `RPMHPD_CX`；常开关键时钟 `0x9004/0x9008/0x90cc/0x93a4/0x93a8` |
| `adreno_smmu: iommu@3da0000` | `0x03da0000`（`0x40000`） | `compatible = "qcom,sm8735-smmu-500", "qcom,adreno-smmu", "qcom,smmu-500", "arm,mmu-500"`；`#global-interrupts = <1>`；26 路实测对齐 SPI 中断；时钟 `GPU_CC_HLOS1_VOTE_GPU_SMMU_CLK`；电源域 `GPU_CC_CX_GDSC`；`dma-coherent` |
| `qfprom: efuse@221c8000` | `0x221c8000`（`0x1000`） | `gpu_speed_bin@138`（`reg = <0x138 0x2>`, `bits = <0 9>`） |

### 1.3 Adreno 825 Speedbin 与 OPP 频压/带宽/ACD 全表

原厂 `tunap-base-0x2b6.dts` 定义了 3 组 speedbin，其中 `speed-bin = 0`（默认）与 `speed-bin = 242 (0xf2)` 频表完全一致（映射至 `BIT(0) = 0x1`，最高 `1150 MHz`），`speed-bin = 216 (0xd8)` 映射至 `BIT(1) = 0x2`（最高 `1025 MHz`）：

| 档位频率 (MHz) | 电压等级 (`opp-level`) | 峰值 DDR 带宽 (`opp-peak-kBps`) | `qcom,opp-acd-level` | `opp-supported-hw` |
|---:|---|---:|---|---|
| 264 | `RPMH_REGULATOR_LEVEL_LOW_SVS_D1` (`0x38`) | `781250` | `0xc8295ffd` | `0x3`（全 Bin） |
| 362 | `RPMH_REGULATOR_LEVEL_LOW_SVS` (`0x40`) | `5285156` | `0xc8295ffd` | `0x3`（全 Bin） |
| 510 | `RPMH_REGULATOR_LEVEL_SVS` (`0x80`) | `8171875` | `0xc02c5ffd` | `0x3`（全 Bin） |
| 644 | `RPMH_REGULATOR_LEVEL_SVS_L1` (`0xc0`) | `8171875` | `0xa82b5ffd` | `0x3`（全 Bin） |
| 688 | `RPMH_REGULATOR_LEVEL_SVS_L2` (`0xe0`) | `8171875` | `0x882b5ffd` | `0x3`（全 Bin） |
| 763 | `RPMH_REGULATOR_LEVEL_NOM` (`0x100`) | `12449218` | `0x882b5ffd` | `0x3`（全 Bin） |
| 873 | `RPMH_REGULATOR_LEVEL_NOM_L1` (`0x140`) | `16500000` | `0xa82a5ffd` | `0x3`（全 Bin） |
| 937 | `RPMH_REGULATOR_LEVEL_TURBO` (`0x180`) | `16500000` | `0x882a5ffd` | `0x3`（全 Bin） |
| 1025 | `RPMH_REGULATOR_LEVEL_TURBO_L1` (`0x1a0`) | `18597656` | `0x88295ffd` | **`0x2`（仅 Bin 1 / 216）** |
| 1050 | `RPMH_REGULATOR_LEVEL_TURBO_L0` (`0x190`) | `18597656` | `0x882a5ffd` | **`0x1`（Bin 0 / 242）** |
| 1100 | `RPMH_REGULATOR_LEVEL_TURBO_L1` (`0x1a0`) | `18597656` | `0x88295ffd` | **`0x1`（Bin 0 / 242）** |
| 1150 | `RPMH_REGULATOR_LEVEL_TURBO_L2` (`0x1b0`) | `18597656` | `0xa8285ffd` | **`0x1`（Bin 0 / 242）** |

> GMU BCM 带宽投票配置：`SH0`（`buswidth = 16`）、`MC0`（`buswidth = 4`）、`ACV`（`fixed = true, perfmode = BIT(2), perfmode_bw = 10687500`，对应 `MHZ_TO_KBPS(2736, 4)`）。

### 1.4 视频子系统（`videocc-sm8735` + `qcom-iris` VPU 3.3）明细

1. **`videocc: clock-controller@aaf0000`**（`0x10000`）：
   - 单 `LUCID_OLE` PLL0（默认 `576 MHz`：`l=0x1e, alpha=0x0, cal_l=0x44`）；
   - RCG：`video_cc_mvs0_clk_src`（`0x8000`，档位 `576 / 633 / 720 / 1014 / 1098 / 1113 / 1332 / 1600 MHz`）、`video_cc_ahb_clk_src`（`0x8018`）、`video_cc_xo_clk_src`（`0x80f4`）、`video_cc_sleep_clk_src`（`0x8110`）；
   - 分频与分支：`video_cc_mvs0_div_clk_src`（`0x80ac`，÷3）、`video_cc_mvs0c_div2_div_clk_src`（`0x8058`，÷2）、`video_cc_mvs0_clk`（`0x80a0`）、`video_cc_mvs0c_clk`（`0x804c`）、`video_cc_mvs0_shift_clk`（`0x8144`）、`video_cc_mvs0c_shift_clk`（`0x8148`）；
   - GDSC：`VIDEO_CC_MVS0C_GDSC`（`0x8034`）、`VIDEO_CC_MVS0_GDSC`（`0x808c`，`HW_CTRL_TRIGGER`，父域 `MVS0C`）；
   - 复位：`INTERFACE_BCR (0x80d8)`、`MVS0_BCR (0x8088)`、`MVS0C_BCR (0x8030)`、`MVS0_CLK_ARES (0x80a0, bit 2)`、`MVS0C_CLK_ARES (0x804c, bit 2)`、`XO_CLK_ARES (0x810c, bit 2)`；
   - 常开关键时钟：`0x80dc`（`VIDEO_CC_AHB_CLK`）、`0x8128`（`VIDEO_CC_SLEEP_CLK`）、`0x810c`（`VIDEO_CC_XO_CLK`）。
2. **`iris: video-codec@aa00000`**（`0xf0000`，IRQ `GIC_SPI 174`）：
   - 硬件代次：**Iris 3.3 / VPU 3.3**（与 SM8650 同属 `iris_vpu33_ops`，但为 **2-pipe** 架构，`num_vpp_pipe = 2`）；
   - 固件：`vpu30_2v.mbn`（板级 DT 覆写 `firmware-name = "qcom/sm8735/yupei/vpu30_2v.mbn"`），保留内存 `video_mem@95f00000`（`8 MiB`）；
   - IOMMU：`<&apps_smmu 0x1940 0>, <&apps_smmu 0x1947 0>`（`dma-coherent`）；
   - Interconnect：`MASTER_APPSS_PROC -> SLAVE_VENUS_CFG`（`cpu-cfg`）、`MASTER_VIDEO_MVP -> SLAVE_EBI1`（`video-mem`）；
   - 时钟：`GCC_VIDEO_AXI0_CLK`（`iface`）、`VIDEO_CC_MVS0C_CLK`（`core`）、`VIDEO_CC_MVS0_CLK`（`vcodec0_core`）；
   - 复位：`GCC_VIDEO_AXI0_CLK_ARES`（`bus`）、`VIDEO_CC_XO_CLK_ARES`（`xo`）、`VIDEO_CC_MVS0C_CLK_ARES`（`core`）；
   - 电源域：`VIDEO_CC_MVS0C_GDSC`（`venus`）、`VIDEO_CC_MVS0_GDSC`（`vcodec0`）、`RPMHPD_MXC`（`mxc`）、`RPMHPD_MMCX`（`mmcx`）；
   - OPP 频表（`mvs0_clk` 频率 = `mvs0_clk_src / 3`）：`192 / 240 / 338 / 366 / 444 / 533.33 MHz`。

---

## 二、用户态 Mesa 26.x 对 Adreno 825 的支持现状与 Stage 4b 集成路线

通过核查上游 Mesa GitLab 仓库（`26.0`、`26.2` 与 `main` 分支）以及参考项目 `xiaomipad-8pro-mainline-main/mesa/` 打包体系，得出以下明确结论：

1. **Ubuntu 26.04 默认 Mesa 26.0.x 与 8 Pro 所用 Mesa 26.2.6 均尚未包含 Adreno 825**：
   - `26.0` 分支中仅有占位型 `FD830` 定义；
   - `26.2` 分支已包含 `Adreno (TM) 810` 与 `Adreno (TM) 830`，但**尚未登记 `chip_id = 0xffff44030000`（Adreno 825）**；若直接运行，Freedreno/Turnip 会报 `unsupported chip_id` 并回退到 `llvmpipe`。
2. **上游 Mesa `main`（26.3-devel）已正式合入官方 Adreno 825 支持**：
   - 关键提交 **`955dffdd`**（2026-11-27，MR `!46716`，*`freedreno: Add Adreno 825`*）在 `src/freedreno/common/freedreno_devices.py` 中正式登记了 `GPUId(chip_id=0xffff44030000, name="Adreno (TM) 825")`，配置为：
     - `CHIP.A8XX`、`[a7xx_base, a7xx_gen3, a8xx_base, a8xx_gen1, a8xx_vpc_cache_med]`
     - `gmem_size = 2432 * 1024`、`num_ccu = 4`、`num_slices = 2`、`tile_align_w = 64`、`tile_align_h = 32`、`cs_shared_mem_size = 32 * 1024`、`fibers_per_sp = 64 * 2 * 32`
   - 其前置/关联上游 A8xx 关键修复提交一并确认：
     - `d6007622`（`freedreno/common: Rework gen8 VPC GMEM cache`，引入 `a8xx_vpc_cache_med`）
     - `901c006e`（`freedreno/common: fix A8XX VPC position cache size typos`）
     - `f6e1717e`（`freedreno/a8xx: Fix gen8 fibers_per_sp`）
     - `791d6d0f`（`freedreno/a8xx: Implement QCTDD10982019 for gen8`）
     - `4a8bf17d`（`freedreno,ir3: model dual wave pair dispatch of A8XX FS`）
     - `e9532f4a`（`tu/a8xx: Add and handle QCTDD11454083_indexed_draw_degenerate_prims quirk`）
3. **Stage 4b 已落地集成路线（实机验收详见第五节）**：
   - 采用 **Mesa 26.2.6（`-Dllvm=disabled`）+ 8 Pro 已验证的 10 项 A8xx/Freedreno/Turnip/ir3 补丁 + 回移上游 `d6007622`/`901c006e`/`f6e1717e`/`791d6d0f`/`955dffdd` 的 `yupei-adreno825.patch`**；
   - Stage 4b 已在纯 RAM Ubuntu 26.04 环境下通过覆盖包完成 GLES 3.2、Vulkan 1.4.354 Turnip、144 Hz 原生 GNOME Wayland 硬件合成及 GStreamer V4L2 6 路硬编解码验收（详见第五节）；后续 Stage 6 持久化落盘时沿用 `xiaomipad-8pro-mainline-main/mesa/` 同款 Ubuntu `resolute` 宿主同名 `.deb` 打包方式原位替换 `/usr/lib/aarch64-linux-gnu`。

---

## 三、Stage 4a 内核改造清单

1. **时钟与电源域驱动**：
   - 新增 `include/dt-bindings/clock/qcom,sm8735-gpucc.h` 与 `drivers/clk/qcom/gpucc-sm8735.c`（`CONFIG_SM_GPUCC_8735`）；
   - 在 `drivers/clk/qcom/gxclkctl-kaanapali.c` 中新增 `"qcom,sm8735-gxclkctl"` 匹配，并在 `Makefile` 将 `gxclkctl-kaanapali.o` 绑定到 `CONFIG_SM_GPUCC_8735`；
   - 新增 `include/dt-bindings/clock/qcom,sm8735-videocc.h` 与 `drivers/clk/qcom/videocc-sm8735.c`（`CONFIG_SM_VIDEOCC_8735`）。
2. **Adreno 825 GPU 与 GMU 驱动（`drm/msm`）**：
   - 在 `drivers/gpu/drm/msm/adreno/a8xx_catalog.c` 中新增 `a825_nonctxt_regs` 与 `0x44030000`（Adreno 825 / `gen8_6_0`）目录项（`gmem = SZ_2M + SZ_256K + SZ_128K`、`max_slices = 2`、`gmu_chipid = 0x8060000`、`preempt_record_size = 3372 * SZ_1K`、`zapfw = "gen80000_zap.mbn"`、speedbin `0/242 -> 0`, `216 -> 1`）；
   - 在 `drivers/gpu/drm/msm/adreno/a6xx_gmu.c` 中修复三处上游 SM8735/A8xx 实锤缺陷：
     1. `a6xx_gmu_rpmh_votes_init()`：由裸 `cmd_db_read_aux_data("gmxc.lvl", NULL)` 改为 `a6xx_gmu_rpmh_read_arc("gmxc.lvl", &gmxc_count)`，正确识别并跳过 SM8735P AOP `cmd-db` 中全 `0` 占位的 `gmxc.lvl`（`addr=0x300d0`，16 项全 `0`），回退至 `mx.lvl`；
     2. `a6xx_gmu_pdev_bind()`：不再静默丢弃 `a6xx_gmu_pwrlevels_probe(gmu)` 的返回值，避免投票表构造失败时静默留下全 `0` 投票表；
     3. `a6xx_gmu_rpmh_dep_votes_init()`：将依赖投票高 18 位掩码由 `(0x3fff << 14)` 修正为 `(0x3ffffU << 14)`（`0xffffc000`），与高通 `adreno_gen8_rpmh.c` 的 `FIELD_PREP(GENMASK(31, 14), 0x3FFFF)` 对齐。
3. **Iris VPU 3.3 驱动（`qcom-iris`）**：
   - 在 `drivers/media/platform/qcom/iris/iris_platform_vpu3x.c`、`iris_platform_common.h` 与 `iris_probe.c` 中新增 `sm8735_data`（`qcom,sm8735-iris`，复用 `iris_vpu33_ops`、`num_vpp_pipe = 2`、`vpu30_2v.mbn`）。
4. **设备树（`sm8735.dtsi` & `sm8735-xiaomi-yupei.dts`）**：
   - 在 `sm8735.dtsi` 中补齐 `qfprom@221c8000`（`gpu_speed_bin`）、`gpu@3d00000`（含 12 档 OPP 与 `gpu_zap_shader`）、`gxclkctl@3d64000`、`gmu@3d6c000`、`gpucc@3d90000`、`adreno_smmu@3da0000`、`iris@aa00000`、`videocc@aaf0000`；
   - 在 `sm8735-xiaomi-yupei.dts` 中启用 `&gpu`、`&gpu_zap_shader` 与 `&iris` 并指定板级私有固件路径，同时继续保持 `&ufs_mem_hc` / `&ufs_mem_phy` 为 `disabled`。

---

## 四、Stage 4a 实机纯 RAM 验证结果（全部通过）

测试镜像：`work/stage4-out/boot-yupei-stage4a-gpu-ram.img`（纯内存 `fastboot boot`，`ufs@1d84000` 保持 `disabled`，提交 `b8d26f2d1`，补丁 `work/stage4-out/yupei-stage4a-kernel.patch`，完整捕获日志见 `work/stage4-out/stage4a-final-capture.txt`）。

### 4.1 GMU 二次唤醒超时根因闭环记录
- **故障现象**：早期测试中开机首次启动 GPU（Boot 0，`t=2.21s`）成功，但首次自动休眠并经过 `rpmhpd_sync_state()`（`t=2.656s`）后，第 2/3/4 次唤醒发送 `HFI_H2F_MSG_GX_BW_PERF_VOTE` 必然超时，并伴随 `Timeout waiting for GMU OOB set GPU_SET: 0x4` 与 `HAL_clk_ValidateRegTimeout (0x0073008c)`。
- **实机诊断证据**：通过只读探针抓出 SM8735P 的 `cmd-db` 原始表与 `rpmhpd_sync_state()` 时间线，实锤：
  - `gmxc.lvl`（`addr=0x300d0`）在 SM8735P 上为 16 项全 `0` 占位表；
  - 上游旧代码因未校验非零长度而误选 `gmxc.lvl`，导致 `a6xx_gmu_pwrlevels_probe()` 返回 `-22 (-EINVAL)` 且返回值被静默忽略，**`gmu->gx_arc_votes[0..11]` 全部为 `0x00000000`**；
  - Boot 0 仅因早于 `t=2.656s` 的 `rpmhpd_sync_state()`（`gfx.lvl` 仍被 HLOS 钳位在 `active=11`）而侥幸通过；`sync_state` 将 `gfx.lvl` 释放归零后，GMU 发送全 `0` 投票无法拉起 `VDD_GFX`，导致 `GX_CLKCTL`（`0x3d64000`）掉电全读 `0` 并锁相超时。
- **修复效果**：合入上述 `a6xx_gmu.c` 三项修复后，连续 3 轮冷启动/休眠/唤醒 + IB 提交全部零超时、零报错通过。

### 4.2 关键验收数据汇总

| 验收项目 | 实测结果 | 状态 |
|---|---|---|
| **设备节点** | `/dev/dri/card1`、`/dev/dri/renderD128`、`/dev/video0`、`/dev/video1`、`/dev/fastrpc-adsp-secure`、`/dev/nvt-thp-spi0.0`、`/dev/hidraw0` | ✅ 通过 |
| **GPU 参数 (`DRM_IOCTL_MSM_GET_PARAM`)** | `CHIP_ID=0xf244030000`（Bin 0）、`GMEM_SIZE=0x260000`（2432 KiB）、`MAX_FREQ=1150 MHz`、`HIGHEST_BANK_BIT=16`、`RAYTRACING=1`、`NR_RINGS=12` | ✅ 通过 |
| **GMU 固件与多轮休眠唤醒** | `gen80600_gmu.bin` v5.4.1；Run 1（`SUSPENDS=1`）→ `suspended` → Run 2（`SUSPENDS=2`）→ `suspended` → Run 3（`SUSPENDS=3`），3 轮 `CP_NOP`（`hdr=0x70100001`）`GEM_SUBMIT` + `WAIT_FENCE fence=1 RETIRED OK!` | ✅ 通过 |
| **GPU DVFS 实时调频** | `available_frequencies`: 11 档 `264–1150 MHz`；测试后 `cur_freq = 644000000`（GMU 动态调频生效） | ✅ 通过 |
| **Iris VPU 3.3 硬编解码** | `/dev/video0`（解码 `H264/HEVC/VP90/AV01 -> NV12/Q08C/P010/Q10C`）`REQBUFS + STREAMON OK`（`vpu30_2v.mbn` 经 TZ PAS 启动成功）；`/dev/video1`（编码 `NV12/Q08C -> H264/HEVC`）就绪 | ✅ 通过 |
| **Stage 3a / 3b 回归与内核清洁度** | `msmdrmfb` 3200×2136 `connected`、`ktz8866-backlight` 正常、`adsp running`、`xiaomi-qbg-battery`（`P82_9200mah_45w`）正常、`devices_deferred` 为空；**0 条 GMU 超时、0 条 OOB 超时、0 条 CP Fault、0 条 SMMU Fault** | ✅ 通过 |

---

## 五、Stage 4b 用户态 Mesa 26.2.6 构建与实机硬件桌面验收（全部通过）

### 5.1 构建配置与补丁栈

- **上游基线**：官方 `mesa-26.2.6.tar.xz`（Tag `mesa-26.2.6`，Commit `8e87a503ebd91408c88596d1b9eeb5f4c0b2088d`，SHA-256 `b9436b3e1a8be76fbd4823dc884f90596ab7c6ac5e1867a305e66ffccfb31a92`）。
- **构建方式**：WSL2 x86_64 宿主 16 核交叉编译（`aarch64-linux-gnu-gcc 13.3.0` + `Meson 1.9.2` + Ubuntu 26.04 `resolute` ARM64 最小开发 sysroot，`--optimization=2 -Db_ndebug=true -Dllvm=disabled -Dgallium-drivers=freedreno,softpipe -Dvulkan-drivers=freedreno -Dfreedreno-kmds=msm -Dplatforms=wayland,x11 -Degl=enabled -Dgbm=enabled -Dglx=dri -Dglvnd=enabled -Dspirv-tools=disabled`）。禁用 LLVM 既避免冗余 50 MiB 依赖，也使 Freedreno/Turnip（`ir3` 后端）零 SVE/LLVM 兼容隐患；关闭可选 `libxcb-keysyms` 依赖后，全部 `.so` 相对 Ubuntu 26.04 SquashFS 实现 **0 缺失依赖**。
- **应用补丁集**（全部 `--fuzz=0` 无冲突合入）：
  1. 复用 8 Pro 已验证的 10 项 A8xx / Freedreno / Turnip / ir3 稳定性补丁（排除 8 Pro 专属 `freedreno-a830v1.patch`）：`piano-fixes.patch`、`turnip-a8xx-runtime-unroll.patch`、`turnip-ssbo-wide-reads.patch`、`turnip-a8xx-word-reuse.patch`、`freedreno-thread-safe-tex-seqno.patch`、`freedreno-explicit-sync.patch`、`freedreno-syncobj-fd.patch`、`ir3-relative-const-alias.patch`、`ir3-float-helper-order.patch`、`ir3-float-saturation.patch`；
  2. 新增本机 Adreno 825 回移补丁 **`work/stage4-out/yupei-adreno825.patch`**（SHA-256 `cf7fbf0c8f3e96ed0f7e47689ee6c66cf587a567aa24928cf71e8afcd025987e`），整合上游 `d6007622`、`901c006e`、`f6e1717e`、`791d6d0f`（`QCTDD10982019` per-wave pvtmem 双倍尺寸修复）与 `955dffdd`（登记 `GPUId(chip_id=0xffff44030000, name="Adreno (TM) 825")`，`num_ccu=4`、`num_slices=2`、`a8xx_vpc_cache_med`、`fibers_per_sp=64*2*32`，2432 KiB GMEM 由内核 `DRM_IOCTL_MSM_GET_PARAM` 动态上报）。
- **离线单元测试**：`check-device-a825` 验证 speedbin `0 / 216 / 242 / 0xffff` 均精确匹配 `Adreno (TM) 825`（`chip=8, num_ccu=4, num_slices=2, sysmem_vpc_pos=48 KiB, gmem_vpc_bv_pos=24 KiB, double_pvtmem_size_quirk=1`），未知 ID 正确拒绝。
- **导出产物清单**（详见 `work/stage4-out/yupei-mesa-26.2.6-manifest.txt`）：
  - `work/stage4-out/yupei-adreno825.patch`（Adreno 825 + QCTDD10982019 回移补丁）
  - `work/stage4-out/build-yupei-mesa.sh` 与 `work/stage4-out/setup-resolute-sysroot.py`（可复现 ARM64 交叉构建脚本）
  - `work/stage4-out/yupei-mesa-26.2.6-arm64.tar.gz`（7.4 MiB 裁剪后运行时覆盖包，含 GLVND/GBM/EGL/GLX/Freedreno/Turnip 库与 `freedreno_icd.json`）
  - `work/stage4-out/{egl-smoke,shared-context-stress,vk-smoke,vk-smoke.c}`（ARM64 实机验证工具集）
  - `work/stage4-out/boot-yupei-stage4b-ubuntu-ram.img`（纯 RAM 启动镜像，`ufs@1d84000` 保持 `disabled`）

### 5.2 Stage 4b 实机纯 RAM 桌面与 GPU 验收数据汇总

测试镜像：`work/stage4-out/boot-yupei-stage4b-ubuntu-ram.img`（纯内存 `fastboot boot`，经 USB NCM HTTP 挂载 Ubuntu 26.04 LTS SquashFS 并覆盖安装 Mesa 26.2.6，完整日志见 `work/stage4-out/stage4b-mesa-desktop-capture.txt`）。

| 验收项目 | 实测结果 | 状态 |
|---|---|---|
| **动态库 `ldd` 依赖核查** | `libEGL_mesa.so.0`、`libGLX_mesa.so.0`、`libgallium-26.2.6.so`、`libgbm.so.1`、`gbm/dri_gbm.so`、`libvulkan_freedreno.so` 全部 `OK (0 missing)` | ✅ 通过 |
| **OpenGL ES / EGL 硬件渲染 (`egl-smoke`)** | `renderer=Adreno (TM) 825`、`version=OpenGL ES 3.2 Mesa 26.2.6`、`pixel=51,153,229,255`、`render_readback=PASS`（非 `llvmpipe`） | ✅ 通过 |
| **多线程共享上下文压力测试 (`shared-context-stress`)** | `renderer=Adreno (TM) 825`、`contexts=4000 buffers=1943168 shared_context_stress=PASS`（0 崩溃、0 GPU 挂死） | ✅ 通过 |
| **Vulkan 1.4 硬件渲染 (`vk-smoke` / Turnip)** | `device[0]: name="Adreno (TM) 825" type=1 vendorID=0x5143 deviceID=0x44030000 api=1.4.354 driverName="turnip Mesa driver" driverInfo="Mesa 26.2.6"`，`vulkan_queue_submit_fence=PASS` | ✅ 通过 |
| **GNOME Wayland 144 Hz 硬件合成** | `gnome-shell` 日志 `Created gbm renderer for '/dev/dri/card1'`、`GPU /dev/dri/card1 selected primary from builtin panel presence`、`Obtained a high priority EGL context`；输出分辨率 `3200x2136 @ 144.00 Hz`；`/proc/<pid>/maps` 仅映射 `libgallium-26.2.6.so` / `libEGL_mesa.so.0.0.0` / `libgbm.so.1.0.0` / `dri_gbm.so`，**零 `libLLVM` 映射** | ✅ 通过 |
| **GStreamer Iris VPU 3.3 硬编解码枚举** | `gst-inspect-1.0` 自动识别全部 6 个硬件 V4L2 编解码器：`v4l2av1dec`、`v4l2h264dec`、`v4l2h265dec`、`v4l2vp9dec`、`v4l2h264enc`、`v4l2h265enc` | ✅ 通过 |
| **全机外设回归与内核清洁度** | `ktz8866-backlight`（`1390/2047`）、`adsp running`、`upower` `xiaomi-qbg-battery`（`P82_9200mah_45w`）、`yupei-thp-finger` 触控、Nanosic 键盘/触控板（`/dev/hidraw0..1`）、GPU DVFS 11 档 `264–1150 MHz` 均正常；`dmesg` **0 条 GMU 超时、0 条 OOB 超时、0 条 hangcheck/recover、0 条 CP/SMMU 故障、0 条 SIGILL/段错误**；确认 `UFS_DISABLED_CONFIRMED` | ✅ 通过 |

### 5.3 实机目视验收顺带发现的 Ubuntu 26.04 首次向导交接缺陷
- **现象**：首次开机完成 `gnome-initial-setup` 创建用户后，屏幕仍停留在无 Dock、无应用的 `--mode=initial-setup` 背景页。
- **根因**：纯 RAM 环境下 `/tmp/.X11-unix` 未以 `root:root 1777` 预创建，导致首次向导进程（UID `60578`）以自身属主建目录，交接给新建用户（UID `1000`）时 `gnome-shell` 报 `Wrong ownership for directory "/tmp/.X11-unix"` 拒绝拉起 XWayland 并退回空白向导会话（与 GPU/Mesa 无关）。
- **在线修复与固化**：将 `/tmp/.X11-unix` 修正为 `root:root 1777` 并重启 `gdm3` 后，立即进入完整 `--mode=ubuntu` 桌面（`gnome-shell` UID `1000` 仅映射 `libgallium-26.2.6.so`/`libEGL_mesa`/`libgbm`/`dri_gbm.so`，零 `libLLVM`）。后续 RAM overlay 与持久化镜像需通过 `tmpfiles.d` 预先确保 `/tmp/.X11-unix` 属主为 `root:root 1777`。
