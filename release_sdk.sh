#!/usr/bin/env bash
# ===========================================================================
#  release_sdk.sh — Package SDK and optionally upload to GitHub Release
# ===========================================================================
#  Usage:
#    ./release_sdk.sh 1.2.0              # Package sdk v1.2.0 locally
#    ./release_sdk.sh 1.2.0 --upload     # Package and upload to GitHub Release
#
#  Prerequisites for --upload:
#    - gh CLI installed & authenticated (gh auth login)
#    - Git tag v1.2.0 pushed to GitHub
# ===========================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CVIOS_DIR="${REPO_ROOT}/sdk/cvios"
RELEASE_DIR="${REPO_ROOT}/output/release"

VERSION="${1:-}"
UPLOAD=false

if [ -z "${VERSION}" ]; then
    echo "Usage: $(basename "$0") <version> [--upload]"
    echo "Example: $(basename "$0") 1.2.0"
    echo "         $(basename "$0") 1.2.0 --upload"
    exit 1
fi

shift
while [[ $# -gt 0 ]]; do
    case "$1" in
        --upload) UPLOAD=true; shift ;;
        *) echo "[ERROR] Unknown option: $1"; exit 1 ;;
    esac
done

PACKAGE_NAME="cvios-sdk-${VERSION}"
PACKAGE_TGZ="${PACKAGE_NAME}.tar.gz"

# --- Sanity checks ------------------------------------------------------------
if [ ! -d "${CVIOS_DIR}/include" ] || [ ! -d "${CVIOS_DIR}/lib" ]; then
    echo "[ERROR] cvios SDK not found at ${CVIOS_DIR}"
    echo "        Run build_cvios.sh then deploy_to_cvios.sh first."
    exit 1
fi

# --- Package ----------------------------------------------------------------
echo "=== Packaging SDK v${VERSION} ==="

rm -rf "${RELEASE_DIR}"
mkdir -p "${RELEASE_DIR}/${PACKAGE_NAME}"

# Copy cvios contents into package directory
cp -r "${CVIOS_DIR}/include" "${RELEASE_DIR}/${PACKAGE_NAME}/"
cp -r "${CVIOS_DIR}/lib"     "${RELEASE_DIR}/${PACKAGE_NAME}/"
if [ -d "${CVIOS_DIR}/bin" ]; then
    cp -r "${CVIOS_DIR}/bin" "${RELEASE_DIR}/${PACKAGE_NAME}/"
fi

# Write version file
echo "${VERSION}" > "${RELEASE_DIR}/${PACKAGE_NAME}/VERSION"
echo "cvios-sdk ${VERSION} — $(date -I)" > "${RELEASE_DIR}/${PACKAGE_NAME}/RELEASE_NOTES.txt"

# Create tarball
cd "${RELEASE_DIR}"
tar czf "${PACKAGE_TGZ}" "${PACKAGE_NAME}"
cd "${REPO_ROOT}"

echo ""
echo "Package created:"
echo "  ${RELEASE_DIR}/${PACKAGE_TGZ}"
echo ""
echo "Contents:"
tar tzf "${RELEASE_DIR}/${PACKAGE_TGZ}" | head -30
echo "  ..."
echo "  Total: $(tar tzf "${RELEASE_DIR}/${PACKAGE_TGZ}" | wc -l) files"
echo "  Size:  $(du -sh "${RELEASE_DIR}/${PACKAGE_TGZ}" | cut -f1)"

# --- Upload to GitHub --------------------------------------------------------
if [ "${UPLOAD}" = true ]; then
    echo ""
    echo "=== Uploading to GitHub Release ==="

    if ! command -v gh &>/dev/null; then
        echo "[ERROR] gh CLI not found. Install: https://cli.github.com/"
        exit 1
    fi

    # Ensure the tag exists
    TAG="v${VERSION}"
    if ! git tag -l | grep -q "^${TAG}$"; then
        echo "[INFO] Creating tag ${TAG}..."
        git tag -a "${TAG}" -m "SDK Release v${VERSION}"
        git push origin "${TAG}"
    fi

    # Check if release exists, create if not
    if gh release view "${TAG}" &>/dev/null; then
        echo "[INFO] Release ${TAG} already exists, uploading asset..."
    else
        echo "[INFO] Creating release ${TAG}..."
        gh release create "${TAG}" \
            --title "cvios-sdk v${VERSION}" \
            --notes-file "${RELEASE_DIR}/${PACKAGE_NAME}/RELEASE_NOTES.txt"
    fi

    gh release upload "${TAG}" "${RELEASE_DIR}/${PACKAGE_TGZ}"

    echo ""
    echo "=============================================="
    echo "  Release complete!"
    echo "  Download URL:"
    echo "  https://github.com/$(git remote get-url origin | sed 's/.*[:/]\(.*\)\.git/\1/')/releases/download/${TAG}/${PACKAGE_TGZ}"
    echo "=============================================="
fi
