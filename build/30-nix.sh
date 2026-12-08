#!/usr/bin/bash
# Nix multi-user install; store layout and units are in files/ (nix.mount, nix-daemon drop-ins).
set -euo pipefail

dnf5 -y install nix nix-daemon

# Mount point for the writable store (nix.mount binds /var/lib/nix here).
mkdir -p /nix

systemctl enable nix-daemon.socket
