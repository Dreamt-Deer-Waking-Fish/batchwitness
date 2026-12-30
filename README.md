# BatchWitness

Can one environment handle the entire request? If a Linux image lists GCC and a macOS image lists Clang, asking for both currently returns no image.

```mbt
let hosts : Array[@batchwitness.Row] = [
  { id: "linux", items: ["gcc"] },
  { id: "mac", items: ["clang"] },
]
guard @batchwitness.catalog("tools", hosts, Independent) is Ok(c) else {
  fail("invalid inventory")
}
assert_true(c.matching(["gcc"]) == Ok(["linux"]))
assert_true(c.matching(["gcc", "clang"]) == Ok([]))
```

The domain is finite. Every nonempty subset is allowed as a request. Repetitions carry no weight. No solver for versions, conflicts, resources or installation is implied. Supply case-sensitive printable ASCII identifiers of 1–128 bytes without spaces. IDs must be unique within a catalog. The limits are eight rows per side, 4,096 raw items per row or request, and 1 MiB of identifier bytes per catalog. Duplicates count toward the input budget.

Run `moon test --target wasm-gc` and `moon test --target js` with the MoonBit toolchain and Node.js installed. See [the public tests](catalog_test.mbt). No external runtime packages are required.

[中文](README.zh-CN.md) · [MIT](LICENSE)

Validation stops at the first error in caller order. Names in a valid result follow ASCII order. A valid but unknown name matches no row. `snapshot()` exports normalized rows, so rebuilding it counts the new input bytes. The budget describes each actual input, not an invariant of the set it denotes.

## Inspect a migration

Call `@batchwitness.coverage(before, after)`. A forward route records every new row that covers an old one. A backward route checks the reverse. `Vacant` skips a source with no requests. `Stranded` identifies a row whose complete request has nowhere to go. For the request family, splitting one row [gcc, clang] into two separate rows is a reduction. Merging them expands the family. Replacing gcc with rustc can remove and add requests at once.

Both inventories must use the same domain. The pair budget sums both raw identifier counts, including both domain strings, and is inclusive at 1 MiB. Monetary cost, package installation and version comparisons are outside this relation.

A domain mismatch takes precedence over size. `PAIR_BUDGET` is an operation limit, so a catalog over 512 KiB cannot be compared even to itself. This returns an error with the measured pair size, never a semantic judgment. `Equivalent` means equal nonempty request families. Empty rows and redundant copies may differ.

## Find a minimal change

`differences(before, after)` returns `lost` and `gained` separately. Each present witness lists the smallest request by item count, all accepting origins and every missing item per destination. Ties use the lexicographically first sorted tuple. [Algorithm and counterexample](docs/algorithm.md) · [Tests](difference_test.mbt)

## Read a file

See [the complete manifest and validation rules](docs/manifest.md). Pass the file contents to `parse_manifest`, compare `manifest.before` with `manifest.after`, and call `manifest.encode()` for a stable normalized representation.

[Run the sparse and dense stress cases](docs/measure.md) · [Check the answer with a second algorithm](docs/algorithm.md#rechecking-an-untrusted-claim)

## Plan a repair

`restore(before, after)` gives the fewest added target cells that preserve **all** old requests. One cell may repair several requests. With no destinations a nonempty demand returns `NoDestination`. The optimum ignores operational capacity. Check `plan.fits_limits()` before applying it to a normalized catalog. [Proof, ties and limitations](docs/repair.md) · [Direct replay tests](repair_test.mbt)

## Audit a change in one command

Build with `moon build --target js --release`, then run `node tools/batchwitness.mjs examples/first.json` (Node 20+). Each pair of tools still works on paper, but the three together no longer fit. Look for `reduced`, the three names in `lost.request` and one suggested addition. Add `--fail-on-loss` before the filename to turn a loss into exit 1. The library entry point is `audit_json`. [Report, replay and exit codes](docs/report.md)

## Compare real snapshots and hypothetical policies

[Eight fixtures with sources, expected outputs and caveats](examples/README.md) exercise three decisions. Check one environment for an entire tool request, compare wheel filenames across two locks, or decide whether one group should cover both changed paths. Try the projection, the larger extraction and the later Ubuntu snapshot in that order. The shortest loss has three, two and one members respectively. Only the input changed. Run `python tools/check_examples.py` after the JS build for forward and reverse replay, including a separate minimum-insertion search. The checked-in inputs work offline.
