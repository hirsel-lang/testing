#!/bin/sh
# Checks that the pure core (diff.text, diff.first_line, diff.hex, approx) gives the same
# bytes natively and on Wasm32: tools/parity.hirsel digests a fixed stream of cases, and
# `hirsel compute parity` runs it on both targets. Usage: tools/wasm-parity.sh HIRSEL
set -eu
hirsel=$1
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$root"/pure/*.hirsel "$root"/pure/hirsel.lock "$root"/tools/parity.hirsel "$work"/
sed -e '/^    sources: /a\        ("parity.hirsel", "parity"),' \
    -e '/^    tests: /,/^    )),$/d' "$root"/pure/hirsel.hcfg > "$work"/hirsel.hcfg
"$hirsel" compute parity "$work" --export hirsel.ai/testing/pure@0/parity/sweep --input ""
