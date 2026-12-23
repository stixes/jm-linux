#!/usr/bin/bash
# Checks `just trust-published` in IMAGE against the host states it has to handle, each in a
# throwaway container without network, with just the files it needs mounted read-only:
#   jm-linux as built (no change), Bluefin without jm-linux's key (adds key, lookup and entry),
#   a second run (no change), a stale key in /etc, a missing signature lookup, and a tag entry
#   that overrides the repository's, an empty, invalid or duplicate-key policy, a default bootc
#   refuses, or another registries.d file for the repository (all refused, nothing changed).
# The scenarios are scripts for the container; they expand there, not here.
# shellcheck disable=SC2016
set -euo pipefail

image="${1:?usage: tests/trust-published.sh IMAGE}"
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"

# Only the files the recipe and the scenarios read go into the containers, never the checkout
# (which may hold a local cosign.key); :Z labels the copy for SELinux hosts.
fixture="$(mktemp -d)"
trap 'rm -rf "${fixture}"' EXIT
for f in Justfile files/usr/lib/pki/containers/jm-linux.pub files/etc/containers/registries.d/jm-linux.yaml \
    ci/base-trust/ublue-os.pub; do
    install -D -m 0644 "${repo_dir}/${f}" "${fixture}/${f}"
done

run() {
    echo "--- $1"
    podman run --rm --network none -v "${fixture}:/src:ro,Z" -w /src "${image}" bash -euo pipefail -c '
        fail() { echo "FAIL: $*" >&2; exit 1; }
        trust() { just --justfile /src/Justfile --working-directory /src trust-published; }
        policy=/etc/containers/policy.json
        entry() { jq -c ".transports.docker[\"ghcr.io/stixes/jm-linux\"]" "${policy}"; }
        want() { printf "[{\"type\":\"sigstoreSigned\",\"keyPath\":\"%s\",\"signedIdentity\":{\"type\":\"matchRepository\"}}]" "$1"; }
        '"$2"
}

run "jm-linux as built: nothing to change" '
    out="$(trust)"
    grep -q "already requires" <<< "${out}" || fail "changed a jm-linux host: ${out}"
    [[ "$(entry)" == "$(want /usr/lib/pki/containers/jm-linux.pub)" ]] || fail "entry is $(entry)"
    echo "ok"'

run "Bluefin host: key, lookup and entry added; others kept; second run changes nothing" '
    # A Bluefin host: no jm-linux key in /usr, no lookup, no entry.
    rm /usr/lib/pki/containers/jm-linux.pub /etc/containers/registries.d/jm-linux.yaml
    jq "del(.transports.docker[\"ghcr.io/stixes/jm-linux\"])" "${policy}" > /tmp/p && cp /tmp/p "${policy}"
    others="$(jq -S "del(.transports.docker[\"ghcr.io/stixes/jm-linux\"])" "${policy}")"
    trust
    [[ "$(entry)" == "$(want /etc/pki/containers/jm-linux.pub)" ]] || fail "entry is $(entry)"
    cmp -s /etc/pki/containers/jm-linux.pub files/usr/lib/pki/containers/jm-linux.pub || fail "key not installed"
    cmp -s /etc/containers/registries.d/jm-linux.yaml files/etc/containers/registries.d/jm-linux.yaml || fail "lookup not installed"
    [[ "$(jq -S "del(.transports.docker[\"ghcr.io/stixes/jm-linux\"])" "${policy}")" == "${others}" ]] || fail "other entries changed"
    grep -q "already requires" <<< "$(trust)" || fail "second run changed something"
    echo "ok"'

run "stale key in /etc: replaced" '
    rm /usr/lib/pki/containers/jm-linux.pub
    install -D -m 0644 /src/ci/base-trust/ublue-os.pub /etc/pki/containers/jm-linux.pub
    jq ".transports.docker[\"ghcr.io/stixes/jm-linux\"] = $(want /etc/pki/containers/jm-linux.pub)" "${policy}" > /tmp/p && cp /tmp/p "${policy}"
    trust
    cmp -s /etc/pki/containers/jm-linux.pub files/usr/lib/pki/containers/jm-linux.pub || fail "stale key kept"
    echo "ok"'

run "missing signature lookup: reinstalled" '
    rm /etc/containers/registries.d/jm-linux.yaml
    trust
    cmp -s /etc/containers/registries.d/jm-linux.yaml files/etc/containers/registries.d/jm-linux.yaml || fail "lookup missing"
    echo "ok"'

run "tag entry overriding the repository: refused" '
    jq ".transports.docker[\"ghcr.io/stixes/jm-linux:latest\"] = [{\"type\": \"insecureAcceptAnything\"}]" "${policy}" > /tmp/p && cp /tmp/p "${policy}"
    if out="$(trust 2>&1)"; then fail "accepted an overriding tag entry"; fi
    grep -q "ghcr.io/stixes/jm-linux:latest" <<< "${out}" || fail "refusal does not name the entry: ${out}"
    echo "ok"'

run "empty or invalid policy: refused, left as it was" '
    valid_policy="$(cat "${policy}")"
    for bad in "" "{\"default\": []}" "${valid_policy}${valid_policy}" "[]"; do
        printf "%s" "${bad}" > "${policy}"
        if out="$(trust 2>&1)"; then fail "accepted the policy: ${bad:0:60}"; fi
        grep -q "empty or not a containers policy" <<< "${out}" || fail "refusal does not say why: ${out}"
        [[ "$(cat "${policy}")" == "${bad}" ]] || fail "changed the refused policy: ${bad:0:60}"
    done
    echo "ok"'

run "duplicate keys in the policy: refused, left as it was" '
    # Two "docker" objects: a JSON parser that keeps the last would drop the first one'"'"'s restriction.
    printf "%s" "{\"default\": [{\"type\": \"reject\"}], \"transports\": {\"docker\": {\"ghcr.io/example\": [{\"type\": \"reject\"}]}, \"docker\": {}}}" > "${policy}"
    before="$(cat "${policy}")"
    if out="$(trust 2>&1)"; then fail "accepted duplicate keys"; fi
    grep -q "duplicate keys" <<< "${out}" || fail "refusal does not say why: ${out}"
    [[ "$(cat "${policy}")" == "${before}" ]] || fail "changed the refused policy"
    echo "ok"'

run "default accepting anything: refused (bootc would refuse the switch)" '
    jq ".default = [{\"type\": \"insecureAcceptAnything\"}]" "${policy}" > /tmp/p && cp /tmp/p "${policy}"
    before="$(cat "${policy}")"
    if out="$(trust 2>&1)"; then fail "accepted an insecureAcceptAnything default"; fi
    grep -q "accepts any image by default" <<< "${out}" || fail "refusal does not say why: ${out}"
    [[ "$(cat "${policy}")" == "${before}" ]] || fail "changed the refused policy"
    echo "ok"'

run "another registries.d file for the repository or a tag of it: refused (.yaml, hidden too)" '
    d=/etc/containers/registries.d
    for file in other.yaml .old.yaml; do
        for scope in ghcr.io/stixes/jm-linux ghcr.io/stixes/jm-linux:latest; do
            printf "docker:\n  %s:\n    use-sigstore-attachments: true\n" "${scope}" > "${d}/${file}"
            if out="$(trust 2>&1)"; then fail "accepted a second lookup for ${scope} in ${file}"; fi
            grep -q "${file} also configures ${scope}" <<< "${out}" || fail "refusal does not name the file: ${out}"
        done
        rm "${d}/${file}"
    done
    # containers/image reads only .yaml, so a .yml file is no conflict.
    printf "docker:\n  ghcr.io/stixes/jm-linux:\n    use-sigstore-attachments: true\n" > "${d}/other.yml"
    grep -q "already requires" <<< "$(trust)" || fail "a .yml file was taken for a conflict"
    echo "ok"'
