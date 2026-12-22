#!/bin/bash
# Cross-build from macOS or Linux. Zig 0.14.1, Python 3, NSIS 3.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build dist
python3 tools/shader.py
cp assets/*.png build/
zig="${ZIG:-zig}"
python3 tools/icon.py
"$zig" c++ -std=c++17 -target x86_64-windows-gnu -O2 -s -municode -Wl,--subsystem,windows \
    windows/main.cpp build/icon.res -o build/AmberEye.exe \
    -ld3d11 -ld3dcompiler_47 -ldxgi -lwindowscodecs -lole32 -lshell32 -luser32 -ladvapi32 -luuid -lwtsapi32
makensis -V2 windows/setup.nsi
