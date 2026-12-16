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
    # know jm-linux's key yet. A no-op on hosts that already require it, such as jm-linux itself.
    set -euo pipefail
    policy=/etc/containers/policy.json
    repo="{{ trimmed }}"
    if jq -e --arg repo "${repo}" '.transports.docker[$repo][0] | .type == "sigstoreSigned" and (.keyPath | test("/jm-linux.pub$"))' "${policy}" > /dev/null 2>&1; then
        echo "${policy} already requires jm-linux's signature on ${repo}"
        exit 0
    fi
    # Kept under /etc: a Bluefin host has no jm-linux key in /usr. bootc keeps both files across
    # the switch, since they differ from the image defaults.
    sudo install -D -m 0644 files/usr/lib/pki/containers/jm-linux.pub /etc/pki/containers/jm-linux.pub
    sudo install -D -m 0644 files/etc/containers/registries.d/jm-linux.yaml /etc/containers/registries.d/jm-linux.yaml
    tmp="$(mktemp)"
    trap 'rm -f "${tmp}"' EXIT
    # Adds the one entry; every other entry of the host's policy stays as it is.
    jq --arg repo "${repo}" '.transports.docker[$repo] = [{
        "type": "sigstoreSigned",
        "keyPath": "/etc/pki/containers/jm-linux.pub",
        "signedIdentity": {"type": "matchRepository"}
    }]' "${policy}" > "${tmp}"
    sudo install -m 0644 "${tmp}" "${policy}"
    echo "${policy} now requires jm-linux's signature on ${repo}"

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
    podman run --rm --device /dev/kvm --device /dev/net/tun --cap-add NET_ADMIN \
        -p 127.0.0.1:8006:8006 \
        -e CPU_CORES=4 -e RAM_SIZE=8G -e DISK_SIZE=64G -e TPM=Y \
        -v ./vm/output/qcow2/disk.qcow2:/boot.qcow2 \
        {{ qemu }}

# Verify the published image: cosign key signature, then GitHub provenance and SBOM attestations
verify:
    #!/usr/bin/bash
    # Resolves latest once, so all three checks cover the same digest.
    set -euo pipefail
    ref="{{ trimmed }}@$(skopeo inspect --no-creds --format '{{{{.Digest}}' docker://{{ published }})"
    echo "Verifying ${ref}"
    cosign verify --insecure-ignore-tlog --new-bundle-format=false --key files/usr/lib/pki/containers/jm-linux.pub "${ref}" > /dev/null
    gh attestation verify "oci://${ref}" -R stixes/jm-linux
    gh attestation verify "oci://${ref}" -R stixes/jm-linux --predicate-type https://cyclonedx.org/bom

# shellcheck the build steps, validators, tests and the image's own scripts
lint:
    shellcheck build/*.sh brew/validate.sh flatpak/validate.sh tests/*.sh files/usr/libexec/jm-linux/*

# Check dinokeeper's bootstrap in the local build (recipes, install service)
test-dinokeeper:
    tests/dinokeeper.sh {{ image }}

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
