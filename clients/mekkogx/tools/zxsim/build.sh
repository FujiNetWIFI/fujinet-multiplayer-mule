#!/usr/bin/env bash
# build.sh -- tools/zxsim/zxsim against the FujiNet Go Spectrum desktop's core
# (DESKTOP, default ~/Workspace/fujinet-go-spectrum-desktop; BUILD, default its
# build-tests: `cmake --build build-tests --target zx_headless` there first).
set -euo pipefail
cd "$(dirname "$0")"
D=${DESKTOP:-$HOME/Workspace/fujinet-go-spectrum-desktop}
B=${BUILD:-$D/build-tests}
gcc -O2 -std=gnu11 -Wall -Wno-unused-result -I"$D/core/include" zxsim.c \
    "$B/core/libzx_session.a" "$B/core/libzx_core.a" "$B/core/libfuse_core.a" \
    "$B/core/libzx_libspectrum.a" -lz -lglib-2.0 -lm \
    $(pkg-config --libs sdl3 2>/dev/null || echo -lSDL3) -ldl -lpthread -o zxsim
echo "built $(pwd)/zxsim"
