#!/usr/bin/bash
# Requires a cosign signature by jm-linux.pub on images from ghcr.io/stixes/jm-linux.
set -euo pipefail

# matchRepository: cosign signs the repository, not the tag.
policy=/etc/containers/policy.json
jq '.transports.docker["ghcr.io/stixes/jm-linux"] = [{
    "type": "sigstoreSigned",
    "keyPath": "/usr/lib/pki/containers/jm-linux.pub",
    "signedIdentity": {"type": "matchRepository"}
}]' "${policy}" > "${policy}.tmp"
mv "${policy}.tmp" "${policy}"
