#!/usr/bin/bash
# Stops the build when bluefin-dx:stable moves to a new Fedora release.
set -euo pipefail

# Raise together with a review of the other steps against the new release.
supported=45

current="$(rpm -E %fedora)"
if [[ "${current}" != "${supported}" ]]; then
    echo "bluefin-dx:stable is on Fedora ${current}; jm-linux supports ${supported}." >&2
    exit 1
fi
