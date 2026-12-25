# 小米平板 8（`yupei` / SM8735P）Stage 6C-1 原生双摄像头移植与实机验收规格

> **文档状态**：✅ 已完成全栈实机验收（前置 OV08D10 + 后置 OV13B10 + CN3927V 对焦马达 + Titan 975 CAMSS + `libcamera 0.7.0` SoftISP + PipeWire / GNOME Snapshot 实时预览可用）  
> **对应代码基线**：`~/yupei-work/linux-yupei` 分支 `yupei/stage6`（commits `9d52ede68` → `b7f55c7ef` → `bb07c753d` → `b24a962f1`，基于 Linux `7.4-rc2`）  
> **关联文档**：[总移植规划](yupei-porting-plan.md) · [硬件基线](yupei-hardware-baseline.md) · [Stage 6B 双系统落盘规格](stage6b-skyward-dualboot-spec.md)  
> **导出补丁**：`work/stage6-out/patches/0005..0008-*.patch`

---

## 一、SM8735P（`yupei`）摄像头硬件真值拓扑

> 以下全部硬件参数均从本机原厂 `tunap-base-0x2b6.dts` 与 `yupei-dtbo-os4.0.12.0.dts` 提取并经实机验证，**未套用小米平板 8 Pro（`piano` / SM8750P）任何参数**。

| 模块 | 型号 / IP | 总线 / MMIO / 资源明细 |
|---|---|---|
| **摄像头主时钟** | `camcc-sm8735` | `0x0ade0000`（7× `LUCID_OLE` PLL、126 路时钟、8 路 BCR、6 路 GDSC） |
| **MCLK 时钟控制器** | `cambistmclkcc-sm8735` | `0x01760000`（`RIVIAN_OLE` PLL；后摄 MCLK3 = id 6，前摄 MCLK4 = id 8，均为 `19.2 MHz`） |
| **CAMSS ISP** | **Titan 975**（`qcom,sm8735-camss`） | `isp@ac86000`：5× CSIPHY v2.2.1（`0x0ada9000..0x0adb1000`）、3× CSID975 + 2× CSID-lite、3× TFE975 + 2× VFE-lite、3× TPG，SMMU SID `0x1c00` |
| **前置摄像头** | **OmniVision OV08D10**（8MP） | `cam_cci0@ac7b000`（`GPIO70/71`）I2C 7-bit 实测地址 **`0x10`**，2-lane → `msm_csiphy4`，`reset=GPIO123`，`AVDD=GPIO97`，`DVDD=L1G`，`DOVDD=L20B (1.8V)`，`MCLK=GPIO68`（MCLK4） |
| **后置摄像头** | **OmniVision OV13B10**（13MP） | `cam_cci1@ac7c000`（`GPIO74/75`）I2C 7-bit 实测地址 **`0x10`**，4-lane → `msm_csiphy3`，`reset=GPIO184`，`AVDD=GPIO99`，`DVDD=L3D (1.2V)`，`DOVDD=L20B (1.8V)`，`MCLK=GPIO67`（MCLK3） |
| **后置对焦马达** | **CN3927V**（VCM） | 挂接 `cam_cci1@ac7c000` 7-bit 地址 `0x0c`，`AFVDD=L14B (2.8V)`，通过 `lens-focus = <&vcm_rear_wide>` 绑定至 `ov13b10` |

---

## 二、内核驱动移植清单（Commits `9d52ede68` → `b24a962f1`）

1. **`9d52ede68`**（`0005`）：新增 `clk-qcom` 驱动 `camcc-sm8735.c`、`cambistmclkcc-sm8735.c` 及 `CLK_ALPHA_PLL_TYPE_RIVIAN_OLE` 支持与 DT bindings。
2. **`b7f55c7ef`**（`0006`）：为 `ov13b10.c` 补齐 `of_match_table`，在 `qcom-rpmh-regulator` 补齐 `bob1` 电源轨，在 `sm8735.dtsi` 与 `sm8735-xiaomi-yupei.dts` 中接通 `camcc`/`cambistmclkcc`/`cci0`/`cci1`/电源轨/引脚与传感器节点，并启用内核配置项（含 `CONFIG_RESET_GPIO=y`）。
3. **`bb07c753d`**（`0007`）：在 `drivers/media/platform/qcom/camss/` 中新增 `CAMSS_8735`（`qcom,sm8735-camss`，Titan 975）支持并在 DTS 中连接 `csiphy3 ↔ ov13b10`（4-lane）与 `csiphy4 ↔ ov08d10`（2-lane）。
4. **`b24a962f1`**（`0008`）：收尾固化四项实机发现：
   - `sm8735.dtsi`：`cci0_default` / `cci1_default` 设为 `drive-strength = <2>; bias-pull-up;`（与原厂 `tunap` 一致）；
   - `sm8735-xiaomi-yupei.dts`：双摄传感器节点正式定址为 `camera@10` / `reg = <0x10>`；
   - `ov08d10.c`：在 `ov08d10_init_controls()` 补齐 `v4l2_fwnode_device_parse()` + `v4l2_ctrl_new_fwnode_properties()`，使 `libcamera` 可读取 `orientation`（前置）与 `rotation`；
   - 内核配置内建 `CONFIG_DMABUF_HEAPS_SYSTEM=y` 与 `CONFIG_UDMABUF=y`，开箱即提供 `/dev/dma_heap/system` 给 `libcamera` SoftISP。

---

## 三、关键实机排障记录（防踩坑沉淀）

1. **CCI I2C NACK / 队列超时**：初始 `cci0_default` / `cci1_default` 未启用内部上拉导致 `ac7c000.cci master 0 queue 1 timeout`。对照原厂 `tunap` 补齐 `drive-strength = <2>; bias-pull-up;` 后，CCI 通信立刻稳定。
2. **双摄真实 7-bit I2C 地址均为 `0x10`（非 `0x36`）**：两颗 OmniVision 模组的 `SID` 硬件引脚在 `yupei` 主板上拉低，原厂 `0x36` 探测返回 `-ENXIO`/`-EIO`，上电总线扫描确认两颗芯片均在 **`0x10`** 应答且 Chip ID 校验完全匹配。
3. **`libcamera` SoftISP 依赖 `/dev/dma_heap/system` 权限**：Ubuntu 26.04 自带 `libcamera 0.7.0` 原生支持 `qcom-camss` Simple Pipeline + CPU SoftISP，但需 `/dev/dma_heap/system` 对普通用户可读写；通过内建 `CONFIG_DMABUF_HEAPS_SYSTEM=y` + `/etc/udev/rules.d/90-yupei-camera.rules`（`GROUP="video", MODE="0666", TAG+="uaccess"`）彻底解决 `DmaBufAllocator` 报错，使 PipeWire 与 GNOME 相机（Snapshot）可直接获取彩色视频流。
4. **V4L2 RAW10 FourCC 大小写区分**：`SGRBG10P`（OV13B10）为小写 `pgAA`，`SGBRG10P` 为大写 `pGAA`；`SBGGR10P`（OV08D10）为 `pBAA`。

---

## 四、实机验收结果与构建产物

### 4.1 实机验收摘要
- **Media Graph & 驱动**：`/dev/media0` 注册完整，`ov13b10 ↔ msm_csiphy3`、`ov08d10 ↔ msm_csiphy4` 链接 `[ENABLED,IMMUTABLE]`，`cn3927 focus` 镜头实体注册正常；全程 **0 SMMU fault、0 CSIPHY/CSID/VFE 报错**。
- **MIPI CSI-2 原始帧抓图（`media-ctl` + `v4l2-ctl`）**：
  - 前置 OV08D10（`1632×1224 SBGGR10P`）：3 帧 `7.2 MiB`，非零像素 `98.8%`，均值 `30.0`；
  - 后置 OV13B10（`2104×1560 SGRBG10P`）：3 帧 `12 MiB`，非零像素 `99.4%`，均值 `39.6`。
- **`libcamera 0.7.0` + PipeWire + GNOME 相机**：
  - `cam -l` 识别双摄，`cam --capture=3` 实测前置 **30.03 fps**（`1632×1224`）、后置 **120.08 fps**（`1364×768`）；
  - 启用 `system_heap` + SoftISP 后，`wpctl status` 注册 `[libcamera]` 节点，GNOME Snapshot 桌面相机实测可用。

### 4.2 最终清洁产物（`work/stage6-out/skyward/`）
- `ubuntu-yupei-boot.img`（AVB SHA256_RSA4096, rollback `1788220800`）：SHA-256 `a3f08b9720c36f34e922eacaab922b7f46ed2148eba7b7cc6bb21ab3b29598e1`
- `ubuntu-yupei-vendor_boot.img`（AVB SHA256_RSA4096, rollback `0`）：SHA-256 `838569f09f0cc7dd5bf4e75056a6fea19a0f92cd20b66cd5087ab6be85a29e17`
- `yupei-cam-ko-only.tar.gz`（7 枚摄像头 `.ko` 模块）：SHA-256 `855f72c7dc08747277b30f09e91f6c24a6698b5bfa8d4c842f954255b3b01708`
- 持久化构建脚本 `work/stage6-out/skyward/build_stage6b_persistent.sh` 已同步固化摄像头模块自动加载、`/etc/udev/rules.d/90-yupei-camera.rules`、`libcamera-tools`/`libspa-0.2-libcamera`/`v4l-utils`/`i2c-tools`、`flash-kernel` 屏蔽与 `apt-daily*` 定时器屏蔽。
