#!/usr/bin/env bash
# =============================================================================
# run_flow.sh: RTL to GDS (Phase 5, Vu Quoc Anh, SE203519)
# Usage : bash scripts/run_flow.sh <run_tag> [extra flow options]
#         CONFIG=config_closure.json bash scripts/run_flow.sh <tag>   (P5: other config)
# Flow  : FLOW=openlane2  OpenLane 2.0.0b17 with the tools from
#                         scripts/setup_tools_wsl.sh (the setup used for the
#                         published results: Yosys 0.38, OpenROAD 2023-07,
#                         Magic 8.3.464, Netgen 1.5.272, KLayout 0.28.16)
#         FLOW=librelane  LibreLane run directly: inside the tool shell
#                         ('librelane --dockerized' with no config), PDK in ~/.ciel
#         FLOW=docker     LibreLane from Ubuntu with the venv active: the run
#                         goes into Docker ('librelane --dockerized ... config.json')
#         FLOW=auto       (default) openlane2 if /opt/ol/bin/openlane exists,
#                         else librelane if openroad is on the PATH (tool shell),
#                         else docker if librelane is on the PATH (Ubuntu + venv)
# Output: runs/<run_tag>/  (final/ holds GDS, netlists, metrics.json)
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
TAG=${1:?usage: run_flow.sh <run_tag> [options]}; shift
FLOW=${FLOW:-auto}
CFG=${CONFIG:-config.json}
if [ "$FLOW" = auto ]; then
    if   [ -x /opt/ol/bin/openlane ];          then FLOW=openlane2
    elif command -v librelane >/dev/null 2>&1 && command -v openroad >/dev/null 2>&1; then FLOW=librelane
    elif command -v librelane >/dev/null 2>&1; then FLOW=docker
    else echo "ERROR: no flow found. Activate the venv first: source ~/ll-venv/bin/activate"; exit 1
    fi
fi
export QT_QPA_PLATFORM=offscreen          # KLayout runs without a display

case "$FLOW" in
    openlane2)
        # put the matching tool versions first on the PATH for this run only
        export PATH=/opt/ord/bin:/opt/ol/bin:/opt/eda/bin:$PATH
        PDK_ROOT=${PDK_ROOT:-/opt/pdk/share/pdk}
        # Odb.CheckDesignAntennaProperties checks the LEF view for reuse as a
        # macro only, and needs an odb call (dbMTerm.hasDiffArea) that
        # OpenROAD 2023-07 does not have: skipped.
        openlane --manual-pdk --pdk-root "$PDK_ROOT" --run-tag "$TAG" \
                 -S Odb.CheckDesignAntennaProperties "$@" "$CFG"
        ;;
    librelane)
        PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
        librelane --pdk-root "$PDK_ROOT" --run-tag "$TAG" "$@" "$CFG"
        ;;
    docker)
        # the project must sit under your Ubuntu home (not /mnt/c/...)
        echo "flow: librelane --dockerized, run tag $TAG"
        librelane --dockerized --run-tag "$TAG" "$@" "$CFG"
        ;;
    *)  echo "ERROR: FLOW must be openlane2, librelane, docker or auto"; exit 1 ;;
esac
