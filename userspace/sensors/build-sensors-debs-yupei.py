#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build yupei-sensors and yupei-iio-sensor-proxy ARM64 Debian packages for Xiaomi Pad 8 (yupei / SM8735P).

Uses pinned upstream hexagonrpc, libssc, and iio-sensor-proxy sources + patches from the
xiaomipad-8pro-mainline reference repo, paired with yupei stock ODM/vendor sensor configs.
NEVER includes device-specific persist calibration in the generated .deb packages.
"""
import argparse
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile

LIBDIR = "usr/lib/aarch64-linux-gnu/yupei-sensors"
PROXY_LIBDIR = "usr/lib/aarch64-linux-gnu/yupei-iio-sensor-proxy"
REF_REPO_URL = "https://github.com/yzddmr6/xiaomipad-8pro-mainline.git"
REQUIRED_SYSROOT_HEADERS = (
    "usr/include/glib-2.0/glib.h",
    "usr/include/gudev-1.0/gudev/gudev.h",
    "usr/include/libqmi-glib/libqmi-glib.h",
    "usr/include/libqrtr-glib/libqrtr-glib.h",
    "usr/include/protobuf-c/protobuf-c.h",
    "usr/include/polkit-1/polkit/polkit.h",
)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(*argv, **kwargs):
    return subprocess.run([str(v) for v in argv], check=True, **kwargs)


def copy_file(src: Path, dst: Path, mode: int = 0o644):
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dst)
    dst.chmod(mode)


def ensure_bare_repo(repo_git: Path, lockfile: Path):
    lock = json.loads(lockfile.read_text())
    url = lock.get("url")
    commit = lock["commit"]
    if not repo_git.exists():
        if not url:
            raise FileNotFoundError(f"Missing git cache {repo_git} and no 'url' in {lockfile}")
        repo_git.parent.mkdir(parents=True, exist_ok=True)
        tmp_git = repo_git.with_suffix(".git.part")
        if tmp_git.exists():
            shutil.rmtree(tmp_git)
        print(f"Cloning {url} -> {repo_git} ...", flush=True)
        run("git", "clone", "--bare", url, tmp_git)
        tmp_git.replace(repo_git)
    has_commit = subprocess.run(
        ["git", "-C", str(repo_git), "cat-file", "-e", f"{commit}^{{commit}}"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    ).returncode == 0
    if not has_commit:
        if not url:
            raise RuntimeError(f"Commit {commit} not present in {repo_git} and no 'url' in {lockfile}")
        print(f"Fetching commit {commit} into {repo_git} ...", flush=True)
        res = subprocess.run(["git", "-C", str(repo_git), "fetch", "--no-tags", url, commit])
        if res.returncode != 0:
            run("git", "-C", str(repo_git), "fetch", "--no-tags", url, "+refs/heads/*:refs/heads/*")
    return lock


def unpack_and_patch(repo_git: Path, lockfile: Path, dest: Path):
    lock = ensure_bare_repo(repo_git, lockfile)
    dest.mkdir(parents=True, exist_ok=True)
    data = subprocess.check_output(["git", "-C", str(repo_git), "archive", lock["commit"]])
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        archive.extractall(dest, filter="data")
    run("git", "init", "-q", dest)
    for patch in lock["patches"]:
        p = lockfile.parent / patch["path"]
        if sha256(p) != patch["sha256"]:
            raise ValueError(f"Patch hash mismatch: {p}")
        run("git", "-C", dest, "apply", "--check", "--whitespace=error-all", p)
        run("git", "-C", dest, "apply", p)
    return lock


def build_cross_ini(sysroot: Path, protoc_c: str, gdbus_codegen: str) -> str:
    return (
        "[binaries]\n"
        "c = 'aarch64-linux-gnu-gcc'\n"
        "cpp = 'aarch64-linux-gnu-g++'\n"
        "ar = 'aarch64-linux-gnu-ar'\n"
        "strip = 'aarch64-linux-gnu-strip'\n"
        "pkg-config = 'pkg-config'\n"
        f"protoc-c = '{protoc_c}'\n"
        f"gdbus-codegen = '{gdbus_codegen}'\n\n"
        "[built-in options]\n"
        f"c_args = ['-isystem', '{sysroot}/usr/include', '-isystem', '{sysroot}/usr/include/aarch64-linux-gnu']\n"
        f"cpp_args = ['-isystem', '{sysroot}/usr/include', '-isystem', '{sysroot}/usr/include/aarch64-linux-gnu']\n"
        f"c_link_args = ['-L{sysroot}/usr/lib/aarch64-linux-gnu', '-Wl,-rpath-link,{sysroot}/usr/lib/aarch64-linux-gnu']\n"
        f"cpp_link_args = ['-L{sysroot}/usr/lib/aarch64-linux-gnu', '-Wl,-rpath-link,{sysroot}/usr/lib/aarch64-linux-gnu']\n\n"
        "[host_machine]\n"
        "system = 'linux'\n"
        "cpu_family = 'aarch64'\n"
        "cpu = 'aarch64'\n"
        "endian = 'little'\n\n"
        "[properties]\n"
        f"sys_root = '{sysroot}'\n"
        f"pkg_config_libdir = '{sysroot}/usr/lib/aarch64-linux-gnu/pkgconfig:{sysroot}/usr/share/pkgconfig'\n"
    )


def write_maintscripts(root: Path, unit: str):
    ctrl = root / "DEBIAN"
    ctrl.mkdir(parents=True, exist_ok=True)
    scripts = {
        "postinst": f"""if [ "$1" = configure ]; then
    deb-systemd-helper unmask {unit} >/dev/null || true
    deb-systemd-helper enable {unit} >/dev/null || true
    if [ -d /run/systemd/system ]; then
        systemctl --system daemon-reload || true
        deb-systemd-invoke restart {unit} || true
    fi
    if command -v udevadm >/dev/null; then udevadm control --reload-rules || true; fi
fi
""",
        "prerm": f"""if [ "$1" = remove ] || [ "$1" = deconfigure ]; then
    if [ -d /run/systemd/system ]; then deb-systemd-invoke stop {unit} || true; fi
fi
""",
        "postrm": f"""if [ "$1" = purge ]; then
    if [ ! -f /usr/lib/systemd/system/{unit} ] && command -v deb-systemd-helper >/dev/null; then
        deb-systemd-helper purge {unit} >/dev/null
    fi
fi
if [ -d /run/systemd/system ]; then systemctl --system daemon-reload || true; fi
if command -v udevadm >/dev/null; then udevadm control --reload-rules || true; fi
""",
    }
    for name, body in scripts.items():
        f = ctrl / name
        f.write_text("#!/bin/sh\nset -e\n" + body)
        f.chmod(0o755)


def build_deb(root: Path, out_dir: Path, name: str, version: str, depends: str,
              relations: str, description: str, epoch: int, sources: dict):
    docs = root / "usr/share/doc" / name
    docs.mkdir(parents=True, exist_ok=True)
    (docs / "sources.json").write_text(json.dumps(sources, indent=2) + "\n")
    changelog = (
        f"{name} ({version}) unstable; urgency=medium\n\n"
        f"  * Xiaomi Pad 8 (yupei / SM8735P) ADSP SSC sensors integration.\n\n"
        f" -- yupei-porting <yupei@localhost>  Fri, 25 Dec 2026 10:00:00 +0800\n"
    )
    (docs / "changelog.gz").write_bytes(gzip.compress(changelog.encode(), mtime=epoch))
    for man in (root / "usr/share/man").rglob("*.[1-9]"):
        man.with_suffix(man.suffix + ".gz").write_bytes(gzip.compress(man.read_bytes(), mtime=epoch))
        man.unlink()
    files = {
        str(p.relative_to(root)): sha256(p)
        for p in sorted(root.rglob("*"))
        if p.is_file() and not p.is_symlink() and "DEBIAN" not in p.relative_to(root).parts
    }
    installed = sum(
        p.stat().st_size
        for p in root.rglob("*")
        if p.is_file() and not p.is_symlink() and "DEBIAN" not in p.relative_to(root).parts
    )
    ctrl = root / "DEBIAN"
    (ctrl / "control").write_text(
        f"Package: {name}\nVersion: {version}\nArchitecture: arm64\nSection: misc\nPriority: optional\n"
        f"Maintainer: yupei-porting <yupei@localhost>\n"
        f"Installed-Size: {(installed + 1023) // 1024}\nDepends: {depends}\n{relations}"
        f"Description: {description}\n Xiaomi Pad 8 (yupei / SM8735P) sensor integration.\n"
    )
    (ctrl / "md5sums").write_text(
        "".join(hashlib.md5((root / p).read_bytes()).hexdigest() + "  " + p + "\n" for p in files)
    )
    for p in [*root.rglob("*"), root]:
        if not p.is_symlink():
            if p.is_dir():
                p.chmod(0o755)
            elif p.stat().st_mode & 0o111:
                p.chmod(0o755)
            elif p.stat().st_mode & 0o200:
                p.chmod(0o644)
        os.utime(p, (epoch, epoch), follow_symlinks=False)
    deb = out_dir / f"{name}_{version}_arm64.deb"
    run("dpkg-deb", "--root-owner-group", "-Zxz", "-z1", "--build", root, deb)
    return {"file": deb.name, "sha256": sha256(deb), "file_count": len(files)}


def main():
    repo_root = Path(__file__).resolve().parents[2]
    default_work = Path(os.environ.get("WORKDIR", str(repo_root / "work")))

    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--workdir",
        type=Path,
        default=default_work,
        help="Working directory (default: $WORKDIR or <repo>/work)",
    )
    p.add_argument(
        "--ref-repo",
        type=Path,
        default=None,
        help="Path to xiaomipad-8pro-mainline checkout (default: <workdir>/xiaomipad-8pro-mainline)",
    )
    p.add_argument(
        "--src-cache",
        type=Path,
        default=None,
        help="Directory with hexagonrpc.git, libssc.git, iio-sensor-proxy.git (default: <workdir>/sensors/src-cache)",
    )
    p.add_argument(
        "--yupei-sensors-fw",
        type=Path,
        default=None,
        help="Directory containing odm_etc_sensors and vendor_etc_sensors (default: <workdir>/firmware/sensors)",
    )
    p.add_argument(
        "--cross-file",
        type=Path,
        default=None,
        help="Meson ARM64 cross-compilation file (default: <workdir>/mesa/arm64-resolute-cross.ini)",
    )
    p.add_argument(
        "--sysroot",
        type=Path,
        default=None,
        help="Ubuntu 26.04 ARM64 sysroot path (default: <workdir>/mesa/sysroot)",
    )
    p.add_argument(
        "--output",
        type=Path,
        default=None,
        help="Output build directory (debs written to <output>/debs; default: <workdir>/out/sensors)",
    )
    p.add_argument("--meson", default=os.environ.get("MESON", ""), help="Path to meson binary (default: <workdir>/mesa/bin/meson or meson)")
    p.add_argument("--version", default="0.1+20261225.1")
    p.add_argument("--proxy-version", default="3.9+yupei20261225.1")
    p.add_argument("--accel-matrix", default="0, 1, 0; -1, 0, 0; 0, 0, 1")
    a = p.parse_args()

    work = a.workdir.resolve()
    a.ref_repo = (a.ref_repo or (work / "xiaomipad-8pro-mainline")).resolve()
    a.src_cache = (a.src_cache or (work / "sensors/src-cache")).resolve()
    a.yupei_sensors_fw = (a.yupei_sensors_fw or (work / "firmware/sensors")).resolve()
    a.cross_file = a.cross_file.resolve() if a.cross_file is not None else None
    a.sysroot = (a.sysroot or (work / "mesa/sysroot")).resolve()
    a.output = (a.output or (work / "out/sensors")).resolve()

    # Verify extracted yupei sensor firmware configs exist upfront (fail fast before downloads/builds)
    for sub in ("odm_etc_sensors", "vendor_etc_sensors"):
        d = a.yupei_sensors_fw / sub
        if not d.is_dir() or not any(p.is_file() and not p.is_symlink() for p in d.rglob("*")):
            raise FileNotFoundError(
                f"Required sensor config directory missing or empty: {d} "
                f"(run tools/extract-firmware.sh first or pass --yupei-sensors-fw)"
            )

    # Check required host build tools upfront
    required_tools = {
        "git": "git",
        "aarch64-linux-gnu-gcc": "gcc-aarch64-linux-gnu",
        "aarch64-linux-gnu-strip": "binutils-aarch64-linux-gnu",
        "protoc-c": "protobuf-c-compiler",
        "gdbus-codegen": "libglib2.0-dev-bin",
        "glib-compile-resources": "libglib2.0-dev-bin",
        "patchelf": "patchelf",
        "dpkg-deb": "dpkg",
        "pkg-config": "pkg-config",
    }
    missing_tools = [f"{cmd} ({pkg})" for cmd, pkg in required_tools.items() if shutil.which(cmd) is None]
    if missing_tools:
        raise RuntimeError(
            "Missing required host tool(s): " + ", ".join(missing_tools)
            + ". Install them with apt-get before building sensors packages."
        )
    protoc_c = shutil.which("protoc-c")
    gdbus_codegen = shutil.which("gdbus-codegen")

    # Auto-clone reference repo (for pinned upstream lockfiles & patches) if absent
    if not (a.ref_repo / "device/sensors").is_dir():
        a.ref_repo.parent.mkdir(parents=True, exist_ok=True)
        print(f"Cloning {REF_REPO_URL} -> {a.ref_repo} ...", flush=True)
        run("git", "clone", "--depth=1", REF_REPO_URL, a.ref_repo)

    # Auto-populate/refresh Ubuntu 26.04 ARM64 sysroot & Meson if sensor headers or meson are missing
    missing_hdrs = [h for h in REQUIRED_SYSROOT_HEADERS if not (a.sysroot / h).is_file()]
    cand_meson = a.sysroot.parent / "bin/meson"
    if missing_hdrs or (not a.meson and not cand_meson.is_file() and shutil.which("meson") is None):
        setup_script = repo_root / "tools/setup-resolute-sysroot.py"
        if not setup_script.is_file():
            raise FileNotFoundError(
                f"Sysroot {a.sysroot} is missing sensor headers ({missing_hdrs[:3]}...) and {setup_script} was not found."
            )
        print(f"Populating Ubuntu 26.04 ARM64 sysroot (with sensor dev headers) at {a.sysroot.parent} ...", flush=True)
        run(sys.executable, setup_script, "--workdir", a.sysroot.parent)
        still_missing = [h for h in REQUIRED_SYSROOT_HEADERS if not (a.sysroot / h).is_file()]
        if still_missing:
            raise RuntimeError(f"Sysroot {a.sysroot} is still missing required sensor headers: {still_missing}")

    if not a.meson:
        a.meson = str(cand_meson) if cand_meson.is_file() else "meson"

    out = a.output
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    build = out / "build"
    debs = out / "debs"
    build.mkdir()
    debs.mkdir()

    sysroot = build / "sysroot"
    run("cp", "-a", "--reflink=auto", a.sysroot, sysroot)
    cross = build / "cross.ini"
    if a.cross_file is not None and a.cross_file.is_file():
        orig_cross = a.cross_file.read_text().replace(str(a.sysroot), str(sysroot))
        inject = []
        if "protoc-c" not in orig_cross:
            inject.append(f"protoc-c = '{protoc_c}'")
        if "gdbus-codegen" not in orig_cross:
            inject.append(f"gdbus-codegen = '{gdbus_codegen}'")
        if inject and "[binaries]" in orig_cross:
            orig_cross = orig_cross.replace("[binaries]\n", "[binaries]\n" + "\n".join(inject) + "\n", 1)
        cross.write_text(orig_cross)
    else:
        cross.write_text(build_cross_ini(sysroot, protoc_c, gdbus_codegen))

    # Do NOT leak cross PKG_CONFIG_* env vars into native (build-machine) Meson lookups;
    # cross.ini [properties] sys_root + pkg_config_libdir scope pkg-config to the host (arm64) machine.
    build_env = os.environ.copy()
    build_env.pop("PKG_CONFIG_SYSROOT_DIR", None)
    build_env.pop("PKG_CONFIG_LIBDIR", None)
    build_env.pop("PKG_CONFIG_PATH", None)

    epoch = int(os.environ.get("SOURCE_DATE_EPOCH", "1798164000"))
    os.environ["SOURCE_DATE_EPOCH"] = str(epoch)

    locks = {}
    targets = [
        ("hexagonrpc", a.src_cache / "hexagonrpc.git", a.ref_repo / "device/sensors/hexagonrpc/source.json"),
        ("libssc", a.src_cache / "libssc.git", a.ref_repo / "device/sensors/libssc/source.json"),
        ("sensorproxy", a.src_cache / "iio-sensor-proxy.git", a.ref_repo / "device/sensors/libssc/sensorproxy.json"),
    ]
    for name, repo_git, lockfile in targets:
        src = build / f"{name}-source"
        dst = build / f"{name}-build"
        print(f"=== Building {name} ===", flush=True)
        locks[name] = unpack_and_patch(repo_git, lockfile, src)
        opts = [
            "--prefix=/usr", "--libdir=lib/aarch64-linux-gnu", "--libexecdir=libexec",
            "--buildtype=release", "-Db_pie=true",
            "-Dc_args=-fstack-protector-strong -D_FORTIFY_SOURCE=2",
            f"-Dc_link_args=-L{sysroot}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,{sysroot}/usr/lib/aarch64-linux-gnu -Wl,--allow-shlib-undefined -Wl,-z,relro,-z,now",
        ]
        if name == "sensorproxy":
            opts += [
                "-Dssc-support=enabled", "-Dtests=false",
                "-Dudevrulesdir=/usr/lib/udev/rules.d",
                "-Dsystemdsystemunitdir=/usr/lib/systemd/system",
            ]
        log_path = build / f"{name}.log"
        with log_path.open("wb") as log:
            run(a.meson, "setup", dst, src, "--cross-file", cross, *opts, env=build_env, stdout=log, stderr=subprocess.STDOUT)
            run(a.meson, "compile", "-C", dst, env=build_env, stdout=log, stderr=subprocess.STDOUT)
            if name == "libssc":
                run(a.meson, "install", "-C", dst, "--destdir", sysroot, env=build_env, stdout=log, stderr=subprocess.STDOUT)
            if name == "sensorproxy":
                run(a.meson, "install", "-C", dst, "--destdir", build / "sensorproxy-install", env=build_env, stdout=log, stderr=subprocess.STDOUT)

    # Stage yupei-sensors
    sensor = out / "stages/yupei-sensors"
    sensor.mkdir(parents=True)

    # Adapted sensors-prepare (verify every expected upstream token is replaced)
    prep_src = (a.ref_repo / "packaging/piano-sensors/usr/libexec/piano/sensors-prepare").read_text()
    replacements = [
        ("b'xiaomi,piano'", "b'xiaomi,yupei'"),
        ("piano device tree required", "yupei device tree required"),
        ("b'qcom,sm8750-adsp-pas'", "b'qcom,sm8735-adsp-pas'"),
        ("piano ADSP remoteproc", "yupei ADSP remoteproc"),
        ("/usr/share/piano/sensors", "/usr/share/yupei/sensors"),
        ("piano-sensors:", "yupei-sensors:"),
    ]
    prep_yupei = prep_src
    for old, new in replacements:
        if old not in prep_yupei:
            raise RuntimeError(f"Upstream sensors-prepare template changed: missing expected token {old!r}")
        prep_yupei = prep_yupei.replace(old, new)
    prep_dst = sensor / "usr/libexec/yupei/sensors-prepare"
    prep_dst.parent.mkdir(parents=True, exist_ok=True)
    prep_dst.write_text(prep_yupei)
    prep_dst.chmod(0o755)
    copy_file(a.ref_repo / "device/sensors/qrtr.py", sensor / "usr/libexec/yupei/qrtr.py", 0o644)

    # Systemd unit
    unit_dst = sensor / "usr/lib/systemd/system/yupei-hexagonrpcd-sns.service"
    unit_dst.parent.mkdir(parents=True, exist_ok=True)
    unit_dst.write_text(
        "# SPDX-License-Identifier: MIT\n"
        "[Unit]\n"
        "Description=Yupei ADSP sensor PD FastRPC file service\n"
        "ConditionPathExists=/dev/fastrpc-adsp-secure\n"
        "After=systemd-udevd.service\n"
        "Before=iio-sensor-proxy.service\n\n"
        "[Service]\n"
        "Type=exec\n"
        "StateDirectory=yupei/sensors\n"
        "StateDirectoryMode=0700\n"
        "RuntimeDirectory=yupei-sensors\n"
        "RuntimeDirectoryMode=0700\n"
        "UMask=0077\n"
        "ExecStartPre=/usr/libexec/yupei/sensors-prepare\n"
        "ExecStart=/usr/bin/hexagonrpcd -f /dev/fastrpc-adsp-secure -d adsp -s -R /run/yupei-sensors/hexagonfs -w /var/lib/yupei/sensors/registry\n"
        "TimeoutStartSec=10\n"
        "TimeoutStopSec=5\n"
        "Restart=no\n"
        "ProtectSystem=strict\n"
        "ProtectHome=true\n"
        "ProtectKernelTunables=true\n"
        "ProtectKernelModules=true\n"
        "ProtectControlGroups=true\n"
        "PrivateTmp=true\n"
        "NoNewPrivileges=true\n"
        "RestrictAddressFamilies=AF_UNIX AF_QIPCRTR\n\n"
        "[Install]\n"
        "WantedBy=multi-user.target\n"
    )

    # udev rules
    udev_dst = sensor / "usr/lib/udev/rules.d/81-yupei-sensors.rules"
    udev_dst.parent.mkdir(parents=True, exist_ok=True)
    udev_dst.write_text(
        "# SPDX-License-Identifier: MIT\n"
        "# Xiaomi Pad 8 (yupei / SM8735P) ADSP SSC sensors udev rules\n"
        'ACTION=="remove", GOTO="yupei_sensors_end"\n'
        'SUBSYSTEM!="misc", GOTO="yupei_sensors_end"\n'
        'KERNEL=="fastrpc-adsp*", ENV{IIO_SENSOR_PROXY_TYPE}=""\n'
        'KERNEL=="fastrpc-sdsp*", ENV{IIO_SENSOR_PROXY_TYPE}=""\n'
        f'KERNEL=="fastrpc-adsp-secure", ENV{{IIO_SENSOR_PROXY_TYPE}}="ssc-accel ssc-light", ENV{{ACCEL_MOUNT_MATRIX}}="{a.accel_matrix}", ENV{{ACCEL_LOCATION}}="display", TAG+="systemd", ENV{{SYSTEMD_WANTS}}+="yupei-hexagonrpcd-sns.service iio-sensor-proxy.service"\n'
        'LABEL="yupei_sensors_end"\n'
    )

    # Copy yupei stock ODM & vendor configs ONLY (NO persist calibration!)
    odm_src = a.yupei_sensors_fw / "odm_etc_sensors"
    vendor_src = a.yupei_sensors_fw / "vendor_etc_sensors"
    for label, src_dir in (("odm_etc_sensors", odm_src), ("vendor_etc_sensors", vendor_src)):
        if not src_dir.is_dir():
            raise FileNotFoundError(f"Required sensor config directory missing: {src_dir}")
    odm_count = 0
    for f in sorted(odm_src.rglob("*")):
        if f.is_file() and not f.is_symlink():
            copy_file(f, sensor / "usr/share/yupei/sensors/odm" / f.relative_to(odm_src), 0o444)
            odm_count += 1
    vendor_count = 0
    for f in sorted(vendor_src.rglob("*")):
        if f.is_file() and not f.is_symlink() and "javalibs" not in f.parts:
            copy_file(f, sensor / "usr/share/yupei/sensors/vendor" / f.relative_to(vendor_src), 0o444)
            vendor_count += 1
    if odm_count == 0 or vendor_count == 0:
        raise RuntimeError(
            f"Incomplete sensor configs under {a.yupei_sensors_fw}: "
            f"odm_etc_sensors={odm_count} files, vendor_etc_sensors={vendor_count} files"
        )
    (sensor / "usr/share/yupei/sensors/registry/registry").mkdir(parents=True, exist_ok=True)

    # Stage yupei-iio-sensor-proxy
    proxy = out / "stages/yupei-iio-sensor-proxy"
    shutil.copytree(build / "sensorproxy-install/usr", proxy / "usr")
    copy_file(
        build / "sensorproxy-source/data/net.hadess.SensorProxy.policy",
        proxy / "usr/share/polkit-1/actions/net.hadess.SensorProxy.policy",
    )
    copy_file(
        a.ref_repo / "packaging/piano-iio-sensor-proxy/usr/share/dbus-1/system-services/net.hadess.SensorProxy.service",
        proxy / "usr/share/dbus-1/system-services/net.hadess.SensorProxy.service",
    )
    dropin = proxy / "usr/lib/systemd/system/iio-sensor-proxy.service.d/10-yupei.conf"
    dropin.parent.mkdir(parents=True, exist_ok=True)
    dropin.write_text("[Unit]\nAfter=yupei-hexagonrpcd-sns.service\nWants=yupei-hexagonrpcd-sns.service\n")
    if (proxy / "usr/libexec/installed-tests").exists():
        shutil.rmtree(proxy / "usr/libexec/installed-tests")

    # Copy built ELFs & set RPATH
    copy_file(build / "hexagonrpc-build/hexagonrpcd/hexagonrpcd", sensor / "usr/bin/hexagonrpcd", 0o755)
    copy_file(build / "hexagonrpc-build/libhexagonrpc/libhexagonrpc.so.0.5", sensor / LIBDIR / "libhexagonrpc.so.0.5", 0o644)
    copy_file(build / "libssc-build/src/libssc.so.2", proxy / PROXY_LIBDIR / "libssc.so.2", 0o644)
    run("patchelf", "--set-rpath", "/" + LIBDIR, sensor / "usr/bin/hexagonrpcd")
    run("patchelf", "--set-rpath", "/" + PROXY_LIBDIR, proxy / "usr/libexec/iio-sensor-proxy")

    for root in (sensor, proxy):
        for path in root.rglob("*"):
            if path.is_file() and not path.is_symlink() and path.read_bytes()[:4] == b"\x7fELF":
                run("aarch64-linux-gnu-strip", "--strip-unneeded", path)

    man = sensor / "usr/share/man/man1/hexagonrpcd.1.gz"
    man.parent.mkdir(parents=True, exist_ok=True)
    man.write_bytes(gzip.compress((build / "hexagonrpc-source/hexagonrpcd/hexagonrpcd.1").read_bytes(), mtime=epoch))

    write_maintscripts(sensor, "yupei-hexagonrpcd-sns.service")
    write_maintscripts(proxy, "iio-sensor-proxy.service")

    pkgs = [
        build_deb(
            sensor, debs, "yupei-sensors", a.version,
            "libc6 (>= 2.38), python3, systemd, udev, init-system-helpers (>= 1.52)",
            "Conflicts: hexagonrpc, hexagonrpcd, piano-sensors\n",
            "ADSP sensor service and stock configuration for Xiaomi Pad 8 (yupei)",
            epoch, locks,
        ),
        build_deb(
            proxy, debs, "yupei-iio-sensor-proxy", a.proxy_version,
            f"yupei-sensors (= {a.version}), libc6 (>= 2.38), libglib2.0-0t64 (>= 2.76), "
            "libqmi-glib5 (>= 1.33.4), libprotobuf-c1, libgudev-1.0-0 (>= 237), "
            "libpolkit-gobject-1-0, polkitd, dbus, systemd, udev, init-system-helpers (>= 1.52)",
            "Provides: iio-sensor-proxy (= 3.9)\nConflicts: iio-sensor-proxy, piano-iio-sensor-proxy\nReplaces: iio-sensor-proxy\n",
            "SensorProxy with libssc for Xiaomi Pad 8 (yupei) rotation and ambient light",
            epoch, locks,
        ),
    ]
    (debs / "SHA256SUMS").write_text("".join(f"{r['sha256']}  {r['file']}\n" for r in pkgs))
    print(json.dumps({"status": "OK", "packages": pkgs}, indent=2))


if __name__ == "__main__":
    main()
