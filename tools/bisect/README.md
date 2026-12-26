# hirsel.ai/bisect

Choose the next revision to test, or identify the revision that introduced a regression.
The library needs only `std`. Call `bisect.plan` again with the same graph and one more observation
after each run.

```hirsel
let history: List[bisect.Revision] = [
    bisect.Revision(id: 1, parents: []),
    bisect.Revision(id: 2, parents: [1]),
    bisect.Revision(id: 3, parents: [1]),
    bisect.Revision(id: 4, parents: [2, 3]),
]
let mut facts: List[bisect.Observation] = [
    bisect.Observation(id: 1, verdict: Good),
    bisect.Observation(id: 4, verdict: Bad),
]
let decision = bisect.plan(history, facts)?
```

This merge leaves three possible causes. Probe 2 first. If it passes, test 3.
Two passing parents identify the merge itself. If 2 cannot run, add a `Skip`
for 2 and probe 3. A pass at 3 now leaves `Ambiguous([2, 4])`.

## Contract

Supply a closed parent DAG with unique numeric IDs in any order. Each revision
fails exactly when it is the single introducing revision or one of its descendants.
Use the same deterministic test and configuration throughout. A fix, flaky test,
changed requirement or second independent regression can invalidate this model.
Some violations still fit a single cause. Include all parents through the start of
the search, marking known good boundaries as roots when truncating older history.

- `Good` excludes a revision and all its ancestors. Each `Bad` restricts the cause
  to that revision and its ancestors. A common ancestor counts once across a merge.
- Unobserved and `Unknown` revisions are eligible probes. A `Skip` excludes a
  probe without excluding a cause. Later evidence still counts. Repeated facts
  are idempotent and input order has no effect on a valid graph.
- `NeedBad` asks for a failing observation. With at least one failure,
  `Inconsistent` means no single cause explains all facts, including contradictory
  verdicts at one ID. `Found(id)` means exactly one cause fits.
- `Probe(split)` lists all remaining candidates in ascending ID order and gives the
  counts left by either result. It minimizes the larger count and breaks ties by
  lowest probe ID. Even a revision outside the candidate set can distinguish causes
  on separate branches. Each answer strictly reduces the candidate set. Each skip
  removes one available probe. `Ambiguous(ids)` returns the sorted possibilities
  when no remaining probe separates them.

The planner rejects missing parents, unknown observation IDs, duplicate IDs and
cycles. The bounds are 4,096 revisions, 16,384 parent entries (including repeated
edges) and 16,384 observations per call. After indexing IDs and sorting the DAG
topologically, it propagates 64 possible causes per pass. The search uses linear
working space and at most 64 passes over the vertices and edges, plus a final sort
of the candidates. There is no recursive graph walk in the library.

Run `hirsel test . --all --frozen` here. The oracle walks parent paths separately
for every possible cause on all 64 ordered four-vertex DAGs and all 256 ways to
label each graph. Further examples cover out-of-order IDs, unavailable probes,
disjoint failures, malformed inputs and a full 4,096-revision chain.
