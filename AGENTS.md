# AGENTS.md

`jm-linux`: stixes' bootc image, Bluefin DX (`ghcr.io/ublue-os/bluefin-dx:stable`) plus a few additions. CI publishes the signed `ghcr.io/stixes/jm-linux:latest`; the laptop tracks it. README.md lists what the image adds.

## Layout

```
Containerfile          # src stage (build/ brew/ flatpak/ ujust/), dinokeeper layer -> build/main.sh -> COPY files/ / -> bootc container lint
build/NN-*.sh          # build steps, run in order by build/main.sh
files/                 # overlaid on /: systemd units and drop-ins, tmpfiles, link file, image trust, dinokeeper host.md
brew/ flatpak/ ujust/  # installed by build/10-user-extras.sh
tests/dinokeeper.sh    # dinokeeper's in-image selftest against a build (`just test-dinokeeper`, CI)
vm/disk.toml           # bootc-image-builder config for `just vm-disk`
.github/dependabot.yml       # weekly grouped GitHub Actions pins + Containerfile images, 7-day cooldown
.github/workflows/dependabot-automerge.yml  # auto-merges Dependabot patch/minor Actions PRs once `build` passes
.github/workflows/build.yml  # PR: lint + build. main push + Saturday cron: build, push, sign, verify, SBOM, attest, scan
```

## Rules

- Packages enter the image only through `dnf5` in `build/`. ujust recipes use Homebrew, Flatpak or distrobox.
- `supported` in `build/00-fedora-release.sh` is the Fedora release the steps are written for; raising it is a deliberate upgrade.
- ujust recipes follow Bluefin's verb-noun names (`install-`, `setup-`, `remove-`) in group `jm-linux`; `build/10-user-extras.sh` fails on a name Bluefin already defines.
- Services the image needs are enabled in `build/` with `systemctl enable`, so existing installs pick them up through `/etc`; a preset in `files/` would reach fresh installs only.
- One tag, `latest`. Repo and package are public; pulls need no credential.
- Signing: legacy `.sig` tag, no Rekor upload (`--tlog-upload=false`); `policy.json` verifies by key only. The private key is the repo secret `SIGNING_SECRET`.
- Check with `just lint`, `just fmt-check`, `just validate-brewfiles`, `just validate-flatpaks` and, after `just build`, `just test-dinokeeper`.
- dinokeeper (the sysadmin agent) lives in its own repo, github.com/stixes/dinokeeper, and comes in as a digest-pinned layer that Dependabot bumps. jm-linux owns only `files/usr/share/dinokeeper/host.md` (facts about this image) and the import in `ujust/jm-linux.just`. Its behaviour evals run from the dinokeeper repo: `just test_image=localhost/jm-linux:latest eval`.
- Changes land on `main` directly (admin bypass of the `build` ruleset). Others contribute through fork PRs only, merged by hand; nobody else gets write access, since branch workflows can read `SIGNING_SECRET`.
- Commit as `Jesper Mathiassen <1520848+stixes@users.noreply.github.com>`, set in repo-local git config. Confirm `git config user.email` shows it before every commit (fresh clone: set it first).
- GitHub operations run as `stixes`: `GH_TOKEN=$(gh auth token -u stixes) gh ...`; git push uses the repo-local credential helper.
