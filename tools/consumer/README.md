# Testing a packed library

`hirsel add` binds a local archive, so a library's consumer is an ordinary package. Keep it in
`examples/consumer` with every dependency except the library itself. Copy it out of the repository
first, so that it can use only the archive. With the library checked out in `source` and this
repository in `ci-testing`:

```sh
cp -r source/examples/consumer consumer
hirsel pack source --frozen -o consumer/snapshot.hpkg > consumer/packed.txt
cd consumer
hirsel add snapshot.hpkg --allow Dir
hirsel build . --frozen --grant Dir=. -o check-consumer
./check-consumer
hirsel audit . --frozen --json > audit.json
cd ..
hirsel run ci-testing/tools/consumer --frozen --dir consumer -- snapshot
```

`add` writes the archive's root into the manifest and the lock. Any command that reads the archive
refuses one with another root. `--allow` is the authority the consumer grants, left out for a pure
library, and `--as` sets an alias. Add several archives one after another, and append each `pack`
output to `packed.txt`.

The last command takes the library's name. It fails unless the audit covers every archive in
`packed.txt` with the root `pack` reported, and reaches the exports and exactly the authority that
[the policy](policy.hirsel) lists for that library. An unknown name, a refused or incomplete
audit and unresolved authority fail too.

Pass `--package-store` to `pack`, `add`, `build` and `audit` if the repository vendors its
dependencies.

A benchmark or an example that doesn't test the archive needs none of this. Make it a member of the
repository's root workspace with a `Path` dependency on the library.

The receipt parser derives from the Hirsel h2 audit tool under the included
[MIT license](H2-LICENSE).
