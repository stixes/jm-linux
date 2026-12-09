# Local build, test and deploy. CI publishes the signed ghcr.io/stixes/jm-linux:latest.

image := "localhost/jm-linux:latest"
published := "ghcr.io/stixes/jm-linux:latest"
base := "ghcr.io/ublue-os/bluefin-dx:stable"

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
deploy-published:
    sudo bootc switch --enforce-container-sigpolicy {{ published }}

# Build a qcow2 disk of the local build into vm/output/ (bootc-image-builder)
vm-disk: build
    podman save {{ image }} | sudo podman load
    mkdir -p vm/output
    sudo podman run --rm --privileged --pull=newer \
        --security-opt label=type:unconfined_t \
        -v ./vm/disk.toml:/config.toml:ro \
        -v ./vm/output:/output \
        -v /var/lib/containers/storage:/var/lib/containers/storage \
        quay.io/centos-bootc/bootc-image-builder:latest \
        --type qcow2 --rootfs btrfs {{ image }}
    sudo chown -R "$(id -u):$(id -g)" vm/output

# Boot vm/output's qcow2; console at http://localhost:8006
vm-run:
    podman run --rm --privileged --device /dev/kvm \
        -p 127.0.0.1:8006:8006 \
        -e CPU_CORES=4 -e RAM_SIZE=8G -e DISK_SIZE=64G -e TPM=Y \
        -v ./vm/output/qcow2/disk.qcow2:/boot.qcow2 \
        docker.io/qemux/qemu

# Verify the published image: cosign key signature, then GitHub provenance and SBOM attestations
verify:
    cosign verify --insecure-ignore-tlog --new-bundle-format=false --key files/usr/lib/pki/containers/jm-linux.pub {{ published }} > /dev/null
    gh attestation verify oci://{{ published }} -R stixes/jm-linux
    gh attestation verify oci://{{ published }} -R stixes/jm-linux --predicate-type https://cyclonedx.org/bom

# shellcheck the build steps, validators and tests
lint:
    shellcheck build/*.sh brew/validate.sh flatpak/validate.sh tests/*.sh

# Check dinokeeper in the local build (no model); its behaviour evals run from the dinokeeper repo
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

# Remove local builds (user and root storage), the pulled base, dangling layers and vm/output
clean:
    -podman rmi --force {{ image }} {{ base }}
    podman image prune --force
    -sudo podman rmi --force {{ image }}
    rm -rf vm/output
