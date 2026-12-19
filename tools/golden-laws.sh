#!/usr/bin/env bash
# The laws that need a golden directory. A package's test grant cannot name a directory
# of the package by a relative path (it resolves inside each test's private working
# directory), so each law runs in a fixture package whose grant is absolute.
#
# 1. golden_laws.hirsel against fixtures/golden.
# 2. The accept law, end to end: on a fixture package whose golden tests fail (one file
#    missing, one stale) and pass (one current), `accept` writes exactly the two pending
#    files with the tests' values, and a rerun of the tests passes.
# 3. The accept link law: accept follows no symbolic link, neither a NAME.golden leaf nor
#    any directory component, final or intermediate, of DIR or of a NAME. Each case runs
#    in its own private fixture whose links point at a private directory outside it (and,
#    for one, at a directory inside it); accept exits 2, prints no `wrote` line, and every
#    link and its target are unchanged.
#
# Usage: tools/golden-laws.sh HIRSEL   (run from the package root)
set -euo pipefail
hirsel=${1:?usage: tools/golden-laws.sh HIRSEL}
root=$(pwd)
laws=$(mktemp -d)
work=$(mktemp -d)
links=$(mktemp -d)
trap 'rm -rf "$laws" "$work" "$links"' EXIT

cp -r "$root/fixtures/golden" "$laws/golden"
cp "$root/golden.hirsel" "$root/pure/diff.hirsel" "$root/golden_laws.hirsel" "$laws/"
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
cp "$root/golden.hirsel" "$root/pure/diff.hirsel" "$work/"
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

# A report with one failed row whose stdout holds a pending block of `new\n` per name.
report() {
    printf '{"result":{"tests":[{"passed":false,"stdout":"'
    for n in "$@"; do
        printf '@@hirsel.ai/testing golden v1 %s 4\\nnew\\n\\n@@end hirsel.ai/testing golden\\n' "$n"
    done
    printf '"}]}}'
}

# Every entry below $1 with its type, link target and file digest.
tree() {
    (cd "$1" && find . -printf '%y %p %l\n' | sort && find . -type f -exec sha256sum {} + | sort)
}

# link_case NAME DIR BLOCK...: runs accept in $links/NAME/work with DIR and the blocks, and
# checks that it refused and that nothing in the case changed.
link_case() {
    local name=$1 case=$links/$1 into=$2
    shift 2
    report "$@" > "$case/work/report.json"
    local before
    before=$(tree "$case")
    set +e
    (cd "$case/work" && "$hirsel" run "$root" -- accept report.json "$into") \
        > "$case/stdout" 2> "$case/stderr"
    local status=$?
    set -e
    [ "$status" = 2 ] || fail "$name: exit $status, want 2"
    [ ! -s "$case/stdout" ] || fail "$name: reported a write: $(cat "$case/stdout")"
    rm "$case/work/report.json" "$case/stdout" "$case/stderr"
    report "$@" > "$case/work/report.json"
    [ "$(tree "$case")" = "$before" ] || fail "$name: accept changed the fixture"
    rm "$case/work/report.json"
}

# Each case: work/ is where accept runs, outside/ is what its links point at.
new_case() {
    mkdir -p "$links/$1/work/golden" "$links/$1/outside"
}

# The NAME.golden leaf is a link to a file outside.
new_case leaf
printf 'outside\n' > "$links/leaf/outside/leaf.golden"
ln -s "$links/leaf/outside/leaf.golden" "$links/leaf/work/golden/leaf.golden"
link_case leaf golden leaf

# DIR's final component is a link to a directory outside.
new_case dir_final
rmdir "$links/dir_final/work/golden"
ln -s "$links/dir_final/outside" "$links/dir_final/work/golden"
link_case dir_final golden a

# DIR's intermediate component is a link to a directory outside.
new_case dir_middle
mkdir "$links/dir_middle/outside/golden"
ln -s "$links/dir_middle/outside" "$links/dir_middle/work/via"
link_case dir_middle via/golden a

# DIR's intermediate component is a link that stays inside the working directory.
new_case dir_inside
mkdir -p "$links/dir_inside/work/real/golden"
ln -s real "$links/dir_inside/work/alias"
link_case dir_inside alias/golden a

# A NAME's final directory is a link outside; the earlier block is not written either.
new_case name_final
ln -s "$links/name_final/outside" "$links/name_final/work/golden/sub"
link_case name_final golden a sub/x

# A NAME's intermediate directory is a link outside.
new_case name_middle
mkdir "$links/name_middle/outside/inner"
ln -s "$links/name_middle/outside" "$links/name_middle/work/golden/mid"
link_case name_middle golden mid/inner/x

echo "accept link law: held"
