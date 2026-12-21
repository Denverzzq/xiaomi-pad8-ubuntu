# Stage 1 最小主线内核点亮技术规格与实机验收（纯 RAM 启动 + USB NCM Shell）

> **文档状态**：✅ **已实机纯 RAM 验收通过**  
> **对应分支与提交**：`yupei/stage1`（commit `2e1606a92`，基于 `Linux 7.4-rc2` 基线 `e87020348`）  
> **归档产物**：补丁 `work/stage1-out/yupei-stage1-kernel.patch` · 诊断镜像 `work/stage1-out/boot-yupei-ram-os4.0.12.0.img` · 验收日志 `work/stage1-out/stage1-live-capture.txt`  
> **关联文档**：[硬件基线总表](yupei-hardware-baseline.md) · [总移植规划](yupei-porting-plan.md) · [下一阶段：Stage 2/3a 规格](stage2-3a-peripherals-display-spec.md)

---

## 1. 阶段目标与安全红线

在不刷写任何分区、不挂载 UFS 的前提下，通过 `fastboot boot` 在内存中启动第一颗基于 `Linux 7.4-rc2` 的 `sm8735-xiaomi-yupei` 最小主线内核，打通三条核心调试生命线：
1. `ramoops`（`0xa3500000`，4 MiB）持久化崩溃日志；
2. `simple-framebuffer`（`0xfc800000`，43 MiB，3200×2136）帧缓冲显示；
3. USB 2.0 外设模式 NCM 网卡 + `telnet 192.168.88.2 2323` 诊断 Shell（内置 180 秒看门狗自动重启回原厂 Android）。

---

## 2. WSL2 参考源码工作目录

均位于 WSL2 ext4 高速文件系统 `~/yupei-work/`：

| 目录 | 来源与版本 | 用途 |
|---|---|---|
| `~/yupei-work/linux-yupei` | `yzddmr6/linux-sm8750` `main`（`e87020348`，Linux `7.4-rc2`） | 开发基线内核（内置 `CONFIG_QCOM_ABL_ROOT_IDENTITY`、NT36532E THP、KTZ8866、WN8030、Gunyah 等 8 Pro 基础设施补丁） |
| `~/yupei-work/ref-qcom-sm8750` | `LineageOS/android_kernel_qcom_sm8750`（`lineage-22.2`）稀疏检出 | `SM8735 (Tuna)` GPL 寄存器真值源（`gcc-tuna.c`、`tcsrcc-tuna.c`、`pinctrl-tuna.c`、`clk-rpmh.c`、`dispcc-tuna.c`、`gpucc-tuna.c`、`interconnect/qcom/tuna.c` 等） |
| `~/yupei-work/ref-micode-yupei` | `MiCode/Xiaomi_Kernel_OpenSource`（`yupei-w-oss`） | 小米 `yupei` 专属外设参考（如 Stage 5 的 `sia91xx` 音频驱动参考） |

---

## 3. Stage 1 实际落地内核改动清单（commit `2e1606a92`，共 14 个文件）

| 序号 | 目标文件（在 `linux-yupei` 内） | 参考来源 | 核心内容 |
|---|---|---|---|
| 1 | `include/dt-bindings/clock/qcom,sm8735-gcc.h` | `qcom,gcc-tuna.h` | SM8735 GCC 时钟、复位与 GDSC 绑定编号 |
| 2 | `drivers/clk/qcom/gcc-sm8735.c` + `Kconfig`/`Makefile` | `gcc-tuna.c` 对照 `gcc-sm8750.c` | 主线风格 SM8735 全局时钟控制器（`qcom,sm8735-gcc`，3022 行） |
| 3 | `drivers/clk/qcom/tcsrcc-sm8735.c` + `Kconfig`/`Makefile` | `tcsrcc-tuna.c` | SM8735 TCSR 参考时钟控制器（`qcom,sm8735-tcsr`，提前随 Stage 1 落地，为 USB/UFS/PHY 奠基） |
| 4 | `drivers/pinctrl/qcom/pinctrl-sm8735.c` + `Kconfig.msm`/`Makefile` | `pinctrl-tuna.c`（192 GPIO）对照 `pinctrl-sm8750.c` | 主线风格 SM8735 TLMM 引脚控制器（`qcom,sm8735-tlmm`，2314 行） |
| 5 | `drivers/clk/qcom/clk-rpmh.c` & `drivers/pmdomain/qcom/rpmhpd.c` | `tuna_rpmh_clocks` + `stage1-soc-map.json` | 新增 `qcom,sm8735-rpmh-clk` 与 `qcom,sm8735-rpmhpd`（ARC 供电域：`cx`/`ebi`/`gfx`/`lcx`/`lmx`/`mmcx`/`mxc`/`mx`/`nsp`） |
| 6 | `arch/arm64/boot/dts/qcom/sm8735.dtsi`（最小版） | `sm8750.dtsi` + [stage1-soc-map.json](../work/stock-dt/stage1-soc-map.json) | 8 核 ARMv9.2 + PSCI、GICv3（`0x17100000`）、PDC（`0x0b220000`）、Timer、完整 `reserved-memory`、`cmd-db`（`0x81c60000`）、`apps_rsc`（`0x17a00000`）、`gcc`、`tcsrcc`、`tlmm`、`spmi`、`ssusb@a600000` + `hsphy@88e3000` |
| 7 | `arch/arm64/boot/dts/qcom/sm8735-xiaomi-yupei.dts`（最小版）+ `Makefile` | `sm8750-xiaomi-piano.dts` + `yupei` DTBO | `xiaomi,mainline-model = "Xiaomi Pad 8"`、`xiaomi,mainline-compatible = "xiaomi,yupei", "qcom,sm8735"`、`ramoops@a3500000`、`simple-framebuffer@fc800000`、`pm7550ba@7` `eusb2-repeater@fd00`、USB2 `dr_mode = "peripheral"` |
| 8 | `arch/arm64/configs/yupei-diagnostic.config` | `piano-diagnostic.config` | 开启 `CONFIG_SM_GCC_8735=y`、`CONFIG_SM_TCSRCC_8735=y`、`CONFIG_PINCTRL_SM8735=y`、`CONFIG_QCOM_ABL_ROOT_IDENTITY=y`、`CONFIG_DRM_SIMPLEDRM=y`、`CONFIG_PSTORE_RAM=y`、`CONFIG_USB_CONFIGFS_NCM=y` |

---

## 4. 离线打包流水线与实机验收结论

### 4.1 离线打包与隔离校验
1. 交叉编译内核与板级 DTB：`make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- Image qcom/sm8735-xiaomi-yupei.dtb`。
2. DTBO 安全隔离校验：运行 [work/tools/prepare-boot-dtb-yupei.py](../work/tools/prepare-boot-dtb-yupei.py)，使用 `ufdt_apply_overlay` 对 `sm8735-xiaomi-yupei.dtb` + `tunap-base-0x2b6.dtb` + 原厂 DTBO 执行模拟合并，确认 **0 硬件节点污染** 且 `arch_timer` 导出正常。
3. 打包 v2 纯 RAM 诊断镜像（体积 `38.08 MiB`，远小于 `96 MiB` `boot_a` 上限，复用 8 Pro [initramfs/init](../xiaomipad-8pro-mainline-main/initramfs/init)）。

### 4.2 实机验收汇总（`work/stage1-out/stage1-live-capture.txt`）

| 验收项目 | 实机采集结果 | 状态 |
|---|---|---|
| **DTBO 版本锁定** | 实机 A 槽匹配 `OS4.0.12.0`（145 fixups，`yupei-boot-os4.0.12.0.dtb`），`fastboot boot boot-yupei-ram-os4.0.12.0.img` 一次点亮 | ✅ 通过 |
| **内核与身份覆写** | `Linux 7.4.0-rc2-yupei-diag+ aarch64`；`/proc/device-tree/model = Xiaomi Pad 8`；`compatible = xiaomi,yupei qcom,sm8735` | ✅ 通过 |
| **CPU 与内存** | 8 核全部上线（`MIDR 0x410fd811`），可用内存 `11118 MiB`（12 GiB 物理内存扣除保留区），保留内存布局与原厂一致 | ✅ 通过 |
| **USB NCM 调试生命线** | `udc a600000.usb` 正常注册，宿主机识别 USB NCM 网卡，`telnet 192.168.88.2 2323` 稳定连通 | ✅ 通过 |
| **帧缓冲与 `pstore`** | `/dev/fb0`（`simpledrmdrmfb`，`3200×2136`，32 bpp）、`/dev/dri/card0` 与 `/sys/fs/pstore` 均正常就绪 | ✅ 通过 |
