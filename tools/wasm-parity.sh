#!/bin/sh
# Checks that the pure core (diff.text, diff.first_line, diff.hex, approx) gives the same
# bytes natively and on Wasm32: tools/parity.hirsel digests a fixed stream of cases, and
# `hirsel compute parity` runs it on both targets. Usage: tools/wasm-parity.sh HIRSEL
set -eu
hirsel=$1
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$root"/testing.hirsel "$root"/golden.hirsel "$root"/diff.hirsel "$root"/accept.hirsel \
    "$root"/hirsel.lock "$root"/tools/parity.hirsel "$work"/
# Compute admits no launch grants, so the copy drops the program and the tests.
sed -e 's|("accept.hirsel", "accept"),|("accept.hirsel", "accept"),\n        ("parity.hirsel", "parity"),|' \
    -e '/program: /d' -e '/^    tests: /,/^    )),$/d' "$root"/hirsel.hcfg > "$work"/hirsel.hcfg
"$hirsel" compute parity "$work" --export hirsel.ai/testing@0/parity/sweep --input ""
