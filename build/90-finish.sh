#!/usr/bin/bash
# Image identity and package-manager leftovers.
set -euo pipefail

# PRETTY_NAME is the boot menu title. ID and ID_LIKE stay as the base sets them:
# bootc-image-builder picks its distro definition from them.
version="$(sed -n "s/^OSTREE_VERSION=//p" /usr/lib/os-release | tr -d "'\"")"
sed -i -e '/^NAME=/d' -e '/^PRETTY_NAME=/d' -e '/^VARIANT_ID=/d' -e '/^IMAGE_ID=/d' /usr/lib/os-release
cat >> /usr/lib/os-release << EOF
NAME="JM-Linux"
PRETTY_NAME="JM-Linux (Version: ${version})"
VARIANT_ID=jm-linux
IMAGE_ID="jm-linux"
EOF

rm -rf /run/dnf /var/lib/dnf/repos
