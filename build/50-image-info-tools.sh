#!/usr/bin/bash
# Removes Bluefin's tools that act on image-info.json, which names jm-linux (90-finish.sh):
# each would switch to, or look up, an upstream Bluefin image or channel.
set -euo pipefail

just_dir=/usr/share/ublue-os/just
entry="${just_dir}/00-entry.just"
drop=(devmode toggle-devmode install-system-flatpaks bluefin-apps rebase-helper changelogs)

before="$(just --justfile "${entry}" --summary | tr ' ' '\n')"
for name in "${drop[@]}"; do
    grep -qx "${name}" <<< "${before}" || { echo "Bluefin no longer defines ujust ${name}" >&2; exit 1; }
done

# Drops each recipe with its comments and attributes, and every alias pointing at one.
for f in "${just_dir}/system.just" "${just_dir}/changelog.just"; do
    awk -v names="${drop[*]}" '
        BEGIN { n = split(names, a, " "); for (i = 1; i <= n; i++) dropped[a[i]] = 1 }
        /^$/ || /^[#[]/ { held = held $0 "\n"; next }
        /^[ \t]/ { if (!skip) printf "%s%s\n", held, $0; held = ""; next }
        /^alias / { if (!($4 in dropped)) printf "%s%s\n", held, $0; held = ""; next }
        { name = $1; sub(/:.*/, "", name); sub(/^@/, "", name); skip = (name in dropped)
          if (!skip) printf "%s%s\n", held, $0; held = "" }
        END { printf "%s", held }
    ' "${f}" > "${f}.new"
    mv "${f}.new" "${f}"
done

after="$(just --justfile "${entry}" --summary | tr ' ' '\n')"
for name in "${drop[@]}"; do
    if grep -qx "${name}" <<< "${after}"; then
        echo "ujust ${name} still defined" >&2
        exit 1
    fi
done

rm /usr/bin/ublue-rollback-helper
sed -i -e '/^.ujust rebase-helper. /d' -e '/^.ujust changelogs. /d' /usr/share/ublue-os/motd/tips/10-tips.md
