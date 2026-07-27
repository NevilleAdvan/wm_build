#!/usr/bin/env bash
# ===========================================================================
#  setup_env.sh — Check & install build prerequisites for windowsmanager
# ===========================================================================
#  Usage:
#    ./setup_env.sh              # Interactive: check + ask before install
#    ./setup_env.sh --check      # Check only, no install
#    ./setup_env.sh --install    # Check + install without prompting
# ===========================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

MODE="${1:-interactive}"  # interactive | check | install

APT_PACKAGES=(
    cmake
    gcc
    g++
    pkg-config
    libegl-dev
    libcairo2-dev
    libjpeg-turbo8-dev
    libgles-dev
)

# ---- Colors ---------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
fail() { echo -e "  ${RED}✗${NC} $1"; }
warn() { echo -e "  ${YELLOW}⚠${NC} $1"; }
info() { echo -e "  ${CYAN}→${NC} $1"; }

# ---- Helpers --------------------------------------------------------------
check_cmd() {
    if command -v "$1" &>/dev/null; then
        ok "$1 found: $(command -v "$1")"
        return 0
    else
        fail "$1 not found"
        return 1
    fi
}

check_apt_pkg() {
    if dpkg -s "$1" &>/dev/null; then
        ok "$1 installed"
        return 0
    else
        fail "$1 not installed"
        return 1
    fi
}

check_pc() {
    if pkg-config --exists "$1" 2>/dev/null; then
        ok "$1 ($(pkg-config --modversion "$1"))"
        return 0
    else
        fail "$1 (pkg-config module not found)"
        return 1
    fi
}

# ===========================================================================
#  Phase 1 — System tools
# ===========================================================================
echo ""
echo "=========================================="
echo "  Phase 1: Build toolchain"
echo "=========================================="

TOOLCHAIN=(cmake gcc g++ pkg-config make)
TOOLCHAIN_MISSING=()
for tool in "${TOOLCHAIN[@]}"; do
    check_cmd "$tool" || TOOLCHAIN_MISSING+=("$tool")
done

# ===========================================================================
#  Phase 2 — APT system packages
# ===========================================================================
echo ""
echo "=========================================="
echo "  Phase 2: System packages (apt)"
echo "=========================================="

APT_MISSING=()
for pkg in "${APT_PACKAGES[@]}"; do
    check_apt_pkg "$pkg" || APT_MISSING+=("$pkg")
done

# ===========================================================================
#  Phase 3 — Third-party SDK (weston + wayland + IVI)
# ===========================================================================
echo ""
echo "=========================================="
echo "  Phase 3: Third-party SDK (weston + wayland + IVI)"
echo "=========================================="

THIRDPARTY_DIR="${REPO_ROOT}/sdk/thirdparty/weston"

if [ -d "${THIRDPARTY_DIR}/lib/pkgconfig" ]; then
    info "thirdparty SDK found at ${THIRDPARTY_DIR}"
    # Check modules against the thirdparty .pc files
    THIRDPARTY_PC_DIRS="${THIRDPARTY_DIR}/lib/pkgconfig:${THIRDPARTY_DIR}/share/pkgconfig"
    THIRDPARTY_OK=true
    for mod in wayland-client wayland-server wayland-egl \
               ivi-application ilmControl ilmCommon \
               libweston-12 weston wayland-protocols; do
        if PKG_CONFIG_PATH="${THIRDPARTY_PC_DIRS}" pkg-config --exists "$mod" 2>/dev/null; then
            ver=$(PKG_CONFIG_PATH="${THIRDPARTY_PC_DIRS}" pkg-config --modversion "$mod")
            ok "$mod (${ver}) [thirdparty]"
        else
            fail "$mod missing in thirdparty"
            THIRDPARTY_OK=false
        fi
    done
    if [ "$THIRDPARTY_OK" = false ]; then
        warn "Third-party SDK is incomplete. You may need to re-copy it."
    fi
else
    info "thirdparty SDK not found at ${THIRDPARTY_DIR}"
    info "Run 'repo sync' to update the sdk repository."
    THIRDPARTY_OK=false
fi

# ===========================================================================
#  Summary & install
# ===========================================================================
echo ""
echo "=========================================="
echo "  Summary"
echo "=========================================="

ALL_MISSING=("${TOOLCHAIN_MISSING[@]}" "${APT_MISSING[@]}")

if [ "${#ALL_MISSING[@]}" -eq 0 ] && [ "$THIRDPARTY_OK" = true ]; then
    echo -e "  ${GREEN}All prerequisites satisfied!${NC}"
    echo "  You can now run:  ./build_cvios.sh"
    exit 0
fi

if [ "${#ALL_MISSING[@]}" -gt 0 ]; then
    echo -e "  ${YELLOW}Missing toolchain / system packages:${NC}"
    for item in "${ALL_MISSING[@]}"; do
        echo "    - $item"
    done
fi
if [ "$THIRDPARTY_OK" != true ]; then
    echo -e "  ${YELLOW}Third-party SDK (weston/wayland/IVI) not found. Run 'repo sync' to update the sdk repository.${NC}"
fi

# Non-interactive check mode → exit here
if [ "$MODE" = "check" ]; then
    exit 1
fi

# Ask before installing
if [ "$MODE" != "install" ]; then
    echo ""
    read -r -p "Install missing system packages? [Y/n] " REPLY
    if [[ ! "$REPLY" =~ ^[Yy]?$ ]]; then
        echo "Skipping installation."
        exit 1
    fi
fi

# ---- Install APT packages ------------------------------------------------
if [ "${#ALL_MISSING[@]}" -gt 0 ]; then
    echo ""
    info "Running: sudo apt update && sudo apt install -y ${ALL_MISSING[*]}"
    sudo apt update
    sudo apt install -y "${ALL_MISSING[@]}"
    echo ""
    echo -e "  ${GREEN}System packages installed.${NC}"
fi

echo ""
echo -e "  ${GREEN}Done!${NC}"
