# BatchWitness

[简体中文](README.zh-CN.md) · [Examples](examples/README.md) · [Input](docs/manifest.md) · [Output](docs/report.md) · [Algorithm](docs/algorithm.md) · [MIT](LICENSE)

[Try the interactive comparison](https://dreamt-deer-waking-fish.github.io/batchwitness/) · [Mooncakes](https://mooncakes.io/docs/Dreamt-Deer-Waking-Fish/batchwitness) · [Build and test runs](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/actions/workflows/ci.yml)

**One job needs all three tools.** A migration can keep every tool and every pair available while losing the last environment that supplies the whole set. BatchWitness returns one minimum-length example per changed direction, explains what each row is missing and computes the fewest cells to add to existing targets to preserve all old requests. Inputs describe inventories. They cannot establish that software can actually be installed.

| Candidate | cmake | g++ | gradle |
| --- | :---: | :---: | :---: |
| Before · old | ✓ | ✓ | ✓ |
| After · x | ✓ | — | ✓ |
| After · y | ✓ | ✓ | — |
| After · z | — | ✓ | ✓ |

## Run it locally

Install [MoonBit](https://www.moonbitlang.com/download/) and Node.js 20 or later. Tested with `moon 0.1.20261218` and `moonc 1.0.0-rc3+59b6157b9`. The library uses only MoonBit's standard library. No npm install, keys or service account are needed. Run these commands from the checkout root. The demo opens in Chinese. Choose **English** at the top to switch languages.

```sh
moon build --target js --release
node tools/batchwitness.mjs examples/first.json
node tools/build_demo.mjs
```

The command prints `relation = reduced`, `lost.request = ["cmake","g++","gradle"]`, `gained = null` and `restoration.additions = 1`. All three possible additions cost one cell and fit the limits. Adding g++ to x uses three bytes, fewer than either alternative.

Open `_build/batchwitness.html` at its default three-tool example. `demo/index.html` is only a template. If local scripts are restricted, run `python -m http.server 8080 --bind 127.0.0.1 --directory _build` from the checkout and visit `http://127.0.0.1:8080/batchwitness.html`. Stop the local server with Ctrl+C.

Deselect g++ to find x, reselect it to see the loss, then simulate one addition to x. The selected request works again. Reverse keeps the simulated copy. Reset restores the original input and direction. Only the manual picker is limited to eight names. The audit always uses the full inventories. The page embeds the compiled JS backend and all eight fixtures, supports English and Chinese, and can load a pasted manifest. Export includes both inventories, direction, simulated edits, report and selection. It can contain your data. Keep it local when appropriate. An experiment export is distinct from a manifest.

For a pure MoonBit example run `moon run cmd/demo --target wasm-gc --release`. For the standard checks use `python -B tools/verify.py` with Python 3.11+ (on Windows, `py -3.11 -B tools/verify.py`). See [the verification guide](docs/verification.md) for the tested toolchain, comparison methods and regeneration options.

## Use the library

For a registry install, start in an empty directory outside any Moon workspace. Save these two lines as `moon.mod`.

```text
name = "example/consumer"
version = "0.1.0"
```

```sh
moon add Dreamt-Deer-Waking-Fish/batchwitness@0.1.0
```

Keep the updated `moon.mod`. Copy only `moon.pkg` and `main.mbt` from the [consumer example](docs/consumer.md#install-from-mooncakes) ([versioned copy on GitHub](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/blob/v0.1.0/docs/consumer.md#install-from-mooncakes)). Run `moon run . --target wasm-gc --release` and `moon run . --target js --release`. Each run prints `true` twice.

Follow the [four-file example](docs/consumer.md). It includes `moon.work`, `moon.mod`, `moon.pkg` and a complete program. No registry publication is needed. The [downstream test](tools/cross_backend.py) reads the documented blocks and checks the output on both backends. [Public interface](pkg.generated.mbti)

One catalog has a Linux row with gcc and a macOS row with clang. The query for gcc matches Linux. The query for both names has no matches. [Executable query tests](catalog_test.mbt)

## Input contract

The domain is finite. Every nonempty subset is allowed as a request. Repetitions carry no weight. No solver for versions, conflicts, resources or installation is implied. Supply case-sensitive printable ASCII identifiers of 1–128 bytes without spaces. IDs must be unique within a catalog. The limits are eight rows per side, 4,096 raw items per row or request, and 1 MiB of identifier bytes per catalog including row IDs and the domain. Duplicates count toward the input budget.

Validation stops at the first error in caller order. Names in a valid result follow ASCII order. A valid but unknown name matches no row. `Catalog::snapshot()` exports normalized rows, so rebuilding it counts the new input bytes. The budget describes each actual input, not an invariant of the set it denotes.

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

A Git source snapshot or an extracted module supports the standard checks above. For a clean standalone Git checkout, also run `python -B tools/check_package.py`. It compares a fresh package with tracked paths and working tree bytes, runs the standard checks on one extracted copy, and starts a separate consumer with a fresh, unbuilt copy for each backend. No registry login or publication is required.

## Audit a change in one command

After the JS build, run `node tools/batchwitness.mjs --fail-on-loss examples/first.json`. The gate turns loss into exit 1. A valid comparison without the gate exits 0. Input failures exit 2 and build or internal failures exit 3. The library entry point is `audit_json`. [Report, replay and exit codes](docs/report.md)

## Compare real snapshots and hypothetical policies

[Eight fixtures with sources, expected outputs and caveats](examples/README.md) exercise three decisions. Check one environment for an entire tool request, compare wheel filenames across two locks, or decide whether one group should cover both changed paths. Try the projection, the larger extraction and the later Ubuntu snapshot in that order. The shortest loss has three, two and one members respectively. The first comparison changes scope and the second changes time. The wheel examples inspect filename tags. The path split uses two literal public paths under a hypothetical policy. Run `python -B tools/check_examples.py` after the JS build for forward and reverse replay, including a separate minimum-insertion search. The checked-in inputs work offline.

Run `moon test --target wasm-gc` and `moon test --target js` for individual backend checks. [Performance measurements](docs/measure.md) are optional.
