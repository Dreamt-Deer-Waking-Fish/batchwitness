# BatchWitness

**Can one machine still run the whole job?** BatchWitness is a MoonBit library for comparing inventories before and after a change. It finds the shortest request that stopped working, counts how many combinations changed and proposes the fewest cells to add to preserve all old requests.

[Try three tools](https://dreamt-deer-waking-fish.github.io/batchwitness/#en/first) · [Offline HTML](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/releases/download/v0.1.0/batchwitness.html) · [SHA256SUMS](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/releases/download/v0.1.0/SHA256SUMS) · [Mooncakes](https://mooncakes.io/docs/Dreamt-Deer-Waking-Fish/batchwitness) · [简体中文](README.zh-CN.md)

| One job needs all three | cmake | g++ | gradle |
| --- | :---: | :---: | :---: |
| Before · old | ✓ | ✓ | ✓ |
| After · x | ✓ | — | ✓ |
| After · y | ✓ | ✓ | — |
| After · z | — | ✓ | ✓ |

Each pair still fits a row. The trio fits none. In the demo, deselect **g++** and row **x** works. Select it again, then simulate adding it to **x**. All seven nonempty requests now fit. **Reset** restores the original comparison.

## Two changes a list diff can miss

| Open a pinned example | What to inspect | Result |
| --- | --- | --- |
| [Ubuntu runner documents](https://dreamt-deer-waking-fish.github.io/batchwitness/#en/runner-day) | Pairs drawn from the 142 names present on both sides | **29 of 6,792** previously supported pairs lost their last shared row. Ansible 2.21.6 and Ant 1.10.15 are still listed separately. |
| [Prefect lock files](https://dreamt-deer-waking-fish.github.io/batchwitness/#en/wheel-broad) | Trios among 343 names under the broader wheel filename rules | **1 of 6,666,891** possible trios gained a common row. `pywin32`, `pyyaml-ft` and `ray` now meet on W13. |

Switch Ubuntu to **All names**. The lost pair count jumps to **2,197** because it includes removed names. The two views answer different questions about the same inputs. [Eight fixtures, source revisions and extraction rules](examples/README.md)

These are projections of public records. A row lists independent facts. An inventory match cannot guarantee installation or execution. The page runs locally after loading. Experiment downloads include the original input and may contain private data.

## Try your own inventory

Choose **Edit input** in the demo and paste this [manifest](examples/first.json). Change one cell at a time. A request fits when **one** row contains every requested name.

```json
{
  "format": "batchwitness/1",
  "domain": "tools",
  "semantics": "independent",
  "before": [{"id": "old", "items": ["cmake", "g++", "gradle"]}],
  "after": [
    {"id": "x", "items": ["cmake", "gradle"]},
    {"id": "y", "items": ["cmake", "g++"]},
    {"id": "z", "items": ["g++", "gradle"]}
  ]
}
```

## Run from source

Install [MoonBit](https://www.moonbitlang.com/download/) and Node.js 20+. The library uses only MoonBit core. No npm install is needed. In the source root, run

```sh
moon build --target js --release
node tools/batchwitness.mjs examples/first.json
node tools/build_demo.mjs
```

The JSON report gives `relation = reduced`, `lost.request = ["cmake","g++","gradle"]`, `gained = null` and `restoration.additions = 1`. Of the three one-cell solutions, adding `g++` uses the fewest bytes. Open `_build/batchwitness.html` for the interactive version. The offline file starts in Chinese. Use **English** at the top.

```sh
node tools/batchwitness.mjs --impact examples/runner-day.json
node tools/batchwitness.mjs --impact --fail-on-loss examples/wheel-broad.json
node tools/batchwitness.mjs --fail-on-loss examples/first.json
```

1. Read `retained.bySize[1].lost` for the string `"29"`. Counts use decimal strings for exact arithmetic. Index 1 means groups of size two.
2. The wheel check exits **0**. An expansion preserves all previous requests.
3. The three-tool example prints a valid report and exits **1**. The loss gate always checks **all names and all request sizes**. Input or usage errors exit **2**. Build or internal failures exit **3**. Use `-` to read standard input.

[Input limits](docs/manifest.md) · [Report and CI policy](docs/report.md) · [Exact counts and examples](docs/impact.md)

## Use the MoonBit library

In an empty directory outside any Moon workspace, create `moon.mod` with the two lines below and run the install command.

```text
name = "example/consumer"
version = "0.1.0"
```

```sh
moon add Dreamt-Deer-Waking-Fish/batchwitness@0.1.0
```

Keep the updated `moon.mod`. Copy just the `consumer/moon.pkg` and `consumer/main.mbt` blocks from the [working example](docs/consumer.md#install-from-mooncakes) ([pinned copy](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/blob/v0.1.0/docs/consumer.md#install-from-mooncakes)) into `moon.pkg` and `main.mbt` in that directory.

```sh
moon run . --target wasm-gc --release
moon run . --target js --release
```

Each run prints `true` twice after checking the impact of splitting one row and the cost of restoring coverage. The [same example](docs/consumer.md) also runs in a local workspace.

| MoonBit API | Question |
| --- | --- |
| `catalog`, `coverage` | Which rows still cover every request from a source row? |
| `differences` | What is the [shortest loss or gain](docs/algorithm.md), where did it fit, and what is missing in each rejecting row? |
| `impact` | How many distinct requests were kept, lost or gained? See sizes 1–8 and totals over all nonempty supported sizes. |
| `restore` | How few [target cells](docs/repair.md) suffice to preserve **every** previous request? Check `plan.fits_limits()` before simulating a plan. |
| `parse_manifest`, `audit_json`, `impact_json` | How can a tool use these operations on JSON strings? |

The [public interface](pkg.generated.mbti) accepts up to eight rows per side, 4,096 raw items per row and 1 MiB of identifier bytes per comparison. Names are case-sensitive printable ASCII without spaces. Repetitions spend input budget but have no effect on set membership. Any nonempty subset can be requested. A plan can enable extra combinations, and may be operationally infeasible.

## Verify and extend

Run `moon run cmd/demo --target wasm-gc --release` for a MoonBit-only example. With Python 3.11+ and Node 20+, run `python -B tools/verify.py`. A clean Git checkout also supports `python -B tools/check_package.py`. The checks compare JS with Wasm-GC, exercise the documented consumer and use independent oracles for witnesses, counts and repair costs.

[Verification and toolchain](docs/verification.md) · [CI runs](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/actions/workflows/ci.yml) · [Measurements](docs/measure.md) · [MIT](LICENSE) · [Third-party notices](docs/verification.md#sources-and-limits)
