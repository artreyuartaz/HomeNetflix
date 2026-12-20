"""Builds dist/HomeFlix-Linux.tar.gz - the installer package for Linux Mint (x86_64).

Run from anywhere:   py -3 linux\\build_linux_package.py

What it does
  * takes main.py, config.py, requirements.txt and static/ straight from the Windows project
    (so both versions always stay in sync)
  * bundles a static Linux ffmpeg  (downloaded once into linux/ffmpeg_src/)
  * bundles the Python packages for Python 3.10-3.13 as wheels (downloaded once into linux/wheels_src/)
  * writes everything into one .tar.gz with the "executable" flag set on the scripts, so the
    installer can be double-clicked on Mint (a .zip made on Windows would lose that flag)
"""
import io
import subprocess
import sys
import tarfile
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
DIST = ROOT / "dist"
VERSION = "1.4-linux"
TOP = "HomeFlix-Linux"

FFMPEG_URL = "https://johnvansickle.com/ffmpeg/releases/ffmpeg-release-amd64-static.tar.xz"
FFMPEG_ARCHIVE = HERE / "ffmpeg_src" / "ffmpeg.tar.xz"
WHEELS = HERE / "wheels_src"
PY_VERSIONS = ["3.10", "3.11", "3.12", "3.13"]  # Mint 21 = 3.10, Mint 22 = 3.12


def fetch_ffmpeg() -> None:
    if FFMPEG_ARCHIVE.is_file():
        return
    print("Downloading static Linux ffmpeg (~40 MB)...")
    FFMPEG_ARCHIVE.parent.mkdir(parents=True, exist_ok=True)
    urllib.request.urlretrieve(FFMPEG_URL, FFMPEG_ARCHIVE)


def fetch_wheels() -> None:
    for v in PY_VERSIONS:
        d = WHEELS / ("py" + v.replace(".", ""))
        if d.is_dir() and any(d.glob("*.whl")):
            continue
        print(f"Downloading Python packages for Python {v}...")
        subprocess.run(
            [sys.executable, "-m", "pip", "download", "-q", "--only-binary=:all:",
             "--platform", "manylinux2014_x86_64", "--platform", "manylinux_2_28_x86_64",
             "--implementation", "cp", "--python-version", v,
             "-d", str(d), "-r", str(ROOT / "requirements.txt")],
            check=True)


def add_bytes(tar: tarfile.TarFile, name: str, data: bytes, mode: int) -> None:
    info = tarfile.TarInfo(f"{TOP}/{name}")
    info.size, info.mode, info.uname, info.gname = len(data), mode, "root", "root"
    tar.addfile(info, io.BytesIO(data))


def add_file(tar: tarfile.TarFile, src: Path, name: str, mode: int = 0o644, text: bool = False) -> None:
    data = src.read_bytes()
    if text:  # shell scripts must have Unix (LF) line endings
        data = data.replace(b"\r\n", b"\n")
    add_bytes(tar, name, data, mode)


def main() -> None:
    fetch_ffmpeg()
    fetch_wheels()
    DIST.mkdir(exist_ok=True)
    out = DIST / "HomeFlix-Linux.tar.gz"

    with tarfile.open(out, "w:gz", compresslevel=9) as tar:
        d = tarfile.TarInfo(TOP)
        d.type, d.mode = tarfile.DIRTYPE, 0o755
        tar.addfile(d)

        # installer, instructions, helper files
        pkg = HERE / "package"
        add_file(tar, pkg / "Install Home Flix.sh", "Install Home Flix.sh", 0o755, text=True)
        add_file(tar, pkg / "HOW_TO_INSTALL.txt", "HOW_TO_INSTALL.txt", text=True)
        add_file(tar, pkg / "extras" / "uninstall.sh", "extras/uninstall.sh", 0o755, text=True)
        add_file(tar, pkg / "extras" / "env.example", "extras/env.example", text=True)
        add_file(tar, pkg / "extras" / "homeflix.svg", "extras/homeflix.svg", text=True)
        add_bytes(tar, "VERSION", VERSION.encode(), 0o644)

        # the app itself (shared with the Windows version)
        for name in ("main.py", "config.py", "requirements.txt"):
            add_file(tar, ROOT / name, f"app/{name}", text=True)
        for f in sorted((ROOT / "static").rglob("*")):
            if f.is_file():
                add_file(tar, f, f"app/static/{f.relative_to(ROOT / 'static').as_posix()}")

        # ffmpeg: only the program and its license/readme from the static build
        with tarfile.open(FFMPEG_ARCHIVE, "r:xz") as xz:
            for m in xz.getmembers():
                base = m.name.split("/")[-1]
                if m.isfile() and base in ("ffmpeg", "GPLv3.txt", "readme.txt"):
                    data = xz.extractfile(m).read()
                    add_bytes(tar, f"app/ffmpeg/{base}", data, 0o755 if base == "ffmpeg" else 0o644)

        # Python packages, one set per supported Python version
        for sub in sorted(WHEELS.iterdir()):
            for whl in sorted(sub.glob("*.whl")):
                add_file(tar, whl, f"wheels/{sub.name}/{whl.name}")

    print(f"Built {out}  ({out.stat().st_size / 1_048_576:.1f} MB)")


if __name__ == "__main__":
    main()
