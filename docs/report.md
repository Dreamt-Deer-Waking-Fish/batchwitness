# Audit a change or measure its impact

The CLI reads one [manifest](manifest.md) from a file or standard input and writes one compact JSON document to standard output. Choose the question first.

| Question | CLI option | MoonBit API | JS bridge | Result |
| --- | --- | --- | --- | --- |
| What changed and how could the old requests be preserved? | Default | `audit_json(input)` | `audit(input)` | `batchwitness/report/1` |
| How many combinations changed, including among names that remain? | `--impact` | `impact_json(input)` | `impact(input)` | [`batchwitness/impact/1`](impact.md) |

Both functions take and return strings. The only text-only command is `--help`, used alone. From the source root with Node 20+ and [MoonBit](https://www.moonbitlang.com/download/) installed, run the following.

```sh
moon build --target js --release
node tools/batchwitness.mjs examples/first.json
node tools/batchwitness.mjs --fail-on-loss examples/first.json
```

The first audit succeeds with `relation = reduced`. The old row supplied three tools. Each new row lacks exactly one, so the shortest loss is **cmake + g++ + gradle**. The minimum adds g++ to x. The last command prints the same report and exits 1. The original example remains unchanged.

Use `-` for standard input. Put `--impact` and `--fail-on-loss` before the input, in either order, at most once each. Use `--` before a literal filename starting with a dash, including a file named `-`. Flags after the path are rejected. A separate `--impact` token before the first `--` selects the impact envelope even on a usage error.
The envelope choice is tested explicitly. `foo.json --impact` and
`--impact --help` are usage errors in the report envelope because the
option follows the file or is combined with help. `--impact --impact file`
and `-- --impact extra` are also usage errors. A duplicate-free
`--impact` before the file selects the impact envelope even when the
input later fails. A valid impact error has exactly
`{"format":"batchwitness/impact/1","status":"invalid","code":"..."}`.
The code is one of the transport, parse, row or budget codes listed below.
An accepted pair that fails an internal consistency check has exactly the
same shape with `status = "internal"` and
`code = "impact_disagreement"`. It is never represented as zero counts.

## Use the loss gate

After the build, use the command below as a single CI step. Let the runner preserve the process exit status. Sending output through a pipe can hide failures if the shell uses the last command's status.

```sh
node tools/batchwitness.mjs --impact --fail-on-loss examples/runner-day.json
```

This fixture exits **1**. The valid JSON has `status = "ok"` and a non-null `full.lost`. The shortest loss is one item, while `retained.bySize[1].lost` counts 29 pairs made entirely from surviving names. Changing the input to `examples/wheel-broad.json` exits **0** with one new triple. The gate always considers the full vocabulary at every request size. It does not depend on the current webpage selection. With the gate off, either valid result exits 0.

| Exit | Meaning |
| --- | --- |
| 0 | Valid comparison, or help. Without the gate this includes losses, no destinations and over-budget plans. |
| 1 | A valid report has a loss and the gate was requested. |
| 2 | Invalid input, invocation or file read. |
| 3 | Missing build, inconsistent result, unexpected engine error or a broken output stream. A broken stream can truncate output. |

## Query the bridge

The bridge also exports `wireBudget`, `probe` and `probeItems`. The page checks the shape and types of a selection, copies the strings once, then calls `probeItems(input, names)` with a plain string array. This uses the MoonBit `FixedArray[String]` representation for JavaScript. A single item `["cmake g++"]` is invalid. The text form `probe(input, "cmake g++")` deliberately denotes two items. Never join unvalidated names into a text query. With arguments of the declared types, both return JSON text containing two sorted arrays of matching row IDs, or `null` for an invalid input or request. An unselected page records an empty request and null matches.

## Reading batchwitness/report/1

Only `status = ok` gives a comparison. Require that status before reading other fields. All identifiers are case-sensitive. Within a row the names are unique and sorted by ASCII. Array order is stable. Compare parsed objects, not object key order.

| Field | Meaning |
| --- | --- |
| format, status, domain, semantics | Report version, result status, shared namespace and the explicit `independent` request model. |
| relation | `equivalent` if neither direction loses a request, `reduced` for loss alone, `expanded` for gain alone, `incomparable` for both. |
| forward, backward | A route per source ID in each direction. A `fits` route lists all accepting targets for the **entire** source row. `stranded` and `vacant` have no targets. Vacant rows make no demands. |
| lost, gained | Null or a canonical minimum request with all accepting `origins` and one `rejected` record per other-side target. Each record contains the entire nonempty missing subset. A missing target list produces no rejection records. |
| witnessesVerified | A second algorithm checked both directions, including absent claims, minimum size and tie breaking. |
| restoration | A plan for the forward direction only. Swap the two inputs for the converse. |
| placementChecked | Each nonempty source appears once, each assigned union is covered by its patched destination, edits and metrics agree, or no target exists. This replay does not independently recompute the minimum. See [the proof and separate exhaustive tests](repair.md). |

When the old side has a nonempty row but the new side has no rows, the restoration object has only `status = no_destination`. A named empty row can receive additions. All other results use `unconstrained_minimum`, with one placement per target, assigned source IDs, and the exact `add` list. `additions` counts missing cells, not rows or distinct names across targets.

Replay on **normalized** snapshots only if `fitsLimits` is true. It combines `fitsRows` (largest resulting target `maxItems` at most 4,096) and `fitsBytes` (both normalized catalogs including the edits and both domains total at most 1,048,576 identifier bytes in `normalizedPairBytes`). The original pair budget counts duplicates. The 3 MiB document cap counts all transport bytes separately. A costlier plan might still fit when the optimum does not. Adding cells can expand the accepted family. A plan is only about a table, never an instruction to install software.

For example, if old rows contain just a and just b respectively and the new row contains only c, the report loses a and gains c. Adding a alone leaves b stranded. The plan adds both a and b. A second audit has no loss even though c remains new.

## Errors and checks

Errors contain only `format`, `status` and a bounded `code`. Identifiers and raw input are omitted. The CLI checks argument syntax, loads the bridge, then reads at most the wire budget before parsing. If the bridge is missing it cannot check a path. See [manifest validation order](manifest.md). A 9th row in a small file can report `row_limit`. A full 8 + 9 table can hit `structure_limit` earlier. Do not depend on a particular priority for multiply invalid inputs.

- CLI invalid codes include `usage` and `read_error`.
- Transport and parse errors include `wire_limit`, `non_ascii`, `structure_limit`, `invalid_json`, `invalid_envelope`, `unknown_format`, `invalid_domain` and `unknown_semantics`.
- Row and budget errors include `invalid_row`, `non_string_item`, `row_limit`, `invalid_row_id`, `duplicate_row_id`, `item_limit`, `invalid_item`, `catalog_budget` and `pair_budget`. A single-domain document cannot express `different_domains`.
- The CLI emits `build_required` for an absent compiled bridge and `engine_error` for other loading or result checks. The audit can report `inconsistent_pair`, `coverage_disagreement`, `witness_disagreement`, `placement_disagreement` or `report_disagreement`. The impact engine uses `impact_disagreement` for an internal inconsistency. A failed comparison is never a zero count.

The CLI maps bytes one-to-one to code units before validation. For direct callers the length guard counts UTF-16 code units. Accepted ASCII strings have identical lengths either way. For invalid non-ASCII input the first diagnostic can differ.

Run `node tools/test_cli.mjs` and `node tools/test_impact.mjs` for file, stream, exit code, invalid input, replay and injected bridge failures. Run `python -B tools/cross_backend.py` with Python 3.11+ to compile a separate downstream module against a local copy of the root package via [moon.work](https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html). It compares complete Wasm-GC and JS reports against both Node commands. It rebuilds the JS bridge and reuses a probe directory under the ignored `_build` tree when the library filenames are unchanged.
