# SPDX-License-Identifier: BSD-3-Clause
# AudioReach topology for Xiaomi Pad 8 (yupei / SM8735P):
# - Speaker playback: MultiMedia1 -> PRIMARY_TDM_RX_0 (LPAIF interface 0,
#   4 x 32-bit slots @ 48 kHz, slot_mask=0xF, sync_mode=1 long, data_delay=1,
#   verified from stock Mi_acdb_cal.acdb @0x1b91da and backend_conf.xml).
# - Internal DMIC capture: VA_CODEC_DMA_TX_0 -> MultiMedia3 (48 kHz, 2ch).
#
# Built against linux-msm/audioreach-topology + piano TDM/playback subgraph
# templates (which fix upstream WR_SH output port = 1 and omit DSP volume).
include(`audioreach/audioreach.m4')
include(`audioreach/stream-subgraph.m4')
include(`audioreach/device-subgraph.m4')
include(`util/route.m4')
include(`util/mixer.m4')
include(`audioreach/tokens.m4')

# MultiMedia1 playback (1..4 ch, S16_LE 48 kHz). No upstream DSP volume module
# so software 100% == 0 dBFS digital unity; hardware gain is capped in the
# SIA9187 driver and sc8280xp machine driver.
STREAM_SG_PCM_ADD(piano/subgraph-stream-playback.m4, FRONTEND_DAI_MULTIMEDIA1,
    `S16_LE', 48000, 48000, 1, 4,
    0x00004001, 0x00004001, 0x00006001, `110000')

# MultiMedia3 capture (2 ch, S16_LE 48 kHz).
STREAM_SG_PCM_ADD(audioreach/subgraph-stream-capture.m4, FRONTEND_DAI_MULTIMEDIA3,
    `S16_LE', 48000, 48000, 2, 2,
    0x00004003, 0x00004003, 0x00006020, `110000')

# Speakers: 4x SI-IN SIA9187 on Primary LPAIF TDM (hw_if_idx = 0).
# Stock Mi_acdb_cal.acdb PARAM_ID_TDM_INTF_CFG (0x0800101B) @0x1b91da:
#   lpaif=0 (LPAIF), intf=0 (PRIMARY), sync_src=1 (internal), dout=1,
#   slot_mask=0xf, nslots=4, slot_width=32, sync_mode=1 (long),
#   invert_sync=0, data_delay=1.
define(`TDM_SYNC_SRC', `1') dnl internal
define(`TDM_DATA_OUT_ENABLE', `1') dnl
define(`TDM_SLOT_MASK', `0xF') dnl
define(`TDM_NSLOTS', `4') dnl
define(`TDM_SLOT_WIDTH', `32') dnl
define(`TDM_SYNC_MODE', `1') dnl long
define(`TDM_INVERT_SYNC', `0') dnl
define(`TDM_DATA_DELAY', `1') dnl
DEVICE_SG_ADD(piano/subgraph-device-tdm-playback.m4, `Primary TDM0', PRIMARY_TDM_RX_0,
    `S32_LE', 48000, 48000, 4, 4,
    LPAIF_INTF_TYPE_LPAIF, 0, 0, DATA_FORMAT_FIXED_POINT,
    0x00004005, 0x00004005, 0x00006050, `PRIMARY_TDM_RX_0')

# VA codec DMA TX0 (3 pairs of LPI DMIC, AP tlmm gpio152 enabled).
DEVICE_SG_ADD(audioreach/subgraph-device-codec-dma-capture.m4, `VA_CODEC_DMA_TX_0', VA_CODEC_DMA_TX_0,
    `S16_LE', 48000, 48000, 2, 2,
    LPAIF_INTF_TYPE_VA, CODEC_INTF_IDX_TX0, 0, DATA_FORMAT_FIXED_POINT,
    0x00004008, 0x00004008, 0x00006080)

STREAM_DEVICE_PLAYBACK_MIXER(PRIMARY_TDM_RX_0, ``PRIMARY_TDM_RX_0'', ``MultiMedia1'')
STREAM_DEVICE_PLAYBACK_ROUTE(PRIMARY_TDM_RX_0, ``PRIMARY_TDM_RX_0 Audio Mixer'', ``MultiMedia1, stream0.logger1'')

STREAM_DEVICE_CAPTURE_MIXER(FRONTEND_DAI_MULTIMEDIA3, ``VA_CODEC_DMA_TX_0'')
STREAM_DEVICE_CAPTURE_ROUTE(FRONTEND_DAI_MULTIMEDIA3, ``MultiMedia3 Mixer'', ``VA_CODEC_DMA_TX_0, device110.logger1'')
