#!/usr/bin/bash
# Brave Origin from Brave's RPM repo; the repo file stays out of the image.
set -euo pipefail

dnf5 -y config-manager addrepo \
    --from-repofile=https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo
rpm --import https://brave-browser-rpm-release.s3.brave.com/brave-core.asc

# The RPM unpacks into /opt (= /var/opt), which the image does not ship.
# The tree lives in /usr/lib/opt; files/usr/lib/tmpfiles.d/brave-origin.conf links it back.
mkdir -p /var/opt
dnf5 -y install brave-origin
mkdir -p /usr/lib/opt
mv /var/opt/brave.com /usr/lib/opt/
rm -rf /var/opt

rm /etc/yum.repos.d/brave-browser.repo
