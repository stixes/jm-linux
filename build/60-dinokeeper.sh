#!/usr/bin/bash
# dinokeeper, the sysadmin agent: its bootstrap (Containerfile) installs it as a system extension at boot.
set -euo pipefail

systemctl enable dinokeeper-install.service
