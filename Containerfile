# jm-linux: Bluefin DX plus stixes' tools (Nix, Brave Origin, recipes, Flatpaks).

# CI passes the base as a digest it has verified against Universal Blue's key (ci/base-trust).
ARG BASE=ghcr.io/ublue-os/bluefin-dx:stable

FROM scratch AS src
COPY build /build
COPY brew /brew
COPY flatpak /flatpak
COPY ujust /ujust

# dinokeeper's bootstrap: installs the sysadmin agent as a system extension (github.com/stixes/dinokeeper).
FROM ghcr.io/stixes/dinokeeper:latest@sha256:04fcb36f71e366f1c5405a20ddeba8f3447ac9a7d55f4a42ae038d2728f196f8 AS dinokeeper

FROM ${BASE}

# Before the build steps: ujust/jm-linux.just imports its recipes, 10-user-extras.sh checks names,
# 60-dinokeeper.sh enables its install service.
COPY --from=dinokeeper /bootstrap /
# Also before them, so build/ can systemctl enable the units files/ ships.
COPY files/ /

RUN --mount=type=bind,from=src,target=/src \
    --mount=type=cache,dst=/var/cache,sharing=locked \
    --mount=type=cache,dst=/var/log,sharing=locked \
    --mount=type=tmpfs,dst=/tmp \
    /src/build/main.sh

# Replaces the labels inherited from bluefin-dx; CI adds source, revision and created.
LABEL org.opencontainers.image.title="jm-linux" \
      org.opencontainers.image.description="Bluefin DX with stixes' tools: Nix, Brave Origin, ujust recipes, Flatpaks" \
      org.opencontainers.image.url="https://github.com/stixes/jm-linux" \
      org.opencontainers.image.vendor="stixes" \
      org.opencontainers.image.licenses="Apache-2.0" \
      io.artifacthub.package.readme-url="https://raw.githubusercontent.com/stixes/jm-linux/main/README.md" \
      io.artifacthub.package.maintainers='[{"name": "stixes"}]'

RUN bootc container lint
