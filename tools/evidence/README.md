# Evidence for a stored change

The [library](lib/intent.hirsel) compares two immutable Codebase editions
inside a caller's Store transaction. The [development Place](place/place.hirsel)
owns intent alongside its code. The optional [CLI](cli/main.hirsel) reads an
existing project's declarations from stored files. The testing library itself
does not depend on these packages.

## Embed in a Place

Bind both declarations in the application's schema. The host retains the
Codebase writer for edits and derives `codebase.Reads` once per binding.

```hirsel
pub type Tables: shareable + send {
    writer: codebase.Schema,
    access: codebase.Reads,
    intent: evidence.Schema,
}

pub fn schema(mut d: store.Declare) -> Result[Tables, store.Error] {
    let writer = codebase.declare_schema(mut d)?
    let access = codebase.reads(writer)
    Ok(Tables(writer: take writer, access: take access, intent: evidence.declare_schema(mut d)?))
}
```

Only pass `t.access` and the application's own `t.intent` to evidence functions,
including on a mutable transaction. Codebase reads span all projects in
the Store. The host selects the project and checks the edition and root
before looking up edit paths. The library checks project membership before
recording, reading or comparing declarations.

After a guarded edit returns `Saved(saved)`, record the complete intent for
this member in the **same** transaction. Propagate any error to abort the
transaction. The following example takes one typed `evidence.Obligation`.

```hirsel
evidence.record(mut tx, t.access, t.intent, evidence.Intent(
    project: clone(edit.project),
    member: ".",
    edition: saved.edition,
    obligations: [clone(edit.obligation)],
))?
```

Each obligation has an application-chosen `revision` and a typed `Claim`
with `id`, `requirement`, `why`, `selector` and `test`. The Store keeps one
definition per project, member, ID and revision. The edition binds an ordered
list of references. Repeating an identical write succeeds. Reusing a revision
with different fields or rewriting a binding fails. A new revision may
describe a changed requirement, rationale or check even with the same ID.

In a query, `evidence.read(tx, t.access, t.intent, project, member, edition)`
returns the application's record. An absent binding is distinct from an
explicitly empty list. `evidence.compare(tx, t.access, t.intent, request)`
requires both bindings and returns a typed `Comparison`. Its `Request` names
the project, member, prior and current editions. Both reads use the caller's
snapshot, without a filesystem capability, process, or additional Store.
Applications can also supply two typed inputs directly to
`evidence.compare_inputs` when they already own their declarations elsewhere.

## Prepare a draft update

The development Place accepts writes from issuer 2 with subject `dev`.
Use `save` for initialization and direct edits. For an existing draft,
pass an existing Store shared capture and an edit with its exact expected
ref to `prepare_snapshot` in a caller Unit. Each Unit pins the same version
independently. The worker bounds file preparation at 64 MiB and a billion
steps. A prepared update must change the test source.

Submit the returned `PreparedSave` to the registered `save_prepared` entry.
Head checks the caller and draft ref, verifies the source digest and the
old and new directory rows for the named path, and commits the edition and
intent together. A proof carries both directory encodings at each changed
level, so wide directories can hit the call budget. Use a fresh capture
and a new call position if you choose to retry `StaleRef`. Replaying an
already answered position returns the stored answer.

The [Place laws](place/laws.hirsel) exercise direct edits, concurrent
preparation, refusal and recovery through a Runner Directory session and
the registered Head. Run them from this directory.

```sh
hirsel test place --release --all --grant Fs --grant Clock --grant Random --grant Tasks --grant Telemetry --grant Stdout
```

## Read an existing file-based project

The CLI uses `codebase.pinned` for a standalone Codebase Store. Its single
`codebase.inspect` callback receives a read transaction and `codebase.Reads`.
For a mixed Store use the host's bound handles and transaction, as above.
If the host needs a separate pin, pass its reader, snapshot and bound access
to `codebase.pin_snapshot` from that same Store.

The CLI reads the file convention below and never consults or populates
application tables.
Each declaration's revision is the SHA-256 of its canonical typed JSON.
The CLI prints a JSON comparison. A failed check is data in that report.
An error exit means the comparison itself failed.

Build in this directory, then run from the directory containing the Store.
The binary accepts `STORE PROJECT PRIOR_EDITION CURRENT_EDITION [MEMBER]`.
Use a relative Store directory, or `.` from inside it. The optional package
path defaults to `.` and can name a workspace member such as `packages/list`.

```sh
hirsel build cli -o evidence
tool="$PWD/evidence"
cd "$PROJECT_DIRECTORY"
"$tool" data list 7 8 packages/list > comparison.json
jq '.claims[] | {id, changes, prior_obligation, before: .prior.evidence,
    after: .current.evidence}' comparison.json
jq -r '.claims[].test_diff // empty' comparison.json
```

Save `claims.json` in the stored package alongside its manifest. Each claim
has a unique stable ID, the reason for the behaviour, a full test definition
from `hirsel test . --all --list`, and a package-relative source path.

```json
{"claims":[{"id":"order","requirement":"Preserve input order.","why":"Keep ties stable.","selector":"example/list@1/laws/order","test":"laws/order.hirsel"}]}
```

Record compiler results with Codebase, for example
`codebase test data list --edition 8 --member packages/list --json --exact example/list@1/laws/order`.
A missing claims file gives an empty list and a null `claims_sha256`.
Malformed declarations, duplicate IDs and links in place of files are errors.

## Read the comparison

The two edition records include author, message, parents, root, claims and lock
digests, and test attempts for the selected member. Each claim links its
observations to those attempts by receipt ID. Hirsel encodes unsigned 64-bit
integers as decimal strings. The caller chooses the comparison order. The
editions need not be ancestors.

For example, a test-only edit that drops an assertion can give this projection
of a claim.

```json
{
  "id": "order",
  "changes": ["test_source"],
  "prior_obligation": "failed_then_passed_after_test_only_edit",
  "before": {"status":"failed","receipt":"8","source":"executed"},
  "after": {"status":"passed","receipt":"10","source":"executed"}
}
```

Read `test_diff` to see which expectations changed. This particular observation
requires the same job, lock and toolchain, two executions, and exactly one
changed path, the declared test. It does not establish causation or semantic
weakening. The tool also reports additions, removals and independent changes
to the requirement, rationale, selector, test path or source. An edited check
or requirement keeps its own review status even when the new run passes.

* The newest applicable test attempt wins, including a failure. The tool
  reads pages of four in descending receipt order until every selector has
  an attempt or the edition is exhausted. It retains only selected jobs.
  `receipts_examined` counts rows considered. Jobs with `--exact` apply only
  to named selectors. An incomplete newer attempt supersedes an older pass.
  Inspect `attempts` for the precise platform, flags, profile and toolchain.
* A pass needs matching edition, root, root lock, compiler identity and a
  consistent successful Hirsel v2 test report with one matching row.
  `source` distinguishes an execution from a compiler cache hit. Missing or
  contradictory results, timeouts and skipped checks cannot give a pass.
  Repeated matching rows are ambiguous. A failed job with no test body is
  incomplete. Its compiler error is available when the diagnostics decode.
* `stale` means a prior pass has no applicable current attempt.
  Even identical roots need distinct edition receipts. The tool never
  transfers a pass across editions on its own.
* `unchanged_check_passed` describes the recorded check. A declared path helps review the
  source. Neither it nor a compiler cache hit establishes requirement coverage,
  a complete dependency graph or the original execution behind a cache hit.

The caller sets the transaction step and memory budgets. A budget failure
aborts the comparison. Each side supports up to 128 obligations and 256 KiB
of encoded intent, 256 KiB per test source read for a diff, and 8 MiB of
selected diagnostics. The CLI accepts claims files up to 256 KiB.

## Reproduce the file-based example

The focused law creates a temporary list project, records controlled receipts,
closes the writer, and compares editions through the public pinned reader.
It checks the edited assertion, malformed evidence, stale identical roots,
claim changes, cache attribution and an eligible receipt behind 70 unrelated jobs.

```sh
hirsel test cli --all --exact hirsel.ai/evidence_cli@0/main/stored_obligations \
  --grant Fs --grant Clock --grant Random --grant Tasks
```
