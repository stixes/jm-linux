# jm-linux: Bluefin DX plus stixes' tools (Nix, Brave Origin, recipes, Flatpaks).

FROM scratch AS src
COPY build /build
COPY brew /brew
COPY flatpak /flatpak
COPY ujust /ujust

# dinokeeper, the sysadmin agent layer behind `ujust invoke-dinokeeper` (github.com/stixes/dinokeeper).
FROM ghcr.io/stixes/dinokeeper:latest@sha256:0fdf416c55349e0efbca87142e783b3a0109b823f67e76214351644f673514e4 AS dinokeeper

FROM ghcr.io/ublue-os/bluefin-dx:stable

# Before the build steps: ujust/jm-linux.just imports its recipe, and 10-user-extras.sh checks names.
COPY --from=dinokeeper /system_files /

RUN --mount=type=bind,from=src,target=/src \
    --mount=type=cache,dst=/var/cache,sharing=locked \
    --mount=type=cache,dst=/var/log,sharing=locked \
    --mount=type=tmpfs,dst=/tmp \
    /src/build/main.sh

COPY files/ /
# Replaces the labels inherited from bluefin-dx; CI adds source, revision and created.
LABEL org.opencontainers.image.title="jm-linux" \
      org.opencontainers.image.description="Bluefin DX with stixes' tools: Nix, Brave Origin, ujust recipes, Flatpaks" \
      org.opencontainers.image.url="https://github.com/stixes/jm-linux" \
      org.opencontainers.image.vendor="stixes" \
      org.opencontainers.image.licenses="Apache-2.0" \
      io.artifacthub.package.readme-url="https://raw.githubusercontent.com/stixes/jm-linux/main/README.md" \
      io.artifacthub.package.maintainers='[{"name": "stixes"}]'

RUN bootc container lint
