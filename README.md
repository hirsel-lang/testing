# hirsel.ai/testing

Use `hirsel.ai/testing_pure@0` for assertions, table tests, diffs, vectors and
normalization with **`authority: []`**. The full `hirsel.ai/testing@0` includes the
same modules plus scratch directories, golden files and the accept program.
Both depend only on toolchain `std@1`.

Hirsel checks every export when binding a package. Choose one of these commands,
substituting the reviewed Git commit for `REV`.

```sh
hirsel add github:hirsel-lang/testing/pure@REV --as testing
hirsel add github:hirsel-lang/testing@REV --allow Dir,Stdout,Stderr,Args
```

The full package's ceiling covers the existing golden and accept APIs. It gives
a test no runtime grants. Only pass the capabilities a helper needs.

| Module | Use |
|---|---|
| `testing.assert` | Compare values, extract successful results and inspect failures |
| `testing.cli` | Check the exit status and streams of a captured command |
| `testing.vectors` | Decode hex records or generate deterministic bytes |
| `testing.normalize` | Clean captured text before comparing or snapshotting it |
| `testing` (full) or `testing.testing` (pure) | Run table tests with `each` and compare floats with `approx` |
| `testing.diff` | Produce unified line and windowed hex diffs |
| `testing.scratch` (full) | Run a fixture in a fresh directory under an explicit `Dir` |
| `testing.golden` (full) | Compare text or a typed value with a reviewed `NAME.golden` file |
| `accept` (full) | Write pending golden files from a `hirsel test --json` report |

## Assertions and CLI captures

Pass the actual value first. Mismatches raise `Fail(message)`, so assertions
work inside `@test` and `each`. Successful checks return unit unless they
extract a payload.

```hirsel
@test
fn line_endings() {
    let rows = testing.assert.ok(testing.vectors.pairs("in=410d0a\nout=410a"))
    testing.assert.len(rows, 1)
    let Some(text) = string.view_utf8(rows[0].input) else { fail("expected UTF-8") }
    testing.assert.eq_bytes(string.as_bytes(testing.normalize.lf(text)), rows[0].output)
}
```

- `eq` and `ne` compare `key + codec` values and render diagnostics with
  `std.show`. `eq_str` shows a line diff. `eq_bytes` shows the length change
  (actual minus expected), first differing offset and a marked hex window.
  In both diffs, `-` is expected and `+` is actual.
- `ok`, `err` and `some` consume a result or option and return the matching
  payload. `none` checks for absence. The unexpected payload must support
  `codec` for rendering. `err_contains(result, part)` checks a string error.
- `contains`, `starts_with` and `ends_with` check literal strings.
  `len(list, expected)` counts list elements, including bytes in `Bytes`.
- `approx_f64(actual, expected, epsilon, max_ulps)` accepts exact equality
  or finite values within either non-negative absolute epsilon or the specified
  number of representable steps. Signed zeros share a step. NaNs and negative
  or NaN `epsilon` values always fail.
- `cli.exit(output, code)`, `cli.stdout(output, text)` and
  `cli.stderr(output, text)` inspect a `std.exec.Output` without spawning
  anything. A signal fails the exit check. Stream checks reject truncation
  and invalid UTF-8 and compare all text, including trailing newlines.

## Hex fixtures and byte streams

`vectors.parse(text)` returns `Result[List[Record], String]`. Each record
has a 1-based starting `line` and a `fields` map of case-sensitive names to
bytes. `vectors.pairs(text)` extracts `input` and `output` from `in` and
`out` in record order. Extra fields must also be hex.

```text
# An empty input
in =
out = 00

in = 41 42 43
out = abCD  # mixed case
```

Blank lines separate records. Comments run from `#` through the end of the
line. Keys use ASCII letters, digits, dots, underscores and hyphens.
Malformed fields, duplicate keys and missing pair members return an error
with the line number. `vectors.hex(text)` accepts spaces and tabs between
bytes and reports zero-based byte offsets into the hex text.

`fill_pattern(pattern, size)` repeats the pattern to the requested length.
An empty pattern requires size zero. `lcg_bytes(seed, size)` emits the high
byte after each step of `state = 1664525 * state + 1013904223` modulo 2³².
Use it for repeatable test data only.

## Normalization

Compose only the transformations your fixture needs. `normalize.lf` replaces
CRLF with LF and preserves lone CR. `strip_ansi` removes complete ESC sequences,
including colors and OSC hyperlinks. `redact_timestamps` replaces valid RFC 3339
timestamps with `<TIMESTAMP>`. `redact_uuids` replaces canonical hyphenated UUIDs
with `<UUID>`. `redact_temp_dir(text, path)` replaces the supplied directory
with `<TMP>`, preserving descendant names and leaving similarly named siblings
alone. Golden comparisons stay byte-exact.

## Scratch directories

```hirsel
@test
fn fixture(parent: Dir) -> Result[(), String] {
    testing.scratch.with_dir(parent, fn(dir: Dir) -> Result[(), String] {
        testing.scratch.write_tree(dir, [
            testing.scratch.File(path: "data/input", data: b"one\n"),
        ])?
        testing.assert.eq_str(testing.scratch.read_text(dir, "data/input")?, "one\n")
        Ok(())
    })
}
```

Grant the test `Dir(".")` for its private working directory. `with_dir` passes
a fresh child directory to the callback, returns its `Result[T, String]` and
removes the tree on success, returned errors and raised assertions. A cleanup
failure raises `Fail`. The host can leave a directory behind if creation is
cancelled before it delivers the generated name. `write_tree` checks all
relative paths before writing, creates parent directories and writes in order.
An I/O error can leave earlier files in place until scope exit. `read_text`
rejects invalid UTF-8.

## Tables: `each`

```hirsel
pub fn each[C, E](cases: List[C], body: scoped[view] fn(C) -> Result[(), E] nowait) -> Result[(), Table[E]]
pub type Table[E] = Rows(List[Row[E]]) | Refused(index: u64, rows: List[Row[E]])
pub type Row[E] { index: u64, failure: Failure[E] }
pub type Failure[E] = Returned(E) | Raised(kind: CauseKind, site: u64)
```

`each` runs `body` on every row, each under `isolate`, and returns `Ok(())` when every
row returns `Ok(())`. Otherwise it returns `Rows` with every failing row in table order,
not just the first. A row that returned `Error(e)` is `Returned(e)`. A row that raised
(`fail`, `assert`, `Bounds`, `Overflow`, …) is `Raised` with its primary cause's kind and
site word (`core.site_word`). When the current allowance refuses to isolate a row,
`each` stops there and returns `Refused` with that row's index and the rows that failed
before it.

```hirsel
@test
fn parses() -> Result[(), testing.Table[String]] {
    testing.each(cases(), fn(c: Case) -> Result[(), String] {
        assert(parse(c.input) == c.want)
        Ok(())
    })
}
```

## Floats: `approx`

```hirsel
pub fn approx[F: float](a: F, b: F, rel: F, abs: F) -> bool
```

`approx` decides in this order:

1. If `a` or `b` is NaN, it is false.
2. If `a` equals `b` (IEEE equality, so `+0` equals `-0` and each infinity equals
   itself), it is true.
3. If `a` or `b` is infinite, it is false, whatever the tolerances.
4. Otherwise it is true exactly when `|a - b| <= abs` or
   `|a - b| <= rel * max(|a|, |b|)`, each computed in `F`.

A NaN or negative tolerance accepts nothing beyond rule 2. The relative tolerance scales
with the larger magnitude, so `approx(a, b, ..)` equals `approx(b, a, ..)`.

## Golden files: `golden.text` and `golden.value`

```hirsel
pub fn golden.text(dir: Dir, out: Stdout, name: String, got: String) -> Result[(), Golden]
pub fn golden.value[T: codec + readable](dir: Dir, out: Stdout, name: String, got: T) -> Result[(), Golden]
pub type Golden = Differs(name: String, line: u64, diff: String) | Missing(name: String) |
    Unreadable(name: String, error: std.file.Error) | Unrenderable(name: String, reason: String) |
    BadName(name: String)
```

`text` compares `got` with the file `NAME.golden` in `dir`, byte for byte.

- Equal: `Ok(())`.
- Different: `Error(Differs(name, line, diff))`. `line` is the first differing line of the
  file, 1-based (the line after its last when the file is a prefix of `got`). `diff` is
  `diff.text(file, got)`.
- No file: `Error(Missing(name))`. A golden file nobody reviewed is a failure.
- Any other read error: `Error(Unreadable(name, error))`.
- A `name` that is not `/`-separated segments of `[A-Za-z0-9._-]`, or has a `.` or `..`
  segment: `Error(BadName(name))`.

On `Differs` and `Missing`, `text` first writes `got` to `out` as a pending block, which
`accept` reads. `text` never writes to `dir`. Grant the test a read-only directory, so it
cannot:

```hdata
tests: Some(Tests(sources: [..], grants: [ReadOnlyDir("/abs/path/to/golden"), Stdout], ..)),
```

```hirsel
@test
fn renders(golden_dir: Dir, out: Stdout) -> Result[(), testing.golden.Golden] {
    testing.golden.text(golden_dir, out, "page", render(sample()))
}
```

`value` renders `got` with `std.json.typed`, pretty-prints it with two spaces per level,
adds a final newline, and calls `text`. A type or value with no JSON form is
`Unrenderable`.

### The pending block

```text
@@hirsel.ai/testing golden v1 NAME LENGTH
<LENGTH bytes of content>
@@end hirsel.ai/testing golden
```

The marker starts a line. `LENGTH` is the content's byte length, so content holding the
end marker or no final newline reads back exactly. `golden.blocks(s)` parses the blocks
of a stdout and refuses a malformed one with the byte offset of its marker.

## Accepting golden files

```sh
hirsel test . --json > report.json
hirsel run path/to/testing -- accept report.json golden
```

`accept REPORT.json [DIR]` reads a `hirsel test --json` report. For each failed test row
it reads the pending blocks of the row's `stdout` and writes each to `DIR/NAME.golden`.
`DIR` defaults to `golden`. Both paths are relative to the directory the command runs
in. Rows that passed are skipped. Two blocks for one name must have the same content;
otherwise, or when the report or a block is malformed, `accept` writes nothing and exits
2. `DIR` and any directory in `NAME` must already exist: `accept` opens each once, one path
component at a time and through no symbolic link, before it writes anything, and writes nothing and exits 2
when one cannot be opened. `DIR` `.` is the working directory. Nothing outside `DIR` is
written.

Each file is written with `std.file.replace`: a temp file beside it, synced, renamed over
it, then the directory synced. A reader or a crash sees the old contents or the new ones,
never a mix, and a symbolic link at `NAME.golden` is refused rather than followed. The
files are replaced one at a time, so the set is not atomic: when a write fails `accept`
exits 2, the files it reported as `wrote` are written, and the failed file is unchanged.
If only the directory sync fails, `accept` says the file was written but may not survive
a crash, and exits 2.

Review the written files with `git diff` before committing them. There is no mode in
which a test writes its own golden file, in CI or anywhere else.

## Diffs: `diff.text` and `diff.hex`

```hirsel
pub fn diff.text(left: String, right: String) -> String
pub fn diff.hex(left: Bytes, right: Bytes) -> String
pub fn diff.first_line(left: String, right: String) -> Option[u64]
```

Both diffs return `""` when the sides are equal, and otherwise a String to put in an
`Error`.

`text` is a unified diff from `left` to `right` with the fewest changed lines (Myers'
linear-space algorithm). Each hunk starts with `@@ -L,N +R,M @@` and shows its lines with
three lines of context: ` ` kept, `-` only in `left`, `+` only in `right`. A last line
without a newline is followed by `\ No newline at end of file`.

`hex` names the offset of the first differing byte and both lengths, then shows three
16-byte rows of each side: the row before the difference, the row with it, and the row
after. `^^` marks the first differing byte, and `..` a position past a side's end.

```text
bytes differ at offset 18 (0x12); left has 40 bytes, right has 41
- 00000000  00 01 02 03 04 05 06 07 08 09 0a 0b 0c 0d 0e 0f
+ 00000000  00 01 02 03 04 05 06 07 08 09 0a 0b 0c 0d 0e 0f
- 00000010  10 11 12 13 14 15 16 17 18 19 1a 1b 1c 1d 1e 1f
+ 00000010  10 11 ff 13 14 15 16 17 18 19 1a 1b 1c 1d 1e 1f
                  ^^
```

## Testing a packed library

A library's CI packs it, adds the archive to a consumer outside the checkout, then builds, runs and
audits that consumer. [The consumer tool](tools/consumer/README.md) has the commands and checks the result.

## Laws

Run the test lines in .github/workflows/laws.yml from the root with
`hirsel test` and `--all --rerun --frozen --test-timeout 300 -j 2`.
The read-only cases use `--fixture cases=fixtures/golden`. Acceptance writes
only to temporary directories. The symlink checks use
`--fixture d=fixtures/work/links` and inspect the original links after each refusal. The pure package has an empty grant list.

The reference job builds tools/reference to fill the absolute fixture directory
in fixtures/reference.hdata.in. Exec binds a fixed image path. Before running
the law, CI checks the GNU printf image against the reviewed digest with
`sha256sum --strict --check fixtures/reference.sha256`. The policy allows one
literal argument, an empty environment and the goldens directory. The law
checks denied arguments and profiles, exact stdout and agreement with same.golden.

The approximation cases follow CPython 3.13.1 (067145177975eadd61a0c907d0d177f7b6a5a3de)
Lib/test/test_math.py IsCloseTests. There are 58 expected comparisons. The two
negative-tolerance exceptions have no equivalent in the boolean API.
See fixtures/CPYTHON-LICENSE. For native and Wasm32 parity the workflow runs
`hirsel compute parity pure --export hirsel.ai/testing_pure@0/parity/sweep --input ""`
on the fixed case stream in pure/parity.hirsel.
