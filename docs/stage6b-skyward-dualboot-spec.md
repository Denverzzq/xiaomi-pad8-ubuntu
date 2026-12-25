# 小米平板 8（`yupei` / SM8735P）Stage 6B 双系统落盘工程规格（Skyward 路线 1）

> **文档状态**：✅ **Stage 6B（6B-1 / 6B-2 / 6B-3 / 6B-4）全阶段实机验收通过**——已完成全量 6-LUN GPT + 21 分区双端 SHA-256 备份、Skyward 持久化刷入 `recovery_a`、100 GiB（108 GB）Ubuntu 26.04 ARM64 原生落盘安装、SM8735P Boot Image v4 AVB 签名与模块化内核冷启、LPASS 音频 ADSP watchdog 根治（`CLK_IS_CRITICAL` 经冷启与 `s2idle` 休眠唤醒全绿灯）及全套桌面体验固化  
> **目标机型**：小米平板 8（`yupei` / P82，型号 `25097RP43C`，SoC **Qualcomm SM8735P / TunaP**，`msm-id=0x2b6`，`soc_id=694`，`miboard-id=0xa`）—— **严禁与小米平板 8 Pro（`piano` / SM8750P）混淆**  
> **内核代码基线**：`~/yupei-work/linux-yupei` 分支 `yupei/stage6` @ `39a38344e`（Linux `7.4-rc2-yupei+`，含持久化 UFS DTS `657a06c8c` 与 SM8735P LPASS `CLK_IS_CRITICAL` 音频/休眠修复 `39a38344e`，保持 `sm8735-xiaomi-yupei.dts` 纯 RAM 安全）  
> **原厂系统基线**：HyperOS `OS4.0.12.0.XPZCNXM`（Android 17，本机活动槽位 A 槽 `dtbo_a` 145 fixups）  
> **关联文档**：[总移植规划](yupei-porting-plan.md) · [硬件基线](yupei-hardware-baseline.md) · [Stage 5a+ / 6A 规格](stage5a+6-wifi-peripherals-dualboot-spec.md)

---

## 一、架构定位与路线选择（为什么选择 Skyward 路线 1）

### 1.1 路线 1 核心设计

Stage 6B 采用 **Skyward 路线 1（不动 GPT + 单 A 槽 3 分区轮换 + `userdata` Pinned Extents / `/skyward/map`）** 作为小米平板 8 落盘持久化 Ubuntu 26.04 ARM64 双系统的主方案：

1. **零 GPT 改写**：保持 UFS 全 6 个 LUN 的出厂 GPT 分区表原封不动，不拆分 `userdata`，不触碰 `super` 动态分区，彻底规避 4 KiB 扇区 GPT 手动重算与 Android 格式化重置风险。
2. **数据区物理块钉死（Pinned Extents）**：在 Android `userdata` 的 F2FS 文件系统中，由 Skyward Recovery 创建两个固定物理块区域（`Area`）——`/data/skyward/systems/store`（约 `600 MiB`，存放双系统启动镜像组）与 `/data/skyward/systems/ubuntu.img`（如 `64 GiB`，存放 Ubuntu 26.04 ext4 根文件系统），通过 `FIEMAP` 记录物理区间并由 `device-mapper`（`dm-linear`）绕过 F2FS 与 FBE 加密层直接映射为块设备。
3. **单 A 槽 3 分区原子轮换**：基于 `skyward-pad8-main`（Rust Recovery），将其原生的 2 分区（`boot` + `init_boot`）轮换扩展为 **3 分区（`boot_a` + `init_boot_a` + 可选 `vendor_boot_a`）** 原子轮换。主线 Linux 需要自带隔离后的 `vendor_boot.img`（承载 `prepare-boot-dtb-yupei.py` 处理后的 DTB 与 `bootconfig`），切换系统时三镜像同槽进退，Android 原生 `_b` 槽及 `dtbo_a`/`vbmeta_a`/`persist` 全程零改写。
4. **`recovery_a` 独立救砖中枢**：Skyward 驻留于 `recovery_a`（`100 MiB`），独立于 `boot_a`/`init_boot_a`/`vendor_boot_a`。即使某次 Ubuntu 内核/initramfs 异常或切换中途断电，长按音量上+电源或经 `misc` BCB 进入 `recovery_a` 即可自动续传或一键切回 HyperOS。

### 1.2 路线 1 与备选独立 GPT 拆分方案对比

| 维度 | **主方案：Skyward 路线 1（本文档）** | 备选方案：8 Pro 式独立 GPT 分区拆分（见 [stage5a+6 规格 §三](stage5a+6-wifi-peripherals-dualboot-spec.md)） |
|---|---|---|
| **GPT 修改风险** | **零修改**（不动任何 LUN 的 GPT） | 需缩小 `userdata` 并在 LUN0 末尾新建 `linux_rootfs` / `linux_data` |
| **Android 数据保留** | **无损安装**（无需双清即可直接在剩余空间划出 `ubuntu.img`） | 通常需先清空或离线收缩 F2FS `userdata` 后重建分区 |
| **卸载与空间回收** | Skyward 内一键卸载（去不可变属性并删文件），空间立即归还 Android | 需重刷原始 GPT 备份并重新格式化 `userdata` |
| **恢复与防变砖能力** | `recovery_a` 内置 GUI 切换 + `/metadata/skyward/systems.toml` 断电续传 + `system-init` 失败自动回落 | 依赖 PC 端 `fastboot boot` 维护 RAM 镜像手动恢复 |
| **前置工程投入** | 需完成 `yupei` 机型适配（`devices/yupei.toml`）与 `skyward-systems` 3 分区扩展 | 需适配 8 Pro 的 `yupei-switch.py`、KernelSU 模块与离线 GPT 拆分脚本 |
| **长期使用边界** | 受 Android 双清影响（恢复出厂会删 `userdata` 内文件，但不会损毁系统分区） | 独立 GPT 分区不受 Android 常规双清影响（但线刷会覆写 GPT） |

---

## 二、核心安全与存储机理

### 2.1 F2FS GC 防护机理（`crates/skyward-block/src/area.rs`）

Android `userdata` 使用 F2FS + FBE（File-Based Encryption），后台 GC（垃圾回收）和写时复制（CoW）会迁移普通文件的物理块。Skyward 在 `area::create()` 中复用与 Android 原生 `libfiemap`（DSU / Virtual A/B）一致的五重防护链：

1. **前置 Pin 锁定**：检测 `/sys/fs/f2fs/<dev>/features` 支持 `pin_file` 时，先对空文件执行 `F2FS_IOC_SET_PIN_FILE`（`0x4004_F50D`，参数 `1`），再通过 `fallocate(fd, 0, 0, size)` 分配物理块（处理 `EAGAIN` 分段分配直到填满）；随后校验 `FS_IOC_GETFLAGS` 已置位 `FS_NOCOW_FL`（`0x0080_0000`）且 `F2FS_IOC_GET_PIN_FILE`（`0x8004_F50E`）返回迁移块数 `moved == 0`。
2. **物理区间采集与严格过滤**：调用 `FS_IOC_FIEMAP`（`0xC020_660B`，带 `FIEMAP_FLAG_SYNC`），合并相邻物理区间并拒绝任何带有 `UNFIT` 标志（未分配、延迟分配、未对齐、内联/尾部合并或共享块，掩码 `0x2 | 0x4 | 0x8 | 0x100 | 0x200 | 0x400 | 0x800 | 0x2000`）或存在空洞的文件，区间上限 `MAX_EXTENTS = 50,000`。
3. **底层块设备穿透校验**：`partition_under()` 沿 `/sys/block/dm-*/slaves` 向下穿透 `default-key`/`crypt`/`bow`/`linear(offset=0)` 一对一映射层，确认底层裸分区为 `PARTNAME=userdata`，确保 `FIEMAP` 物理偏移直接对应 `userdata` 裸分区字节偏移。
4. **不可变属性锁死**：调用 `FS_IOC_SETFLAGS` 为文件置位 `FS_IMMUTABLE_FL`（`0x0000_0010`），防止 Android 用户态、清理工具或误操作删除或截断该文件（卸载时由 `Area::remove()` 清除该位后删除）。
5. **4 KiB `SKYWARD AREA` 魔数头校验**：每个区域首 `4096` 字节为明文头（经独立 `dm-linear` 绕过 F2FS/FBE 直接写入）：
   - `0..16`：固定魔数 `b"SKYWARD AREA\0\0\0\x01"`
   - `16..32`：16 字节随机区域 ID（`/dev/urandom` 生成，TOML 中以 32 位小写十六进制保存）
   - `32..40`：小端 `u64` 区域总字节数（含 4 KiB 头）
   - 每次切换系统、写入镜像或 Ubuntu initramfs 映射根分区前，`check_header()` 都会直接从 `userdata` 裸分区的 `extents[0].0` 读出并核验魔数、ID 与长度；一旦 Android 双清或块被复用，魔数头失效，流程立即 Fail-Closed 拒绝挂载或写入，杜绝越界踩坏用户数据。

### 2.2 双系统互斥原则（严禁 Ubuntu 挂载 `userdata`）

- **绝对红线**：在主线 Ubuntu 运行期间，**严禁以任何方式（读写或只读）挂载 Android 的 `userdata` 分区**！Ubuntu 仅通过 `dm-linear` 访问 `ubuntu.img` 所对应的固定物理扇区；若同时在 Linux 侧挂载 F2FS `userdata`，双层缓存与元数据写入将直接导致 F2FS 损坏。
- **内核级安全带**：经核查当前 `yupei` 主线内核配置（`~/yupei-work/out/stage5c-kernel/.config`），`# CONFIG_F2FS_FS is not set`，主线内核本身未编译 F2FS 驱动，从内核层进一步阻断了误挂载风险（持久化内核应继续保持 `CONFIG_F2FS_FS` 关闭）。
- **跨系统文件互传替代方式**：
  1. **Skyward Recovery 内置文件管理 / MTP / ADB**（在恢复模式下统一读写 `/data/media/0` 或挂载 `ubuntu.img`）；
  2. **局域网传输 / 云盘 / 同步服务**（Syncthing、SFTP、SMB、KDE Connect）；
  3. **外接 USB-C U 盘 / 移动固态硬盘**（主线 4nm QMP v6 USB3 5 Gbps 已在 Stage 3b 实机跑通）。

### 2.3 长期使用边界与运维须知

- **`userdata` 空间余量**：`skyward-systems/src/install.rs` 的 `room()` 函数强制为 Android OTA 保留至少一个 `super` 分区容量（本机 `13 GiB`）+ `store` 容量（3 分区模式下约 `600 MiB`）+ 4 KiB 头；建议分配 `ubuntu.img` 后仍为 Android 保留 ≥ 20 GiB 可用空间，避免 F2FS 高水位触发激进 GC。
- **碎片控制**：首次创建 `ubuntu.img` 前如 `userdata` 空间极度碎片化，可能导致 `FIEMAP` 区间数接近 `50,000` 上限；建议在充足连续空闲空间下一次性分配合理容量（如 `64 GiB`）。
- **Android 恢复出厂设置（双清）影响**：执行普通 Wipe Data 会清除 `userdata` 中的 `store` 与 `ubuntu.img`；Skyward 内置了“保留双系统的恢复出厂”（`--reset_keeping=... --keep_systems`），且即使 `/metadata` 被清空，`switch::held()` 也能通过 `boot::starts_from_data()` 识别出 A 槽仍驻留第二系统镜像（`Held::Unrecorded`）并提示用户处理。

### 2.4 `recovery_a` 物理隔离救砖网与绝对禁碰分区红线

| LUN | 分区名 | 本机实测大小（4 KiB 扇区） | Stage 6B 权限 | 说明 |
|---|---|---|---|---|
| LUN0 | `misc` | `4.0 MiB`（`1,024` 扇区） | **允许 BCB 读写** | 仅读写前 `2048` 字节 BCB（`boot-recovery` + `--switch_system=...`），保留 `32 KiB` 后 `memtag` 等区域 |
| LUN0 | `metadata` | `64.0 MiB`（`16,384` 扇区） | **仅 Skyward 读写** | 持久化状态文件 `/metadata/skyward/systems.toml`（原子临时文件 + `fsync` + `rename`） |
| LUN0 | `userdata` | 动态至盘尾 | **仅 Pinned Extents** | 仅通过 Skyward 创建固定块文件；Ubuntu 侧仅经 `dm-linear` 访问 `ubuntu.img` 区间 |
| LUN4 | `boot_a` | **`96.0 MiB`**（`24,576` 扇区） | **3 分区轮换** | Android 内核 ↔ 主线 Linux `7.4-rc2` 内核 |
| LUN4 | `init_boot_a` | **`8.0 MiB`**（`2,048` 扇区） | **3 分区轮换** | Android `init_boot`（含 KernelSU）↔ 主线精简 initramfs + Skyward `/skyward/map` |
| LUN4 | `vendor_boot_a` | **`96.0 MiB`**（`24,576` 扇区） | **3 分区轮换** | Android `vendor_boot` ↔ 主线隔离 DTB（`prepare-boot-dtb-yupei.py`）+ `bootconfig` |
| LUN4 | `recovery_a` | **`100.0 MiB`**（`25,600` 扇区） | **纯 RAM 验通后刷入** | 驻留 Skyward Recovery，物理隔离的独立救砖与切换控制台 |
| LUN4 | `dtbo_a` | `24.0 MiB`（`6,144` 扇区） | **🚫 绝对禁碰** | 通过 `prepare-boot-dtb-yupei.py` 离线隔离兼容，永不刷写 |
| LUN4 | `vbmeta_a` | `128 KiB`（`32` 扇区） | **🚫 绝对禁碰** | 保持原厂状态，不额外刷写或破坏链式校验 |
| LUN5 | `persist` | `32.0 MiB`（`8,192` 扇区） | **🚫 绝对禁碰** | 存放传感器标定、TEE 密钥与无线校准，仅只读挂载 |
| LUN4 | 全部 `*_b` 槽 | 与 `*_a` 对称 | **🚫 绝对禁碰** | 全程仅操作当前活动槽位 `_a`，保留 `_b` 原样 |

---

## 三、子阶段 6B-1：`skyward-pad8-main` 的 `yupei` 机型适配（✅ 已完成纯 RAM 实机验收）

> **Stage 6B-1 实机验收摘要（零分区写入，纯 RAM `fastboot boot`）**：
> - 最终配置与补丁已同步至 `skyward-pad8-main/`：`devices/yupei.toml`（`3200×2136` 横屏、`density = 440`、`corner_radius = 54`、`[touch].rotation = 270`、`enable_touch_raw = "1"`、`vendor.xiaomi.hw.touchfeature-service` THP 服务）、`crates/skyward-config/src/lib.rs`（新增 `Touch.rotation`）、`crates/skyward/src/{input.rs,ui.rs}`（触控旋转映射）、`crates/skyward-info/src/lib.rs`（优雅忽略电池可选属性 `ENODATA`）、`crates/skyward-programs/src/secure.rs`（`Through::Direct` + `android.hardware.weaver`）。
> - 实机结果：10.9 s 进入 Recovery ADB root；`qseecomd` / `ssgtzd` / `keymint-service-qti` / `gatekeeper-service-qti` / `android.hardware.weaver` 5 个安全服务全部在线并完成密钥协商；NT36532E THP 触控与 270° 坐标映射正常；电池无报错；USB ADB 与 MTP 稳定在线（详见 `work/stage6-out/skyward/stage6b1-skyward-ram-capture.txt`）。

### 3.1 `devices/yupei.toml` 完整配置清单

对照 `crates/skyward-config/src/lib.rs` 的 `DeviceConfig` 结构体与 Android 17 / OS4.0 参考机型 `devices/nezha.toml`，以及本机 `OS4.0.12.0.XPZCNXM` 原厂 `recovery.img`（实测大小 `104,857,600` 字节，公开官方包 SHA-256 `5921aa1f0144658e3e08748d560ca53933cb6d44d99334f08c72e1ef1479911f`），`devices/yupei.toml` 初版字段规划如下：

```toml
[device]
codename = "yupei"
brand = "Xiaomi"
model = "Xiaomi Pad 8"
ab = true
soc = { hans = "第四代骁龙®8s移动平台", hant = "Snapdragon® 8s Gen 4 行動平台", en = "Snapdragon® 8s Gen 4 Mobile Platform" }
os_version_prop = "ro.mi.os.version.incremental"

[display]
# 实机原厂 DRM/FB 物理面板分辨率（待纯 RAM 首启实测确认 Recovery 帧缓冲是竖屏 2136x3200 还是横屏 3200x2136）
width = 2136
height = 3200
density = 360
diagonal = 11.2
corner_radius = 48

[modules]
sources = ["vendor_boot", "vendor_dlkm", "vendor", "system_dlkm"]
# 原厂 Recovery 下 Novatek NT36532E 触控模块名需在纯 RAM 首次启动时经 lsmod / vendor_dlkm 核实
# 若原厂 recovery ramdisk 已内建或由 first_stage 自动加载，可留空或填入对应模块名（如 nt36532_spi / xiaomi_touch）
load = []

[touch]
# 若 NT36532E 在原厂驱动下同样走小米 touch_raw 协议，需在纯 RAM 启动后核实 /sys/class/touch/touch_dev/enable_touch_raw
# 或由 [[service]] 拉起 /odm/bin/thp 服务；纯 RAM 验收阶段优先通过 adb shell 实测 /dev/input/event*
writes = []

[firmware]
# ADSP / TEE 安全世界应用与 WCN7750 固件位于 modem 分区（原厂 Recovery 默认不挂载）
partition = "modem"

[partitions]
# TEE 安全世界监听（qseecomd / keymint）依赖 persist 分区
mounted = ["persist"]

# Android 17 / OS4.0 原厂 Recovery 若缺少 logd 依赖库（对照 nezha.toml），纯 RAM 验证时按需启用
[logd]
libraries = ["/mnt/system/system/lib64/libsysutils.so", "/mnt/system/system/lib64/libcap.so"]

# 释放 CPU performance governor 与空闲掉电，防止 Recovery 下机身发热（对照 nezha.toml）
[[service]]
path = "/vendor/bin/sh"
args = ["/vendor/bin/init.kernel.post_boot.sh"]
libraries = ["/system/lib64", "/vendor/lib64"]
oneshot = true
user = "root"
groups = ["root", "system", "wakelock", "graphics"]

# [haptics]：小米平板 8 无线性振动马达，省略此段（DeviceConfig.haptics 为 Option<Haptics>）
# [wlan]：阶段 6B-1 首版可先省略，待核心显示/触控/解密/双系统验通后再按需补充 WCN7750（qca_cld3_wcn7750）

[update]
server = "https://update.miui.com/updates/miotaV3.php"

[stock]
version = "OS4.0.12.0.XPZCNXM"
# 填写对应 OS4.0.12.0.XPZCNXM 官方完整卡刷包 HTTPS URL（本地已有 recovery.img 时可直接传 --stock 跳过下载）
package = "https://bkt-sgp-miui-ota-update-alisgp.oss-ap-southeast-1.aliyuncs.com/OS4.0.12.0.XPZCNXM/yupei-ota_full-OS4.0.12.0.XPZCNXM-user-17.0-placeholder.zip"
recovery = "5921aa1f0144658e3e08748d560ca53933cb6d44d99334f08c72e1ef1479911f"

[backup]
# 平板无蜂窝基带，EFS/校准类以 persist 为主（可按实机 /dev/block/by-name 核对是否含 fsg/fsc）
efs = ["persist"]
data_skipped = [
    "vendor/tzstorage",
    "vendor/qtee",
    "vendor/mitee",
]

[wipe]
logs = [
    "/data/miuilog",
    "/data/vendor/diag",
    "/data/vendor/bsplog",
    "/data/vendor/log",
    "/data/vendor/ramdump",
    "/data/vendor/ramdump_ssr",
    "/data/vendor/ssrdump",
    "/data/vendor/tombstones",
    "/data/vendor/wlan_logs",
]
```

> **适配注意事项**：
> 1. **平板大屏 DPI 与方向**：Pad 8 面板物理分辨率为 `3200×2136`（11.2 英寸，约 `345 PPI`）。需在纯 RAM 首次启动后通过 `adb shell` 检查 DRM/FB 报告的原生宽×高方向，确认 UI 缩放密度（`360` 或 `400`）与触控坐标轴映射无 90° 错位。
> 2. **NT36532E 触控在原厂 Recovery 下的工作模式**：Pad 8 在 Android 侧使用 SPI THP（`nt36532` + 小米 touch 层）。纯 RAM 首启后若触控无响应，通过 `adb shell` 检查 `/proc/bus/input/devices`、`lsmod` 与 `/sys/class/touch/touch_dev/`，确认需要加载的 `.ko` 模块（`[modules].load`）及是否需要写 `enable_touch_raw = "0"` 或拉起用户态触控服务（`[[service]]`）。
> 3. **FBE 解密与密钥服务**：Skyward 自动从手机自身 `/vendor/etc/init`、`/odm/etc/init` 与 `vintf` 解析 `keymint`/`gatekeeper`/`weaver` 启动依赖；纯 RAM 首启后如解密报错，核查是否需在 `[libraries]` 或 `[[owners]]` 补充 OS4.0.12.0 缺失动态库或节点权限。

### 3.2 构建工具链与打包命令

在 WSL2 或 Linux 构建环境中准备 `rust-toolchain.toml` 指定版本的 Rust（含 `aarch64-linux-android` target）、**Android NDK r29** 与 **`cargo-ndk`**，在 `skyward-pad8-main/` 根目录执行：

```bash
# 1. 构建手机端 Skyward Recovery 主程序（ARM64 Android）
cargo ndk -t arm64-v8a --platform 30 build --release -p skyward

# 2. 静态链接构建第二系统引导程序 skyward-system-init（兼作 /skyward/map）
RUSTFLAGS="-C target-feature=+crt-static" \
  cargo ndk -t arm64-v8a --platform 30 build --release -p skyward-system-init \
  --target-dir target/system-init

# 3. 构建主机端打包工具 skyward-pack
cargo build --release -p skyward-pack

# 4. 基于本地原厂 OS4.0.12.0 recovery.img 打包 Skyward 镜像（约 100 MiB，含无签名 AVB footer）
target/release/skyward-pack recovery \
  --stock <STOCK_ROM_DIR>/images/recovery.img \
  --binary target/aarch64-linux-android/release/skyward \
  --system-init target/system-init/aarch64-linux-android/release/system-init \
  --config devices/yupei.toml \
  --font resources/fonts/MiSansVF.ttf \
  --mono resources/fonts/KirkMono-Regular.ttf \
  --mono-license resources/fonts/KirkMono-OFL.txt \
  --out target/skyward-yupei-recovery.img

# 5. 若需生成纯 RAM fastboot boot 测试镜像（合并原厂 boot.img 内核 + Skyward ramdisk）
target/release/skyward-pack boot \
  --kernel <STOCK_ROM_DIR>/images/boot.img \
  --ramdisk target/skyward-yupei-recovery.img \
  --out target/skyward-yupei-ramboot.img
```

### 3.3 纯 RAM 验收门禁（绝不先刷 `recovery_a`）

在平板进入 bootloader 模式后，**先使用纯 RAM 启动验收**（不写任何分区）：

```powershell
fastboot -s <serial> boot skyward-yupei-ramboot.img
```

全部满足以下 **5 项门禁** 后，方可进入后续改造与刷入 `recovery_a`：
1. **显示与布局**：Skyward 界面正常点亮，方向、圆角与字号在 3200×2136 屏幕上无裁切、无错位。
2. **触控准确**：全屏四角与底部按钮点击、滑动与输入法按键坐标完全吻合。
3. **FBE 数据解密**：输入锁屏密码/图案后成功解密并挂载 `/data`，文件管理器可列出 `/data/media/0`。
4. **`/metadata` 读写**：`adb shell` 确认 `/metadata` 可正常只读挂载并临时重挂载读写。
5. **USB ADB & MTP**：`adb shell`（root）与 MTP 文件传输稳定在线，无频繁掉线或 `logd` 重启循环。

---

## 四、子阶段 6B-2：`skyward-systems` 3 分区（`boot` + `init_boot` + `vendor_boot`）扩展改造规格（✅ 已完成实现、单测与镜像构建）

> **Stage 6B-2 实施与验证结果**：
> - **核心改动文件**：`crates/skyward-systems/src/{avb.rs,lib.rs,state.rs,store.rs,package.rs,install.rs,switch.rs,boot.rs}` 及 `crates/skyward-install/src/run.rs`（单刷 `vendor_boot` 前触发 `installed_boot_set()` 保护）。其中新增 `avb.rs` 为 Skyward 重建的 `init_boot`（`install_now` 与 `switch::other_init_boot`）自动补齐无签名 AVB 1.0 哈希尾（`AVB0` + `AVBf`，`alg=0`、`rollback_index=0`、`partition_name="init_boot"`，填充至完整 `store.init_boot` 分区大小），满足 SM8735P ABL 在解锁态下的 AVB footer 校验要求。
> - **单元测试**：`cargo test --workspace` 全工作区 **1,165 passed / 0 failed / 0 ignored**（其中 `skyward-systems` **39 passed / 0 failed**，覆盖 3 分区/2 分区安装包 `VNDRBOOT` v3/v4 头校验、600 MiB+4 KiB 容量预算、`init_boot → vendor_boot → boot` 严格写入顺序、3 分区互切与字节/SHA-256 精确还原、`init_boot` 无签名 AVB 1.0 footer 生成与 `with_start`/`starts_from_data`/`with_program` 往返校验、断电中途 `resume()` 续传、`vendor_boot` 外部篡改触发 `Held::Rewritten` 与 `ensure_installed()` 拒绝覆写、`own_vendor_boot` 下 `changed_in()` 避免误报及旧 2 分区状态向下兼容）。
> - **静态检查**：主机 `cargo clippy --workspace --all-targets -- -D warnings` 与交叉编译 `cargo ndk -t arm64-v8a --platform 30 clippy --workspace --all-targets -- -D warnings` 均 **0 warnings / 0 errors** 通过。
> - **最终产物**：`work/stage6-out/skyward/skyward-yupei-recovery.img`（`104,857,600` 字节 / `100 MiB`，基于官方 `OS4.0.12.0` `recovery.img` 封装，ramdisk `51,705,835` 字节），SHA-256：`30e48601292f6a8081fcbcb803b261b5c4ad593aedf0872a672f494ef3fa86f4`。

上游 `skyward-pad8-main` 的 `skyward-systems` 默认假设第二系统复用原厂 `vendor_boot`（仅轮换 `boot` + `init_boot`）。但主线 Linux 7.4-rc2 需要独立的 `vendor_boot.img`（包含经 `prepare-boot-dtb-yupei.py` 隔离的 SM8735P 主线 DTB 与 `bootconfig`）。因此需要对 `crates/skyward-systems/src/` 下的 **6 个源文件** 进行精准、向下兼容的 3 分区扩展改造。

### 4.1 逐文件改造清单

| 文件路径 | 涉及结构体 / 函数 | 具体改造内容 |
|---|---|---|
| `crates/skyward-systems/src/state.rs` | `Store`、`Saved`、`Written`、`System` | 1. `Store` 新增 `#[serde(default)] pub vendor_boot: u64`（记录 `vendor_boot` 分区字节数，本机 `96 MiB`）；<br>2. `Saved` 新增 `#[serde(default)] pub vendor_boot: String`（记录该条目内 `vendor_boot` 全分区 SHA-256）；<br>3. `Written` 新增 `#[serde(default)] pub vendor_boot: String`（记录切换写入后 `vendor_boot` 实读 SHA-256）；<br>4. `System` 新增 `#[serde(default)] pub own_vendor_boot: bool`（标记第二系统是否自带独立 `vendor_boot.img`，与原有的 `vendor_boot: String` 原厂校验哈希区分）。 |
| `crates/skyward-systems/src/store.rs` | `VENDOR_BOOT`、`Store::size_for`、`Store::offset`、`parts`、`save`、`check`、`held`、`restore`、`put` | 1. 新增常量 `pub const VENDOR_BOOT: &str = "vendor_boot";`；<br>2. `Store::size_for(boot, init_boot, vendor_boot)` 改为 `HEADER + ENTRIES * (boot + init_boot + vendor_boot)`；<br>3. `Store::offset(entry)` 改为 `HEADER + u64::from(entry) * (self.boot + self.init_boot + self.vendor_boot)`；<br>4. `parts()` 在 `store.vendor_boot > 0` 时追加 `(VENDOR_BOOT, partition(dir, VENDOR_BOOT, slot), store.vendor_boot, store.boot + store.init_boot)`；<br>5. `save()` / `check()` / `held()` 遍历全部 3 个分区读写与 SHA-256 核验；<br>6. `restore()` 按 **`init_boot → vendor_boot → boot`** 的顺序依次写入并读回校验（详见 §4.3）；<br>7. `put()` 增加参数 `vendor_boot: Option<(&mut dyn Read, u64)>`：当提供独立 `vendor_boot.img` 时将其补零写入该条目第 3 段；当为 `None` 时自动复制当前槽位原厂 `vendor_boot` 填充（向下兼容不含 `vendor_boot.img` 的旧安装包）。 |
| `crates/skyward-systems/src/package.rs` | `VENDOR_BOOT`、`Contents`、`read()` | 1. 新增常量 `pub const VENDOR_BOOT: &str = "vendor_boot.img";`；<br>2. `Contents` 新增 `pub vendor_boot: Option<u64>`；<br>3. `read()` 检测 zip 内是否存在 `vendor_boot.img`，若存在则校验 `size > 0` 并记录字节数，不存在则为 `None`。 |
| `crates/skyward-systems/src/install.rs` | `Store::needed`、`room_now`、`changed`、`install_now` | 1. `Store::needed()` 与 `room_now()` 将 `vendor_boot` 分区大小纳入 `store` 预留空间计算；<br>2. `install_now()` 首次创建 `store` 时查询并保存 `boot`/`init_boot`/`vendor_boot` 三分区大小；调用 `store::put()` 时若 `contents.vendor_boot.is_some()` 则流式传入 `zip.by_name(VENDOR_BOOT)`，否则读取当前槽位原厂 `vendor_boot` 分区填充；写入 `System { own_vendor_boot: contents.vendor_boot.is_some(), ... }`；<br>3. `changed()` 逻辑优化：当 `system.own_vendor_boot == true` 时，仅比对 `dtbo` 是否被 HyperOS OTA 变更（因第二系统使用自带的 `vendor_boot`），避免误报；`own_vendor_boot == false` 时维持原厂 `vendor_boot` + `dtbo` 双比对。 |
| `crates/skyward-systems/src/switch.rs` | `switch`、`resume`、`finish`、`held` | 1. `finish()` 通过升级后的 `store::save()` 与 `store::restore()` 自动完成 3 分区原子备份与恢复；<br>2. `held()` 对比 `Written` 时涵盖 `boot`、`init_boot`、`vendor_boot` 全部 3 个哈希：任一分区被外部 `fastboot` 改写即返回 `Held::Rewritten`，阻断 `ensure_installed()` 静默覆盖；<br>3. 兼容旧状态文件（`state.written == None` 或 `written.vendor_boot.is_empty()`）的回退比对。 |
| `crates/skyward-systems/src/boot.rs` | `with_start`、`with_program`、`starts_from_data` | **主体逻辑无需破坏性改动**，重点核验：<br>1. `with_start()` / `with_program()` 将 `skyward/map`（`0o750`）与 `skyward/system.toml`（`0o644`）打成 LZ4-legacy（`02 21 4c 18`）cpio 追加到主线 `init_boot.img` 原有 ramdisk 末尾，并记录 `own_ramdisk` 字节长度；<br>2. `starts_from_data()` 逆向扫描 `init_boot` 中的 LZ4-legacy 头并检出 `skyward/system.toml`，在 `/metadata` 丢失时仍可准确识别 `Held::Unrecorded`。 |

### 4.2 Store 布局扩展与容量预算

`store` 文件位于 `/data/skyward/systems/store`，采用 **头部 + 3 槽双缓冲** 结构（Entry 0 / Entry 1 交替保存主系统 HyperOS 的最新完整快照，Entry 2 `OTHER` 固定保存第二系统 Ubuntu）：

| 区域 | 偏移计算 | Pad 8（`yupei`）实测大小 | 说明 |
|---|---|---|---|
| `Area` Header | `0x0000` | `4 KiB` | `SKYWARD AREA` 魔数 + 随机 ID + 总字节数 |
| **Entry 0**（Installed 槽 0） | `4 KiB + 0 × 200 MiB` | `96 + 8 + 96 = 200 MiB` | HyperOS A 槽快照（`boot_a` + `init_boot_a` + `vendor_boot_a`） |
| **Entry 1**（Installed 槽 1） | `4 KiB + 1 × 200 MiB` | `96 + 8 + 96 = 200 MiB` | HyperOS 交替备份槽，保证写入新快照期间上一份完好 |
| **Entry 2**（`OTHER` 槽） | `4 KiB + 2 × 200 MiB` | `96 + 8 + 96 = 200 MiB` | Ubuntu 26.04 槽（主线 `boot.img` + `init_boot.img` + `vendor_boot.img`） |
| **Store 总大小** | — | **`600 MiB + 4 KiB`** | 全程 pinned + immutable，绝不移动物理块 |

### 4.3 原子写入顺序与断电续传安全

1. **写入前先落状态**：`switch::switch()` 先构造目标 `init_boot`（验证不超 `8 MiB` 且包含最新 `system-init`），随后将 `state.switching = Some(Switching { to, slot, saved: false })` 以“写临时文件 → `fsync` → `rename` → 目录 `fsync`”原子落盘到 `/metadata/skyward/systems.toml`。
2. **先存后写**：若目标槽位当前是 HyperOS（`Who::Installed`）且 `!switching.saved`，先将当前 3 分区完整读出写入 `Store::next_save()`（Entry 0/1 交替），回读校验 3 个 SHA-256 全匹配后，再将 `switching.saved = true` 与新 `state.saved` 原子写入 `/metadata`。
3. **严格分区写入顺序（`init_boot → vendor_boot → boot`）**：在 `store::restore()` 中调整遍历顺序，先写 `init_boot`（`8 MiB`）→ 再写 `vendor_boot`（`96 MiB`）→ 最后写 `boot`（`96 MiB`），每写完一个分区立即 `sync_all()` + `drop_cache()` + 全分区回读 SHA-256 校验。将 `boot` 放在最后可最大程度降低半写态下内核与 DTB 错配的窗口；即使中途断电，下次进 Skyward 自动调用 `install::resume()` 依据 `/metadata/skyward/systems.toml` 无缝续传完成，且绝不会把半写态分区误当成 HyperOS 覆盖备份。
4. **`ensure_installed()` 保护与 `starts_from_data()`**：在 Skyward 中执行任何刷包、槽位切换、恢复出厂或备份启动分区前，均会调用 `ensure_installed()`；若当前处于 Ubuntu 态且 3 分区哈希与 `state.written` 一致，则自动切回 HyperOS 后再继续；若外部通过 `fastboot` 改动了 3 分区中的任意一个（`Held::Rewritten`），则强制中止并要求用户在“双系统”页面明确确认，绝不静默覆盖。

---

## 五、子阶段 6B-3：主线 Ubuntu 26.04 持久化内核、Initramfs（`/skyward/map`）与 Skyward 安装包构建（✅ 已完成构建与解析自检）

> **Stage 6B-3 构建与离线自检结果（零实机写入）**：
> - **持久化内核与独立 DTS**：在 `yupei/stage6` 提交 `657a06c8c`（已导出 `work/stage6-out/yupei-stage6b-persistent-kernel.patch`），新增 `sm8735-xiaomi-yupei-persistent.dts`（`#include "sm8735-xiaomi-yupei.dts"` 并仅在持久化构型中开启 `&ufs_mem_phy` / `&ufs_mem_hc`）；`CONFIG_BLK_DEV_DM=y`、`CONFIG_NVMEM_SPMI_SDAM=y`、`CONFIG_NVMEM_REBOOT_MODE=y`、`CONFIG_RD_LZ4=y`、`CONFIG_EXT4_FS=y`、`# CONFIG_F2FS_FS is not set`。经 `prepare-boot-dtb-yupei.py`（`OS4.0.12.0` `dtbo_a`，145 fixups，421 硬件节点不变）生成隔离 DTB，核验 `ufs@1d84000` 与 `phy@1d80000` 均为 `"okay"`。
> - **100 GiB 容量机制**：`system.toml` 设置 `minimum = 107374182400`（精确 `100 GiB`），Skyward `install::sizes()` 自动向上取整并在 UI 默认提供 **`108 GB`（`100.58 GiB`）**（以及 `128 GB` / `256 GB`）；zip 内携带紧凑 `8.7 GiB`（`9,328,132,096` 字节）ext4 `rootfs.img`（建盘参数 `-E resize=262144M`），首次启动由 `yupei-resize-root.service` 在线执行 `resize2fs /dev/skyward-root` 无缝扩容至全量 `108 GB`（`100.58 GiB`）空间。
> - **Skyward 主机解析自检（`skyward-systems` 实测通过）**：
>   - `package::is_system()` = `true`，`package::read()` 检出 `id="ubuntu"`、`init_boot=true`、`vendor_boot=Some(90112)`、`least()=107374182400`；
>   - `BootImage::parse(boot.img)` 校验 v4 内核 `42,500,608` 字节（`ramdisk=0`）；
>   - `boot::with_start(init_boot.img, system-init)` 与 `boot::with_program()` 往返均通过，注入 `system-init`（`1,036,248` 字节）后 `init_boot.img` 总长 **`1,875,968` 字节（`1.79 MiB` ≤ `8 MiB`）**，`boot::starts_from_data()` 返回 `true`；
>   - `yupei-switch-os`（`/usr/local/bin/yupei-switch-android` / `yupei-reboot-skyward`）生成的 2048 字节 BCB 通过布局校验，完整保留 `status[32..64]` 与 `stage/reserved[832..2048]`。
> - **归档产物（`work/stage6-out/skyward/`，详见 `SHA256SUMS`）**：
>   - `ubuntu-26.04-yupei-skyward.zip`：`4,149,409,177` 字节（`3.86 GiB`，ZIP64 Deflate），SHA-256：`eb9678b47eb075392d43287ccfa2d79a09da42ad9fed032f88b97ce719e9c434`
>   - `ubuntu-yupei-boot.img`：`42,508,288` 字节（`40.54 MiB`），SHA-256：`e99e9706178fd460d649b842421209abee47121e1ae9c935d6f78af0a9080e4e`
>   - `ubuntu-yupei-init_boot.img`：`1,155,072` 字节（`1.10 MiB`），SHA-256：`ba27bf5063f6b7c3e24cdde41ecf39047ee6b8d33bc0fcc42d89aa1d0df8629b`
>   - `ubuntu-yupei-vendor_boot.img`：`90,112` 字节（`88 KiB`），SHA-256：`df95c52352784ae5a8ee050680c4af459bf9f8859a6992d6b6f6752734ca24c4`
>   - 构建脚本：`work/stage6-out/skyward/build_stage6b_persistent.sh`

### 5.1 持久化内核配置核查（已对照 `stage5c-kernel/.config` 实测）

经只读核查当前最新内核构建配置 `~/yupei-work/out/stage5c-kernel/.config`，持久化内核需确认及修改项如下：

| 配置项 / DTS 节点 | 当前纯 RAM 基线状态 | Stage 6B 持久化要求 | 工程原因 |
|---|---|---|---|
| `CONFIG_BLK_DEV_DM` | ⚠️ **`=m`**（模块） | **必须改为 `=y`（内建）** | `/skyward/map` 在极早期 initramfs 直接打开 `/dev/device-mapper` 创建 `dm-linear` 根设备，内建可彻底避免模块加载依赖与竞态 |
| `CONFIG_RD_LZ4` / `CONFIG_DECOMPRESS_LZ4` / `CONFIG_LZ4_DECOMPRESS` | ✅ `=y` | 保持 `=y` | 内核原生解压 Skyward 追加到 `init_boot.img` 末尾的 LZ4-legacy cpio（`/skyward/map` + `/skyward/system.toml`） |
| `CONFIG_SCSI_UFSHCD` / `CONFIG_SCSI_UFSHCD_PLATFORM` / `CONFIG_SCSI_UFS_QCOM` / `CONFIG_PHY_QCOM_QMP_UFS` | ✅ `=y` | 保持 `=y` | 主线 UFS 4.0 MCQ 控制器与 QMP PHY 驱动内建，initramfs 启动即探测 `userdata` 与 `misc` |
| `CONFIG_EXT4_FS` / `CONFIG_DEVTMPFS` / `CONFIG_TMPFS` | ✅ `=y` | 保持 `=y` | 挂载 ext4 `ubuntu.img` 与 `/dev` 节点 |
| `CONFIG_F2FS_FS` | ✅ `is not set` | **保持关闭** | 内核级防误挂载 Android `userdata` 安全带 |
| `CONFIG_NVMEM_SPMI_SDAM` / `CONFIG_NVMEM_REBOOT_MODE` | ✅ `=m` | 保持 `=m`（推荐改为 `=y`） | 支持 Ubuntu 侧 `systemctl reboot recovery` / `reboot bootloader` 经 PMIC SDAM 写入重启原因 |
| `sm8735-xiaomi-yupei.dts` 中 `&ufs_mem_hc` / `&ufs_mem_phy` | `disabled`（纯 RAM 保护） | **切为 `status = "okay"`** | 仅在持久化内核分支/独立 DTS 中启用 UFS（保留纯 RAM 诊断构型能力） |

### 5.2 Boot Image v4 三镜像构建规范

小米平板 8（`yupei`）使用 **Android Boot Image v4**（`vendor_boot` 页大小 `4096` 字节，含 `bootconfig`），三镜像构建分工明确：

1. **`boot.img`（≤ `96 MiB`）**：
   - 使用 AOSP `mkbootimg --header_version 4` 封装主线压缩内核 `Image.gz`（含 Stage 1–6A 全套驱动与 `CONFIG_BLK_DEV_DM=y`），不带 ramdisk（ramdisk 独立放在 `init_boot.img`）。
2. **`vendor_boot.img`（≤ `96 MiB`）**：
   - 使用 `mkbootimg --header_version 4 --pagesize 4096` 封装：
     - `--dtb`：由 `work/tools/prepare-boot-dtb-yupei.py` 基于当前 A 槽 **`OS4.0.12.0` `dtbo_a`（145 fixups）** 离线隔离生成的 `sm8735-xiaomi-yupei-isolated.dtb`；
     - `--vendor_cmdline` / `--vendor_bootconfig`：主线启动参数（如 `earlycon=efifb` / `console=tty0` / `loglevel=4` / `yupei.boot=skyward`；Stage 5c 已实测去除 `clk_ignore_unused pd_ignore_unused` 后 2/2 轮 `s2idle` 稳定，持久化镜像不再携带调试参数）；
     - `--vendor_ramdisk`：空或极简占位（所有主线 initramfs 统一收敛至 `init_boot.img`，简化维护）。
3. **`init_boot.img`（≤ `8 MiB`）**：
   - 使用 `mkbootimg --header_version 4` 封装主线精简 **LZ4-legacy 压缩** 的 `initramfs.cpio.lz4`（建议控制在 `2–4 MiB` 内，为 Skyward 动态追加静态链接的 `/skyward/map` + `/skyward/system.toml` 留足 ≥ `2 MiB` 裕量）。
   - **关键约束**：`init_boot.img` 本身必须为合法的 Boot Image v4（`kernel_size = 0`），Skyward 在安装（`boot::with_start`）和每次切换（`boot::with_program`）时会自动截断至 `own_ramdisk` 并追加最新版 `/skyward/map` 与 `/skyward/system.toml`。

### 5.3 主线 Initramfs 与 `/skyward/map` 集成流程

查阅 `crates/skyward-system-init/src/main.rs`（`sys::map()`）可知，当该静态二进制以路径 `/skyward/map`（`argv[0]` 基名为 `"map"`）被调用时，它会依次完成：
1. 读取 `/skyward/system.toml`（含 `id`、`filesystem`、`init` 与 `root: Area` 的 `extents` 列表）；
2. 轮询 `/sys/class/block/*/uevent`（超时 15 秒）查找 `PARTNAME=userdata`，创建 `/dev/block/userdata`；
3. 读取 `/sys/class/misc/device-mapper/dev` 并创建 `/dev/device-mapper`；
4. 直接从 `userdata` 偏移 `extents[0].0` 读取 4 KiB 并校验 `SKYWARD AREA` 魔数、ID 与长度；
5. 调用 `dm::activate("skyward-root", &targets, false)` 映射 `HEADER..size`（跳过前 4 KiB 头），创建块设备节点 **`/dev/skyward-root`**（对应底层 `dm-linear` `/dev/dm-0`），向标准输出打印 `/dev/skyward-root\n` 并以退出码 `0` 退出。

因此，主线 Ubuntu `init_boot.img` 中的 `/init` 脚本（BusyBox `ash`）极简且确定性高：

```sh
#!/bin/sh
set -eu

mount -t devtmpfs devtmpfs /dev
mount -t proc proc /proc
mount -t sysfs sysfs /sys

# 1. 调用 Skyward 注入的静态 /skyward/map 映射 userdata 中的 pinned extents
ROOT_DEV="$(/skyward/map)"
if [ ! -b "$ROOT_DEV" ]; then
    echo "skyward-init: /skyward/map failed or invalid block device: $ROOT_DEV" > /dev/kmsg
    exec /bin/sh
fi

# 2. 挂载 ext4 根文件系统（严禁挂载 userdata）
mkdir -p /newroot
mount -t ext4 -o rw,noatime "$ROOT_DEV" /newroot

# 3. 移交虚拟文件系统并 switch_root 至 systemd (/sbin/init)
mount --move /dev /newroot/dev
mount --move /proc /newroot/proc
mount --move /sys /newroot/sys
exec switch_root /newroot /sbin/init
```

> **异常保护说明**：若 `/skyward/map` 返回非零（例如用户误双清导致 `SKYWARD AREA` 魔数失效），initramfs 不应盲目尝试挂载其他分区；可先写 BCB `boot-recovery`（`--system_stopped --reason=...`）至 `misc` 并触发重启回 Skyward Recovery，或降级到 USB NCM 救援 shell。

### 5.4 标准化 `.deb` 包组装清单与 Skyward 安装包（`.zip`）结构

#### 5.4.1 Ubuntu 26.04 ARM64 持久化根文件系统必装 `.deb` 清单

| 包名 | 关键内容 | 来源阶段 |
|---|---|---|
| `linux-image-7.4.0-rc2-yupei` | 主线内核模块（`/lib/modules/7.4.0-rc2-yupei`）、Stage 6A Wi-Fi+BT 共存与全部驱动 | `yupei/stage6` @ `c82e4371b` + `CONFIG_BLK_DEV_DM=y` |
| `yupei-local-firmware` | 本机只读提取的 ADSP / GPU（`gen80600_gmu.bin` 等）/ VPU（`vpu30_2v.mbn`）/ NT36532E / WN8030 / WCN7750-BT（`ornbtfw10`）/ WCN7750-Wi-Fi（`ath12k/WCN7750/hw1.0/*`）固件（**严禁入公开仓库**） | `work/private-firmware/` |
| `yupei-mesa` | 无 LLVM 构建的 Mesa 26.2.6（`yupei-adreno825.patch`，GLES 3.2 + Turnip Vulkan 1.4） | Stage 4b |
| `yupei-sensors` + `yupei-iio-sensor-proxy` | `hexagonrpcd`、`libssc`、71 ODM + 6 Vendor 传感器静态配置、udev `ACCEL_MOUNT_MATRIX="0, 1, 0; -1, 0, 0; 0, 0, 1"` 及本机 `persist` 标定同步脚本 | Stage 6A（`work/stage6-out/sensors/*.deb`） |
| `yupei-device-support` | `yupei-thp-finger`、AudioReach `Xiaomi-Pad-8-tplg.bin` + UCM2 + PipeWire 4ch 限幅配置、`/etc/tmpfiles.d/x11-yupei.conf`（固化 `/tmp/.X11-unix` `1777 root:root`）、`yupei-switch-os` 跨系统切换工具 | Stage 2b–6B |

#### 5.4.2 Skyward 第二系统 `.zip` 安装包结构

使用无压缩或标准 Deflate 打包为 `ubuntu-26.04-yupei-skyward.zip`，根目录包含 5 个文件：

| 文件名 | 必需性 | 说明 |
|---|---|---|
| `system.toml` | 必需 | 见下方示例清单（`id = "ubuntu"`，严禁使用 `"installed"`） |
| `boot.img` | 必需 | Boot Image v4 主线内核镜像（≤ `96 MiB`） |
| `init_boot.img` | 必需 | Boot Image v4 主线精简 initramfs（≤ `8 MiB`，预留 `/skyward/map` 追加空间） |
| `vendor_boot.img` | 必需（6B-2 扩展） | Boot Image v4 主线隔离 DTB + `bootconfig`（≤ `96 MiB`） |
| `rootfs.img` | 必需 | 原始 ext4 根文件系统镜像（安装后首次启动由 `resize2fs` 自动扩容至所选 `Area` 大小，如 `64 GiB`） |

`system.toml` 示例：

```toml
id = "ubuntu"
name = "Ubuntu 26.04"
version = "26.04-yupei-stage6b"
filesystem = "ext4"
init = "/sbin/init"
# 最小允许分配容量（字节）：16 GB
minimum = 16000000000
```

### 5.5 跨系统一键切换命令（基于 `misc` BCB）

对照 `crates/skyward-sys/src/bcb.rs`，Skyward 在 `misc` 分区前 `2048` 字节读取标准 Android BCB（`command[0..32]` 为 `"boot-recovery\0"`，`recovery[64..832]` 为 `"recovery\n--switch_system=<target>\n\0"`），重启进入 `recovery_a` 后由 Skyward 自动完成 3 分区轮换并直接重启进入目标系统：

- **Ubuntu → Android（HyperOS）**：
  - 封装 `yupei-switch-os android`（root 执行）：安全定位 `PARTNAME=misc` 块设备，保留 `misc` 偏移 `2048` 字节之后及 `status`/`stage` 字段不变，仅覆写 `command = "boot-recovery"` 与 `recovery = "recovery\n--switch_system=installed\n"`，执行 `fsync()` 后调用 `systemctl reboot recovery`。
- **Android（HyperOS）→ Ubuntu**：
  - 方案 A（推荐，免 root 亦可）：手动重启进入 Skyward Recovery（音量上+电源）→ 主页点击 **Dual boot** → 切换至 **Ubuntu 26.04** 并重启；
  - 方案 B（KernelSU root 一键切换）：通过快捷脚本向 `/dev/block/by-name/misc` 写入 `command = "boot-recovery"` 与 `recovery = "recovery\n--switch_system=ubuntu\n"` 后执行 `reboot recovery`。

---

## 六、子阶段 6B-4：Fail-Closed 备份、实机安装与回归验收流程

### 6.1 落盘前必做备份（不可跳过）

在刷入 `recovery_a` 或执行任何分区写入前，必须在 Android root（或纯 RAM Skyward `adb shell`）下完成以下全量备份并做双端 SHA-256 核验，归档至主机离线安全位置（**绝不提交到代码仓库**）：

1. **全 6 个 UFS LUN（`sda`–`sdf`）的原始 GPT 备份**：每个 LUN 备份主 GPT（前 `34` 个 4 KiB 扇区）与备份 GPT（尾 `34` 个 4 KiB 扇区）及 `sgdisk -p` 文本快照；
2. **全部非 `userdata` 关键分区原厂镜像**：
   - LUN4：`boot_a`、`init_boot_a`、`vendor_boot_a`、`recovery_a`、`dtbo_a`、`vbmeta_a`（及对应 `_b` 槽对照备份）；
   - LUN0：`misc`、`metadata`；
   - LUN5：`persist`（设备唯一校准与无线/传感器数据，极其重要）；
3. **双端哈希核验**：平板侧 `sha256sum` 与主机侧 `Get-FileHash -Algorithm SHA256` 逐文件 100% 一致后，方可推进上线。

### 6.2 分步渐进式上线验收门禁

```mermaid
flowchart LR
    S1["1. 全量分区与6-LUN GPT备份"] --> S2["2. 纯RAM验证Skyward (fastboot boot)"]
    S2 --> S3["3. 刷入recovery_a并验回落"]
    S3 --> S4["4. 离线单元测试3分区扩展"]
    S4 --> S5["5. Skyward安装Ubuntu .zip"]
    S5 --> S6["6. 3轮Android<->Ubuntu互切+全栈回归"]
```

1. **门禁 1（纯 RAM 验通 Skyward 6B-1）**：✅ 已通过 `fastboot boot skyward-yupei-6b1-ram.img` 实机验收（显示、触控 270°、TEE/FBE 5 服务就绪、电池、ADB/MTP 全部绿灯）。
2. **门禁 2（3 分区扩展单元测试通过 6B-2）**：✅ 已通过主机 `cargo test --workspace`（1,165/1,165 通过，含 `skyward-systems` 39/39 与 `init_boot` 无签名 AVB 1.0 footer 往返测试）、主机 `cargo clippy --workspace --all-targets -- -D warnings` 及 `cargo ndk -t arm64-v8a --platform 30 clippy --workspace --all-targets -- -D warnings` 全部 0 告警，并已重编 100 MiB `skyward-yupei-recovery.img`（SHA-256 `30e48601292f6a8081fcbcb803b261b5c4ad593aedf0872a672f494ef3fa86f4`）。
3. **门禁 3（刷入 `recovery_a` 并验收救砖网）**：
   ```powershell
   fastboot -s <serial> flash recovery_a skyward-yupei-recovery.img
   fastboot -s <serial> reboot recovery
   ```
   确认冷启进入 Skyward Recovery 正常，再重启回 HyperOS 确认 Android 日常使用、Wi-Fi、FBE、KernelSU 均零异常。
4. **门禁 4（安装 Ubuntu 26.04 `.zip` 安装包）**：
   - 将 `ubuntu-26.04-yupei-skyward.zip` 通过 MTP / ADB 推入设备或外接 U 盘；
   - 在 Skyward **Install** 页面选择安装包与根空间大小（如 `64 GB`），观察 `Allocating` → `Writing`（含写后回读 SHA-256 校验）→ `Finishing` 全部成功；
   - 确认 `/metadata/skyward/systems.toml` 生成完整的 `store`、`system`（含 `own_vendor_boot = true`、`own_ramdisk` 及 `root.extents`）。
5. **门禁 5（3 轮跨系统互切与全栈硬件回归）**：
   - **Round 1**：Skyward 内切换至 Ubuntu → 核验主线内核经 `/skyward/map` 挂载 `/dev/skyward-root` 并进入 GNOME 144 Hz 桌面 → 复核未挂载 `userdata`（`mount | grep userdata` 为空）→ 运行 `yupei-switch-os android` 一键切回 HyperOS；
   - **Round 2**：HyperOS 内正常使用并触发切换回 Ubuntu → 验收全栈硬件（144 Hz 双 DSI、Adreno 825 GLES/Vulkan、Iris VPU、NT36532E 触控/手写笔、WN8030 键盘、WCN7750 Wi-Fi+BT 共存、4× SIA9187 扬声器 + DMIC、ADSP SSC 自动旋屏/光感、红外 `ir-spi`、笔无线充 `sc96231`、`xiaomi_qbg`/`bq25960` 充电）；
   - **Round 3**：在持久化 Ubuntu 下执行连续 **2 轮 `s2idle` 休眠唤醒**（电源键 / 霍尔开盖 / 键盘唤醒），确认 `0` 内核告警、`0` SMMU fault、`0` WPSS/ADSP crash，再切回 HyperOS 确认 Android 完好无损。

---

## 七、风险与回退预案

- **场景 A：Skyward 刷入 `recovery_a` 后无法进入或黑屏**  
  → 进入 bootloader，执行 `fastboot -s <serial> flash recovery_a <原厂备份 recovery_a.img>` 秒级恢复原厂 Recovery。
- **场景 B：Ubuntu 启动卡死或内核崩溃**  
  → 长按音量上+电源进入 `recovery_a`（Skyward），在 **Dual boot** 页面一键切回 HyperOS（自动从 `store` Entry 0/1 恢复原厂 `boot_a` + `init_boot_a` + `vendor_boot_a`）；若连 `recovery_a` 也不可用，直接用 `fastboot` 刷回 §6.1 备份的原厂三镜像。
- **场景 C：HyperOS 日后执行 OTA 升级**  
  → OTA 会更新 `dtbo_a` 等分区；升级前务必先切回 HyperOS 并关闭双系统占用状态，升级完成后重新提取新版本 `dtbo_a`，使用 `prepare-boot-dtb-yupei.py` 重建主线 `vendor_boot.img` 并更新 Ubuntu 安装包。

---

## 八、Stage 6B-4 实机落盘验收记录与关键排障沉淀

### 8.1 实机备份、刷入与落盘结果

1. **全量离线备份（100% 双端 SHA-256 核验）**：归档至主机离线目录 `work/stage6-backups/20261225-pre-stage6b/`（含全 6 个 UFS LUN 的 12 份主/备 GPT、21 个原厂分区镜像及 `BACKUP_SHA256SUMS.txt`；严禁入库）。
2. **Skyward 持久化刷入 `recovery_a`**：最终产物 `work/stage6-out/skyward/skyward-yupei-recovery.img`（SHA-256 `1442130ba09bb19d66f77395226227ec85557e05e0db69e42e383a9d7ce1848c`，含 `init_boot_footed_preserving()` 保留 AVB PROP 描述符）。
3. **100 GiB Ubuntu 26.04 原生落盘**：经 Skyward 安装 `ubuntu-26.04-yupei-skyward.zip`（在 `userdata` 创建 108 GB / 100.58 GiB Pinned Extents 根镜像），首次冷启进入 Ubuntu 26.04 原生 OOBE 向导并直达 144 Hz GNOME Wayland 桌面，`df -h /` 确认为 `/dev/skyward-root 99G`，未挂载 `userdata`。
4. **当前实机热更新后内核镜像**：`work/stage6-out/skyward/ubuntu-yupei-boot.img`（SHA-256 `9776b0db43b6438659a15b1698253bf17b6cf893d4c61579cf61c47a216fd35e`，含 commit `39a38344e` LPASS 投票修复，完整校验表见 `work/stage6-out/skyward/SHA256SUMS`）。
5. **实机全栈验收**：144 Hz 双 DSI 显示、Adreno 825 GPU / Iris VPU、NT36532E 触控、WN8030 键盘/触控板、WCN7750 Wi-Fi 7（固定 MAC 跨重启保活校园网认证）+ BT 6.0、4× SIA9187 扬声器（`-12 dB` 硬保护）+ 内置 DMIC 麦克风、ADSP SSC 传感器（`yupei-hexagonrpcd-sns` + `iio-sensor-proxy` 均 `active`）、`xiaomi_qbg`/`bq25960` 充电、`s2idle` 深度休眠唤醒（`success=1 fail=0 last_failed_dev=''`，唤醒后 `XiaomiPad8` 声卡与 PipeWire 扬声器/麦克风完全在线）以及跨系统一键互切均已实机验通。

### 8.2 Stage 6B-4 关键实机坑点与根因修复

| 实机现象 | 根因分析 | 最终修复与固化位置 |
|---|---|---|
| **冷启 Boot Image v4 退回 Fastboot** | SM8735P ABL 即便解锁 BL 仍要求 `boot_a`/`init_boot_a`/`vendor_boot_a` 带完整 AVB footer、原厂 `os_version=15.0.0/2026-09`、`rollback_index=1788220800` 及 `com.android.build.boot.*` PROP；连续启动失败还会将 `slot-unbootable:a` 置为 `yes` | 使用本机密钥（严禁入库）签发 `SHA256_RSA4096` AVB footer；Skyward 新增 `init_boot_footed_preserving()`；遇 `slot-unbootable:a=yes` 执行 `fastboot --set-active=a` 复位；内核开启 `CONFIG_BOOT_CONFIG=y` |
| **切 Ubuntu 后 `reboot recovery` 报 Load Error** | SM8735P ABL 在引导 `recovery_a` 或 `fastboot boot` 时同样校验当前槽的 `vendor_boot_a` | `yupei-switch-os` / `yupei-reboot-skyward` 在写 `misc` BCB 前先从 Store 恢复原厂三镜像组并清 `occupied`/`written`，再调用 `systemctl reboot`（避免 systemd 259 `systemctl reboot recovery` 报 `Too many arguments`） |
| **内置驱动冷启找不到固件** | 持久化 `init_boot_a` 仅 8 MiB，无法塞入 30 MiB+ 私有固件，导致 `=y` 内置驱动在挂载 rootfs 前 `request_firmware` 失败 | 将 15 个固件依赖驱动（`qcom_q6v5_pas`/`qcom_pd_mapper`/`msm`/`qcom_iris`/`sia91xx`/`sc8280xp`/`xiaomi_qbg`/`bq25980`/`nt36532e_thp`/`hid_nanosic_wn8030`/`hci_uart`/`ath12k_wifi7` 等）改为 `=m` 并由 `/etc/modules-load.d/yupei.conf` 在挂载 rootfs 后加载 |
| **开机/休眠后无声（Dummy Output）且 ADSP 反复 watchdog 崩溃** | 实机打点证实：最后一个 AudioReach 流关闭（或 `s2idle` 触发 `va_macro`/`lpass_tlmm` `pm_runtime_force_suspend`）释放 `LPASS_HW_MACRO_VOTE` / `LPASS_HW_DCODEC_VOTE` 后约 **0.86–0.91 s**，SM8735P ADSP 固件在 LPASS 下电路径触发硬件 watchdog，恢复后 `q6prm-lpass-clock` 注册失败丢声卡 | 内核 commit `39a38344e`（`sound/soc/qcom/qdsp6/q6dsp-lpass-clocks.c`）在 `qcom,sm8735` 上为 `LPASS_HW_MACRO_VOTE` 与 `LPASS_HW_DCODEC_VOTE` 标记 `CLK_IS_CRITICAL`；同步保留 `/etc/udev/rules.d/90-yupei-lpass-pm.rules` 双重兜底。冷启与 `s2idle` 唤醒后零崩溃、声卡常驻 |
| **关机/切系统黑屏背光卡住 30–90 秒** | `unattended-upgrades.service` 关机时等待超时 | 屏蔽 `unattended-upgrades.service` 并配置 `/etc/systemd/system.conf.d/50-yupei-timeout.conf`（`DefaultTimeoutStopSec=10s`） |
| **短按电源键直接断电重启、合盖不休眠** | Ubuntu 默认 `HandlePowerKey=poweroff` 且 `sleep.conf` 未限定 `SuspendState=freeze` | 固化 `/etc/systemd/sleep.conf.d/50-yupei-sleep.conf` 与 `/etc/systemd/logind.conf.d/50-yupei-power.conf`（短按电源键与合盖均进 `s2idle`，长按关机） |
| **登录界面与桌面亮度自跳** | GDM 登录界面独立持有 `ambient-enabled=true`，开机即读 `stk3bcx` 光感改写背光 | 固化系统级 `/usr/share/glib-2.0/schemas/50_yupei-ubuntu-desktop.gschema.override`（`ambient-enabled=false`、`power-button-action='suspend'`）并执行 `glib-compile-schemas` |
| **重启后校园网认证失效 / Snap Firefox 播 B 站闪退 / `dracut` 报错** | `ath12k` 每次随机生成 MAC；Snap Firefox 在 ARM64 缺 SVE 环境下不稳定；旧版 Ubuntu 镜像残留 `7.0.0-14-generic` 记录 | 新增首次启动服务 `yupei-wifi-fixed-mac.service`（本机随机生成持久化本地管理 MAC，不写死真实 MAC）；改用清华源 + Mozilla 官方 `.deb` Firefox；清理 `*-generic` 残留记录；全部固化至 `work/stage6-out/skyward/build_stage6b_persistent.sh` |
