# This image: jm-linux

- jm-linux is Bluefin DX (`ghcr.io/ublue-os/bluefin-dx:stable`) plus a few additions, published as
  the signed image `ghcr.io/stixes/jm-linux:latest`. The variant is DX.
- Additions over Bluefin: multi-user Nix (store on `/var/lib/nix`, mounted at `/nix`), Brave Origin,
  the wired NIC named `eth0`, Claude Desktop in a distrobox (`ujust install-claude-desktop`).
- Homebrew bundles: `ujust setup-base-tools`, `ujust setup-dev-tools`, `ujust setup-fonts`
  (Brewfiles in `/usr/share/jm-linux/brew/`).
- Image changes go to https://github.com/stixes/jm-linux; its `AGENTS.md` holds the rules:
  - host packages: a `dnf5 install` in a `build/NN-*.sh` step
  - files under `/usr` and `/etc` defaults: the `files/` overlay
  - ujust recipes: `ujust/jm-linux.just`; Brew bundles: `brew/*.Brewfile`; preinstalled Flatpaks:
    `flatpak/*.preinstall`
