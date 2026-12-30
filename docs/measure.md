# Reproduce the bounded stress case

Run these from the repository root. A MoonBit toolchain plus Node.js covers both production targets. Python 3.11 with its standard library is sufficient for the small comparison program.

```sh
moon run cmd/measure --target wasm-gc --release
moon run cmd/measure --target js --release
python3 tools/measure.py
```

The fixture packs eight source and eight destination rows with 4,096 distinct entries per row. Every source row has the same inventory. Destination i replaces item i with its own new name. A loss needs all eight displaced items. Any of the eight replacements is a singleton gain. All three programs check the exact names before timing. The MoonBit executable reports checksum 108 for the two request lengths summed over 12 iterations. It also measures 12 independent two-direction rechecks.

The simple [Python comparison](../tools/cover_baseline.py) expects a trusted normalized schema. It constructs its sets, orders names and computes both smallest requests. MoonBit starts with validated, sorted catalogs, returns origins and individual rejection details, and reports verification time separately. These are different tasks. No sampling result here measures end-to-end JSON or process startup. The MoonBit commands use the monotonic timer in the standard bench package. Clocks have finite precision. Runtime warm-up, allocation, scheduling and the data distribution all matter.

Use [the limit tests](../eight_test.mbt) for dense mask coverage, empty rows, subsets of real targets and the ninth-row refusal. [Small domains](../verify_test.mbt) exhaust all 65,536 ordered pairs of distinct-row families over three names. Another [direct oracle](../oracle_test.mbt) exercises 2,048 deterministic eight-row pairs on five names, including duplicates and lexical prefix ties. A finite test does not establish a latency guarantee.

## Dense, two-way workload

The second part of the MoonBit command exercises every nonzero missing mask except the full mask in **each** of the 16 source scans. Use disjoint sets U and V of 254 names, ordered by increasing mask population and then by mask. On the left, include all U and just the V names whose mask lacks this row. On the right, swap U and V. Each row holds 254 + 127 + 131 shared or varying names. The first singleton mask and its seven-bit complement give the earliest pair in each direction. No singleton can work.

Each side costs 8 domain bytes plus 8 one-byte row names plus 8 × (512 × 128 − 2) item bytes, exactly 524,288 bytes. The compact wire form is larger. Twenty warm-up calls precede 25 measured parses, bidirectional searches and independent rechecks of both directions. Each stage is measured separately in microseconds. Totals come from each individual sample. Adding percentile values would be incorrect. The median and nearest-rank p95 are observations 13 and 24 after sorting. Timing excludes file input, output and report serialization. These workloads exercise different limits and do not certify worst-case performance or peak heap use.

## Restoration

A separate timed loop builds eight disjoint 4,096-item sources and replaces one unique name on each destination. Every original source needs its own missing item added to its corresponding destination. The plan has eight edits, with 4,097 items in every resulting row. The loop therefore checks the advice is flagged as too wide even though the byte budget allows it. Four warm-up and 25 measured planning calls use validated catalogs. This measures the planner alone.
