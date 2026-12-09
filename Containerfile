# jm-linux: Bluefin DX plus stixes' tools (Nix, Brave Origin, recipes, Flatpaks).

FROM scratch AS src
COPY build /build
COPY brew /brew
COPY flatpak /flatpak
COPY ujust /ujust

FROM ghcr.io/ublue-os/bluefin-dx:stable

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
