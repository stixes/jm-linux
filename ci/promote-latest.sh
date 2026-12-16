#!/usr/bin/bash
# Moves TAG of IMAGE to DIGEST, only forward: DIGEST's run-number label (github.run_number of the
# workflow run that built it, which a re-run keeps) must be greater than that of the image TAG
# names now. A re-run of an older run, whether it reuses its digest or rebuilds its commit, does
# not move TAG back. Fails closed: TAG may be missing only when the registry says so, and an
# image without the label is only replaced if TAG's image has no such label at all (it predates
# it); a label that is present must be a canonical run number on both sides.
# Outcomes, also written to $GITHUB_OUTPUT as published=true|false (true: TAG names DIGEST now):
#   moved            TAG pointed at an older run, or nothing           published=true
#   already there    TAG already names DIGEST (a retry after a move)   published=true
#   declined         TAG names a newer run, or the same run's other    published=false
#                    digest (a re-run that rebuilt)
# A deliberate rollback is a manual `skopeo copy`. Renaming the workflow file restarts
# github.run_number; promote the first build after that by hand.
#   ci/promote-latest.sh IMAGE TAG DIGEST
set -euo pipefail
shopt -s inherit_errexit

image="${1:?usage: ci/promote-latest.sh IMAGE TAG DIGEST}"
tag="${2:?usage: ci/promote-latest.sh IMAGE TAG DIGEST}"
digest="${3:?usage: ci/promote-latest.sh IMAGE TAG DIGEST}"
label=io.github.stixes.jm-linux.run-number

err="$(mktemp)"
trap 'rm -f "${err}"' EXIT
# A run number as GitHub writes it: a positive decimal without leading zeros, short enough for
# bash arithmetic. Anything else is refused, never compared.
valid() { [[ "$1" =~ ^[1-9][0-9]{0,17}$ ]]; }
outcome() { echo "published=$1" >> "${GITHUB_OUTPUT:-/dev/null}"; }
# Prints skopeo's JSON for docker://$1; fails with skopeo's error in ${err}.
inspect() { skopeo inspect --no-tags "docker://$1" 2> "${err}"; }
# Prints the label from JSON on stdin; fails if the image has no such label (key absent).
run_number() { jq -er --arg l "${label}" '(.Labels // {}) | if has($l) then .[$l] else error("absent") end'; }

candidate="$(inspect "${image}@${digest}")" || { cat "${err}" >&2; exit 1; }
new="$(run_number <<< "${candidate}" 2> /dev/null)" || new="(no label)"
if ! valid "${new}"; then
    echo "${image}@${digest} has no valid ${label} label (got '${new}')" >&2
    exit 1
fi

if current_json="$(inspect "${image}:${tag}")"; then
    current_digest="$(jq -er .Digest <<< "${current_json}")"
    if [[ "${current_digest}" == "${digest}" ]]; then
        echo "${image}:${tag} already names ${digest} (run ${new})"
        outcome true
        exit 0
    fi
    if ! current="$(run_number <<< "${current_json}" 2> /dev/null)"; then
        echo "${image}:${tag} predates the ${label} label; moving it to run ${new}"
    elif ! valid "${current}"; then
        echo "${image}:${tag} has an invalid ${label} label: '${current}'" >&2
        exit 1
    elif ((10#${new} <= 10#${current})); then
        echo "::warning::Not moving ${tag}: it names run ${current}, this is run ${new}"
        outcome false
        exit 0
    fi
elif grep -q 'manifest unknown' "${err}"; then
    echo "${image}:${tag} does not exist yet; publishing run ${new}"
else
    echo "Cannot read ${image}:${tag}; not moving it:" >&2
    cat "${err}" >&2
    exit 1
fi

skopeo copy --preserve-digests "docker://${image}@${digest}" "docker://${image}:${tag}"
now="$(skopeo inspect --no-tags --format '{{.Digest}}' "docker://${image}:${tag}")"
if [[ "${now}" != "${digest}" ]]; then
    echo "${image}:${tag} is ${now}, expected ${digest}" >&2
    exit 1
fi
echo "${image}:${tag} -> ${digest} (run ${new})"
outcome true
