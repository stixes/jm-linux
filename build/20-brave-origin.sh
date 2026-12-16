#!/usr/bin/bash
# Brave Origin from Brave's RPM repo; the repo file and key stay out of the image.
set -euo pipefail

# Brave's release signing keys (brave-core.asc, linked from https://brave.com/signing-keys/),
# accepted only with these primary-key fingerprints. A rotation fails the build until reviewed here.
fingerprints="47D32A74E9A9E013A4B4926C68D513D36A73CD96
B2A3DCA350E67256740DF904DE4EC67BE4B0DCA0
DBF1A116C220B8C7164F98230686B78420038257"

# gpg gets a throwaway home: /root (/var/roothome) does not exist during the build.
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
key="${tmp}/brave-core.asc"
export GNUPGHOME="${tmp}/gnupg"
mkdir -m 0700 "${GNUPGHOME}"
curl -fsSL -o "${key}" https://brave-browser-rpm-release.s3.brave.com/brave-core.asc
# Primary-key fingerprints only; subkeys follow their primary as further fpr lines.
primaries="$(gpg --show-keys --with-colons "${key}" |
    awk -F: '$1 == "pub" { want = 1; next } want && $1 == "fpr" { print $10; want = 0 }' | LC_ALL=C sort)"
if [[ "${primaries}" != "${fingerprints}" ]]; then
    printf 'Unexpected key(s) in brave-core.asc:\n%s\n' "${primaries}" >&2
    exit 1
fi
rpm --import "${key}"

# Written here rather than downloaded, so only signed packages from this baseurl are accepted.
cat > /etc/yum.repos.d/brave-browser.repo << 'EOF'
[brave-browser]
name=Brave Browser
enabled=1
gpgcheck=1
repo_gpgcheck=0
baseurl=https://brave-browser-rpm-release.s3.brave.com/$basearch
EOF

# The RPM unpacks into /opt (= /var/opt), which the image does not ship.
# The tree lives in /usr/lib/opt; files/usr/lib/tmpfiles.d/brave-origin.conf links it back.
if [[ -e /var/opt ]]; then
    echo "/var/opt already exists in the base; review this step before moving Brave out of it" >&2
    exit 1
fi
mkdir /var/opt
dnf5 -y install brave-origin
mkdir -p /usr/lib/opt
mv /var/opt/brave.com /usr/lib/opt/
# Fails if anything besides Brave landed in /var/opt, rather than deleting it.
rmdir /var/opt

rm /etc/yum.repos.d/brave-browser.repo

# Repairs /var/opt/brave.com on installs where tmpfiles' L found something already there.
systemctl enable jm-linux-brave-opt.service
