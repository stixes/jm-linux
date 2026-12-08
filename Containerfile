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

RUN bootc container lint
