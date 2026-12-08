#!/usr/bin/bash
# Image identity and package-manager leftovers.
set -euo pipefail

# ID and ID_LIKE stay as the base sets them; bootc-image-builder picks its distro definition from them.
sed -i -e '/^VARIANT_ID=/d' -e '/^IMAGE_ID=/d' /usr/lib/os-release
printf 'VARIANT_ID=jm-linux\nIMAGE_ID="jm-linux"\n' >> /usr/lib/os-release

rm -rf /run/dnf /var/lib/dnf/repos
