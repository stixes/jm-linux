# jm-linux

A personal [bootc](https://bootc-dev.github.io/bootc/) image: [Bluefin DX](https://projectbluefin.io/) (`ghcr.io/ublue-os/bluefin-dx:stable`) with a few additions for [stixes](https://github.com/stixes)' daily driver.

## What it adds

- **JM-Linux branding** in `os-release`, which titles the boot menu entries.
- **Nix**: multi-user `nix` with the store on `/var/lib/nix`, bind-mounted at `/nix`.
- **Brave Origin**, from Brave's RPM repository.
- **Wired NIC as `eth0`**: a stable name for docks and onboard ports; wifi is untouched.
- **ujust recipes** (`ujust --list`, group `jm-linux`): `setup-base-tools`, `setup-dev-tools` and `setup-fonts` install the Homebrew bundles; `install-claude-desktop` / `remove-claude-desktop` manage Claude Desktop in an Ubuntu distrobox.
- **Flatpaks** preinstalled on first boot: Firefox, Slack.
- **[dinokeeper](https://github.com/stixes/dinokeeper)**, a sysadmin agent: `ujust invoke-dinokeeper [prompt]` opens opencode with an agent that administers the laptop the Bluefin way, least privilege first, with root only through `pkexec`. It installs itself at first boot as a signed system extension and updates with `ujust update-dinokeeper`, without an image rebuild; `ujust remove-dinokeeper` removes it for good. `/usr/share/dinokeeper/host.md` tells it about jm-linux; you customise it in `~/.local/share/dinokeeper/workspace` (memory, your own rules, providers).
- **Bluefin's upstream-switching tools removed**: `rebase-helper`, `toggle-devmode`, `changelogs` and `install-system-flatpaks` act on the upstream Bluefin image; `image-info.json` names jm-linux for the login message and fastfetch.

## Builds and updates

GitHub Actions builds the image on pushes to `main` and every Saturday, pushes it to `ghcr.io/stixes/jm-linux:latest` and signs it with cosign. Each build also gets GitHub attestations (SLSA build provenance and a CycloneDX SBOM) and a grype scan; the Security tab shows only findings jm-linux adds, while findings inherited from Bluefin are counted in the run summary. The image trusts only that signature for its own updates (`build/40-image-trust.sh`), so Bluefin's automatic updates or `sudo bootc upgrade` pick up new builds once the machine tracks it.

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/stixes/jm-linux:latest
```

## Local work

```bash
just build             # localhost/jm-linux:latest
just deploy-local      # boot this machine into the local build
just deploy-published  # back to the signed CI image
just verify            # check the published image's signature and attestations
just vm-disk vm-run    # qcow2 of the local build, booted in a browser VM
just lint fmt-check
just test-dinokeeper   # dinokeeper's bootstrap in the local build
just clean             # remove local builds, the pulled base and vm/output
```

## License

[Apache-2.0](LICENSE). The local VM recipes and layout follow Universal Blue's [image-template](https://github.com/ublue-os/image-template) (Apache-2.0).
