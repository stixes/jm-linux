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

# Stops unless distrobox uses podman (Bluefin's default), which the Claude Desktop recipes check,
# remove and clean up with; its exported launchers then reach the box the same way.
_distrobox-uses-podman:
    #!/usr/bin/bash
    set -euo pipefail
    # distrobox's own lookup: these config files in order, then DBX_CONTAINER_MANAGER; autodetect
    # takes podman whenever it is installed.
    manager="$(
        container_manager=autodetect
        for f in /usr/share/distrobox/distrobox.conf /usr/share/defaults/distrobox/distrobox.conf \
            /usr/etc/distrobox/distrobox.conf /usr/local/share/distrobox/distrobox.conf \
            /etc/distrobox/distrobox.conf "${XDG_CONFIG_HOME:-${HOME}/.config}/distrobox/distrobox.conf" \
            "${HOME}/.distroboxrc"; do
            # shellcheck source=/dev/null
            if [[ -r "${f}" ]]; then . "${f}"; fi
        done
        echo "${DBX_CONTAINER_MANAGER:-${container_manager}}"
    )"
    if [[ "${manager}" != podman && "${manager}" != autodetect ]] || ! command -v podman > /dev/null; then
        echo "distrobox uses ${manager}; the Claude Desktop recipes need it to use podman (Bluefin's default)." >&2
        exit 1
    fi

# Install or upgrade Claude Desktop in an Ubuntu distrobox with its own home
[group('jm-linux')]
install-claude-desktop: _distrobox-uses-podman
    #!/usr/bin/bash
    set -euo pipefail
    box=claude-desktop
    # podman container exists: 0 exists, 1 absent, anything else is podman failing (stop there).
    status=0
    podman container exists "${box}" || status=$?
    case "${status}" in
        0) ;;
        1) distrobox create --yes --no-entry \
            --name "${box}" --image quay.io/toolbx/ubuntu-toolbox:24.04 \
            --home "${HOME}/.local/distrobox-home/${box}" ;;
        *) echo "podman cannot check for the ${box} container (exit ${status})" >&2; exit "${status}" ;;
    esac
    distrobox enter "${box}" -- bash -euo pipefail -s <<'SETUP'
    # Anthropic's apt signing key, accepted only with this fingerprint.
    fingerprint=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
    keyring=/usr/share/keyrings/claude-desktop.asc
    source=/etc/apt/sources.list.d/claude-desktop.list
    # Both are files this recipe writes; a symlink there is someone else's setup, left alone.
    for f in "${source}" "${keyring}"; do
        if [[ -L "${f}" ]]; then
            echo "${f} is a symlink; this recipe manages it as a plain file. Remove the link to continue." >&2
            exit 1
        fi
    done
    # The source and key this recipe wrote earlier are saved, and the source sits out the first
    # update, so a broken one cannot block its own repair. Until the whole run succeeds, a
    # failure puts both back as they were (or removes them if there were none).
    key="$(mktemp)"
    backup="$(mktemp -d)"
    if [[ -e "${source}" ]]; then sudo cp -a "${source}" "${backup}/source"; fi
    if [[ -e "${keyring}" ]]; then sudo cp -a "${keyring}" "${backup}/keyring"; fi
    finish() {
        local status=$?
        rm -f "${key}"
        if ((status != 0)); then
            for f in source keyring; do
                if [[ -e "${backup}/${f}" ]]; then sudo cp -a "${backup}/${f}" "${!f}"; else sudo rm -f "${!f}"; fi
            done
            echo "Restored the previous Claude apt source and key" >&2
        fi
        sudo rm -rf "${backup}"
    }
    trap finish EXIT
    sudo rm -f "${source}"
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
    sudo apt-get update -qq --error-on=any
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y claude-desktop
    distrobox-export --app claude-desktop --export-label none
    SETUP

# Remove Claude Desktop, its distrobox and its home (sign-in and app data)
[group('jm-linux')]
remove-claude-desktop: _distrobox-uses-podman
    #!/usr/bin/bash
    set -euo pipefail
    box=claude-desktop
    gum confirm "Remove the ${box} distrobox and ~/.local/distrobox-home/${box}?" || exit 0
    # podman container exists: 0 exists, 1 absent, anything else is podman failing: then nothing is
    # removed, so the home is never deleted while its container may still be there.
    status=0
    podman container exists "${box}" || status=$?
    case "${status}" in
        # podman rm, not distrobox rm or distrobox-export --delete: their launcher cleanup also
        # matches launchers that are not this box's. This box's launchers go below.
        0) podman rm --force "${box}" > /dev/null ;;
        1) ;;
        *) echo "podman cannot check for the ${box} container (exit ${status}); nothing removed" >&2; exit "${status}" ;;
    esac
    # Launchers distrobox-export left for this box, in the host directory it writes them to (also
    # when the container was removed some other way): only <box>-*.desktop files whose Exec enters
    # this box, so other Claude launchers stay.
    for launcher in "${HOME}/.local/share/applications/${box}"-*.desktop; do
        if [[ -f "${launcher}" ]] && grep -qE "^Exec=.*distrobox-enter +(-n|--name) +${box}( |$)" "${launcher}"; then
            rm -f "${launcher}"
            echo "Removed ${launcher}"
        fi
    done
    rm -rf "${HOME}/.local/distrobox-home/${box}"
