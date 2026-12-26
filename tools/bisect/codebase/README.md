# hirsel.ai/bisect_codebase

Use recorded test executions to find a regression in the ancestors of one
Codebase edition. The [planner](../README.md) remains usable on its own.

Bind both schemas in the host declaration, including on reopen. The host
keeps the writable Codebase schema. Narrow it once per binding and pass
only the read handle, the bisect tables and the caller's transaction to
the search.

```hirsel
type Host {
    writer: codebase.Schema,
    own: bisect_codebase.Tables,
}

fn schema(mut d: store.Declare) -> Result[Host, store.Error] {
    Ok(Host(
        writer: codebase.declare_schema(mut d)?,
        own: bisect_codebase.declare(mut d)?,
    ))
}
```

With the host's `bound` handles, use `let access = codebase.reads(bound.writer)`.
Inside a transaction returning `Result[bisect.Plan, bisect_codebase.Error]` call

```hirsel
bisect_codebase.refresh(mut tx, access, bound.own, search)
```

Propagate errors out of the transaction so a failed second write also
cancels the first. The search opens no database, starts no transaction and
runs no compiler. `observations(tx, bound.own, search)` returns receipt IDs
in ascending order with their edition and verdict. `progress(tx, bound.own,
search)` returns the last plan. Both return None before the first write.
A refresh recomputes from the transaction's current view and replaces both
rows under the complete search key. Abort restores the prior pair.

## Selecting a search

Supply `Search` with a project, immutable tip ID, package member (use `.`
at the root), fully qualified selector, compiler toolchain identity and lock
digest. A Codebase `Reads` handle can read **every project in that Store**.
The host must authorize the requested search. The library rejects a foreign
tip or ancestor and follows only parents of the chosen tip, once per edition.
It rejects missing history and parent IDs that do not precede their children.

The fixed job is a native dev `test --all --json --exact SELECTOR`. The
receipt must match edition, root, job, lock and toolchain. Compiler JSON v2
must report complete impact and one executed, non-timeout test with that
definition and consistent result, source metadata and status. Only a pass
or a test failure of kind `Fail` supplies evidence. Cache hits, refusals,
other selectors and malformed output leave the revision unobserved. Both
sides of a conflicting pair count, yielding `Inconsistent`. Keep the test
meaning fixed across editions. A stable name alone cannot establish that.

A `Probe` names the next edition to test. Record its receipt in the host
and refresh the same search. The library examines up to 4,096 editions,
16,384 parent entries and 16,384 receipts in total, including unrelated
jobs. It pages four receipts at a time and returns an error on overflow.
Reserve space for large diagnostics and set the host's transaction budget
accordingly. Only `bisect.observations` and `bisect.progress` are written.

Run `hirsel test . --all --frozen --grant Clock --grant Random` here for
the package laws. The test host grants are for an in-memory Store.
