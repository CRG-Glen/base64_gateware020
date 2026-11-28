#!/bin/sh
# Step 26d: build the nextpnr-ecp5 the placed SDRAM capture needs.
# yowasp-nextpnr-ecp5 0.11.1 (and nextpnr master) ignores a BEL attribute
# on a FF packed under its LUT: the static placer moves the LUT/FF cluster
# and the refinement then asserts (arch.h:586, slot == nullptr).
# scripts/nextpnr-fixed-cluster.patch fixes both. Builds prjtrellis and
# nextpnr (ECP5 only) under $PREFIX (default /home/user/npr_inst, not /tmp:
# see CLAUDE.md), then:
#   NEXTPNR=$SRC/nextpnr/build/nextpnr-ecp5 python3 scripts/build.py full ...
# Needs cmake, g++, python3-dev, libboost-*-dev, libeigen3-dev.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-/home/user/npr_src}
PREFIX=${PREFIX:-/home/user/npr_inst}
TRELLIS_REV=2d12005
NEXTPNR_REV=87109b99fcd2b64561ec79bc13aa699a56322ae2
mkdir -p "$SRC"
cd "$SRC"
[ -d prjtrellis ] || git clone --recursive https://github.com/YosysHQ/prjtrellis
(cd prjtrellis && git checkout -q $TRELLIS_REV && git submodule update -q --init --recursive)
(cd prjtrellis/libtrellis && cmake -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release . && make -j"$(nproc)" && make install)
[ -d nextpnr ] || git clone https://github.com/YosysHQ/nextpnr
cd nextpnr
git checkout -q $NEXTPNR_REV
git apply --check "$HERE/nextpnr-fixed-cluster.patch" 2>/dev/null && git apply "$HERE/nextpnr-fixed-cluster.patch"
mkdir -p build && cd build
cmake .. -DARCH=ecp5 -DTRELLIS_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_GUI=OFF
make -j"$(nproc)" nextpnr-ecp5
echo "built $SRC/nextpnr/build/nextpnr-ecp5"
