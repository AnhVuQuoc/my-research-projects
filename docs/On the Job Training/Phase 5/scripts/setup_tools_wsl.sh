#!/usr/bin/env bash
# =============================================================================
# setup_tools_wsl.sh: install the Phase 4 tool set on WSL Ubuntu 22.04 / 24.04
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
# Installs the same tool versions that produced the published results:
#   apt     : build tools, Icarus Verilog, Verilator, GTKWave, KLayout
#   conda   : (micromamba, channels litex-hub + conda-forge + main)
#             /opt/eda  Yosys 0.38              (used by OpenLane)
#             /opt/pdk  sky130A, open_pdks 1.0.471 (about 9 GB)
#             /opt/ord  OpenROAD 2.0_9990 (July 2023)
#             /opt/ol   Python 3.10, Magic 8.3.464, Netgen 1.5.272, OpenLane 2.0.0b17
#   source  : CUDD + OpenSTA (current) -> /usr/local/bin/sta
#   pipx    : yowasp-yosys 0.7x (Yosys as WebAssembly, used by the scripts)
# Every step is skipped if its result already exists, so the script can be
# run again after an error. Needs about 15 GB of disk and 30 to 60 minutes.
# Usage: bash scripts/setup_tools_wsl.sh
# =============================================================================
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
MM=$HOME/.local/bin/micromamba
export MAMBA_ROOT_PREFIX=$HOME/.mamba
say() { printf '\n==== %s ====\n' "$*"; }

say "1/8 apt packages"
sudo apt-get update
sudo apt-get install -y build-essential git make cmake swig tcl-dev flex bison \
    libeigen3-dev zlib1g-dev autoconf automake libtool curl bzip2 zip unzip \
    iverilog verilator gtkwave klayout python3-pip python3-venv pipx

say "2/8 micromamba (a small conda package manager)"
if [ ! -x "$MM" ]; then
    mkdir -p "$HOME/.local/bin" /tmp/mm
    curl -L -o /tmp/mm/mm.tar.bz2 https://conda.anaconda.org/conda-forge/linux-64/micromamba-2.3.0-0.tar.bz2
    tar -xjf /tmp/mm/mm.tar.bz2 -C /tmp/mm bin/micromamba
    cp /tmp/mm/bin/micromamba "$MM"
fi
"$MM" --version

say "3/8 conda environments in /opt"
for d in /opt/eda /opt/pdk /opt/ord /opt/ol; do
    [ -d "$d" ] || { sudo mkdir -p "$d"; sudo chown "$USER" "$d"; }
done
mkenv() {   # mkenv <prefix> <packages...>: create the env only if it is empty
    local p=$1; shift
    if [ -z "$(ls -A "$p" 2>/dev/null)" ]; then
        "$MM" create -y -p "$p" -c litex-hub -c conda-forge -c main "$@"
    else
        echo "exists: $p"
    fi
}
mkenv /opt/eda "yosys=0.38_93_g84116c9a3"
mkenv /opt/pdk "open_pdks.sky130a=1.0.471"
mkenv /opt/ord "openroad=2.0_9990_gbfd0102d7" "python=3.10.*=*_cpython" "fmt=8"
mkenv /opt/ol  "python=3.10.*=*_cpython" "magic=8.3.464_0_gcb73ebf" "netgen=1.5.272_0_g178af5f"
"$MM" clean -a -y >/dev/null || true          # free the package cache (several GB)

say "4/8 OpenLane 2.0.0b17 (its pinned klayout 0.28.15 is no longer on PyPI)"
if [ ! -x /opt/ol/bin/openlane ]; then
    /opt/ol/bin/pip install "click<8.2" "cloup<2,>=1.0.1" "pyyaml<7,>=5" "rich<13,>=12" \
        "volare>=0.16.0" "lxml>=4.9.0" "deprecated<2,>=1.2.10" "immutabledict<3,>=2" \
        "libparse<1,>=0.3.1" "psutil>=5.9.0" "httpx<0.28,>=0.22.0" "ioplace-parser~=0.1.0" \
        "klayout==0.28.17.post1"
    /opt/ol/bin/pip install --no-deps "openlane==2.0.0b17"
fi
/opt/ol/bin/openlane --version | head -1

say "5/8 patch OpenLane for OpenROAD 2023-07"
bash "$HERE/patch_openlane.sh"

say "6/8 CUDD and OpenSTA from source"
if ! command -v sta >/dev/null 2>&1 || ! sta -version >/dev/null 2>&1; then
    rm -rf /tmp/cudd /tmp/OpenSTA
    git clone --depth 1 https://github.com/ivmai/cudd.git /tmp/cudd
    (cd /tmp/cudd && autoreconf -fi && ./configure --prefix=/tmp/cudd-inst && make -j"$(nproc)" && make install)
    git clone --depth 1 https://github.com/parallaxsw/OpenSTA.git /tmp/OpenSTA
    mkdir -p /tmp/OpenSTA/build
    (cd /tmp/OpenSTA/build && cmake .. -DCMAKE_BUILD_TYPE=Release -DCUDD_DIR=/tmp/cudd-inst && make -j"$(nproc)")
    sudo cp /tmp/OpenSTA/build/sta /usr/local/bin/sta
fi
sta -version

say "7/8 yowasp-yosys (pipx keeps it out of the system Python)"
command -v yowasp-yosys >/dev/null 2>&1 || pipx install yowasp-yosys
pipx ensurepath >/dev/null 2>&1 || true
export PATH=$HOME/.local/bin:$PATH
yowasp-yosys -V

say "8/8 check"
echo "PDK liberty : $(ls /opt/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib)"
/opt/eda/bin/yosys -V
/opt/ord/bin/openroad -version
/opt/ol/bin/magic --version 2>/dev/null || true
iverilog -V 2>&1 | head -1
verilator --version
klayout -v 2>/dev/null || QT_QPA_PLATFORM=offscreen klayout -b -v
echo
echo "Done. Open a new terminal (or run: source ~/.bashrc) so ~/.local/bin is on the PATH."
