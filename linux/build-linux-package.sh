#!/usr/bin/env bash
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/utils/common.sh"
# Superpower Shell Linux package builder.
# Stages only source-controlled payload folders, then archives that staging tree
# so generated local outputs are not accidentally included in the package.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PACKAGE_VERSION="${PACKAGE_VERSION:-$(tr -d '[:space:]' < "${REPO_ROOT}/VERSION")}"
if [[ ! "$PACKAGE_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Invalid package version: ${PACKAGE_VERSION}" >&2
    exit 1
fi

OUTPUT_DIR="${OUTPUT_DIR:-$SPS_OUTPUT_ROOT/build-linux-package}"
STAGING_DIR="${OUTPUT_DIR}/staging"
ARCHIVE_NAME="${ARCHIVE_NAME:-superpower-shell-${PACKAGE_VERSION}-linux.tar.gz}"

echo "Staging Linux package in ${STAGING_DIR}"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}/payload"
printf '%s\n' 'Core distribution: private extensions disabled.' > "${STAGING_DIR}/payload/.sps-core-distribution"

cp -R "${REPO_ROOT}/linux" "${STAGING_DIR}/payload/linux"
rm -f "${STAGING_DIR}/payload/linux/build-linux-package.sh"
# Withheld categories and generated website state never belong in core packages.
rm -rf "${STAGING_DIR}/payload/linux/purple" "${STAGING_DIR}/payload/linux/_restricted_red"
mkdir -p "${STAGING_DIR}/payload/docs"
cp "${REPO_ROOT}/docs/"*.md "${STAGING_DIR}/payload/docs/"
cp -R "${REPO_ROOT}/script-style" "${STAGING_DIR}/payload/script-style"
mkdir -p "${STAGING_DIR}/payload/windows/cli"
cp "${REPO_ROOT}/windows/cli/install-toolkit.ps1" "${STAGING_DIR}/payload/windows/cli/install-toolkit.ps1"
cp "${REPO_ROOT}/README.md" "${STAGING_DIR}/payload/README.md"
cp "${REPO_ROOT}/INSTALLATION.md" "${STAGING_DIR}/payload/INSTALLATION.md"
cp "${REPO_ROOT}/CHANGELOG.md" "${STAGING_DIR}/payload/CHANGELOG.md"
cp "${REPO_ROOT}/VERSION" "${STAGING_DIR}/payload/VERSION"
cp "${REPO_ROOT}/LICENSE" "${STAGING_DIR}/payload/LICENSE"
cp "${REPO_ROOT}/THIRD-PARTY-NOTICES.md" "${STAGING_DIR}/payload/THIRD-PARTY-NOTICES.md"

mkdir -p "${OUTPUT_DIR}"
tar -C "${STAGING_DIR}/payload" -czf "${OUTPUT_DIR}/${ARCHIVE_NAME}" .
sha256sum "${OUTPUT_DIR}/${ARCHIVE_NAME}" > "${OUTPUT_DIR}/${ARCHIVE_NAME}.sha256"

echo "Linux package created at ${OUTPUT_DIR}/${ARCHIVE_NAME}"
echo "Checksum created at ${OUTPUT_DIR}/${ARCHIVE_NAME}.sha256"
echo "Install with: pwsh ./windows/cli/install-toolkit.ps1 -Platform Linux -AcceptDisclaimer -NonInteractive -InstallRoot ~/.local/share/superpower-shell/admin-toolkit"
