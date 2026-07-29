#!/usr/bin/env bash
# ===========================================================================
#  build_cvios.sh — Auto-discover and build modules under src/
# ===========================================================================
#  Scans src/*/dependency/*.cmake to discover modules, parses PATH_<module>
#  and DEPENDS_<module>, topologically sorts by dependency order, then
#  builds each module in sequence.
#
#  Usage:
#    ./build_cvios.sh                         # Debug build, all modules
#    ./build_cvios.sh Release                 # Release build, all modules
#    ./build_cvios.sh Debug "" -m module      # Build single module
#
#  Dependencies: cmake, make, pkg-config, wayland/cairo/EGL devel packages
# ===========================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SRC_ROOT="${REPO_ROOT}/src"
THIRDPARTY_DIR="${REPO_ROOT}/sdk/thirdparty/weston"

BUILD_TYPE="${1:-Debug}"
BUILD_BASE="${2:-${REPO_ROOT}/output/build}"

# Optional: single-module build (-m <module_name>)
TARGET_MODULE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -m|--module)
            TARGET_MODULE="$2"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

# INSTALL_DIR / INSTALL_PREFIX are derived from each project's dependency/*.cmake
# (set(INSTALL_PREFIX_<module> "...")). They are resolved after discovery.

# --- PKG_CONFIG_PATH -------------------------------------------------------
export PKG_CONFIG_PATH="${THIRDPARTY_DIR}/lib/pkgconfig:${THIRDPARTY_DIR}/share/pkgconfig${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}"

# --- Pass REPO_ROOT to CMake for path resolution ---------------------------
export REPO_ROOT

# --- Sanity checks ---------------------------------------------------------
if [ ! -d "${SRC_ROOT}" ]; then
    echo "[ERROR] Source root not found: ${SRC_ROOT}"
    exit 1
fi

for cmd in cmake make pkg-config; do
    if ! command -v "${cmd}" &>/dev/null; then
        echo "[ERROR] Required tool not found: ${cmd}"
        exit 1
    fi
done

# =========================================================================
#  discover_modules — scan src/*/dependency/*.cmake, parse PATH_ / DEPENDS_
# =========================================================================
declare -A MODULE_PATH
declare -A MODULE_DEPS
declare -A MODULE_INSTALL_PREFIX

discover_modules() {
    local depfile module path deps inst_prefix

    _parse_one() {
        local f="$1" m="$2"
        path=$(grep -oP 'set\(PATH_'${m}'\s+"\K[^"]*' "${f}" 2>/dev/null || true)
        deps=$(grep -oP 'set\(DEPENDS_'${m}'\s+"\K[^"]*' "${f}" 2>/dev/null || true)
        inst_prefix=$(grep -oP 'set\(INSTALL_PREFIX_'${m}'\s+"\K[^"]*' "${f}" 2>/dev/null || true)
        MODULE_PATH["${m}"]="${path}"
        MODULE_DEPS["${m}"]="${deps}"
        MODULE_INSTALL_PREFIX["${m}"]="${inst_prefix}"
        echo "[discover] ${m}: PATH=${path}, INSTALL_PREFIX=${inst_prefix}, DEPENDS=${deps:-none}"
    }

    if [ -n "${TARGET_MODULE}" ]; then
        depfile="${SRC_ROOT}/${TARGET_MODULE}/dependency/${TARGET_MODULE}.cmake"
        if [ ! -f "${depfile}" ]; then
            echo "[ERROR] Module '${TARGET_MODULE}' not found: ${depfile}"
            exit 1
        fi
        _parse_one "${depfile}" "${TARGET_MODULE}"
        return
    fi

    for depfile in "${SRC_ROOT}"/*/dependency/*.cmake; do
        [ -f "${depfile}" ] || continue
        module=$(basename "${depfile}" .cmake)
        _parse_one "${depfile}" "${module}"
    done

    if [ ${#MODULE_PATH[@]} -eq 0 ]; then
        echo "[ERROR] No modules found under ${SRC_ROOT}/*/dependency/"
        exit 1
    fi
}

# =========================================================================
#  topological_sort — Kahn's algorithm on discovered modules
# =========================================================================
topological_sort() {
    local -A indeg=()
    local -A rdeps=()  # reverse deps: rdeps[A]="B C" means B,C depend on A
    local module dep queue sorted

    # Initialize in-degrees
    for module in "${!MODULE_PATH[@]}"; do
        indeg["${module}"]=0
    done

    # Compute in-degrees and reverse adjacency
    for module in "${!MODULE_PATH[@]}"; do
        for dep in ${MODULE_DEPS["${module}"]}; do
            if [ -n "${dep}" ]; then
                indeg["${module}"]=$((indeg["${module}"] + 1))
                rdeps["${dep}"]="${rdeps["${dep}"]} ${module}"
            fi
        done
    done

    # Seed queue with zero-in-degree modules
    queue=()
    for module in "${!MODULE_PATH[@]}"; do
        if [ "${indeg["${module}"]}" -eq 0 ]; then
            queue+=("${module}")
        fi
    done

    # Kahn BFS
    sorted=()
    while [ ${#queue[@]} -gt 0 ]; do
        local cur="${queue[0]}"
        queue=("${queue[@]:1}")
        sorted+=("${cur}")

        for dep in ${rdeps["${cur}"]:-}; do
            [ -n "${dep}" ] || continue
            indeg["${dep}"]=$((indeg["${dep}"] - 1))
            if [ "${indeg["${dep}"]}" -eq 0 ]; then
                queue+=("${dep}")
            fi
        done
    done

    # Cycle detection
    local total="${#MODULE_PATH[@]}"
    local done="${#sorted[@]}"
    if [ "${done}" -ne "${total}" ]; then
        echo "[ERROR] Circular dependency detected! Sorted ${done}/${total} modules."
        exit 1
    fi

    # Output sorted list (one per line) for reading by caller
    printf '%s\n' "${sorted[@]}"
}

# =========================================================================
#  build_module — configure, build, install a single module
# =========================================================================
build_module() {
    local module="$1"
    local path="${MODULE_PATH["${module}"]}"
    local src_dir="${REPO_ROOT}/${path}"
    local build_dir="${BUILD_BASE}/${module}"
    local inst_prefix="${MODULE_INSTALL_PREFIX["${module}"]}"

    if [ -z "${inst_prefix}" ]; then
        echo "[ERROR] Module '${module}' missing INSTALL_PREFIX_${module} in dependency/${module}.cmake"
        exit 1
    fi

    if [ ! -d "${src_dir}" ]; then
        echo "[ERROR] Source directory not found: ${src_dir}"
        exit 1
    fi

    echo ""
    echo "=========================================="
    echo "  Building: ${module}"
    echo "    Source:  ${src_dir}"
    echo "    Build:   ${build_dir}"
    echo "    Type:    ${BUILD_TYPE}"
    echo "=========================================="
    echo ""

    cmake -S "${src_dir}" -B "${build_dir}" \
        -DCMAKE_BUILD_TYPE="${BUILD_TYPE}" \
        -DCMAKE_INSTALL_PREFIX="${inst_prefix}" \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON

    cmake --build "${build_dir}" --parallel "$(nproc)"

    # First module install: clean install dir; subsequent: merge
    if [ "${module}" = "${SORTED_MODULES[0]}" ]; then
        rm -rf "${REPO_ROOT}/output/${inst_prefix}"
    fi

    DESTDIR="${REPO_ROOT}/output" cmake --install "${build_dir}" \
        --prefix "/${inst_prefix}" 2>&1 | sed 's/^/  /'

    echo ""
    echo "  ${module} installed -> output/${inst_prefix}/"
}

# =========================================================================
#  Main
# =========================================================================
echo ""
echo "=========================================="
echo "  Build Configuration"
echo "=========================================="
echo "  Repo root:      ${REPO_ROOT}"
echo "  Build type:     ${BUILD_TYPE}"
echo "  Target module:  ${TARGET_MODULE:-all}"
echo "  Output dir:     ${REPO_ROOT}/output/"
echo "  SDK (cvios):    ${REPO_ROOT}/sdk/cvios"
echo "  SDK (thirdparty): ${THIRDPARTY_DIR}"
echo "=========================================="
echo ""

# Phase 1: Discover modules
echo "--- Discovering modules ---"
discover_modules
echo ""

# Phase 2: Topological sort
echo "--- Resolving dependency order ---"
readarray -t SORTED_MODULES < <(topological_sort)
echo "Build order: ${SORTED_MODULES[*]}"
echo ""

# Phase 3: Build in order
for module in "${SORTED_MODULES[@]}"; do
    build_module "${module}"
done

echo ""
echo "=========================================="
echo "  Build successful!"
echo "  Output: ${REPO_ROOT}/output/"
for module in "${SORTED_MODULES[@]}"; do
    echo "    ${MODULE_INSTALL_PREFIX["${module}"]}/  — ${module}"
done
echo "=========================================="
