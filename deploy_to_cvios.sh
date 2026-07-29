#!/usr/bin/env bash
# ===========================================================================
#  deploy_to_cvios.sh — Copy compiled output to SDK (cvios) directory
# ===========================================================================
#  Scans output/ for module directories (excluding build/), then copies
#  each module's include/, lib/, and bin/ into sdk/cvios/.
#
#  Usage:
#    ./deploy_to_cvios.sh                    # Deploy all modules found in output/
#    ./deploy_to_cvios.sh windowsmanager     # Deploy a single module
#    ./deploy_to_cvios.sh -c                 # Clean cvios/ before deploying
#    ./deploy_to_cvios.sh -c windowsmanager  # Clean, then deploy single module
#    ./deploy_to_cvios.sh -n                 # Dry-run (show what would be copied)
#
#  Dependencies: bash
# ===========================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUTPUT_DIR="${REPO_ROOT}/output"
CVIOS_DIR="${REPO_ROOT}/sdk/cvios"

DRY_RUN=false
CLEAN_FIRST=false
TARGET_MODULE=""

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] [MODULE_NAME]

Options:
  -c          Clean cvios/ (include, lib, bin) before deploying
  -n          Dry-run: show what would be copied without actually doing it
  -h          Show this help message

Arguments:
  MODULE_NAME   Deploy only the named module (e.g., windowsmanager).
                If omitted, all modules under output/ (except build/) are deployed.

Examples:
  $(basename "$0")                     # Deploy all modules
  $(basename "$0") windowsmanager      # Deploy only windowsmanager
  $(basename "$0") -c                  # Clean cvios, then deploy all
  $(basename "$0") -c windowsmanager   # Clean cvios, then deploy windowsmanager
  $(basename "$0") -n                  # Dry-run all modules
EOF
    exit 0
}

# --- Parse arguments ----------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        -c|--clean)
            CLEAN_FIRST=true
            shift
            ;;
        -n|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -h|--help)
            usage
            ;;
        -*)
            echo "[ERROR] Unknown option: $1"
            usage
            ;;
        *)
            TARGET_MODULE="$1"
            shift
            ;;
    esac
done

# --- Sanity checks ------------------------------------------------------------
if [ ! -d "${OUTPUT_DIR}" ]; then
    echo "[ERROR] Output directory not found: ${OUTPUT_DIR}"
    echo "        Run build_cvios.sh first."
    exit 1
fi

# --- Discover modules ---------------------------------------------------------
declare -a MODULES=()

if [ -n "${TARGET_MODULE}" ]; then
    if [ ! -d "${OUTPUT_DIR}/${TARGET_MODULE}" ]; then
        echo "[ERROR] Module not found in output: ${OUTPUT_DIR}/${TARGET_MODULE}"
        exit 1
    fi
    MODULES+=("${TARGET_MODULE}")
else
    for dir in "${OUTPUT_DIR}"/*/; do
        name="$(basename "${dir}")"
        # Skip the build directory
        if [ "${name}" = "build" ]; then
            continue
        fi
        MODULES+=("${name}")
    done

    if [ ${#MODULES[@]} -eq 0 ]; then
        echo "[ERROR] No module directories found under ${OUTPUT_DIR}/ (excluding build/)"
        exit 1
    fi
fi

# --- Ensure cvios target directories exist ------------------------------------
SUBDIRS=("include" "lib" "bin")
for sub in "${SUBDIRS[@]}"; do
    if [ "${DRY_RUN}" = false ]; then
        mkdir -p "${CVIOS_DIR}/${sub}"
    fi
done

# --- Clean if requested -------------------------------------------------------
if [ "${CLEAN_FIRST}" = true ]; then
    echo "--- Cleaning cvios/ ---"
    for sub in "${SUBDIRS[@]}"; do
        if [ -d "${CVIOS_DIR}/${sub}" ]; then
            if [ "${DRY_RUN}" = false ]; then
                rm -rf "${CVIOS_DIR}/${sub:?}"/*
                echo "  cleaned: ${CVIOS_DIR}/${sub}/"
            else
                echo "  [dry-run] would clean: ${CVIOS_DIR}/${sub}/"
            fi
        fi
    done
    echo ""
fi

# --- Deploy each module -------------------------------------------------------
echo "=============================="
echo "  Deploy to cvios"
echo "=============================="
echo "  Output:   ${OUTPUT_DIR}"
echo "  Target:   ${CVIOS_DIR}"
echo "  Modules:  ${MODULES[*]}"
echo "  Dry-run:  ${DRY_RUN}"
echo "  Clean:    ${CLEAN_FIRST}"
echo "=============================="
echo ""

COPIED_COUNT=0
FILE_COUNT=0

for module in "${MODULES[@]}"; do
    echo "--- Module: ${module} ---"
    MODULE_DIR="${OUTPUT_DIR}/${module}"

    for sub in "${SUBDIRS[@]}"; do
        SRC="${MODULE_DIR}/${sub}"
        DST="${CVIOS_DIR}/${sub}"

        if [ ! -d "${SRC}" ]; then
            echo "  [skip] ${sub}/ (not present)"
            continue
        fi

        # Count files for reporting
        file_n=$(find "${SRC}" -type f 2>/dev/null | wc -l)
        if [ "${file_n}" -eq 0 ]; then
            echo "  [skip] ${sub}/ (empty)"
            continue
        fi

        if [ "${DRY_RUN}" = true ]; then
            echo "  [dry-run] ${module}/${sub}/ -> cvios/${sub}/ (${file_n} files)"
            find "${SRC}" -type f | while read -r f; do
                rel="${f#${SRC}/}"
                echo "    -> cvios/${sub}/${rel}"
            done
            ((FILE_COUNT += file_n)) || true
        else
            # Copy contents recursively, preserving structure
            # Using cp -r on contents (with trailing slash) merges into destination
            cp -r "${SRC}"/* "${DST}/" 2>/dev/null || true
            echo "  [ok] ${module}/${sub}/ -> cvios/${sub}/ (${file_n} files)"
            ((FILE_COUNT += file_n)) || true
        fi
        ((COPIED_COUNT++)) || true
    done
done

echo ""
echo "=========================================="
if [ "${DRY_RUN}" = true ]; then
    echo "  Dry-run complete!"
    echo "  Would copy ${FILE_COUNT} files across ${COPIED_COUNT} subdirectories."
else
    echo "  Deploy complete!"
    echo "  Copied ${FILE_COUNT} files across ${COPIED_COUNT} subdirectories."
fi
echo "=========================================="
