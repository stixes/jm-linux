#!/usr/bin/bash
# Brave Origin from Brave's RPM repo. The repo file and Brave's keys stay out of the image: the
# RPM keyring trusts no Brave key once the install is done.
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
# Keys in the RPM keyring before this step; every key added during it is removed at the end.
keys_before="$(rpmkeys --list | cut -d' ' -f1 | LC_ALL=C sort)"
rpm --import "${key}"

# Written here rather than downloaded, so only signed packages from this baseurl are accepted.
cat > /etc/yum.repos.d/brave-browser.repo << 'EOF'
[brave-browser]
name=Brave Browser
enabled=1
gpgcheck=1
repo_gpgcheck=0
baseurl=https://brave-browser-rpm-release.s3.brave.com/$basearch
includepkgs=brave-origin brave-keyring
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

# brave-keyring's %post imports Brave's release, beta and nightly keys from a background process
# (/usr/libexec/brave-key-updater); let it finish, then drop every key this step added.
for _ in $(seq 120); do
    pgrep -f brave-key-updater > /dev/null || break
    sleep 1
done
if pgrep -f brave-key-updater > /dev/null; then
    echo "brave-key-updater still running after 2 minutes" >&2
    exit 1
fi
# Each list is a checked command substitution, so a failing rpmkeys stops the build.
keys_after="$(rpmkeys --list | cut -d' ' -f1 | LC_ALL=C sort)"
added="$(comm -13 <(echo "${keys_before}") <(echo "${keys_after}"))"
while read -r fpr; do
    [[ -n "${fpr}" ]] || continue
    uid="$(rpmkeys --list "${fpr}" | cut -d' ' -f2-)"
    if [[ "${uid}" != *@brave.com\>* ]]; then
        echo "Unexpected key added during the Brave step: ${fpr} ${uid}" >&2
        exit 1
    fi
    rpmkeys --delete "${fpr}"
    echo "Removed ${fpr} ${uid} from the RPM keyring"
done <<< "${added}"
keys_final="$(rpmkeys --list | cut -d' ' -f1 | LC_ALL=C sort)"
if [[ "${keys_final}" != "${keys_before}" ]]; then
    printf 'The RPM keyring differs from before the Brave step:\n%s\n' \
        "$(diff <(echo "${keys_before}") <(echo "${keys_final}"))" >&2
    exit 1
fi

# Repairs /var/opt/brave.com on installs where tmpfiles' L found something already there.
systemctl enable jm-linux-brave-opt.service
