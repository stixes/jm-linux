#!/usr/bin/bash
# Checks ci/promote-latest.sh against a throwaway registry (podman, registry:2): a first
# publication, a newer run, a retry after the move, re-runs of an older or the same run (reused
# or rebuilt digest), a latest that predates the label, candidates and latests with missing,
# empty or non-canonical labels, and a failing registry read. Each refusal must give its reason.
set -euo pipefail
shopt -s inherit_errexit   # a failing fixture step inside $(...) stops the test

cd "$(dirname "$0")/.."
for tool in podman skopeo jq curl; do
    command -v "${tool}" > /dev/null || { echo "tests/promote-latest.sh needs ${tool}" >&2; exit 1; }
done
promote="${PWD}/ci/promote-latest.sh"
registry_image=docker.io/library/registry:2@sha256:a3d8aaa63ed8681a604f1dea0aa03f100d5895b6a58ace528858a7b332415373
port=5055
image="localhost:${port}/jm-linux-test"
tag=latest

work="$(mktemp -d)"
name="jm-linux-promote-test-$$"
cleanup() {
    podman rm -f "${name}" > /dev/null 2>&1 || true
    # Only this run's own image tags.
    podman images --format '{{.Repository}}:{{.Tag}}' | grep "/${name}:" | xargs -r podman rmi > /dev/null 2>&1 || true
    rm -rf "${work}"
}
trap cleanup EXIT

# The throwaway registry speaks plain HTTP: every skopeo here, the script's included, runs
# through a wrapper that marks it insecure.
printf '[[registry]]\nlocation = "localhost:%s"\ninsecure = true\n' "${port}" > "${work}/registries.conf"
real_skopeo="$(command -v skopeo)"
mkdir -p "${work}/insecure" "${work}/failing"
printf '#!/usr/bin/bash\nexec %s --registries-conf %s "$@"\n' "${real_skopeo}" "${work}/registries.conf" > "${work}/insecure/skopeo"
chmod +x "${work}/insecure/skopeo"
export PATH="${work}/insecure:${PATH}"
podman run -d --rm --name "${name}" -p "127.0.0.1:${port}:5000" "${registry_image}" > /dev/null
for _ in $(seq 30); do
    curl -fs "http://localhost:${port}/v2/" > /dev/null && break
    sleep 1
done

fail() { echo "FAIL: $*" >&2; exit 1; }
# Writes stdin as a blob of OCI layout $1; prints "<digest> <size>".
put_blob() {
    local tmp="$1/blob.tmp" sum
    cat > "${tmp}"
    sum="$(sha256sum "${tmp}" | cut -d' ' -f1)"
    mv "${tmp}" "$1/blobs/sha256/${sum}"
    echo "sha256:${sum} $(stat -c %s "$1/blobs/sha256/${sum}")"
}
# Pushes a one-file image by digest and prints the digest. $1 is the run-number label's exact
# value (5, empty, "<no value>", "7" plus a newline), or - for no label. The label is written into
# the image config of the OCI layout directly, since podman escapes control characters in labels.
push() {
    local dir oci manifest config cfg man digest
    dir="$(mktemp -d "${work}/img.XXXXXX")"
    oci="${dir}/oci"
    echo "${RANDOM}" > "${dir}/f"
    printf 'FROM scratch\nCOPY f /f\n' > "${dir}/Containerfile"
    podman build -q -t "${name}:${dir##*.}" --iidfile "${dir}/iid" "${dir}" > /dev/null
    podman push -q "$(< "${dir}/iid")" "oci:${oci}:x"
    if [[ "$1" != - ]]; then
        manifest="${oci}/blobs/sha256/$(jq -r '.manifests[0].digest' "${oci}/index.json" | cut -d: -f2)"
        config="${oci}/blobs/sha256/$(jq -r '.config.digest' "${manifest}" | cut -d: -f2)"
        read -r -a cfg <<< "$(jq -cj --arg v "$1" \
            '.config.Labels = ((.config.Labels // {}) + {"io.github.stixes.jm-linux.run-number": $v})' \
            "${config}" | put_blob "${oci}")"
        read -r -a man <<< "$(jq -cj --arg d "${cfg[0]}" --argjson s "${cfg[1]}" \
            '.config.digest = $d | .config.size = $s' "${manifest}" | put_blob "${oci}")"
        jq --arg d "${man[0]}" --argjson s "${man[1]}" '.manifests[0].digest = $d | .manifests[0].size = $s' \
            "${oci}/index.json" > "${oci}/index.new"
        mv "${oci}/index.new" "${oci}/index.json"
    fi
    digest="sha256:$(skopeo inspect --raw "oci:${oci}:x" | sha256sum | cut -d' ' -f1)"
    skopeo copy -q --preserve-digests "oci:${oci}:x" "docker://${image}@${digest}"
    echo "${digest}"
}
latest() { skopeo inspect --no-tags --format '{{.Digest}}' "docker://${image}:${tag}"; }
set_latest() { skopeo copy -q --preserve-digests "docker://${image}@$1" "docker://${image}:${tag}"; }
promote() { GITHUB_OUTPUT="${work}/out" "${promote}" "${image}" "${tag}" "$1" > "${work}/log" 2>&1; }
# expect DIGEST published=true|false LATEST MESSAGE: promotion succeeds with that output and latest.
expect() {
    : > "${work}/out"
    promote "$1" || fail "$4: promotion failed: $(< "${work}/log")"
    [[ "$(< "${work}/out")" == "$2" ]] || fail "$4: output '$(< "${work}/out")', expected $2"
    [[ "$(latest)" == "$3" ]] || fail "$4: latest is $(latest)"
    echo "ok   $4"
}
# refuse DIGEST REASON MESSAGE: promotion fails for REASON (a grep pattern) and latest stays.
refuse() {
    local before
    before="$(latest)"
    if promote "$1"; then fail "$3: promoted"; fi
    grep -q "$2" "${work}/log" || fail "$3: failed for another reason: $(< "${work}/log")"
    [[ "$(latest)" == "${before}" ]] || fail "$3: latest moved"
    echo "ok   $3"
}

run5="$(push 5)"
run6="$(push 6)"
expect "${run5}" published=true "${run5}" "first publication"
expect "${run6}" published=true "${run6}" "a newer run moves latest"
expect "${run6}" published=true "${run6}" "a retry after the move counts as published"
expect "${run5}" published=false "${run6}" "a re-run of an older run's digest does not move it"
expect "$(push 5)" published=false "${run6}" "an older run rebuilt later does not"
expect "$(push 6)" published=false "${run6}" "the same run rebuilt does not"
grep -q 'Re-run failed jobs' "${work}/log" || fail "same-run rebuild: no recovery warning: $(< "${work}/log")"
echo "ok   ... and says how to recover the earlier attempt's scan"

set_latest "$(push -)"
run7="$(push 7)"
expect "${run7}" published=true "${run7}" "a latest without the label is replaced"

for bad in - '' '<no value>' 0 010 08 9223372036854775808 $'7\n' ' 7'; do
    refuse "$(push "${bad}")" "has no valid" "a candidate labeled '${bad//$'\n'/\\n}' is refused"
done
for bad in '' '<no value>' 010 $'7\n'; do
    set_latest "$(push "${bad}")"
    refuse "$(push 9)" "has an invalid" "a latest labeled '${bad//$'\n'/\\n}' is not replaced"
done
set_latest "${run7}"

# A registry that fails to answer for the tag (not 'manifest unknown') must stop the promotion.
cat > "${work}/failing/skopeo" << EOF
#!/usr/bin/bash
if [[ "\$1" == inspect && "\${*: -1}" == *:${tag} ]]; then
    echo 'reading manifest ${tag}: received unexpected HTTP status: 503 Service Unavailable' >&2
    exit 1
fi
exec ${work}/insecure/skopeo "\$@"
EOF
chmod +x "${work}/failing/skopeo"
run8="$(push 8)"
if PATH="${work}/failing:${PATH}" promote "${run8}"; then fail "promoted although the registry did not answer for ${tag}"; fi
grep -q "Cannot read" "${work}/log" || fail "failing read: failed for another reason: $(< "${work}/log")"
[[ "$(latest)" == "${run7}" ]] || fail "failing read: latest moved"
echo "ok   a failing registry read stops the promotion"
