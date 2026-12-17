# hirsel.ai/testing

Table tests, float comparison, golden files and long-value diffs for Hirsel tests. The
package is `hirsel.ai/testing@0`: pure Hirsel, `authority: []`, and it depends on `std@1`
only. It has no assertion functions: write `assert(got == want)`.

| Module | Use |
|---|---|
| `testing` | `each` runs a table and reports every failing row; `approx` compares floats |
| `testing.golden` | `text` and `value` compare a value with a reviewed `NAME.golden` file |
| `testing.diff` | `text` (a unified line diff) and `hex` (a windowed hex diff) for long values |
| `accept` | The program that writes pending golden files from a `hirsel test --json` report |

## Tables: `each`

```hirsel
pub fn each[C, E](cases: List[C], body: scoped[view] fn(C) -> Result[(), E]) -> Result[(), Table[E]]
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
pub fn golden.text(dir: Dir, out: Stdout, name: String, got: String) -> Result[(), Golden] waits
pub fn golden.value[T: codec](dir: Dir, out: Stdout, name: String, got: T) -> Result[(), Golden] waits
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

```hcfg
tests: Some(Tests(sources: [..], grants: [ReadOnlyDir("/abs/path/to/golden"), Stdout], ..)),
```

```hirsel
@test
fn renders(golden_dir: Dir, out: Stdout) -> Result[(), testing.golden.Golden] waits {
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

## Laws

`hirsel test . --locked` runs the laws in `laws.hirsel`, `diff_laws.hirsel` and
`accept_laws.hirsel`; the last writes `accept`'s files in each test's private directory.
`tools/golden-laws.sh HIRSEL` runs the laws that read golden files (`golden_laws.hirsel`)
and the `accept` law, end to end, each in a fixture package with an absolute read-only
grant: today a test grant cannot name a directory of its own package by a relative path.
`tools/wasm-parity.sh HIRSEL` checks that the pure core (`diff.text`, `diff.first_line`,
`diff.hex` and `approx`) gives the same bytes natively and on Wasm32, with
`hirsel compute parity` over the fixed case stream in `tools/parity.hirsel`.
