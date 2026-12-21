# Stage 2 ：互连总线、只读 UFS、核心输入与纯内存 Ubuntu 26.04 桌面

> [!NOTE]
> **阶段状态**：✅ Stage 2a 与 Stage 2b 均已实机验收通过  
> **目标设备**：小米平板 8（`yupei` / P82，Qualcomm SM8735P / `TunaP`）  
> **内核基线**：Linux `7.4-rc2`（分支 `yupei/stage2` 里程碑 commit `7b9863977`，11 个文件，`+3690/-8` 行）

> [!WARNING]
> 本阶段全程仅通过 `fastboot boot` **纯内存（RAM）启动**，**零 UFS 写入、零分区改动**。主线默认 DTB 保持 UFS 为 `disabled`，仅在专用的只读探测镜像（`boot-yupei-stage2-ufs-ro.img`）中只读启用；纯 RAM 诊断镜像内置 180 秒看门狗，Ubuntu 26.04 体验镜像内置 10 分钟定时器（`piano-ram-expiry.timer`），到期均自动安全重启回原厂 Android。

---

## 1. 阶段验收总览

| 子阶段 | 验证对象 | 关键实机验收结果 |
|---|---|---|
| **Stage 2a** | `icc-sm8735` 互连总线 | ✅ 全部 14 路 NoC / 206 个节点 / 17 个 HLOS BCM 零报错启动；补齐 `mmss_noc -> mc_virt` 带宽保活后 `simpledrm` 持续稳定不黑屏 |
| **Stage 2a** | `gic_its` & `apps_smmu` | ✅ `15000000.iommu`（113 路中断、SMMUv2 83 个上下文库、Stage-1 36-bit VA/IPA）正常就绪，`geniqup` / `ufs` / `usb` 均挂入独立 IOMMU 组，**零 `deferred probe`** |
| **Stage 2a** | 海力士 UFS 4.0（只读） | ✅ 切换为 `qcom,sm8650-qmp-ufs-phy` 后 `0.826s` 点亮：`ESI` + `MCQ` 就绪（`nr_queues=9, io_queues=8, poll_queues=1, queue_depth=64`），准确识别 `SKhynix HN8T171EJKX151 (rev X004)` 全部 6 个 LUN（`sda`~`sdf`，256 GB）及完整 GPT 分区表 |
| **Stage 2a/2b** | 双 KTZ8866 背光 | ✅ `gpi_dma1` + `qupv3_1`（`i2c2`/`i2c6`）全通，注册 `/sys/class/backlight/ktz8866-backlight`，实测开机亮度 `1390 / 2047` 且实时调光 `1390 -> 600 -> 1390` 响应正常 |
| **Stage 2a/2b** | Novatek NT36532E 触控 | ✅ `spi4`（`spi0.0`）自动识别 `lcd-id 0 (csot)`，生成 `/dev/nvt-thp-spi0.0`；加载 `novatek_nt36532_yupei_fw_csot.bin`（245,760 字节）后 `286 ms` 进入 `NORMAL_RUN`，`yupei-thp-finger` 注册虚拟多点触控 `Piano THP Touchscreen`（`event5`，`32000×21360`，`invalid=0`、`baselines=1`） |
| **Stage 2a/2b** | Nanosic WN8030 键盘 | ✅ `i2c5`（`1-004c`）加载 `nanosic/yupei/MCU_Upgrade.bin`（83,436 字节）并启动 MCU，成功注册 `Xiaomi Keyboard`（HID `0018:15D9:00A3.0001` + `/dev/hidraw0`，`event2`）、`Xiaomi Keyboard Mouse`（`event3`）、`Xiaomi Touchpad`（`event4`）、`Xiaomi Keyboard Tablet Mode`（`event0`）与 `nanosic-hall-state` |
| **Stage 2a/2b** | 物理按键与霍尔开关 | ✅ `gpio-keys`（`event1`）就绪：音量+（`pmxr2230 GPIO 6`）、合盖霍尔（`GPIO 134`）、平板模式开关（`GPIO 46`） |
| **Stage 2b** | 纯内存 Ubuntu 26.04 GNOME | ✅ 经 USB 2.0 NCM 以 `35.9 MiB/s` 传输 `3,623 MiB` `ubuntu-desktop.squashfs` 并通过 SHA-256 校验，18 秒完成 `switch_root` + `systemd` 启动；`gdm.service` 与 `gnome-shell` 在 `simpledrm`（`/dev/dri/card0`，`3200×2136`）稳定运行（10.9 GiB 总内存，载入桌面后余量 6.0 GiB） |

---

## 2. Stage 2a：底层总线、只读 UFS 与外设驱动移植

### 2.1 内核驱动与设备树改造清单
1. **互连总线（`icc-sm8735`）**：
   - 从 `Tuna` 参考树提取全部 14 个 NoC、206 个节点与 17 个 HLOS BCM，编写主线 7.4 风格的 `sm8735.c` 与 `qcom,sm8735-rpmh.h`。
   - 为 `simpledrm` 主帧缓冲补充 `mmss_noc -> mc_virt` 带宽保活投票，避免总线降频或关闭导致黑屏。
2. **PMIC RPMh 调压器表（`pmxr2230` 与 PMIC f）**：
   - 补齐 `pmxr2230`（PMIC b）RPMh 调压器表，精确适配 `ldo12`（UFS VCC 2.5V）、`ldo22` / `ldo23`（WN8030 键盘 3.2V / 1.8V）及 PMIC f（UFS PHY / VCCQ）。
3. **IOMMU 与中断控制器**：
   - 新增 `apps_smmu`（`15000000.iommu`，113 路中断）与 `gic_its`，确保 `geniqup`、`ufs`、`usb` 挂入独立 IOMMU 组。
4. **QUPv3_1 与外设节点**：
   - 启用 `gpi_dma1` 与 `qupv3_1`：挂载 `i2c2` / `i2c6`（双 KTZ8866 背光）、`spi4`（Novatek NT36532E 触控）、`i2c5`（Nanosic WN8030 键盘）。
   - 启用 `CONFIG_HID_NANOSIC_WN8030=y`（依赖 `HIDRAW` 与 `LEDS_CLASS`），并修复 `pinctrl-sm8735` 中的 `MSM_GPIO_PIN_FUNCTION(gpio)`。
   - 新增 `gpio-keys`（音量+、合盖霍尔、平板模式开关）。
5. **只读 UFS 4.0 分离式验证设计**：
   - 遵循 8 Pro 安全模型，默认板级 DTB 保持 UFS 为 `disabled`；另行构建独立的 `ufs-ro-diag` DTB，仅用于 `boot-yupei-stage2-ufs-ro.img` 进行只读识别验证。
   - 将 `ufs_mem_phy` 匹配至 `qcom,sm8650-qmp-ufs-phy`（对应 4nm `qcom,ufs-phy-qmp-v4-niobe`）。

### 2.2 构建与离线验证流程
1. 编译 Stage 2a 内核并生成两份纯内存诊断镜像：
   - `boot-yupei-stage2-ram.img`（UFS 禁用：先验收互连、SMMU、I2C/SPI、双背光、触控、键盘与物理按键）；
   - `boot-yupei-stage2-ufs-ro.img`（UFS 只读：在基础外设通过后再验证海力士 UFS 4.0 只读探测）。
2. 两份镜像均需通过 DTBO 隔离离线校验（实测覆盖 145 个 fixup、181 个硬件节点零改动），再通过 `fastboot boot` 上机测试。

---

## 3. Stage 2b：输入固件闭环与纯内存 Ubuntu 26.04 GNOME 桌面

### 3.1 私有固件与输入用户态链路
从本机原厂系统或固件包提取以下私有文件（仅用于本地构建/打包，**严禁提交到公开仓库**）：
- `novatek_nt36532_yupei_fw_csot.bin`（245,760 字节）：供 Novatek NT36532E 下载至触控 IC RAM，配合用户态 `yupei-thp-finger` / `yupei-thp-ram.service` 完成 CSOT 面板基线采集与多点触控上报。
- `nanosic/yupei/MCU_Upgrade.bin`（83,436 字节，与 Pad 8 Pro 同款 SHA-256）：供 WN8030 启动 MCU 并注册键盘、鼠标、触控板与霍尔状态设备。

同时校验物理设备标识隔离：`xiaomi,yupei` / `Xiaomi Pad 8` / `chassis=tablet` / Gunyah `vmid=00 00 00 03`（`PIANO_PHYSICAL_PLATFORM_VERIFIED: fresh detector=none PID1=none chassis=tablet dt_chassis=tablet`）。

### 3.2 纯内存 Ubuntu 26.04 LTS (`Resolute Raccoon`) 启动流程
1. **构建桌面 SquashFS**：基于 Ubuntu 26.04 ARM64 Desktop ISO，复用 `xiaomipad-8pro-mainline` 构建链合并生成约 `3.6 GiB`（`3,623 MiB`）的 `ubuntu-desktop.squashfs`，集成 `yupei-thp-ram.service` 与 `libyupei-llvm-generic.so` 补丁。
2. **USB NCM 拉取与切根**：
   - 使用 `fastboot boot` 下发 `boot-yupei-stage2b-ubuntu-ram.img`（UFS 保持禁用）。
   - 平板通过 USB 2.0 NCM（`192.168.88.2`）访问宿主机 HTTP 服务（`192.168.88.10:18080`），将 `ubuntu-desktop.squashfs` 传输至内存并完成逐字节 SHA-256 校验。
   - 执行 `switch_root` 拉起 `systemd`（`PID 1`）、`gdm.service`、`gnome-shell --mode=initial-setup` 与触控守护进程，在 `simpledrm`（`3200×2136`）上进入完整的 GNOME Wayland 桌面。

---

## 4. 重要注意事项与关键工程避坑

> [!IMPORTANT]
> 以下均为 SM8735P（`yupei`）在 Stage 2 实机验证中确认的关键技术约束，后续维护或复现时请严格遵守。

### 1. UFS PHY 硬件代际差异（4nm Niobe vs. 3nm SM8750）
- 核验原厂 DTBO `fragment@15` 证实：SM8735（4nm）的 UFS PHY 为 **`qcom,ufs-phy-qmp-v4-niobe`**，其 SerDes/TX 校准表与主线 **`qcom,sm8650-qmp-ufs-phy`** 逐字节一致。
- **不可**直接套用 SM8750（3nm）的 UFS PHY 配置，否则会导致 UFS PHY 初始化超时。

### 2. PMIC 调压器表必须独立适配 `pmxr2230`
- 必须使用针对 `pmxr2230`（PMIC b）与 PMIC f 的独立 RPMh 调压器定义（`ldo12` 2.5V、`ldo22`/`ldo23` 3.2V/1.8V 等），避免沿用 `pm8550` 导致电压范围不匹配。

### 3. `boot.img` 镜像格式与防白屏启动参数
- 打包测试镜像时，内核必须使用**未压缩的 `Image`**（约 38 MB）并搭配 `--os_version 16.0.0 --os_patch_level 2026-02`，切勿误打包压缩的 `Image.gz`。
- 在 Stage 3 原生 `dispcc-sm8735` 接入前，内核命令行必须保留 **`clk_ignore_unused pd_ignore_unused`** 与 **`console=tty0`**。缺少 `clk_ignore_unused` 会导致 `clk_disable_unused()` 关闭 bootloader 维持的显示时钟，直接引发白屏。

### 4. SM8735P 上 `llvmpipe` 的 SVE/SVE2 `SIGILL` 规避方案
- 在当前运行环境下，SM8735P 的部分 SVE/SVE2 指令处于屏蔽状态；桌面使用 `llvmpipe` 软渲染时，默认 LLVM JIT 生成的 SVE/SVE2 指令会触发 `gnome-shell` 持续 `SIGILL` 崩溃与黑屏循环。
- **解决措施**：编译并注入适配 SM8735P 的 BTI/PAC 安全 **`libyupei-llvm-generic.so`**（精确匹配 `LLVM_21.1` 符号版本），强制 `llvmpipe` 使用纯 ARMv8 NEON `generic` 目标。同时在调试镜像的 `prepare-ubuntu` 中可配置 `debug.exception-trace=1` 与 `loglevel=3`，防止 `tty0` 控制台被审计日志刷屏。

### 5. `pinctrl` 与磁吸键盘配置依赖
- `pinctrl-sm8735` 必须修复 `MSM_GPIO_PIN_FUNCTION(gpio)`，否则 Nanosic WN8030 的 GPIO、调压器与 I2C 探测将无法通过。
- 磁吸键盘驱动的准确内核配置项为 `CONFIG_HID_NANOSIC_WN8030=y`（依赖 `HIDRAW` 与 `LEDS_CLASS`）。
