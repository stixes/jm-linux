#!/usr/bin/bash
# Checks flatpak/*.preinstall: each file loads with GLib's GKeyFile, as flatpak loads it (a file
# that fails to parse is dropped whole), holds at least one [Flatpak Preinstall <app>] group, and
# every app exists on Flathub at its Branch. Needs python3 with GObject introspection (python3-gi).
set -euo pipefail
cd "$(dirname "$0")"
FLATPAK_USER_DIR="$(mktemp -d)"
export FLATPAK_USER_DIR
trap 'rm -rf "${FLATPAK_USER_DIR}"' EXIT
flatpak remote-add --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo

# Prints "<app> <branch>" per preinstall group ("-" for a missing Branch=), or fails on a file
# GKeyFile rejects or one without preinstall groups.
apps() {
    # The distribution's interpreter, which has gi (python3-gi), whatever is first on PATH.
    /usr/bin/python3 -I - "$1" << 'PY'
import sys
import gi
gi.require_version("GLib", "2.0")
from gi.repository import GLib

path = sys.argv[1]
kf = GLib.KeyFile()
try:
    kf.load_from_file(path, GLib.KeyFileFlags.NONE)
except GLib.Error as e:
    sys.exit(f"FAIL {path}: GKeyFile rejects it: {e.message}")
prefix = "Flatpak Preinstall "
groups = [g for g in kf.get_groups()[0] if g.startswith(prefix)]
if not groups:
    sys.exit(f"FAIL {path}: no [{prefix}<app>] group")
for g in groups:
    try:
        branch = kf.get_string(g, "Branch")
    except GLib.Error:
        branch = "-"
    print(g[len(prefix):], branch or "-")
PY
}

fail=0
for f in *.preinstall; do
    if ! list="$(apps "${f}")"; then
        fail=1
        continue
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
    done <<< "${list}"
done
exit "${fail}"
