#!/usr/bin/bash
# Checks dinokeeper's bootstrap in IMAGE: its recipes in ujust, its install service enabled and
# runnable, and the install itself, running the service's own ExecStart, in throwaway containers:
#   - installs the signed extension with release metadata this OS accepts, is a no-op when
#     current, and remove leaves the opt-out marker the service honours;
#   - with a copy of the trust files it installs, and with another key in that copy it refuses
#     the image on its signature (not on some other error).
# systemd-sysext is stubbed (no systemd in a container), so activation by systemd and reboots are
# not covered here; the agent's behaviour is tested in the dinokeeper repo. Needs network access
# to ghcr.io/stixes/dinokeeper.
set -euo pipefail

image="${1:?usage: tests/dinokeeper.sh IMAGE}"

# Shared by the container scripts: a systemd-sysext stub that only logs. It expands in the container.
# shellcheck disable=SC2016
stub='stub="$(mktemp -d)"
printf "#!/bin/sh\necho \"(stub) systemd-sysext \$*\"\n" > "${stub}/systemd-sysext"
chmod +x "${stub}/systemd-sysext"
export PATH="${stub}:${PATH}"
fail() { echo "FAIL: $*" >&2; exit 1; }
unit=/usr/lib/systemd/system/dinokeeper-install.service
# The command the service runs, word-split as systemd does for these plain words.
read -r -a install_cmd <<< "$(sed -n "s/^ExecStart=//p" "${unit}")"'

echo "--- bootstrap"
podman run --rm "${image}" bash -euo pipefail -c "${stub}"'
    recipes="$(just --justfile /usr/share/ublue-os/just/00-entry.just --summary | tr " " "\n")"
    for recipe in install-dinokeeper update-dinokeeper remove-dinokeeper; do
        grep -qx "${recipe}" <<< "${recipes}" || fail "ujust lacks ${recipe}"
    done
    systemctl is-enabled -q dinokeeper-install.service || fail "dinokeeper-install.service not enabled"
    [[ "${install_cmd[*]}" == "/usr/libexec/dinokeeper/sysext install" ]] ||
        fail "ExecStart is \"${install_cmd[*]}\"; review this test against the new bootstrap"
    [[ -x "${install_cmd[0]}" ]] || fail "ExecStart ${install_cmd[0]} is not an executable in the image"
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
    ext=/var/lib/extensions/dinokeeper
    "${install_cmd[@]}"
    [[ -x "${ext}/usr/bin/dinokeeper" ]] || fail "no dinokeeper binary in ${ext}"
    release="${ext}/usr/lib/extension-release.d/extension-release.dinokeeper"
    grep -q "^IMAGE_VERSION=sha256:" "${release}" || fail "extension-release lacks the image digest"
    # dinokeeper'"'"'s contract is a portable extension: ID=_any, which systemd-sysext merges on any OS
    # release without VERSION_ID or SYSEXT_LEVEL checks, for our architecture. Any other release
    # metadata fails here for review, since this test cannot tell whether systemd would merge it.
    id="$(. "${release}" && echo "${ID:-}")"
    arch="$(. "${release}" && echo "${ARCHITECTURE:-}")"
    # Unset means "system portable"; an explicit scope must include system to merge on a running host.
    read -r -a scope <<< "$(. "${release}" && echo "${SYSEXT_SCOPE-system portable}")"
    [[ " ${scope[*]} " == *" system "* ]] || fail "extension SYSEXT_SCOPE=${scope[*]} excludes the running system"
    [[ "${id}" == _any ]] || fail "extension ID=${id:-unset}; expected _any (review against systemd-sysext)"
    [[ "${arch}" == "$(uname -m | tr _ -)" ]] || fail "extension ARCHITECTURE=${arch:-unset} is not $(uname -m)"
    "${install_cmd[@]}" | grep -q "up to date" || fail "a second install did not see itself up to date"
    /usr/libexec/dinokeeper/sysext remove
    [[ ! -e "${ext}" ]] || fail "remove left ${ext}"
    [[ -e /etc/dinokeeper/disabled ]] || fail "remove left no /etc/dinokeeper/disabled marker"
    echo "ok   install, update check, remove"'

echo "--- signature enforcement"
podman run --rm "${image}" bash -euo pipefail -c "${stub}"'
    # The same copy of the trust files must install (so a refusal below is not about the copy) ...
    trust="$(mktemp -d)"
    cp -r /usr/share/dinokeeper/trust/. "${trust}/"
    DINOKEEPER_TRUST="${trust}" "${install_cmd[@]}" > /dev/null || fail "an unmodified copy of the trust files did not install"
    /usr/libexec/dinokeeper/sysext remove > /dev/null
    # ... and with another key (jm-linux'"'"'s) in place of dinokeeper.pub it must refuse on the signature.
    cp /usr/lib/pki/containers/jm-linux.pub "${trust}/dinokeeper.pub"
    if out="$(DINOKEEPER_TRUST="${trust}" "${install_cmd[@]}" 2>&1)"; then
        fail "installed an image its trust key did not sign"
    fi
    grep -q "Source image rejected: .*signature" <<< "${out}" || fail "failed, but not on the signature: ${out}"
    [[ ! -e /var/lib/extensions/dinokeeper ]] || fail "a refused install left an extension behind"
    echo "ok   installs with its trust files, refuses an image not signed by the trusted key"'
