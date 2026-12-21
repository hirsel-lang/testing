# Packed consumer checks

Check out this repository under `ci-testing` at a fixed revision and
the consuming repository under `source`. Start in their common, empty
parent directory. The CLI must see the consumer outside either workspace.
The init step copies the template and main module into a new directory.
Give the executable only its normal grants.

```
hirsel run ci-testing/tools/consumer --frozen --dir . -- init source/examples/consumer
hirsel pack source --frozen -o consumer/snapshot.hpkg > consumer/SNAPSHOT.pack
hirsel run ci-testing/tools/consumer --frozen --dir consumer -- stage SNAPSHOT
hirsel lock consumer
hirsel build consumer --frozen --grant Dir=. -o check-consumer
./check-consumer
hirsel audit consumer --frozen --json > consumer/audit.json
hirsel run ci-testing/tools/consumer --frozen --dir consumer -- audit snapshot
```

Check each exit status. For multiple archives pass one uppercase token per
pack output in the same stage invocation. The last argument of audit is the
repository name. Keep the pack outputs for root verification. Unknown policies,
missing exports, unsuccessful v2 receipts and unresolved authority fail closed.

The receipt parser derives from the Hirsel h2 audit tool under the included
[MIT license](H2-LICENSE).
