# How many requests changed?

A missing name can hide a split. In the [Ubuntu document comparison](../examples/README.md#ubuntu-x64-images) the shortest loss is the single entry `AzCopy%2010.34.1`. What happens to requests built entirely from names that **still appear on both sides**?

```sh
moon build --target js --release
node tools/batchwitness.mjs --impact examples/runner-day.json
```

Look at `retained.bySize[1]`. This is the complete **size-two** entry in the returned JSON.

```json
{
  "size": 2,
  "possible": "10011",
  "kept": "6763",
  "lost": "29",
  "gained": "0",
  "neither": "3219",
  "lostExample": ["Ansible%202.21.6", "Ant%201.10.15"],
  "gainedExample": null
}
```

On the old side, row `2604` lists both Ansible 2.21.6 and Ant 1.10.15. On the new side, `2204` lists neither, `2404` lacks Ant and `2604` lacks Ansible. Each name still appears somewhere, but no single row can satisfy this pair. `retained.lost` includes the complete evidence. Keep the literal `%20` in machine input.
The successful envelope is a complete object with two scopes. For example,
the first fields of the command output are

```json
{"format":"batchwitness/impact/1","status":"ok",
 "domain":"tools","semantics":"independent",
 "full":{"names":176,"totals":{"kept":"6763","lost":"2197","gained":"2404"}, "...":"..."},
 "retained":{"names":142,"totals":{"kept":"6763","lost":"29","gained":"0"}, "...":"..."}}
```

The ellipses above stand for the required `lost`, `gained` and
`bySize` members. Counts and examples are decimal strings or arrays in
the actual compact JSON. A rejected pair uses the same format with
`status = "invalid"` and a bounded `code`, for example
`{"format":"batchwitness/impact/1","status":"invalid","code":"pair_budget"}`.
The CLI maps that invalid envelope to exit 2. An internal
`impact_disagreement` maps to exit 3. This keeps invalid input separate
from a valid comparison whose counts happen to be zero.

| Scope for the same two lists | Names | Possible pairs | Kept | Lost | Gained | Neither |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `full` | 176 | 15,400 | 6,763 | 2,197 | 2,404 | 4,036 |
| `retained` | 142 | 10,011 | 6,763 | 29 | 0 | 3,219 |

Of the **6,792 previously supported** pairs in the second row, 29 disappeared, about 0.43%. The denominator for a gain is the number supported **after** the change. A zero denominator gives no rate. These are counts of distinct requests under a model. No frequency of use, outage rate or installation result follows from them.

## Read the result

`impact(before, after)` accepts two validated catalogs. A rejected comparison returns `ComparisonRejected`. A failed internal check returns `ImpactDisagreement`. See the [typed interface](../pkg.generated.mbti), [consumer program](consumer.md) and [input limits](manifest.md).

`impact_json(input)`, the JS bridge's `impact(input)` and the CLI's `--impact` use the same [manifest](manifest.md) as the [audit](report.md). A successful document has `format = "batchwitness/impact/1"`, `status = "ok"`, the original `domain`, `semantics = "independent"` and two scopes.

- `full` uses the union of observed names. `retained` uses the intersection. Filter both inputs to that vocabulary, keeping every row ID, even on rows that become empty. Validate the original budgets before filtering. A request accepted on both sides always uses shared names, so the two kept counts coincide for every size.
- Each scope has `names`, `totals`, `lost`, `gained` and an eight-element `bySize` array. Entry `k - 1` covers groups of exactly `k` distinct names. Order and repetition carry no weight. If `k > names` all five counts are zero.
- **Only `names` and `size` are JSON numbers.** Request counts are unsigned base-ten strings without leading zeroes except `"0"`. Use arbitrary precision, for example `BigInt(s.kept) + BigInt(s.lost)` in JavaScript. A size count may need 34 digits. A total may need 1,234. The typed MoonBit API uses `BigInt`.
- `totals` contains `kept`, `lost` and `gained` across **all** nonempty sizes supported by at least one side, including sizes 9 through 4,096. A row of nine names compared with no destinations loses 511 requests. The first eight slices account for 510. Groups fitting neither side contribute only to the per-size `neither` field.
- At scope level, `lost` and `gained` are each a [witness](report.md#reading-batchwitnessreport1) or `null`. Each includes a shortest request, all accepting origins and the missing items for every rejecting row. Equal lengths use the earliest sorted ASCII tuple. The `full` witnesses agree with `audit_json`.
- At each size, `lostExample` and `gainedExample` hold a sorted request of that exact size, or `null` when the corresponding count is zero. The **first** nonzero size per scope and direction matches the shortest witness. Larger examples are reproducible representatives with no lexical-minimum promise.

Errors contain only `format`, `status` and `code`. Check `status` before reading either scope. The CLI flag `--fail-on-loss` always gates on a loss in `full`. An exit of 1 still carries the complete valid report. See [policy and errors](report.md).

## Count each request once

Let a row be a set of names. For a nonempty subset of rows `S` let `m(S)` be the number of names in their intersection. Exactly `C(m(S), k)` distinct requests of size `k` fit every row in `S`. For all nonempty sizes together, use `2^m(S) - 1`.

Sum these quantities over nonempty subsets of a family, adding odd subset sizes and subtracting even ones. A request supported by `t > 0` rows has weight `1 - (1 - 1)^t = 1`. Unsupported requests have weight zero. Duplicate rows, overlap and contained rows therefore cause no overcount.

Let `A` be this sum on the old rows, `B` on the new rows and `U` on both families together. The following identities hold at each size and for the three accepted totals.

```text
kept   = A + B - U
lost   = U - B
gained = U - A
neither at size k = C(names, k) - U at size k
```

[The counting code](../impact_counts.mbt) collects one incidence mask per name. Each row has its own bit, even when a row ID occurs on both sides. Starting with a histogram of exact masks, for each bit add the count with that bit set into the entry with that bit clear. After processing all bits, each entry sums over its supersets, giving `m(S)`. The zero mask yields the vocabulary size.

With `r ≤ 16` combined rows and `n ≤ 65,536` names, one scope needs `2^r` histogram slots and `r × 2^(r−1)` additions when `r > 0`. Building the masks visits every normalized item. Subset signs are accumulated by intersection width in three arrays. Each coefficient has magnitude below 65,536. Every nonempty intersection has at most 4,096 items. Only nonzero coefficients need wide arithmetic. Starting at `C(m,0) = 1`, multiply by `m−k+1` **before** dividing by `k`, stopping when `k > m`. This describes counting alone. [Searching and verifying examples](algorithm.md) takes additional work.
`union_counts` also forms the first eight binomial coefficients and the
`2^m - 1` total for every nonzero coefficient width. In a deliberately
pathological input the 4,096-item bound can therefore make wide-integer
work much larger than the histogram pass. The public checks include a
12-row mask-diverse fixture with 4,094 distinct intersection widths.
Neither that fixture nor the repeated-width measurement is a latency
promise or a peak-memory bound. Deployment decisions should measure the
actual target toolchain and architecture.

## Why examples exist

For each accepting row, a failed request needs at most one name missing from each opposing row. With no opposing rows, any singleton suffices. A shortest witness therefore fits one of the eight slices. Adding another name from the same source row cannot create a match on a rejecting row. Conversely, any loss of size `k` has an accepting row whose shortest loss is no larger than `k`.

[The sampler](../impact.mbt) extends a shortest seed using names in that projected row. It checks membership against the original rows, verifies shared-name eligibility, and independently rechecks the shortest claims. The [direct MoonBit tests](../impact_oracle_test.mbt) enumerate subsets on small vocabularies. A [separate Python calculation](../tools/check_impact.py) groups identical support sets and convolves their size distributions for [cross-backend checks](verification.md).

For background, counting subsets of a union of row powersets relates to [Wild's work on counting faces from facets](https://arxiv.org/abs/1302.1039). [Björklund, Husfeldt and Koivisto](https://epubs.siam.org/doi/10.1137/070683933) discuss inclusion–exclusion and fast subset transforms in set partitioning. The small bound on rows makes the direct derivation above practical here.
