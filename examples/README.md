# Eight reproducible views of a migration

Start with [first.json](first.json). After the change each pair still works but no single row accepts all three. With the JS bridge built, run `node tools/batchwitness.mjs examples/first.json` for the detailed report. `python3 tools/check_examples.py` uses the Python 3.11 standard library, Node 20+ and the built bridge. It checks both directions, enumerates requests in order up to size three when inclusion fails, compares a separate cover solver and verifies each missing item and origin. It also verifies routes, costs and assignments, then replays all 16 plans. A separate branch-and-bound search tries to beat a feasible upper bound on concrete missing cells without reading the solver's result. Eight bidirectional controls and three advisory-only capacity checks cover costly nearest-row choices, grouped edits, a four-item minimum, duplicates, literal percent signs, a vacant row, equality and a missing destination.

The fixtures deliberately contrast different scopes. Three views of one change are **one** underlying change. Never use the table to estimate incident frequency. “Additions” counts the minimum total cells on the destination side that preserve all previous requests. It ignores whether such a change is desirable or even physically possible.

|Fixture|Old versus new|Lost request|Gained request|Additions|
|---|---|---|---|---:|
|[First](first.json)|Reduced|cmake, g++, gradle|None|1|
|[Runner focus](runner-focus.json)|Reduced|CMake 3.31.6, GNU C++ 14.x, Gradle 9.9.1|None|1|
|[Runner extract](runner-full.json)|Incomparable|Ansible 2.21.6, Lerna 10.1.1|AzCopy 10.34.2|14|
|[Runner day end](runner-day.json)|Incomparable|AzCopy 10.34.1|Ansible 2.22.0|42|
|[Three wheels](wheel-focus.json)|Expanded|None|pywin32, pyyaml-ft, ray|0|
|[Exact tags](wheel-exact.json)|Incomparable|pytest-codspeed, snowflake-connector-python|coverage, pyyaml-ft, ray|1|
|[Broader tags](wheel-broad.json)|Expanded|None|pywin32, pyyaml-ft, ray|0|
|[Path groups](paths.json)|Reduced|Both files|None|1|

In the exact-tag table the chosen plan adds pytest-codspeed to W13. It assigns L11–L14 and W13 demands to that destination. Such reassignment only makes sense when the platform is a free choice. It does not create a new wheel. The two path names are listed below.

The table displays spaces for `%20`. The extractor uses URL quoting with `-._~+/` left intact, so a literal percent sign is encoded too. The engine orders encoded tokens. Decode them once with percent decoding for display, keeping plus signs intact. The first example is synthetic. The six image and wheel views use pinned documents and chosen predicates. The last view is a hypothetical rule over two public paths. None demonstrates a real incident, successful installation or adoption by the projects.

## Ubuntu x64 images

Compare the [parent](https://github.com/actions/runner-images/blob/defaed523ed759d372cf758620ba2908d434c3be/images/ubuntu/Ubuntu2404-Readme.md#L60) and [update](https://github.com/actions/runner-images/commit/645299bb55e5a4d81c20ecb8758ee4c24e91d9d2). The 22.04 and 26.04 files retain identical byte digests across those commits. In the three-token projection the 24.04 row loses Gradle 9.9.1. Together the new three rows contain all pairs, but none contains all three. This is about exact pre-listed requirements. Allowing other versions would change the input predicates.

The larger extraction uses hyphen bullets under Language and Runtime, Tools, Project Management, Package Management and Cached Tools. It accepts two or three numeric components, optionally followed by a space and explanatory text. It skips suffixes like Ruby 3.0.2p107 and four-part versions. Only GNU C++, GNU Fortran and Clang are bucketed by major version. This policy defines the question. It is neither a complete image inventory nor a universal equivalence rule. The extracted union has 158 identifiers before and 173 after. A two-item loss outranks the three-item example. Restoring the whole table takes 14 additions.

The 24.04 file changed at 12:33 UTC on 27 November 2026. The day-end control keeps the same starting point but also includes the later [26.04](https://github.com/actions/runner-images/commit/52bc3f6a8bd06786f0750aef29b8615318e85887) and [22.04](https://github.com/actions/runner-images/commit/275215a97fc709778b45ee4b184e5c7d6f5c566d) updates. This time one name suffices. These are file snapshots. The interval does not measure deployments or downtime.

## Wheel filenames

Use the pinned Prefect [old](https://github.com/PrefectHQ/prefect/blob/7c96aec7d0516f4a6e8ff20bdf889adafff63d4c/uv.lock) and [new](https://github.com/PrefectHQ/prefect/blob/24685db8dd91790bc3a5311e9efa129be22b4e65/uv.lock) lock files. Retain the 346 common normalized names appearing once with a version on each side (352 before, 357 after). New, removed and multiply defined names are outside this comparison. Check wheel names and versions against their entries. Check that the lock admits 3.x.3 for each minor under study. This probe does not test every patch. A token requests a filename for that package name **at the version in that side's lock**. The three focused versions are pywin32 311 → 312, pyyaml-ft 8.0.0 → 8.0.0 and ray 2.56.0 → 2.59.0. The three-name projection uses the exact predicate. Only W13 accepts all three after the update. If deployment must use one fixed platform, check that row directly.

W11–W14 are ordinary CPython 3.11–3.14 on Windows AMD64. L11–L14 use Linux x86-64. The exact experiment requires the interpreter and ABI both to equal cp3xx and a platform tag of win_amd64, manylinux2014_x86_64 or manylinux_2_17_x86_64 as appropriate. Exactly 37 names appear in at least one row on each side. This is a deliberate narrow test, excluding many compatible wheels.

The broader experiment uses packaging's CPython and compatible tag generators with explicit CPython ABIs and Windows or a supplied manylinux list through glibc 2.39. This covers 343 names per side. Source builds, environment markers, dependency solving, installation and execution are outside both predicates. Names absent from every row of both tables cannot be witnesses. A name present on just one side can be a one-item witness. Switching predicates can change the result. Never compare one side's broad rules with the other's exact rules.

## Path grouping

The paths `integration-cli/docker_api_network_test.go` and `integration/network/network_linux_test.go` come from [Moby #53643](https://github.com/moby/moby/pull/53643/files). Compare one explicit group with two groups, inspired by [a later policy change](https://github.com/moby/moby/commit/10539e56d890401c607f87482880b8875ff58c55). The split rejects a mixed batch on purpose in some projects. Decide whether the policy should allow it before acting. No glob evaluation or reproduction of the complete label workflow is implied.

## Reconstruct the examples

[Source pins](sources.json) contain the original commit identifiers and SHA-256 digests for the eight image document reads (two unchanged across the first comparison) and two locks. The head commit is provenance only. The verified input is the path and blob list. A separate SHA-256 pins the sorted list of filename and blob ID pairs from the Moby files API, serialized as compact JSON. The grouping is our own thought experiment. For optional re-extraction, use Python 3.11 and `packaging==26.2` in an isolated environment for wheel filename parsing and tag construction. No software from the example inventories is installed. The following command downloads the ten pinned texts and one public path listing to the chosen empty cache, validates their hashes and compares the whole regenerated input with each fixture. Omit `--fetch` to use an existing cache. The extractor never executes upstream code.

```sh
python3 -m pip install -r tools/requirements-extract.txt
python3 tools/extract.py .local-cache --fetch
python3 tools/extract.py .local-cache
```

`--write` only creates missing fixtures. It never overwrites an existing one. Reading the included examples needs neither a network nor the optional library.
