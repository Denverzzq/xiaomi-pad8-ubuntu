# Stage 4 ：Adreno 825 GPU 与 Iris VPU 3.3 视频编解码移植

> [!NOTE]
> **文档状态**：Stage 4a 离线硬件审计与内核设计已完成，待实机纯 RAM 验收后补录实测数据。  
> **目标设备**：小米平板 8（`yupei` / P82，Qualcomm SM8735P / `TunaP`，`msm-id=0x2b6`，`soc_id=694`，`miboard-id=0xa`）  
> **内核基线**：Linux `7.4-rc2`（分支 `yupei/stage4`，基于已通过 Stage 1–3b 验收的 `yupei/stage3` @ `4f14e7b2a`）

> [!WARNING]
> 本阶段全程仅通过 `fastboot boot` 纯内存启动，且保持 `ufs@1d84000` 为 `disabled`；**严禁写入 UFS、严禁触碰 `vbmeta` / `dtbo` / A/B 槽位，严禁向仓库提交私有固件或设备隐私数据**。

---

## 1. SM8735P GPU 与视频子系统硬件审计

下列寄存器基址、中断号、电源域、时钟源、OPP 频表与 SMMU Stream ID 均从原厂基线 DTB（`tunap-base-0x2b6.dts`）、原厂 DTBO（`yupei-dtbo-os4.0.12.0.dts`）及高通官方 GPL 参考驱动（`gpucc-tuna.c`、`videocc-tuna.c`、`graphics-kernel/adreno-gpulist.h`、`msm_vidc_tuna.c`）交叉核验确认。

### 1.1 Adreno 825（`gen8_6_0`）与 Adreno 830（Pad 8 Pro）核心差异

| 项目 | Pad 8 Pro（`piano` / SM8750P） | Pad 8（`yupei` / SM8735P） | 工程影响 |
|---|---|---|---|
| **GPU 型号与标识** | Adreno 830（`gen8_0_0`，`0x44050001`） | **Adreno 825**（`gen8_6_0`，`0x44030000`） | 7.4-rc2 `a8xx_catalog.c` 尚未收录 `0x44030000`，需新增目录项 |
| **硬件架构代次** | `ADRENO_8XX_GEN1`（3nm，3 Slices，6 CCU） | **`ADRENO_8XX_GEN1`**（4nm，**2 Slices，4 CCU**） | `max_slices = 2`，复用 Gen1 保护表/上电恢复表，独立 `nonctxt` 表 |
| **片上 GMEM 容量** | `12 MiB`（`RB_GC_GMEM_PROTECT = 0x0c000000`） | **`2432 KiB`**（`SZ_2M + SZ_256K + SZ_128K`，`RB_GC_GMEM_PROTECT = 0x02600000`） | 必须精确配置，否则 GMEM 越界将触发 GPU/SMMU 故障 |
| **抢占上下文记录** | `13536 KiB` | **`3372 KiB`**（`ctxt_record_size = 3372 * SZ_1K`） | 按 `gen8_6_0` 实值配置 `preempt_record_size` |
| **GMU 芯片修订号** | `0x8000100` | **`0x8060000`**（`ADRENO_GMU_REV(ADRENO_REV_GEN8_6_0)`） | 写入 `REG_A8XX_GMU_GENERAL_10`，决定 GMU 固件自检与 HFI 行为 |
| **所需固件集** | `gen80000_{sqe,aqe,gmu,zap}` | `gen80000_sqe.fw`、`gen80000_aqe.fw`、**`gen80600_gmu.bin`**、`gen80000_zap.mbn` | GMU 固件专属于 `gen80600`；ZAP 放板级私有路径 `qcom/sm8735/yupei/gen80000_zap.mbn` |
| **GPUCC PLL 类型** | 3nm `TAYCAN_ELU` | **4nm `LUCID_OLE`**（`clk_alpha_pll_lucid_evo_ops`） | 不可复用 `gpucc-sm8750.c`，必须移植独立 `gpucc-sm8735.c` |
| **GX 供电域与 MX 轨** | `RPMHPD_GFX` + **`RPMHPD_GMXC`** + `GPU_CC_CX_GDSC` | `RPMHPD_GFX` + **`RPMHPD_MXC`** + `GPU_CC_CX_GDSC`（无 `gmxc.lvl`） | 主线 `a6xx_gmu.c` 已自动检测 `gmxc.lvl` 缺失并回退至 `mx.lvl`；`gxclkctl` 复用 `gxclkctl-kaanapali.c` 并新增 `qcom,sm8735-gxclkctl` |
| **`adreno_smmu` 中断号** | `GIC_SPI 674, 678..688, ...` | **`GIC_SPI 673, 677..687, 422, 476, 574..577, 659, 661, 664..666, 668..669, 699`** | 相比 SM8750 多数中断号偏移 `-1`，严禁直接沿用 `sm8750.dtsi` |
| **UBWC 配置** | `UBWC 5.0`（`hbb = 16`） | `UBWC 5.0`（`hbb = 16`，`qcom,ubwc-mode = <5>`） | 主线 `drivers/soc/qcom/ubwc_config.c` 已自带 `qcom,sm8735` / `qcom,tunap` 映射 |
| **视频子系统 VPU** | **VPU 3.5**（4-pipe，`vpu35_4v.mbn`，含 `freerun` 时钟与 `AXI1`） | **VPU 3.3 / Iris 3.3**（**2-pipe**，`vpu30_2v.mbn`，单 `AXI0`、无 `freerun`） | 架构对齐 SM8650（`iris_vpu33_ops`），独立移植 `videocc-sm8735.c`（`LUCID_OLE`）与 `sm8735_data` |

### 1.2 GPU 子系统寄存器、电源、时钟与保留内存明细

| 节点 | MMIO 物理地址 / 大小 | 关键资源与依赖 |
|---|---|---|
| `gpu: gpu@3d00000` | `0x03d00000`（`0x6d000`，含 `RSCC @ +0x50000`）；`0x03d9e000`（`0x2000`，`cx_mem`） | IRQ `GIC_SPI 300`；IOMMU `<&adreno_smmu 0 0>, <&adreno_smmu 1 0>`；ICC `MASTER_GFX3D -> SLAVE_EBI1`；`nvmem-cells = <&gpu_speed_bin>` |
| `gpu_zap_shader` | 保留内存 `gpu_microcode_mem@94e9a000`（`0x2000`） | `firmware-name = "qcom/sm8735/yupei/gen80000_zap.mbn"`（PAS ID = `GPU_PAS_ID`） |
| `gxclkctl: clock-controller@3d64000` | `0x03d64000`（`0x6000`，`GX_GDSCR` 位于 `+0x4024 = 0x03d68024`） | `compatible = "qcom,sm8735-gxclkctl"`；`power-domains = <&rpmhpd RPMHPD_GFX>, <&rpmhpd RPMHPD_MXC>, <&gpucc GPU_CC_CX_GDSC>` |
| `gmu: gmu@3d6c000` | `0x03d6c000`（`0x32000`，`mmio_offset = 0x6c000`） | IRQ `304 (hfi)` / `305 (gmu)`；时钟 `ahb`/`gmu`/`cxo`/`axi`/`memnoc`/`hub`；电源域 `cx`/`gx`；IOMMU `<&adreno_smmu 5 0>`；QMP `<&aoss_qmp>`；GMU OPP `500 MHz (LOW_SVS)` / `650 MHz (SVS)` |
| `gpucc: clock-controller@3d90000` | `0x03d90000`（`0x9800`） | `LUCID_OLE` PLL0（`l=0x34, alpha=0x1555, cal_l=0x44`）；父时钟 `bi_tcxo_div2`、`GCC_GPU_GPLL0_CPH_CLK_SRC`、`GCC_GPU_GPLL0_DIV_CPH_CLK_SRC`；`RPMHPD_MX` + `RPMHPD_CX`；常开关键时钟 `0x9004/0x9008/0x90cc/0x93a4/0x93a8` |
| `adreno_smmu: iommu@3da0000` | `0x03da0000`（`0x40000`） | `compatible = "qcom,sm8735-smmu-500", "qcom,adreno-smmu", "qcom,smmu-500", "arm,mmu-500"`；`#global-interrupts = <1>`；26 路对齐 SPI 中断；时钟 `GPU_CC_HLOS1_VOTE_GPU_SMMU_CLK`；电源域 `GPU_CC_CX_GDSC`；`dma-coherent` |
| `qfprom: efuse@221c8000` | `0x221c8000`（`0x1000`） | `gpu_speed_bin@138`（`reg = <0x138 0x2>`, `bits = <0 9>`） |

### 1.3 Adreno 825 Speedbin 与 OPP 频压 / 带宽 / ACD 全表

原厂 `tunap-base-0x2b6.dts` 定义了 3 组 speedbin：`speed-bin = 0`（默认）与 `speed-bin = 242 (0xf2)` 频表完全一致（映射至 `BIT(0) = 0x1`，最高 `1150 MHz`），`speed-bin = 216 (0xd8)` 映射至 `BIT(1) = 0x2`（最高 `1025 MHz`）。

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

- **GMU BCM 带宽投票配置**：`SH0`（`buswidth = 16`）、`MC0`（`buswidth = 4`）、`ACV`（`fixed = true, perfmode = BIT(2), perfmode_bw = 10687500`，对应 `MHZ_TO_KBPS(2736, 4)`）。

### 1.4 视频子系统（`videocc-sm8735` + `qcom-iris` VPU 3.3）

#### `videocc: clock-controller@aaf0000`（`0x10000`）
- **PLL**：单 `LUCID_OLE` PLL0（默认 `576 MHz`：`l=0x1e, alpha=0x0, cal_l=0x44`）。
- **RCG**：`video_cc_mvs0_clk_src`（`0x8000`，档位 `576 / 633 / 720 / 1014 / 1098 / 1113 / 1332 / 1600 MHz`）、`video_cc_ahb_clk_src`（`0x8018`）、`video_cc_xo_clk_src`（`0x80f4`）、`video_cc_sleep_clk_src`（`0x8110`）。
- **分频与分支**：`video_cc_mvs0_div_clk_src`（`0x80ac`，÷3）、`video_cc_mvs0c_div2_div_clk_src`（`0x8058`，÷2）、`video_cc_mvs0_clk`（`0x80a0`）、`video_cc_mvs0c_clk`（`0x804c`）、`video_cc_mvs0_shift_clk`（`0x8144`）、`video_cc_mvs0c_shift_clk`（`0x8148`）。
- **GDSC**：`VIDEO_CC_MVS0C_GDSC`（`0x8034`）、`VIDEO_CC_MVS0_GDSC`（`0x808c`，`HW_CTRL_TRIGGER`，父域 `MVS0C`）。
- **复位**：`INTERFACE_BCR (0x80d8)`、`MVS0_BCR (0x8088)`、`MVS0C_BCR (0x8030)`、`MVS0_CLK_ARES (0x80a0, bit 2)`、`MVS0C_CLK_ARES (0x804c, bit 2)`、`XO_CLK_ARES (0x810c, bit 2)`。
- **常开关键时钟**：`0x80dc`（`VIDEO_CC_AHB_CLK`）、`0x8128`（`VIDEO_CC_SLEEP_CLK`）、`0x810c`（`VIDEO_CC_XO_CLK`）。

#### `iris: video-codec@aa00000`（`0xf0000`，IRQ `GIC_SPI 174`）
- **硬件代次**：Iris 3.3 / VPU 3.3（与 SM8650 同属 `iris_vpu33_ops`，但为 **2-pipe** 架构，`num_vpp_pipe = 2`）。
- **固件与内存**：`vpu30_2v.mbn`（板级 DT 覆写 `firmware-name = "qcom/sm8735/yupei/vpu30_2v.mbn"`），保留内存 `video_mem@95f00000`（`8 MiB`）。
- **IOMMU & Interconnect**：`<&apps_smmu 0x1940 0>, <&apps_smmu 0x1947 0>`（`dma-coherent`）；ICC `MASTER_APPSS_PROC -> SLAVE_VENUS_CFG`（`cpu-cfg`）、`MASTER_VIDEO_MVP -> SLAVE_EBI1`（`video-mem`）。
- **时钟 / 复位 / 电源域**：
  - 时钟：`GCC_VIDEO_AXI0_CLK`（`iface`）、`VIDEO_CC_MVS0C_CLK`（`core`）、`VIDEO_CC_MVS0_CLK`（`vcodec0_core`）。
  - 复位：`GCC_VIDEO_AXI0_CLK_ARES`（`bus`）、`VIDEO_CC_XO_CLK_ARES`（`xo`）、`VIDEO_CC_MVS0C_CLK_ARES`（`core`）。
  - 电源域：`VIDEO_CC_MVS0C_GDSC`（`venus`）、`VIDEO_CC_MVS0_GDSC`（`vcodec0`）、`RPMHPD_MXC`（`mxc`）、`RPMHPD_MMCX`（`mmcx`）。
- **OPP 频表**（`mvs0_clk = mvs0_clk_src / 3`）：`192 / 240 / 338 / 366 / 444 / 533.33 MHz`。

---

## 2. 用户态 Mesa 26.x 支持现状与 Stage 4b 集成路线

核查上游 Mesa GitLab（`26.0`、`26.2` 与 `main` 分支）后确认以下关键事实：

1. **Mesa 26.0.x 与 26.2.6 尚未登记 Adreno 825**：
   - `26.0` 分支仅有占位型 `FD830`；
   - `26.2` 分支已支持 `Adreno (TM) 810` 与 `Adreno (TM) 830`，但未登记 `chip_id = 0xffff44030000`，直接运行会报 `unsupported chip_id` 并回退至 `llvmpipe`。
2. **上游 Mesa `main`（26.3-devel）已正式合入官方 Adreno 825 支持**：
   - 核心提交 **`955dffdd`**（2026-11-27，MR `!46716`，*`freedreno: Add Adreno 825`*）已在 `src/freedreno/common/freedreno_devices.py` 登记 `GPUId(chip_id=0xffff44030000, name="Adreno (TM) 825")`：
     - `CHIP.A8XX`，`[a7xx_base, a7xx_gen3, a8xx_base, a8xx_gen1, a8xx_vpc_cache_med]`
     - `gmem_size = 2432 * 1024`、`num_ccu = 4`、`num_slices = 2`、`tile_align_w = 64`、`tile_align_h = 32`、`cs_shared_mem_size = 32 * 1024`、`fibers_per_sp = 64 * 2 * 32`
   - 需同步关注的前置/关联上游 A8xx 修复提交：
     - `d6007622`（`freedreno/common: Rework gen8 VPC GMEM cache`，引入 `a8xx_vpc_cache_med`）
     - `901c006e`（`freedreno/common: fix A8XX VPC position cache size typos`）
     - `f6e1717e`（`freedreno/a8xx: Fix gen8 fibers_per_sp`）
     - `791d6d0f`（`freedreno/a8xx: Implement QCTDD10982019 for gen8`）
     - `4a8bf17d`（`freedreno,ir3: model dual wave pair dispatch of A8XX FS`）
     - `e9532f4a`（`tu/a8xx: Add and handle QCTDD11454083_indexed_draw_degenerate_prims quirk`）
3. **Stage 4b 集成方案**：
   - 沿用 8 Pro 的 Ubuntu `resolute` 宿主同名 `.deb` 构建链（原位替换 `/usr/lib/aarch64-linux-gnu`，保留 GLVND / EGL / Vulkan / Freedreno / Turnip / Virgl）。
   - 采用 **Mesa 26.2.6 + 8 Pro 已验证的并发/同步/Turnip 补丁集 + 回移上游 Adreno 825 补丁集**（或直接追踪 Mesa 26.3-rc / `main` 快照）。

---

## 3. Stage 4a 内核改造清单

1. **时钟与电源域驱动**：
   - 新增 `include/dt-bindings/clock/qcom,sm8735-gpucc.h` 与 `drivers/clk/qcom/gpucc-sm8735.c`（`CONFIG_SM_GPUCC_8735`）。
   - 在 `drivers/clk/qcom/gxclkctl-kaanapali.c` 中新增 `"qcom,sm8735-gxclkctl"` 匹配，并在 `Makefile` 将 `gxclkctl-kaanapali.o` 绑定至 `CONFIG_SM_GPUCC_8735`。
   - 新增 `include/dt-bindings/clock/qcom,sm8735-videocc.h` 与 `drivers/clk/qcom/videocc-sm8735.c`（`CONFIG_SM_VIDEOCC_8735`）。
2. **Adreno 825 GPU 驱动（`drm/msm`）**：
   - 在 `drivers/gpu/drm/msm/adreno/a8xx_catalog.c` 新增 `a825_nonctxt_regs` 与 `0x44030000`（`gen8_6_0`）目录项：`gmem = SZ_2M + SZ_256K + SZ_128K`、`max_slices = 2`、`gmu_chipid = 0x8060000`、`preempt_record_size = 3372 * SZ_1K`、`zapfw = "gen80000_zap.mbn"`、speedbin 映射 `0/242 -> 0`, `216 -> 1`。
3. **Iris VPU 3.3 驱动（`qcom-iris`）**：
   - 在 `drivers/media/platform/qcom/iris/iris_platform_vpu3x.c`、`iris_platform_common.h` 与 `iris_probe.c` 新增 `sm8735_data`（`qcom,sm8735-iris`，复用 `iris_vpu33_ops`、`num_vpp_pipe = 2`、`vpu30_2v.mbn`）。
4. **设备树（`sm8735.dtsi` & `sm8735-xiaomi-yupei.dts`）**：
   - 在 `sm8735.dtsi` 补齐 `qfprom@221c8000`（`gpu_speed_bin`）、`gpu@3d00000`（12 档 OPP + `gpu_zap_shader`）、`gxclkctl@3d64000`、`gmu@3d6c000`、`gpucc@3d90000`、`adreno_smmu@3da0000`、`iris@aa00000`、`videocc@aaf0000`。
   - 在 `sm8735-xiaomi-yupei.dts` 启用 `&gpu`、`&gpu_zap_shader` 与 `&iris` 并配置私有固件路径，同时保持 `&ufs_mem_hc` / `&ufs_mem_phy` 为 `disabled`。

---

## 4. 实机验收清单（待补录）

- [ ] **Stage 4a（纯 RAM 内核态）**：`gpucc-sm8735` / `gxclkctl` / `adreno_smmu` / `gmu` 正常初始化，`/dev/dri/renderD128` 就绪，OPP 频表与 Speedbin 识别无误，零 SMMU/GMU 故障。
- [ ] **Stage 4a（纯 RAM 视频态）**：`videocc-sm8735` 与 `qcom-iris` 正常加载 `vpu30_2v.mbn`，`/dev/video*` 解码/编码节点注册成功。
- [ ] **Stage 4b（Mesa 用户态）**：`glxinfo` / `eglinfo` 识别 `Freedreno` + `Adreno (TM) 825`，`vulkaninfo` 识别 `Turnip Adreno (TM) 825`。
- [ ] **Stage 4b（稳定性压测）**：`kmscube`、`egl-smoke`、`shared-context-stress Adreno` 零 GPU 挂死、零段错误，GNOME Wayland 144 Hz 硬件合成流畅运行。
