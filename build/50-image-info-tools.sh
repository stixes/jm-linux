#!/usr/bin/bash
# Removes Bluefin's tools that act on image-info.json, which names jm-linux (90-finish.sh):
# each would switch to, or look up, an upstream Bluefin image or channel.
set -euo pipefail

just_dir=/usr/share/ublue-os/just
entry="${just_dir}/00-entry.just"
drop=(devmode toggle-devmode install-system-flatpaks bluefin-apps rebase-helper changelogs)

drop_json="$(printf '%s\n' "${drop[@]}" | jq -R . | jq -sc .)"
# ujust's full recipe and alias definitions (attributes, docs, parameters, bodies), imports included.
dump() { just --justfile "${entry}" --dump --dump-format json; }
# Everything that must survive: the recipes not dropped and the aliases not pointing at one.
kept() {
    jq -S --argjson drop "${drop_json}" '{
        recipes: (.recipes | with_entries(select(.key as $k | $drop | index($k) | not))),
        aliases: (.aliases | with_entries(select(.value.target as $t | $drop | index($t) | not)))
    }'
}

before="$(dump)"
for name in "${drop[@]}"; do
    jq -e --arg n "${name}" '.recipes | has($n)' <<< "${before}" > /dev/null ||
        { echo "Bluefin no longer defines ujust ${name}" >&2; exit 1; }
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

# The text edit above assumes Bluefin's formatting; check its result as just parses it.
after="$(dump)"
left="$(jq -r --argjson drop "${drop_json}" \
    '(.recipes | keys[] | select(. as $k | $drop | index($k))), (.aliases[] | select(.target as $t | $drop | index($t)) | .name)' \
    <<< "${after}")"
if [[ -n "${left}" ]]; then
    printf 'ujust still defines: %s\n' "${left}" >&2
    exit 1
fi
if ! diff <(kept <<< "${before}") <(kept <<< "${after}") >&2; then
    echo "Removing ${drop[*]} changed other ujust recipes or aliases (diff above)" >&2
    exit 1
fi

rm /usr/bin/ublue-rollback-helper
sed -i -e '/^.ujust rebase-helper. /d' -e '/^.ujust changelogs. /d' /usr/share/ublue-os/motd/tips/10-tips.md
