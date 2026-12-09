#!/usr/bin/bash
# Checks brew/*.Brewfile as text, never evaluating the Ruby: every line is blank, a comment or a
# brew/cask/tap entry, and every formula and cask exists in Homebrew.
set -euo pipefail
cd "$(dirname "$0")"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1

fail=0
for f in *.Brewfile; do
    if bad="$(grep -nvE '^(#.*|(brew|cask|tap) "[^"]+")?$' "${f}")"; then
        printf 'FAIL %s: not a comment or brew/cask/tap entry:\n%s\n' "${f}" "${bad}" >&2
        fail=1
    fi
    while read -r kind name; do
        if brew info "--${kind/brew/formula}" "${name}" > /dev/null 2>&1; then
            echo "ok   ${kind} ${name}"
        else
            echo "FAIL ${f}: ${kind} ${name} not found" >&2
            fail=1
        fi
    done < <(sed -nE 's/^(brew|cask) "([^"]+)"$/\1 \2/p' "${f}")
done
exit "${fail}"
