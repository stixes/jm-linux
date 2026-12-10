#!/usr/bin/bash
# Checks dinokeeper's bootstrap in IMAGE: its recipes in ujust and its install service enabled.
set -euo pipefail

image="${1:?usage: tests/dinokeeper.sh IMAGE}"
podman run --rm "${image}" bash -euo pipefail -c '
    recipes="$(just --justfile /usr/share/ublue-os/just/00-entry.just --summary | tr " " "\n")"
    for recipe in install-dinokeeper update-dinokeeper remove-dinokeeper; do
        grep -qx "${recipe}" <<< "${recipes}" || { echo "FAIL: ujust lacks ${recipe}" >&2; exit 1; }
    done
    systemctl is-enabled -q dinokeeper-install.service || { echo "FAIL: dinokeeper-install.service not enabled" >&2; exit 1; }
    echo "dinokeeper bootstrap ok"'
