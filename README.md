# jm-linux

A personal [bootc](https://bootc-dev.github.io/bootc/) image: [Bluefin DX](https://projectbluefin.io/) (`ghcr.io/ublue-os/bluefin-dx:stable`) with a few additions for [stixes](https://github.com/stixes)' daily driver.

## What it adds

- **JM-Linux branding** in `os-release`, which titles the boot menu entries.
- **Nix**: multi-user `nix` with the store on `/var/lib/nix`, bind-mounted at `/nix`.
- **Brave Origin**, from Brave's RPM repository.
- **Wired NIC as `eth0`**: one name for whichever wired NIC is present, onboard or a dock; wifi is untouched. With several wired NICs at once, which one gets `eth0` depends on probe order (`files/usr/lib/systemd/network/10-wired-eth0.link`).
- **ujust recipes** (`ujust --list`, group `jm-linux`): `setup-base-tools`, `setup-dev-tools` and `setup-fonts` install the Homebrew bundles; `install-claude-desktop` / `remove-claude-desktop` manage Claude Desktop in an Ubuntu distrobox.
- **Flatpaks** preinstalled on first boot: Firefox, Slack.
- **[dinokeeper](https://github.com/stixes/dinokeeper)**, a sysadmin agent: `ujust invoke-dinokeeper [prompt]` opens opencode with an agent that administers the laptop the Bluefin way, least privilege first, with root only through `pkexec`. It installs itself at first boot as a signed system extension and updates with `ujust update-dinokeeper`, without an image rebuild; `ujust remove-dinokeeper` removes it for good. `/usr/share/dinokeeper/host.md` tells it about jm-linux; you customise it in `~/.local/share/dinokeeper/workspace` (memory, your own rules, providers).
- **Bluefin's upstream-switching tools removed**: `rebase-helper`, `toggle-devmode`, `changelogs` and `install-system-flatpaks` act on the upstream Bluefin image; `image-info.json` names jm-linux for the login message and fastfetch.

## Builds and updates

GitHub Actions builds the image on pushes to `main` and every Saturday. It builds from one digest of `bluefin-dx:stable`, accepted only with Universal Blue's signature (`ci/base-trust`). The build job has no write access; a separate job pushes the image by digest, another signs it with cosign (it alone holds the signing key), and it gets GitHub attestations (SLSA build provenance and a CycloneDX SBOM). Only then does `ghcr.io/stixes/jm-linux:latest` move to it, and only forward: re-running an older workflow run never rolls it back (`ci/promote-latest.sh`). A grype scan follows; the Security tab shows only findings jm-linux adds, while the run summary also counts the findings in the Bluefin base image itself, which also says when a scan or its upload failed. The image trusts only that signature for its own updates (`build/40-image-trust.sh`), so Bluefin's automatic updates or `sudo bootc upgrade` pick up new builds once the machine tracks it.

### Switching a Bluefin machine to jm-linux

bootc checks the switch against the policy of the system that is running, and Bluefin's policy does not know jm-linux's key. From a checkout of this repo:

```bash
just deploy-published   # runs `just trust-published` first, then the switch below
```

`just trust-published` installs `jm-linux.pub` and the signature lookup under `/etc` and sets one `ghcr.io/stixes/jm-linux` entry in `/etc/containers/policy.json`, keeping every other entry. It replaces a stale key or lookup. It stops without changing anything when the host's policy is unusable (empty, malformed, duplicate keys, or a default that accepts any image, which bootc refuses), or when a tag- or digest-specific entry or another `registries.d` file would override or conflict with jm-linux's. The switch itself is:

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/stixes/jm-linux:latest
```

bootc keeps a locally changed `/etc/containers/policy.json` across updates rather than taking the image's. If `bootc upgrade` ever stops requiring the signature (a policy edited by hand, or one from before jm-linux), run `just trust-published` again: it changes only what differs from the expected state.

## Local work

```bash
just build             # localhost/jm-linux:latest
just deploy-local      # boot this machine into the local build
just deploy-published  # the signed CI image (after `just trust-published`, which it runs)
just verify            # check the published image's signature and attestations
just vm-disk vm-run    # qcow2 of the local build, booted in a browser VM
just lint fmt-check
just test-dinokeeper   # dinokeeper's bootstrap in the local build
just test-trust        # `just trust-published` against fresh, stale and overridden host states
just test-promote      # CI moves latest only forward (throwaway registry)
just clean             # remove local builds, the pulled base and vm/output; containers are kept
```

## License

[Apache-2.0](LICENSE). The local VM recipes and layout follow Universal Blue's [image-template](https://github.com/ublue-os/image-template) (Apache-2.0).
