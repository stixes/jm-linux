# Local build, test and deploy. CI publishes the signed ghcr.io/stixes/jm-linux:latest.

image := "localhost/jm-linux:latest"
published := "ghcr.io/stixes/jm-linux:latest"
trimmed := "ghcr.io/stixes/jm-linux"
base := "ghcr.io/ublue-os/bluefin-dx:stable"

# VM tooling, pinned by digest: bootc-image-builder runs privileged as root. Bump deliberately.
image_builder := "quay.io/centos-bootc/bootc-image-builder:latest@sha256:02251daf6d6f8432bed6c46b4bce14ffefc3880bbdd3265cc8f17134a450ad3f"
qemu := "docker.io/qemux/qemu:latest@sha256:e7f6fda52503a546fd649670ba46e4bc23dc6dcef275bc3fac48877fbbc430df"

default:
    @just --list

# Build the image into user podman storage
build:
    podman build --pull=newer -t {{ image }} .

# Boot this machine into the local build (active after reboot)
deploy-local: build
    podman save {{ image }} | sudo podman load
    sudo bootc switch --transport containers-storage {{ image }}

# Track the signed CI image (active after reboot)
deploy-published: trust-published
    sudo bootc switch --enforce-container-sigpolicy {{ published }}

# Make this host require jm-linux's signature on the CI image (once, before switching from Bluefin)
trust-published:
    #!/usr/bin/bash
    # bootc checks a switch against the running host's policy, and a Bluefin host's policy does not
    # know jm-linux's key yet. Converges the host to: the policy entry below for the repository,
    # with a key identical to files/'s, and the signature lookup from registries.d. Every other
    # policy entry stays; a more specific entry for a tag or digest, which would override the
    # repository's, stops it. Prints what it changed; changes nothing on a host already there.
    set -euo pipefail
    repo="{{ trimmed }}"
    policy=/etc/containers/policy.json
    src_key=files/usr/lib/pki/containers/jm-linux.pub
    src_lookup=files/etc/containers/registries.d/jm-linux.yaml
    lookup=/etc/containers/registries.d/jm-linux.yaml
    # The image's own key (jm-linux hosts) when it is this one; else a copy in /etc (Bluefin hosts).
    image_key=/usr/lib/pki/containers/jm-linux.pub
    key=/etc/pki/containers/jm-linux.pub
    if cmp -s "${image_key}" "${src_key}"; then key="${image_key}"; fi

    # Exactly one policy object with a non-empty default (jq alone would accept an empty file or
    # several documents); anything else is refused before any change.
    if ! jq -se 'length == 1 and (.[0] | type == "object" and (.default | type == "array" and length > 0)
        and all(.default[]; type == "object" and (.type | type == "string")))' "${policy}" > /dev/null 2>&1; then
        printf '%s is empty or not a containers policy. Restore it (on bootc: sudo cp /usr/etc/containers/policy.json %s), then run this again.\n' \
            "${policy}" "${policy}" >&2
        exit 1
    fi
    overrides="$(jq -r --arg repo "${repo}" \
        '.transports.docker // {} | keys[] | select(startswith($repo + ":") or startswith($repo + "@"))' "${policy}")"
    if [[ -n "${overrides}" ]]; then
        printf '%s has entries that override the one for %s:\n%s\nRemove them, then run this again.\n' \
            "${policy}" "${repo}" "${overrides}" >&2
        exit 1
    fi

    changed=0
    if [[ "${key}" != "${image_key}" ]] && ! cmp -s "${key}" "${src_key}"; then
        sudo install -D -m 0644 "${src_key}" "${key}"
        echo "installed ${key}"
        changed=1
    fi
    if ! cmp -s "${lookup}" "${src_lookup}"; then
        sudo install -D -m 0644 "${src_lookup}" "${lookup}"
        echo "installed ${lookup}"
        changed=1
    fi
    want="$(jq -nc --arg key "${key}" \
        '[{"type": "sigstoreSigned", "keyPath": $key, "signedIdentity": {"type": "matchRepository"}}]')"
    if ! jq -e --arg repo "${repo}" --argjson want "${want}" '.transports.docker[$repo] == $want' "${policy}" > /dev/null; then
        tmp="$(mktemp)"
        trap 'rm -f "${tmp}"' EXIT
        jq --arg repo "${repo}" --argjson want "${want}" '.transports.docker[$repo] = $want' "${policy}" > "${tmp}"
        jq -e --arg repo "${repo}" --argjson want "${want}" '.transports.docker[$repo] == $want' "${tmp}" > /dev/null
        sudo install -m 0644 "${tmp}" "${policy}"
        echo "set the ${repo} entry in ${policy} (key ${key})"
        changed=1
    fi
    if [[ "${changed}" == 0 ]]; then
        echo "${policy} already requires jm-linux's signature on ${repo}"
    fi

# Build a qcow2 disk of the local build into vm/output/ (bootc-image-builder)
vm-disk: build
    podman save {{ image }} | sudo podman load
    mkdir -p vm/output
    sudo podman run --rm --privileged \
        --security-opt label=type:unconfined_t \
        -v ./vm/disk.toml:/config.toml:ro \
        -v ./vm/output:/output \
        -v /var/lib/containers/storage:/var/lib/containers/storage \
        {{ image_builder }} \
        --type qcow2 --rootfs btrfs {{ image }}
    sudo chown -R "$(id -u):$(id -g)" vm/output

# Boot vm/output's qcow2; console at http://localhost:8006
vm-run:
    # Rootless: keep-groups keeps /dev/kvm access through the kvm group; :Z labels the disk for SELinux.
    podman run --rm --device /dev/kvm --device /dev/net/tun --cap-add NET_ADMIN --group-add keep-groups \
        -p 127.0.0.1:8006:8006 \
        -e CPU_CORES=4 -e RAM_SIZE=8G -e DISK_SIZE=64G -e TPM=Y \
        -v ./vm/output/qcow2/disk.qcow2:/boot.qcow2:Z \
        {{ qemu }}

# Verify the published image: cosign key signature, then GitHub provenance and SBOM attestations
verify:
    #!/usr/bin/bash
    # Resolves latest once, so all three checks cover the same digest.
    set -euo pipefail
    ref="{{ trimmed }}@$(skopeo inspect --no-tags --no-creds --format '{{{{.Digest}}' docker://{{ published }})"
    echo "Verifying ${ref}"
    cosign verify --insecure-ignore-tlog --new-bundle-format=false --key files/usr/lib/pki/containers/jm-linux.pub "${ref}" > /dev/null
    gh attestation verify "oci://${ref}" -R stixes/jm-linux
    gh attestation verify "oci://${ref}" -R stixes/jm-linux --predicate-type https://cyclonedx.org/bom

# shellcheck the build steps, validators, tests and the image's own scripts
lint:
    shellcheck build/*.sh brew/validate.sh flatpak/validate.sh tests/*.sh ci/*.sh files/usr/libexec/jm-linux/*

# Check dinokeeper's bootstrap in the local build (recipes, service, install, signature refusal)
test-dinokeeper:
    tests/dinokeeper.sh {{ image }}

# Check `just trust-published` against host states in the local build (fresh, stale, overridden)
test-trust:
    tests/trust-published.sh {{ image }}

# Check that CI moves latest only forward (ci/promote-latest.sh, against a throwaway registry)
test-promote:
    tests/promote-latest.sh

# Check the Brewfiles' syntax and that every formula and cask exists
validate-brewfiles:
    brew/validate.sh

# Check the Flatpak preinstall files against GKeyFile syntax and Flathub
validate-flatpaks:
    flatpak/validate.sh

# Check formatting of the Justfile and ujust recipes
fmt-check:
    just --unstable --fmt --check
    just --unstable --fmt --check --justfile ujust/jm-linux.just

# Remove local builds (user and root storage), the pulled base, earlier jm-linux builds and vm/output
clean:
    # Without --force: an image a container still uses is kept (podman reports it), never the container.
    -podman rmi {{ image }} {{ base }}
    podman image prune --force --filter label=org.opencontainers.image.title=jm-linux
    -sudo podman rmi {{ image }}
    rm -rf vm/output
