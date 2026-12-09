#!/usr/bin/bash
# Checks flatpak/*.preinstall: every line is a shape GKeyFile accepts (one bad line makes
# flatpak drop the whole file) and every app exists on Flathub at its Branch.
set -euo pipefail
cd "$(dirname "$0")"
FLATPAK_USER_DIR="$(mktemp -d)"
export FLATPAK_USER_DIR
trap 'rm -rf "${FLATPAK_USER_DIR}"' EXIT
flatpak remote-add --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo

fail=0
for f in *.preinstall; do
    if bad="$(grep -nvE '^(#.*|\[Flatpak Preinstall [A-Za-z0-9._-]+\]|[A-Za-z]+=.+)?$' "${f}")"; then
        printf 'FAIL %s: not a comment, header or key=value:\n%s\n' "${f}" "${bad}" >&2
        fail=1
    fi
    while read -r app branch; do
        if [[ "${branch}" == - ]]; then
            echo "FAIL ${f}: ${app} has no Branch= key" >&2
            fail=1
        elif flatpak remote-info --user flathub "${app}//${branch}" > /dev/null 2>&1; then
            echo "ok   ${app}//${branch}"
        else
            echo "FAIL ${f}: ${app}//${branch} not on Flathub" >&2
            fail=1
        fi
    done < <(awk '/^\[Flatpak Preinstall /{if (app) print app, br; app = substr($3, 1, length($3) - 1); br = "-"}
                  /^Branch=/{br = substr($0, 8)} END{if (app) print app, br}' "${f}")
done
exit "${fail}"
