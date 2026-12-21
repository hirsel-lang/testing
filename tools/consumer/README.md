# Packed consumer checks

Check out this repository under `ci-testing` at a fixed revision. Run these
commands in the consuming repository. Use a fresh consumer directory with a
`main.hirsel` and a `hirsel.hdata.in` that binds the archive at
`@SNAPSHOT_ROOT@`. Give the executable only its normal grants.

```
hirsel pack . --frozen -o examples/consumer/snapshot.hpkg > examples/consumer/SNAPSHOT.pack
hirsel run ci-testing/tools/consumer --frozen --dir examples/consumer -- stage SNAPSHOT
hirsel lock examples/consumer
hirsel build examples/consumer --frozen --grant Dir=. -o check-consumer
./check-consumer
hirsel audit examples/consumer --frozen --json > examples/consumer/audit.json
hirsel run ci-testing/tools/consumer --frozen --dir examples/consumer -- audit snapshot
```

Check each exit status. For multiple archives pass one uppercase token per
pack output in the same stage invocation. The last argument of audit is the
repository name. Keep the pack outputs for root verification. Unknown policies,
missing exports, unsuccessful v2 receipts and unresolved authority fail closed.

The receipt parser derives from the Hirsel h2 audit tool under the included
[MIT license](H2-LICENSE).
