#!/usr/bin/bash
# Checks ci/promote-latest.sh against a throwaway registry (podman, registry:2): a first
# publication, a newer run, a re-run of an older run (same and rebuilt digest), the same run
# again, a latest that predates the label, a candidate without it, and a failing registry read.
set -euo pipefail

cd "$(dirname "$0")/.."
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
# Pushes a one-file image with run-number label $1 (none if empty) by digest; prints the digest.
push() {
    local dir="${work}/img-$1-${RANDOM}" digest
    mkdir -p "${dir}"
    echo "${RANDOM}" > "${dir}/f"
    printf 'FROM scratch\nCOPY f /f\n%s\n' "${1:+LABEL io.github.stixes.jm-linux.run-number=$1}" > "${dir}/Containerfile"
    podman build -q -t "${name}:${1:-none}-${RANDOM}" --iidfile "${dir}/iid" "${dir}" > /dev/null
    podman push -q "$(< "${dir}/iid")" "oci:${dir}/oci:x"
    digest="sha256:$(skopeo inspect --raw "oci:${dir}/oci:x" | sha256sum | cut -d' ' -f1)"
    skopeo copy -q --preserve-digests "oci:${dir}/oci:x" "docker://${image}@${digest}"
    echo "${digest}"
}
latest() { skopeo inspect --no-tags --format '{{.Digest}}' "docker://${image}:${tag}"; }
expect_latest() { [[ "$(latest)" == "$1" ]] || fail "$2: latest is $(latest)"; echo "ok   $2"; }

run5="$(push 5)"
run6="$(push 6)"
run5_rebuilt="$(push 5)"
unlabeled="$(push "")"
run7="$(push 7)"

"${promote}" "${image}" "${tag}" "${run5}" > /dev/null
expect_latest "${run5}" "first publication"
GITHUB_OUTPUT="${work}/out-moved" "${promote}" "${image}" "${tag}" "${run6}" > /dev/null
expect_latest "${run6}" "a newer run moves latest"
GITHUB_OUTPUT="${work}/out-kept" "${promote}" "${image}" "${tag}" "${run5}" > /dev/null
expect_latest "${run6}" "a re-run of an older run's digest does not"
[[ "$(< "${work}/out-moved")" == promoted=true && "$(< "${work}/out-kept")" == promoted=false ]] ||
    fail "promoted output: moved '$(< "${work}/out-moved")', kept '$(< "${work}/out-kept")'"
echo "ok   reports promoted=true/false to the workflow"
"${promote}" "${image}" "${tag}" "${run5_rebuilt}" > /dev/null
expect_latest "${run6}" "an older run rebuilt later does not"
"${promote}" "${image}" "${tag}" "${run6}" > /dev/null
expect_latest "${run6}" "the same run again does not"

skopeo copy -q --preserve-digests "docker://${image}@${unlabeled}" "docker://${image}:${tag}"
"${promote}" "${image}" "${tag}" "${run7}" > /dev/null
expect_latest "${run7}" "a latest without the label is replaced"

if "${promote}" "${image}" "${tag}" "${unlabeled}" > /dev/null 2>&1; then fail "promoted an image without the label"; fi
expect_latest "${run7}" "a candidate without the label is refused"

# Only canonical run numbers are compared: 010 would be octal 8, 08 an arithmetic error.
for bad in 0 010 08 9223372036854775808; do
    candidate="$(push "${bad}")"
    if "${promote}" "${image}" "${tag}" "${candidate}" > /dev/null 2>&1; then fail "promoted run number ${bad}"; fi
done
expect_latest "${run7}" "non-canonical candidate run numbers are refused"
skopeo copy -q --preserve-digests "docker://${image}@$(push 010)" "docker://${image}:${tag}"
run9="$(push 9)"
if "${promote}" "${image}" "${tag}" "${run9}" > /dev/null 2>&1; then fail "replaced a latest labeled 010"; fi
[[ "$(latest)" != "${run9}" ]] || fail "replaced a latest labeled 010"
echo "ok   a latest with a non-canonical run number is not replaced"
skopeo copy -q --preserve-digests "docker://${image}@${run7}" "docker://${image}:${tag}"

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
if PATH="${work}/failing:${PATH}" "${promote}" "${image}" "${tag}" "${run8}" > /dev/null 2>&1; then
    fail "promoted although the registry did not answer for ${tag}"
fi
expect_latest "${run7}" "a failing registry read stops the promotion"
