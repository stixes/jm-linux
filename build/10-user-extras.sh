#!/usr/bin/bash
# Installs the Brewfiles, ujust recipes and Flatpak preinstall list.
set -euo pipefail

install -D -m 0644 -t /usr/share/jm-linux/brew /src/brew/*.Brewfile

# ujust imports 60-custom.just into Bluefin's recipe namespace, where a duplicate name silently wins.
ours="$(just --justfile /src/ujust/jm-linux.just --summary | tr ' ' '\n' | sort)"
bluefin="$(just --justfile /usr/share/ublue-os/just/00-entry.just --summary | tr ' ' '\n' | sort)"
clash="$(comm -12 <(echo "${ours}") <(echo "${bluefin}"))"
if [[ -n "${clash}" ]]; then
    echo "ujust recipes already defined by Bluefin: ${clash}" >&2
    exit 1
fi
install -D -m 0644 /src/ujust/jm-linux.just /usr/share/ublue-os/just/60-custom.just

install -D -m 0644 -t /usr/share/flatpak/preinstall.d /src/flatpak/*.preinstall
