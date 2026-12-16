#!/usr/bin/bash
# Checks dinokeeper's bootstrap in IMAGE: its recipes in ujust, its install service enabled and
# runnable, and the install itself, as the boot service runs it, in throwaway containers:
#   - installs the signed extension, is a no-op when current, and remove leaves the opt-out marker;
#   - refuses the image when the trust key is not dinokeeper's.
# systemd-sysext is stubbed (no systemd in a container); the agent's behaviour is tested in the
# dinokeeper repo. Needs network access to ghcr.io/stixes/dinokeeper.
set -euo pipefail

image="${1:?usage: tests/dinokeeper.sh IMAGE}"

# Shared by the container scripts: a systemd-sysext stub that only logs. It expands in the container.
# shellcheck disable=SC2016
stub='stub="$(mktemp -d)"
printf "#!/bin/sh\necho \"(stub) systemd-sysext \$*\"\n" > "${stub}/systemd-sysext"
chmod +x "${stub}/systemd-sysext"
export PATH="${stub}:${PATH}"
fail() { echo "FAIL: $*" >&2; exit 1; }'

echo "--- bootstrap"
podman run --rm "${image}" bash -euo pipefail -c "${stub}"'
    recipes="$(just --justfile /usr/share/ublue-os/just/00-entry.just --summary | tr " " "\n")"
    for recipe in install-dinokeeper update-dinokeeper remove-dinokeeper; do
        grep -qx "${recipe}" <<< "${recipes}" || fail "ujust lacks ${recipe}"
    done
    unit=/usr/lib/systemd/system/dinokeeper-install.service
    systemctl is-enabled -q dinokeeper-install.service || fail "dinokeeper-install.service not enabled"
    exec="$(sed -n "s/^ExecStart=\([^ ]*\).*/\1/p" "${unit}")"
    [[ -x "${exec}" ]] || fail "ExecStart ${exec:-?} is not an executable in the image"
    grep -qx "ConditionPathExists=!/etc/dinokeeper/disabled" "${unit}" || fail "${unit} ignores the opt-out marker"
    for f in policy.json dinokeeper.pub registries.d/dinokeeper.yaml; do
        [[ -s "/usr/share/dinokeeper/trust/${f}" ]] || fail "trust file ${f} missing"
    done
    for tool in skopeo jq tar; do
        command -v "${tool}" > /dev/null || fail "${tool}, which the installer needs, is missing"
    done
    echo "ok   recipes, service, trust files, tools"'

echo "--- install, update check, remove"
podman run --rm "${image}" bash -euo pipefail -c "${stub}"'
    sysext=/usr/libexec/dinokeeper/sysext
    ext=/var/lib/extensions/dinokeeper
    "${sysext}" install
    [[ -x "${ext}/usr/bin/dinokeeper" ]] || fail "no dinokeeper binary in ${ext}"
    grep -q "^IMAGE_VERSION=sha256:" "${ext}/usr/lib/extension-release.d/extension-release.dinokeeper" ||
        fail "extension-release lacks the image digest"
    "${sysext}" install | grep -q "up to date" || fail "a second install did not see itself up to date"
    "${sysext}" remove
    [[ ! -e "${ext}" ]] || fail "remove left ${ext}"
    [[ -e /etc/dinokeeper/disabled ]] || fail "remove left no /etc/dinokeeper/disabled marker"
    echo "ok   install, update check, remove"'

echo "--- signature enforcement"
podman run --rm "${image}" bash -euo pipefail -c "${stub}"'
    # The same trust files with another key (jm-linux'"'"'s) in place of dinokeeper.pub.
    trust="$(mktemp -d)"
    cp -r /usr/share/dinokeeper/trust/. "${trust}/"
    cp /usr/lib/pki/containers/jm-linux.pub "${trust}/dinokeeper.pub"
    if DINOKEEPER_TRUST="${trust}" /usr/libexec/dinokeeper/sysext install; then
        fail "installed an image its trust key did not sign"
    fi
    [[ ! -e /var/lib/extensions/dinokeeper ]] || fail "a refused install left an extension behind"
    echo "ok   refuses an image not signed by the trusted key"'
