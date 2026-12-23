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

# Stops the Claude Desktop recipes unless they can tell the claude-desktop box and its home are
# theirs: distrobox set to podman (Bluefin's default) in its configuration, which the launchers it
# exports use too; any existing claude-desktop container a distrobox with that home; and a home
# without a container only if it carries the marker install-claude-desktop writes.
_claude-desktop-check:
    #!/usr/bin/bash
    set -euo pipefail
    box=claude-desktop
    home="${HOME}/.local/distrobox-home/${box}"
    # distrobox's configuration files, in its order; launchers run without this shell's environment.
    configured="$(
        container_manager=autodetect
        for f in /usr/share/distrobox/distrobox.conf /usr/share/defaults/distrobox/distrobox.conf \
            /usr/etc/distrobox/distrobox.conf /usr/local/share/distrobox/distrobox.conf \
            /etc/distrobox/distrobox.conf "${XDG_CONFIG_HOME:-${HOME}/.config}/distrobox/distrobox.conf" \
            "${HOME}/.distroboxrc"; do
            # shellcheck source=/dev/null
            if [[ -r "${f}" ]]; then . "${f}"; fi
        done
        echo "${container_manager}"
    )"
    for manager in "${configured}" "${DBX_CONTAINER_MANAGER:-podman}"; do
        # autodetect picks podman whenever it is installed.
        if [[ "${manager}" != podman && "${manager}" != autodetect ]] || ! command -v podman > /dev/null; then
            echo "distrobox uses ${manager}; the Claude Desktop recipes need it to use podman (Bluefin's default)." >&2
            exit 1
        fi
    done
    # podman container exists: 0 exists, 1 absent, anything else is podman failing.
    status=0
    podman container exists "${box}" || status=$?
    case "${status}" in
        0)
            labels="$(podman container inspect --format '{{{{index .Config.Labels "manager"}}' "${box}")"
            mounts="$(podman container inspect --format '{{{{range .Mounts}}{{{{.Source}}{{{{"\n"}}{{{{end}}' "${box}")"
            if [[ "${labels}" != distrobox ]] || ! grep -qxF "${home}" <<< "${mounts}"; then
                echo "The podman container ${box} is not a distrobox with ${home}; not touching it." >&2
                exit 1
            fi
            ;;
        1)
            if [[ -e "${home}" && ! -e "${home}/.jm-linux-claude-desktop" ]]; then
                echo "${home} exists without a ${box} podman container or install-claude-desktop's marker:" \
                    "it may belong to a box in another engine. Move or remove it yourself, then run this again." >&2
                exit 1
            fi
            ;;
        *) echo "podman cannot check for the ${box} container (exit ${status})" >&2; exit "${status}" ;;
    esac

# Install or upgrade Claude Desktop in an Ubuntu distrobox with its own home
[group('jm-linux')]
install-claude-desktop: _claude-desktop-check
    #!/usr/bin/bash
    set -euo pipefail
    box=claude-desktop
    home="${HOME}/.local/distrobox-home/${box}"
    # _claude-desktop-check passed: an existing container is this box, and an existing home without
    # one is marked. The marker says the home is this podman box's; it goes in before distrobox
    # create, which makes the home first, so a failed create leaves a home the retry accepts.
    mkdir -p "${home}"
    touch "${home}/.jm-linux-claude-desktop"
    if ! podman container exists "${box}"; then
        distrobox create --yes --no-entry \
            --name "${box}" --image quay.io/toolbx/ubuntu-toolbox:24.04 --home "${home}"
    fi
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
remove-claude-desktop: _claude-desktop-check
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
