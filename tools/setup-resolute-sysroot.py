#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fetch minimal Ubuntu 26.04 (resolute) ARM64 dev sysroot & Meson >=1.5 wheel."""
import argparse
import concurrent.futures
import lzma
import os
from pathlib import Path
import re
import shutil
import subprocess
import time
import urllib.request
import zipfile

PKGS_WANTED = [
    # Core DRM / compression / XML / ELF / udev
    "libdrm-dev", "libdrm2", "libdrm-common", "libdrm-freedreno1",
    "libexpat1-dev", "libexpat1",
    "zlib1g-dev", "zlib1g",
    "libzstd-dev", "libzstd1",
    "libelf-dev", "libelf1t64",
    "libudev-dev", "libudev1",
    # Wayland
    "libwayland-dev", "libwayland-client0", "libwayland-server0",
    "libwayland-cursor0", "libwayland-egl1", "libwayland-egl-backend-dev",
    "wayland-protocols", "libffi8", "libffi-dev",
    # GLVND / Vulkan / EGL / GLES headers (for Mesa + smoke tests)
    "libglvnd-dev", "libglvnd-core-dev", "libglvnd0",
    "libegl-dev", "libegl1", "libgl-dev", "libgl1",
    "libgles-dev", "libgles2", "libglx-dev", "libglx0",
    "libopengl-dev", "libopengl0",
    "libvulkan-dev", "libvulkan1",
    # X11 / XCB
    "x11proto-dev", "xtrans-dev", "libpthread-stubs0-dev",
    "libxau-dev", "libxau6", "libxdmcp-dev", "libxdmcp6",
    "libx11-dev", "libx11-6", "libx11-xcb-dev", "libx11-xcb1",
    "libxcb1-dev", "libxcb1",
    "libxcb-dri3-dev", "libxcb-dri3-0",
    "libxcb-present-dev", "libxcb-present0",
    "libxcb-randr0-dev", "libxcb-randr0",
    "libxcb-shm0-dev", "libxcb-shm0",
    "libxcb-sync-dev", "libxcb-sync1",
    "libxcb-xfixes0-dev", "libxcb-xfixes0",
    "libxcb-glx0-dev", "libxcb-glx0",
    "libxcb-render0-dev", "libxcb-render0",
    "libxcb-shape0-dev", "libxcb-shape0",
    "libxshmfence-dev", "libxshmfence1",
    "libxext-dev", "libxext6",
    "libxfixes-dev", "libxfixes3",
    "libxrandr-dev", "libxrandr2",
    "libxrender-dev", "libxrender1",
    "libxxf86vm-dev", "libxxf86vm1",
    "libxdamage-dev", "libxdamage1",
    "libpciaccess-dev", "libpciaccess0",
    "libdisplay-info-dev",
]


def fetch_bytes(url: str) -> bytes:
    last_err = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "xiaomi-pad8-ubuntu/1.0"})
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.read()
        except Exception as e:
            last_err = e
            time.sleep(1.0 * (attempt + 1))
    raise last_err


def parse_packages(raw: bytes) -> dict[str, dict[str, str]]:
    text = lzma.decompress(raw).decode("utf-8", errors="replace")
    pkgs = {}
    for stanza in text.split("\n\n"):
        if not stanza.strip():
            continue
        info = {}
        for line in stanza.splitlines():
            if ": " in line and not line.startswith(" "):
                k, v = line.split(": ", 1)
                info[k] = v
        name = info.get("Package")
        if name:
            pkgs[name] = info
    return pkgs


def main():
    repo_root = Path(__file__).resolve().parents[1]
    default_work = Path(os.environ.get("WORKDIR", str(repo_root / "work"))) / "mesa"

    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--workdir",
        type=Path,
        default=default_work,
        help="Working directory for sysroot, deb cache, and meson wheel (default: $WORKDIR/mesa)",
    )
    ap.add_argument(
        "--mirror",
        default=os.environ.get("UBUNTU_PORTS_MIRROR", "https://ports.ubuntu.com/ubuntu-ports"),
        help="Ubuntu Ports mirror URL (default: $UBUNTU_PORTS_MIRROR or ports.ubuntu.com)",
    )
    ap.add_argument(
        "--pypi-simple",
        default=os.environ.get("PYPI_SIMPLE_URL", "https://pypi.org/simple"),
        help="PyPI simple index URL for Meson wheel (default: $PYPI_SIMPLE_URL or pypi.org)",
    )
    args = ap.parse_args()

    work = args.workdir.resolve()
    deb_cache = work / "sysroot-debs"
    sysroot = work / "sysroot"
    meson_dir = work / "meson-pkg"
    mirror = args.mirror.rstrip("/")
    pypi_simple = args.pypi_simple.rstrip("/")

    deb_cache.mkdir(parents=True, exist_ok=True)

    # 1. Install Meson >= 1.5 pure-python wheel if not present
    meson_bin = work / "bin/meson"
    if not meson_bin.exists():
        print(f"Fetching Meson wheel from {pypi_simple}/meson/ ...", flush=True)
        html = fetch_bytes(f"{pypi_simple}/meson/").decode("utf-8")
        wheels = re.findall(r'href="([^"]*meson-1\.[5-9]\.[0-9]+-py3-none-any\.whl)[^"]*"', html)
        if not wheels:
            raise RuntimeError("No suitable Meson 1.5+ wheel found")
        whl_href = wheels[-1]
        if whl_href.startswith("http"):
            whl_url = whl_href
        elif whl_href.startswith("/"):
            from urllib.parse import urlsplit
            parts = urlsplit(pypi_simple)
            whl_url = f"{parts.scheme}://{parts.netloc}{whl_href}"
        elif whl_href.startswith("../../"):
            from urllib.parse import urlsplit
            parts = urlsplit(pypi_simple)
            whl_url = f"{parts.scheme}://{parts.netloc}/" + whl_href.lstrip("./")
        else:
            whl_url = f"{pypi_simple}/meson/{whl_href}"
        whl_path = work / "inputs" / Path(whl_url).name
        whl_path.parent.mkdir(parents=True, exist_ok=True)
        if not whl_path.exists():
            print(f"Downloading {whl_url}", flush=True)
            whl_path.write_bytes(fetch_bytes(whl_url))
        if meson_dir.exists():
            shutil.rmtree(meson_dir)
        meson_dir.mkdir(parents=True)
        with zipfile.ZipFile(whl_path) as zf:
            zf.extractall(meson_dir)
        meson_bin.parent.mkdir(parents=True, exist_ok=True)
        meson_bin.write_text(
            f"#!/bin/sh\nPYTHONPATH={meson_dir} exec python3 -m mesonbuild.mesonmain \"$@\"\n"
        )
        meson_bin.chmod(0o755)
    ver = subprocess.check_output([str(meson_bin), "--version"], text=True).strip()
    print(f"Meson ready: {meson_bin} -> {ver}", flush=True)

    # 2. Fetch Ubuntu 26.04 resolute arm64 main + universe package indexes
    idx = {}
    for comp in ("main", "universe"):
        cache_idx = deb_cache / f"resolute-{comp}-Packages.xz"
        if not cache_idx.exists():
            url = f"{mirror}/dists/resolute/{comp}/binary-arm64/Packages.xz"
            print(f"Fetching {url}...", flush=True)
            cache_idx.write_bytes(fetch_bytes(url))
        parsed = parse_packages(cache_idx.read_bytes())
        for k, v in parsed.items():
            idx.setdefault(k, v)

    wanted = list(PKGS_WANTED)
    if "libdisplay-info-dev" in idx:
        dep_line = idx["libdisplay-info-dev"].get("Depends", "")
        for m in re.findall(r"libdisplay-info[0-9a-zA-Z.-]*", dep_line):
            if m in idx and m not in wanted:
                wanted.append(m)

    to_download = []
    missing = []
    for name in wanted:
        if name not in idx:
            missing.append(name)
            continue
        fn = idx[name]["Filename"]
        dst = deb_cache / Path(fn).name
        to_download.append((name, f"{mirror}/{fn}", dst))
    if missing:
        print(f"Note: optional packages not found in resolute index: {missing}", flush=True)

    def dl_one(item):
        name, url, dst = item
        if not dst.exists():
            dst.write_bytes(fetch_bytes(url))
        return name, dst

    print(f"Downloading {len(to_download)} Ubuntu 26.04 arm64 debs...", flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        results = list(ex.map(dl_one, to_download))

    if sysroot.exists():
        shutil.rmtree(sysroot)
    sysroot.mkdir(parents=True)
    for _, deb in results:
        subprocess.run(["dpkg-deb", "-x", str(deb), str(sysroot)], check=True)

    for p in list(sysroot.rglob("*")):
        if p.is_symlink():
            target = os.readlink(p)
            if target.startswith("/"):
                rel = os.path.relpath(sysroot / target.lstrip("/"), p.parent)
                p.unlink()
                p.symlink_to(rel)

    print(f"Sysroot ready at {sysroot} ({len(results)} packages extracted)", flush=True)


if __name__ == "__main__":
    main()
