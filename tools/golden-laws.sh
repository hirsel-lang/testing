#!/usr/bin/env bash
# The laws that need a golden directory. A package's test grant cannot name a directory
# of the package by a relative path (it resolves inside each test's private working
# directory), so each law runs in a fixture package whose grant is absolute.
#
# 1. golden_laws.hirsel against fixtures/golden.
# 2. The accept law, end to end: on a fixture package whose golden tests fail (one file
#    missing, one stale) and pass (one current), `accept` writes exactly the two pending
#    files with the tests' values, and a rerun of the tests passes.
#
# Usage: tools/golden-laws.sh HIRSEL   (run from the package root)
set -euo pipefail
hirsel=${1:?usage: tools/golden-laws.sh HIRSEL}
root=$(pwd)
laws=$(mktemp -d)
work=$(mktemp -d)
trap 'rm -rf "$laws" "$work"' EXIT

cp -r "$root/fixtures/golden" "$laws/golden"
cp "$root/golden.hirsel" "$root/diff.hirsel" "$root/golden_laws.hirsel" "$laws/"
cat > "$laws/hirsel.hcfg" <<HCFG
pkg_v1.Package(
    name: "local/golden_laws",
    version: "1.0.0",
    min_hirsel: "0.4.4",
    charge: ChargeV1,
    sources: [("golden.hirsel", "golden"), ("diff.hirsel", "diff")],
    dependencies: [("std", Toolchain(package: "std", major: 1, authority: []))],
    tests: Some(Tests(sources: [("golden_laws.hirsel", "laws")], root_limit: Some(67108864), grants: [ReadOnlyDir("$laws/golden"), Stdout], runs: [])),
)
HCFG
"$hirsel" test "$laws" --rerun --test-timeout 300

# The fixture compiles this package's golden and diff modules as its own.
mkdir -p "$work/golden"
cp "$root/golden.hirsel" "$root/diff.hirsel" "$work/"
printf 'kept\n' > "$work/golden/current.golden"
printf 'old\n' > "$work/golden/stale.golden"
cat > "$work/fixture.hirsel" <<'HIRSEL'
@test
fn current(dir: Dir, out: Stdout) -> Result[(), golden.Golden] waits {
    golden.text(dir, out, "current", "kept\n")
}

@test
fn stale(dir: Dir, out: Stdout) -> Result[(), golden.Golden] waits {
    golden.text(dir, out, "stale", "new\nlines\n")
}

@test
fn fresh(dir: Dir, out: Stdout) -> Result[(), golden.Golden] waits {
    golden.text(dir, out, "fresh", "first\n")
}
HIRSEL
cat > "$work/hirsel.hcfg" <<HCFG
pkg_v1.Package(
    name: "local/accept_fixture",
    version: "1.0.0",
    min_hirsel: "0.4.4",
    charge: ChargeV1,
    sources: [("golden.hirsel", "golden"), ("diff.hirsel", "diff")],
    dependencies: [("std", Toolchain(package: "std", major: 1, authority: []))],
    tests: Some(Tests(sources: [("fixture.hirsel", "fixture")], root_limit: Some(67108864), grants: [ReadOnlyDir("$work/golden"), Stdout], runs: [])),
)
HCFG

fail() { echo "accept law: $*" >&2; exit 1; }

before=$(cd "$work/golden" && ls | sort | tr '\n' ' ')
set +e
"$hirsel" test "$work" --rerun --json > "$work/report.json"
status=$?
set -e
[ "$status" = 1 ] || fail "the first run must fail (exit $status)"

(cd "$work" && "$hirsel" run "$root" -- accept report.json golden)

after=$(cd "$work/golden" && ls | sort | tr '\n' ' ')
[ "$before" = "current.golden stale.golden " ] || fail "fixture setup: $before"
[ "$after" = "current.golden fresh.golden stale.golden " ] || fail "accept wrote $after"
[ "$(cat "$work/golden/current.golden")" = "kept" ] || fail "accept changed current.golden"
printf 'new\nlines\n' | cmp -s - "$work/golden/stale.golden" || fail "stale.golden is not the test's value"
printf 'first\n' | cmp -s - "$work/golden/fresh.golden" || fail "fresh.golden is not the test's value"

"$hirsel" test "$work" --rerun > /dev/null || fail "the rerun after accept does not pass"
echo "accept law: held"
