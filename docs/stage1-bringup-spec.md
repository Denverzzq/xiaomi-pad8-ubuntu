# Stage 1 ：最小主线内核纯 RAM 点亮

> [!NOTE]
> **阶段状态**：✅ 已实机验收 
> **目标**：在不刷写任何分区、不挂载 UFS 的前提下，通过 `fastboot boot boot-ram-diag.img` 在内存中启动基于 `Linux 7.4-rc2` 的 `sm8735-xiaomi-yupei` 最小内核。

---

## 1. 阶段验收目标

1. **崩溃日志保底**：启用 `ramoops`（`0xa3500000`，4 MiB），即使早期启动崩溃，重启回原厂 Android 后仍可从 `/sys/fs/pstore` 读取完整内核日志。
2. **基础画面输出**：启用 `simple-framebuffer`（`0xfc800000`，43 MiB，3200×2136）帧缓冲显示。
3. **免拆机交互调试**：启用 USB 2.0 外设模式 NCM 网卡与 `telnet 192.168.88.2 2323` 无密码诊断 Shell，并配备 180 秒看门狗超时自动重启回原厂系统。

---

## 2. 参考源码工作区结构

构建与源码目录建议置于 Linux / WSL2 的 ext4 文件系统（例如 `~/yupei-work/`）：

| 目录 | 来源与版本 | 用途 |
|---|---|---|
| `~/yupei-work/linux-yupei` | `yzddmr6/linux-sm8750` `main`（`e87020348141`，Linux `7.4-rc2`） | 开发基线内核，内置 `CONFIG_QCOM_ABL_ROOT_IDENTITY`、NT36532E THP、KTZ8866、WN8030、Gunyah 等 8 Pro 补丁 |
| `~/yupei-work/ref-qcom-sm8750` | `LineageOS/android_kernel_qcom_sm8750`（`lineage-22.2`）稀疏检出 | SM8735（`Tuna`）GPL 寄存器真值源，含 `gcc-tuna.c`、`pinctrl-tuna.c`、`clk-rpmh.c`、`tcsrcc-tuna.c`、`dispcc-tuna.c`、`gpucc-tuna.c`、`interconnect/qcom/tuna.c`、`llcc-qcom.c` |
| `~/yupei-work/ref-micode-yupei` | `MiCode/Xiaomi_Kernel_OpenSource`（`yupei-w-oss`）元数据仓 | `yupei` 专属外设参考（如后续 Stage 5 的 `sipa_driver`） |

---

## 3. 内核改造清单（共 7 处）

| 序号 | 目标文件（`linux-yupei` 内） | 参考来源 | 核心内容 |
|---|---|---|---|
| 1 | `include/dt-bindings/clock/qcom,sm8735-gcc.h` | `ref-qcom-sm8750/include/dt-bindings/clock/qcom,gcc-tuna.h` | SM8735 GCC 时钟、复位与 GDSC 编号定义 |
| 2 | `drivers/clk/qcom/gcc-sm8735.c` + `Kconfig` / `Makefile` | `gcc-tuna.c`（3329 行）对照 `gcc-sm8750.c`（3258 行） | 主线风格 SM8735 全局时钟控制器（`qcom,sm8735-gcc`） |
| 3 | `drivers/pinctrl/qcom/pinctrl-sm8735.c` + `Kconfig` / `Makefile` | `pinctrl-tuna.c`（2369 行，192 GPIO）对照 `pinctrl-sm8750.c` | 主线风格 SM8735 TLMM 引脚控制器（`qcom,sm8735-tlmm`） |
| 4 | `drivers/clk/qcom/clk-rpmh.c` & `drivers/pmdomain/qcom/rpmhpd.c` | `ref-qcom-sm8750/drivers/clk/qcom/clk-rpmh.c`（`tuna_rpmh_clocks`） | 新增 `qcom,sm8735-rpmh-clk` 与 `qcom,sm8735-rpmhpd`（ARC 供电域：`cx`/`ebi`/`gfx`/`lcx`/`lmx`/`mmcx`/`mxc`/`mx`/`nsp`） |
| 5 | `arch/arm64/boot/dts/qcom/sm8735.dtsi`（最小版） | `sm8750.dtsi` + `TunaP` Base DTB | 8 核 Kryo（`0x0`..`0x700`）+ PSCI、GIC-v3（`0x17100000`）、PDC（`0x0b220000`）、Timer、`reserved-memory`、`cmd-db`（`0x81c60000`）、`apps_rsc`（`0x17a00000`）、`gcc`（`0x100000`）、`tlmm`（`0xf000000`）、`spmi`（`0xc42d000`）、`ssusb@a600000` + `hsphy@88e3000` |
| 6 | `arch/arm64/boot/dts/qcom/sm8735-xiaomi-yupei.dts`（最小版）+ `Makefile` | `sm8750-xiaomi-piano.dts` + `yupei` DTBO | 设置 `xiaomi,mainline-model = "Xiaomi Pad 8"` 与 `xiaomi,mainline-compatible = "xiaomi,yupei", "qcom,sm8735"`（复用 `CONFIG_QCOM_ABL_ROOT_IDENTITY`）；配置 `ramoops@a3500000`、`simple-framebuffer@fc800000`、`pm7550ba@7` `eusb2-repeater@fd00`、USB2 `dr_mode = "peripheral"` |
| 7 | `arch/arm64/configs/yupei-diagnostic.config` | `piano-diagnostic.config` | 启用 `CONFIG_SM_GCC_8735=y`、`CONFIG_PINCTRL_SM8735=y`、`CONFIG_QCOM_ABL_ROOT_IDENTITY=y`、`CONFIG_DRM_SIMPLEDRM=y`、`CONFIG_PSTORE_RAM=y`、`CONFIG_USB_CONFIGFS_NCM=y` |

---

## 4. 离线构建与启动校验流程

在进行真机 `fastboot boot` 之前，需在主机上完整通过以下离线校验：

1. **安装构建工具**：准备交叉编译器、内核构建依赖、`dtc`、`python3-libfdt`，以及 AOSP `ufdt_apply_overlay`、`mkbootimg` 与静态 BusyBox ARM64 二进制。
2. **编译内核与 DTB**：
   执行 `make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- Image qcom/sm8735-xiaomi-yupei.dtb`。
3. **DTBO 隔离离线模拟**：
   使用 `prepare-boot-dtb-yupei.py` 将 `sm8735-xiaomi-yupei.dtb`、`tunap-base-0x2b6.dtb` 与平板当前 A 槽实际的 `dtbo_a` 输入 `ufdt_apply_overlay` 进行模拟合并，确保通过 **0 硬件节点污染校验**。
4. **打包纯 RAM 诊断镜像**：
   复用 8 Pro 的诊断 initramfs 打包生成 v2 格式 `boot-ram-diag.img`（体积严格小于 96 MiB `boot_a` 分区限制，内置 180 秒自动重启看门狗）。

> [!WARNING]
> 上机测试前务必核对平板 A 槽当前 `dtbo_a` 的 SHA-256（区分 `OS4.0.12.0` 的 145 fixups 与其他版本的 146 fixups），确保打包所使用的 DTBO 与实机 100% 一致。
