# Base image trust (CI)

The build job pulls `ghcr.io/ublue-os/bluefin-dx` by digest under `policy.json`, which accepts it
only with a cosign signature by `ublue-os.pub`. That key is Universal Blue's, from
https://github.com/ublue-os/bluefin/blob/main/cosign.pub; the same key ships in Bluefin as
`/etc/pki/containers/ublue-os.pub`. Replace it only from that source, if Universal Blue rotates it.
