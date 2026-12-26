# Evidence for a stored change

Compare two numbered Codebase editions from one read-only snapshot. The command
prints one JSON object. It never runs tests or writes to the Store. Failed or
missing evidence is part of the report. An error exit means the comparison
itself failed. This optional client has its own manifest and lock.

## Run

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
