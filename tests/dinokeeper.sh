#!/usr/bin/bash
# Runs dinokeeper's in-image selftest (no model) in IMAGE, with the host's Homebrew opencode mounted.
set -euo pipefail

image="${1:?usage: tests/dinokeeper.sh IMAGE}"
brew_prefix=/home/linuxbrew/.linuxbrew
if [[ ! -x "${brew_prefix}/bin/opencode" ]]; then
    echo "opencode not found; brew install opencode" >&2
    exit 1
fi
# The image links /home to var/home; the mount targets the real path.
podman run --rm --security-opt label=disable -v "${brew_prefix}:/var/home/linuxbrew/.linuxbrew:ro" \
    "${image}" /usr/libexec/dinokeeper/selftest
