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

# image-info.json feeds the login MOTD and fastfetch; 50-image-info-tools.sh removed its other readers.
info=/usr/share/ublue-os/image-info.json
jq '."image-name" = "jm-linux" | ."image-vendor" = "stixes" | ."image-tag" = "latest"
    | ."image-ref" = "ostree-image-signed:docker://ghcr.io/stixes/jm-linux" | ."base-image-name" = "bluefin-dx"' \
    "${info}" > "${info}.new"
mv "${info}.new" "${info}"

rm -rf /run/dnf /var/lib/dnf/repos
