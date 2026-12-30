#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prepare a Xiaomi Pad 8 (yupei / SM8735P) packaging DTB for the unchanged stock DTBO.

Adapted from xiaomipad-8pro-mainline/tools/prepare-boot-dtb.py (erhai overlay
isolation method): redirects all stock DTBO __fixups__ into a disabled sink
node under /firmware/yupei-stock-overlay/target, while exposing arch_timer for
the observed Gunyah Hypervisor runtime contract. Hardware DTS stays clean.
Requires python3-libfdt and the AOSP ufdt_apply_overlay test tool.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

import libfdt


def properties(fdt, node):
    result = {}
    offset = fdt.first_property_offset(node, quiet=(libfdt.NOTFOUND,))
    while offset >= 0:
        prop = fdt.get_property_by_offset(offset)
        result[prop.name] = bytes(prop)
        offset = fdt.next_property_offset(offset, quiet=(libfdt.NOTFOUND,))
    return result


def tree(fdt):
    result = {}
    offset, depth = 0, 0
    while offset >= 0 and depth >= 0:
        result[fdt.get_path(offset)] = properties(fdt, offset)
        offset, depth = fdt.next_node(offset, depth, quiet=(libfdt.NOTFOUND,))
    return result


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mainline-dtb', type=Path, required=True)
    parser.add_argument('--stock-base', type=Path, required=True)
    parser.add_argument('--stock-overlay', type=Path, required=True)
    parser.add_argument('--ufdt', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--allow-ufs-disabled', action='store_true',
                        help='Allow a RAM-safe DTB with UFS disabled (unsafe for persistent Skyward boot)')
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)

    mainline = libfdt.Fdt(args.mainline_dtb.read_bytes())
    original = tree(mainline)
    if '__symbols__' in {p.rsplit('/', 1)[-1] for p in original}:
        parser.error('Expected a plain, non-overlay mainline DTB')
    if mainline.getprop(0, 'compatible').as_stringlist()[0] != 'xiaomi,yupei':
        parser.error('Expected the yupei board DTB (compatible[0] == "xiaomi,yupei")')
    if not args.allow_ufs_disabled:
        for ufs_node in ('/soc@0/phy@1d80000', '/soc@0/ufs@1d84000'):
            props = original.get(ufs_node)
            if props is None:
                parser.error(f'Persistent DTB is missing required UFS node {ufs_node}')
            status = props.get('status', b'okay\0').rstrip(b'\0').decode('ascii', errors='replace')
            if status != 'okay':
                parser.error(
                    f'Refusing to package persistent boot DTB: {ufs_node} has status="{status}" '
                    '(expected "okay"). Make sure you are using sm8735-xiaomi-yupei-persistent.dtb, '
                    'not the RAM-safe sm8735-xiaomi-yupei.dtb.'
                )

    overlay = libfdt.Fdt(args.stock_overlay.read_bytes())
    fixups = properties(overlay, overlay.path_offset('/__fixups__'))
    if overlay.getprop(0, 'xiaomi,miboard-id').as_uint32_list() != [0xa, 0]:
        parser.error('Not the expected yupei stock overlay (xiaomi,miboard-id != <0xa 0x0>)')

    def apply(source, output, log):
        proc = subprocess.run([str(args.ufdt.resolve()), str(source.resolve()),
                               str(args.stock_overlay.resolve()), str(output)],
                              capture_output=True, timeout=30)
        (out / log).write_bytes(proc.stdout + proc.stderr)
        return proc.returncode

    if apply(args.mainline_dtb, out / 'plain-merged.dtb', 'plain-overlay.log') == 0:
        parser.error('Plain overlay already works; no compatibility transformation is needed')

    mainline.resize(mainline.totalsize() + 128 * 1024)
    base = libfdt.Fdt(args.stock_base.read_bytes())
    for name in ('qcom,msm-id', 'qcom,board-id'):
        mainline.setprop(0, name, bytes(base.getprop(0, name)))

    # Ensure /firmware exists in minimal Stage 1 DTBs as well as full DTBs.
    if '/firmware' not in original:
        mainline.add_subnode(0, 'firmware')

    parent = '/firmware/yupei-stock-overlay'
    mainline.add_subnode(mainline.path_offset('/firmware'), 'yupei-stock-overlay')
    mainline.setprop_str(mainline.path_offset(parent), 'status', 'disabled')
    mainline.add_subnode(mainline.path_offset(parent), 'target')
    target = parent + '/target'

    phandles = [int.from_bytes(props[name], 'big')
                for props in original.values() for name in ('phandle', 'linux,phandle')
                if name in props]
    next_phandle = max(phandles, default=0) + 1
    mainline.setprop_u32(mainline.path_offset(target), 'phandle', next_phandle)

    if 'arch_timer' in fixups:
        parser.error('Board overlay now targets arch_timer; review before exposing it')
    timer_path = '/timer'
    timer = mainline.path_offset(timer_path)
    if 'arm,armv8-timer' not in mainline.getprop(timer, 'compatible').as_stringlist():
        parser.error('Expected the mainline architectural timer at /timer')
    timer_phandle = mainline.get_phandle(timer)
    if not timer_phandle:
        timer_phandle = next_phandle + 1
        mainline.setprop_u32(timer, 'phandle', timer_phandle)

    mainline.add_subnode(0, '__symbols__')
    for name in sorted(fixups):
        mainline.setprop_str(mainline.path_offset('/__symbols__'), name, target)
    mainline.setprop_str(mainline.path_offset('/__symbols__'), 'arch_timer', timer_path)
    mainline.pack()

    prepared = tree(mainline)
    packaged = out / 'yupei-boot.dtb'
    packaged.write_bytes(mainline.as_bytearray())
    merged_path = out / 'stock-overlay-simulated.dtb'
    if apply(packaged, merged_path, 'isolated-overlay.log'):
        raise RuntimeError('Isolated overlay failed; inspect isolated-overlay.log')

    merged = tree(libfdt.Fdt(merged_path.read_bytes()))
    if merged[parent].get('status') != b'disabled\0':
        raise RuntimeError('Stock overlay escaped the disabled parent')

    for path in original:
        if path != '/' and merged.get(path) != prepared[path]:
            raise RuntimeError(f'Stock overlay changed mainline hardware: {path}')

    identity = {'model', 'compatible', 'qcom,msm-id', 'qcom,board-id', 'xiaomi,miboard-id'}
    for name in (original['/'].keys() | merged['/'].keys()) - identity:
        if original['/'].get(name) != merged['/'].get(name):
            raise RuntimeError(f'Stock overlay changed a non-identity root property: {name}')

    unexpected = [p for p in merged if p not in original and p != '/__symbols__'
                  and p != '/firmware' and p != parent and not p.startswith(parent + '/')]
    if unexpected:
        raise RuntimeError(f'Unexpected stock nodes outside isolation: {unexpected[:5]}')

    report = {
        'status': 'OFFLINE_OVERLAY_VERIFIED_RUNTIME_UNTESTED',
        'method': 'Stock yupei board fixups isolated; observed Gunyah arch_timer symbol resolves to /timer',
        'fixup_count': len(fixups),
        'hardware_nodes_unchanged': len(original) - 1,
        'runtime_symbols': {'arch_timer': {'path': timer_path, 'phandle': timer_phandle}},
        'inputs_sha256': {key: digest(getattr(args, key)) for key in
                          ('mainline_dtb', 'stock_base', 'stock_overlay', 'ufdt')},
        'outputs_sha256': {p.name: digest(p) for p in (packaged, merged_path)},
    }
    (out / 'manifest.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
