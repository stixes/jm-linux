#!/usr/bin/bash
# Installs the Brewfiles, ujust recipes and Flatpak preinstall list.
set -euo pipefail

install -D -m 0644 -t /usr/share/jm-linux/brew /src/brew/*.Brewfile

# ujust imports 60-custom.just; recipe names carry a jm- prefix to stay clear of Bluefin's.
install -D -m 0644 /src/ujust/jm-linux.just /usr/share/ublue-os/just/60-custom.just

install -D -m 0644 -t /usr/share/flatpak/preinstall.d /src/flatpak/*.preinstall
