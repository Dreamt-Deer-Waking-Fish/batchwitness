# What the checks actually establish

The core implements finite inventories, route inclusion, minimum differences, independent witness verification, insertion planning and the report format in MoonBit. The JS entry point provides bounded input and a policy exit status. The browser view calls the compiled library for both whole-table comparisons and selected requests. Python is used for file verification and independent reference methods. No service is contacted by the default checks. Only the optional extractor with `--fetch` reads the pinned public inputs over the network.

## Reproduction

The development toolchain was moon 0.1.20261218 and moonc 1.0.0-rc3+59b6157b9 with Node.js 24.15.0. Windows also passed local checks under Node.js 20.0.0 and Python 3.11. Ubuntu on ARM64 used Python 3.12. The Wasm-GC executable runs through MoonBit. Node executes the JS side. The repository workflow `.github/workflows/ci.yml` pins the Linux x86-64 release and core. The binary digest is compared to the official distribution. The core checksum records the downloaded archive at this version. Updating the compiler requires checking the generated interfaces and JS export layout. Always rebuild the release bridge after changing source.

```sh
python -B tools/verify.py
```

- Check formatting, regenerate public interfaces and compare them to the checkout. Check, build and test debug and release modes on Wasm-GC and JS. Run the release executable on both. Both outputs must equal the parsed CLI report on the first fixture.
- Check the command with files, pipes, literal names, missing and damaged modules, closed output, over-budget input, invalid shapes, advisory plans and a loss gate. [Exit status contract](report.md)
- [Check the extractor](../tools/test_extract.py) with local strings. Audit [all eight examples](../examples/README.md) in both directions. Verify exact source and target lists, witnesses, cost, assignments, final width and bytes, and replay each plan. A separate concrete-cell search tests the minimum. Eight small control cases and three over-capacity plans check additional boundaries. Over-capacity advice is checked without replaying an illegal input.
- [Generate a consumer](../tools/cross_backend.py) from [the documented files](consumer.md) and check its two output lines. Then require complete JSON agreement on 37 baseline inputs (including errors, including the mask-diverse stress fixture) and 47 page experiments per backend. Some experiments reuse an input in a different context. The comparator rejects duplicate keys and distinguishes JSON booleans from integers. A standalone reverse comparison is essential because each report offers a forward plan only.
- Build a self-contained HTML file. [Test the scripts embedded in that file](../tools/test_demo.mjs), including all fixtures, forward and reverse simulation, reset, manual selection, duplicates, literal markup, errors and original data preservation. These checks run the view model and engine. They do not simulate browser layout. Reconstruct the current input from the original, edits and direction, and compare the selection with direct membership tests. Desktop and narrow layouts should also be inspected visually. Use `python -B tools/cross_backend.py --with-demo` to repeat this integration step alone.

## Browser and deployment checks

The Node 24 CI job copies the generated HTML into an empty directory as `index.html`. [The browser test](../tools/check_page.mjs) serves only that file on loopback. Chrome starts with an en-US locale at desktop and phone widths. A third run opens a copy in a separate directory via `file://` with the browser offline. Each run checks the expected relation, edit count and page width for all eight inputs in both languages. It also checks selection, simulation, reversal, export, reset, invalid input and a modified import that must change the answer. It additionally opens all six fixed English/Chinese story fragments and five malformed fragments in HTTP and `file:` contexts, verifies no private input is echoed, checks the offline notices panel and rejects any extra request or download. It rejects console errors, script failures and external requests. Other engines and visual quality still need separate inspection.

To repeat this optional check with Chrome and Node 24, replace `/path/to/prefix` with an empty temporary directory outside the checkout. Run these commands after the normal verification step. The first command needs internet access. The last browser context uses Chrome's offline mode after the loopback server has stopped. The library and the demo have no Playwright dependency.

```sh
npm install --prefix /path/to/prefix --no-save --ignore-scripts playwright-core@1.66.1
node tools/check_page.mjs /path/to/prefix/node_modules/playwright-core _build/batchwitness.html
```

Only a push to the original repository's main branch can upload the one-file site. Deployment waits for both Node jobs, checks the current main commit and uses the tested artifact without rebuilding it. The deployment queue [allows multiple pending runs](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency) so a late build for an older commit cannot replace the single waiting slot. A superseded commit skips deployment after it reaches the front of the queue.

## Check the distribution archive

The source snapshot and the distribution both support `python -B tools/verify.py`. This exercises the library and examples without reading Git metadata. The three repository files `.gitattributes`, `.gitignore` and `.github/workflows/ci.yml` stay outside the module archive.

From a clean standalone Git checkout with the tested SDK, run the following additional check.

```sh
python -B tools/check_package.py
```

This command compares a fresh local `moon package --frozen` archive with the tracked paths and working tree bytes. It requires the three repository files, rejects missing or extra entries, and reruns the checks from a new temporary directory. It extracts a separate, unbuilt copy for each backend. Each consumer uses the documented four files in a new local Moon workspace with the sibling library. The test checks the workspace members and the declared name and version, then runs with `--frozen`. It reuses the installed SDK. The checkout and temporary directory must be outside any Moon workspace, with temporary files outside the checkout. Use `TMPDIR` or `TEMP` if necessary. The check rejects changes reported by Git before and after the run. The archive is compared with working tree bytes, not with a stored registry version. Publishing and a fresh registry installation need separate verification. This command never publishes.

Run the optional [performance measurements](measure.md) separately. Timing depends on the host. There is no fixed timing threshold in CI.

## Read the evidence

The inclusion criterion is containment of each nonempty source row in at least one destination. If that fails, a request showing the loss must include a missing token for each destination. The solver uses a finite set cover on destination masks. A second algorithm checks partitions rather than following those same paths. [Proof and counterexamples](algorithm.md)

For minimum insertions, the objective is global. Suppose two source rows have four common tokens plus three different private tokens each. The first two destinations have just the respective private triples. The third has two private tokens from each triple. Taking each nearest target costs eight edits. Moving both to either of the first two costs seven. Sharing the third costs six. [Planner proof](repair.md) · [Independent regression](../tools/check_examples.py)

One minimum loss is seldom the full list. A single old row containing a, b, c and d reduced to a, b and c loses eight requests, all containing d. The shortest length is one and restoring the old row takes one cell. With no destination at all, preserving a nonempty request by filling existing cells is impossible. Adding cells can also enable unrelated requests.

## Replaying a page experiment

Open the generated page through the README's local HTTP command for the browser path checked on Windows. It is a single file with ordinary inline scripts, an inline stylesheet, no imports, and a page policy that blocks network connections. Opening files directly can depend on browser settings. No double-click result is assumed here. The `demo/index.html` template itself cannot run the checks.

The page exports `batchwitness/experiment/1`. Only its `input` member is the current `batchwitness/1` document. For a manual check, save that member as compact ASCII JSON and give it to the CLI. Do not pass the whole experiment as a manifest. `engineSha256` identifies the canonicalized JS bridge before embedding, with CRLF normalized to LF and zero-padded numeric exponents normalized. The canonicalization keeps the public digest stable when the compiler spells an equivalent exponent as `1e+012` on Windows or `1e+12` on Linux. The digest does not cover the page, fixtures or entire release.

The downstream harness prints both a distinct byte count across all inputs and a distinct document count among valid inputs. For the latter it sorts object keys and ignores whitespace, preserving array order and duplicates. This measures fixture overlap, not the number of distinct mathematical problems.

1. Start from `original` in its original direction. If `patches` is null, leave both sides unnormalized.
2. For a simulation, deduplicate and sort items in **every row on both sides**. Keep IDs and row order. On `patches.side`, locate each existing row by its target ID. Add only the named absent tokens and re-sort. Never create rows. This stage covers all prior requests, independent of the current selection. [Tie breaks](repair.md)
3. Exchange the two sides only if `orientation` is `after_to_before`. Check that `simulatedRole` now names the modified side as `source` or `target`, or is null when no edits have been applied. Compare the resulting object to `input`. The one-way plan in `report` describes the current view. It can differ from the applied edits.
4. Reverse keeps the working copy and selection. Reset clears the simulation, restores the original direction and selects the initial example's loss or gain when one exists. A new input starts a separate experiment. No history is stored.

An original old row {c} facing new rows {a,a} and {b} needs one insertion. Reverse and add both a and b to the old row's copy. In that view nothing more is needed. Reverse again and the modified source {a,b,c} needs two insertions on the new side. Reset to get the original cost of one.

## Sources and limits

The implementation uses standard set operations, subset dynamic programming, subset sums and branch and bound. It does not embed upstream schedulers, label evaluators or package managers. Data transformations, public repository revisions and projection choices are documented with the [examples](../examples/README.md) and [source pins](../examples/sources.json). The optional `packaging` dependency is confined to filename parsing, tag construction and version checks. The local library and demo work without it. For protocol and algorithm limits, see [manifest](manifest.md) and [repair](repair.md).

The page exports full experiment context. Reverse retains the active copy. Reset restores the original direction and input of the selected example. A simulated table is a proposed change to its contents only. Neither a file tag nor a row label proves runtime compatibility.
