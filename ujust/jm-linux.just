# vim: set ft=make :
# jm-linux recipes, imported by ujust as 60-custom.just.

import "/usr/share/dinokeeper/sysext.just"

brew_dir := "/usr/share/jm-linux/brew"

# Install or upgrade the everyday CLI tools (base Brewfile)
[group('jm-linux')]
setup-base-tools:
    brew bundle --file {{ brew_dir }}/base.Brewfile

# Install or upgrade the development tools (dev Brewfile)
[group('jm-linux')]
setup-dev-tools:
    brew bundle --file {{ brew_dir }}/dev.Brewfile

# Install or upgrade the terminal and editor fonts (fonts Brewfile)
[group('jm-linux')]
setup-fonts:
    brew bundle --file {{ brew_dir }}/fonts.Brewfile

# Install or upgrade Claude Desktop in an Ubuntu distrobox with its own home
[group('jm-linux')]
install-claude-desktop:
    #!/usr/bin/bash
    set -euo pipefail
    box=claude-desktop
    podman container exists "${box}" || distrobox create --yes --no-entry \
        --name "${box}" --image quay.io/toolbx/ubuntu-toolbox:24.04 \
        --home "${HOME}/.local/distrobox-home/${box}"
    distrobox enter "${box}" -- bash -euo pipefail -s <<'SETUP'
    # Anthropic's apt signing key, accepted only with this fingerprint.
    fingerprint=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
    keyring=/usr/share/keyrings/claude-desktop.asc
    source=/etc/apt/sources.list.d/claude-desktop.list
    key="$(mktemp)"
    # The Claude source this recipe wrote earlier sits out the first update, so a broken key or
    # source cannot block its own repair; on failure it is put back as it was.
    if [[ -e "${source}" ]]; then sudo mv "${source}" "${source}.disabled"; fi
    trap 'rm -f "${key}"; if [[ -e "${source}.disabled" ]]; then sudo mv "${source}.disabled" "${source}"; fi' EXIT
    # --error-on=any: a repository that fails to update stops the recipe instead of a stale index.
    sudo apt-get update -qq --error-on=any
    sudo apt-get install -y -qq curl gnupg
    curl -fsSL -o "${key}" https://downloads.claude.ai/claude-desktop/key.asc
    # Primary-key fingerprints only; subkeys follow their primary as further fpr lines.
    primaries="$(gpg --show-keys --with-colons "${key}" |
        awk -F: '$1 == "pub" { want = 1; next } want && $1 == "fpr" { print $10; want = 0 }')"
    if [[ "${primaries}" != "${fingerprint}" ]]; then
        echo "Unexpected key(s) in key.asc: ${primaries}" >&2
        exit 1
    fi
    sudo install -m 0644 "${key}" "${keyring}"
    echo "deb [signed-by=${keyring}] https://downloads.claude.ai/claude-desktop/apt/stable stable main" |
        sudo tee "${source}" > /dev/null
    sudo rm -f "${source}.disabled"
    sudo apt-get update -qq --error-on=any
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y claude-desktop
    distrobox-export --app claude-desktop --export-label none
    SETUP

# Remove Claude Desktop, its distrobox and its home (sign-in and app data)
[group('jm-linux')]
remove-claude-desktop:
    #!/usr/bin/bash
    set -euo pipefail
    box=claude-desktop
    gum confirm "Remove the ${box} distrobox and ~/.local/distrobox-home/${box}?" || exit 0
    if podman container exists "${box}"; then
        distrobox enter "${box}" -- distrobox-export --app claude-desktop --delete || true
        distrobox rm --force "${box}"
    fi
    rm -rf "${HOME}/.local/distrobox-home/${box}"
