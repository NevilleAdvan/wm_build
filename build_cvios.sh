#!/usr/bin/env bash
# ===========================================================================
#  build_cvios.sh — Build windowsmanager with the cvios SDK
# ===========================================================================
#  Usage:
#    ./build_cvios.sh                    # Debug build, output in build/output/
#    ./build_cvios.sh Release            # Release build
#    ./build_cvios.sh Debug /tmp/mybuild # Custom build dir
#
#  Dependencies: cmake, make, pkg-config, wayland/cairo/EGL devel packages
# ===========================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SOURCE_DIR="${REPO_ROOT}/src/windowsmanager"

BUILD_TYPE="${1:-Debug}"
BUILD_DIR="${2:-${SCRIPT_DIR}/output}"

# --- Sanity checks ---------------------------------------------------------
if [ ! -d "${SOURCE_DIR}" ]; then
    echo "[ERROR] Source directory not found: ${SOURCE_DIR}"
    exit 1
fi

for cmd in cmake make pkg-config; do
    if ! command -v "${cmd}" &>/dev/null; then
        echo "[ERROR] Required tool not found: ${cmd}"
        exit 1
    fi
done

# --- Configuration ---------------------------------------------------------
echo ""
echo "=========================================="
echo "  Build Configuration"
echo "=========================================="
echo "  Source dir:  ${SOURCE_DIR}"
echo "  Build dir:   ${BUILD_DIR}"
echo "  Build type:  ${BUILD_TYPE}"
echo "  SDK path:    ${REPO_ROOT}/sdk/cvios"
echo "=========================================="
echo ""

# --- CMake configure & build -----------------------------------------------
cmake -S "${SOURCE_DIR}" -B "${BUILD_DIR}" \
    -DCMAKE_BUILD_TYPE="${BUILD_TYPE}" \
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON

cmake --build "${BUILD_DIR}" --parallel "$(nproc)"

echo ""
echo "=========================================="
echo "  Build successful!"
echo "  Output: ${BUILD_DIR}/"
echo "=========================================="
