#!/usr/bin/bash
# Runs every numbered step in build/ in order, inside the image build.
set -euo pipefail

for step in /src/build/[0-9][0-9]-*.sh; do
    echo "==> ${step##*/}"
    bash "${step}"
done
