#!/bin/bash
# Tool setup for VectorMark on Ubuntu 24.04 (a Claude Code cloud session or
# any Linux box). Run once: sudo bash tools/setup_env.sh
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# cross compiler + binutils for 68k, FS-UAE (has the free AROS ROM built
# in), Xvfb and ImageMagick for headless runs and screenshots
apt-get install -y -qq --no-install-recommends \
    gcc-m68k-linux-gnu binutils-m68k-linux-gnu fs-uae xvfb imagemagick \
    python3-pip make >/dev/null
# amitools: vamos (runs CPU-only Amiga programs), hunktool, xdftool (ADFs)
pip install --break-system-packages -q amitools machine68k greenlet pillow numpy
echo "tools ready: $(m68k-linux-gnu-gcc --version | head -1), $(fs-uae --version 2>&1 | head -1)"
