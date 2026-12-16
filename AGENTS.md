# AGENTS.md

`jm-linux`: stixes' bootc image, Bluefin DX (`ghcr.io/ublue-os/bluefin-dx:stable`) plus a few additions. CI publishes the signed `ghcr.io/stixes/jm-linux:latest`; the laptop tracks it. README.md lists what the image adds.

## Layout

```
Containerfile          # src stage (build/ brew/ flatpak/ ujust/), dinokeeper bootstrap -> COPY files/ / -> build/main.sh -> bootc container lint
build/NN-*.sh          # build steps, run in order by build/main.sh
files/                 # overlaid on / before the build steps: systemd units and drop-ins, tmpfiles, link file, image trust, scripts in /usr/libexec/jm-linux, dinokeeper host.md
brew/ flatpak/ ujust/  # installed by build/10-user-extras.sh
ci/base-trust/         # CI's policy for the base: bluefin-dx only with Universal Blue's signature
ci/promote-latest.sh   # moves latest to a signed digest, only forward (publish job; tests/promote-latest.sh)
tests/dinokeeper.sh    # dinokeeper's bootstrap in a build: recipes, service, install/remove, signature refusal (`just test-dinokeeper`, CI)
tests/trust-published.sh  # `just trust-published` against host states: fresh Bluefin, stale key, override (`just test-trust`, CI)
tests/promote-latest.sh   # ci/promote-latest.sh against a throwaway registry: forward only, fails closed (`just test-promote`, CI)
vm/disk.toml           # bootc-image-builder config for `just vm-disk`
.github/dependabot.yml       # weekly grouped GitHub Actions pins + Containerfile images, 7-day cooldown
.github/workflows/dependabot-automerge.yml  # auto-merges Dependabot patch/minor Actions PRs once `build` passes
.github/workflows/build.yml  # PR: lint + build + test (read-only). main: build (OCI layout, SBOMs) -> push (by digest) -> sign (`release` env) -> publish (attest, move latest) -> scan
```

## Rules

- Packages enter the image only through `dnf5` in `build/`. ujust recipes use Homebrew, Flatpak or distrobox.
- `supported` in `build/00-fedora-release.sh` is the Fedora release the steps are written for; raising it is a deliberate upgrade.
- ujust recipes follow Bluefin's verb-noun names (`install-`, `setup-`, `remove-`) in group `jm-linux`; `build/10-user-extras.sh` fails on a name Bluefin already defines.
- Services the image needs are enabled in `build/` with `systemctl enable`, so existing installs pick them up through `/etc`; a preset in `files/` would reach fresh installs only.
- One tag, `latest`. Repo and package are public; pulls need no credential. CI pushes by digest and moves `latest` last, after signing and both attestations; only `main` publishes, one run at a time, and `latest` only moves to a newer run (`ci/promote-latest.sh`, by the image's `github.run_number` label, so a re-run of an old run never rolls it back; a rollback is a deliberate manual copy). To retry a failed publication, use "Re-run failed jobs" within 7 days (the image artifact's retention); after that, or once "Re-run all jobs" has rebuilt a run that already moved `latest` (not published again), start a new run on `main`. The build job is read-only; three jobs can write to the registry: `push` (the image, by digest), `sign` (the `.sig`) and `publish` (attestations, moving `latest`).
- Signing: legacy `.sig` tag, no Rekor upload (`--tlog-upload=false`); `policy.json` verifies by key only. The private key is the secret `SIGNING_SECRET` of the `release` environment (deployment branches: `main` only) and nowhere else: there is no repository-level `SIGNING_SECRET`. Only the `sign` job reads it, and it runs none of the build's code.
- Build inputs are authenticated before CI signs the result: the base by digest under `ci/base-trust`, Brave's repo key by its pinned fingerprints in `build/20-brave-origin.sh`. A key rotation fails the build until reviewed.
- A host switching from Bluefin needs `just trust-published` first (README); keep it in step with `build/40-image-trust.sh`.
- Brave's keys are only trusted while `build/20-brave-origin.sh` installs it; the step removes every key it added to the RPM keyring.
- Check with `just lint`, `just fmt-check`, `just validate-brewfiles`, `just validate-flatpaks` and, after `just build`, `just test-dinokeeper` and `just test-trust`; `just test-promote` needs only podman, skopeo, jq and curl.
- dinokeeper (the sysadmin agent) lives in its own repo, github.com/stixes/dinokeeper. The image ships its bootstrap (digest-pinned, Dependabot bumps it), and `dinokeeper-install.service` installs the agent at boot as a signed system extension in `/var/lib/extensions/dinokeeper`; it updates with `ujust update-dinokeeper`, independent of the image. jm-linux owns only `files/usr/share/dinokeeper/host.md` (facts about this image), the import in `ujust/jm-linux.just` and `build/60-dinokeeper.sh`. Its behaviour evals run from the dinokeeper repo.
- Changes land on `main` directly (admin bypass of the `build` ruleset). Others contribute through fork PRs only, merged by hand; nobody else gets write access: a pushed branch runs its own workflow with the repository's token and secrets.
- Commit as `Jesper Mathiassen <1520848+stixes@users.noreply.github.com>`, set in repo-local git config. Confirm `git config user.email` shows it before every commit (fresh clone: set it first).
- GitHub operations run as `stixes`: `GH_TOKEN=$(gh auth token -u stixes) gh ...`; git push uses the repo-local credential helper.
