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

The domain is finite. Every nonempty subset is allowed as a request. Repetitions carry no weight. No solver for versions, conflicts, resources or installation is implied. Supply case-sensitive printable ASCII identifiers of 1–128 bytes without spaces. IDs must be unique within a catalog. The initial limits are five rows, 4,096 raw items per row or request, and 1 MiB of identifier bytes per catalog. Duplicates count toward the input budget.

Run `moon test --target wasm-gc` and `moon test --target js` with the MoonBit toolchain and Node.js installed. See [the public tests](catalog_test.mbt). No external runtime packages are required.

[中文](README.zh-CN.md) · [MIT](LICENSE)

Validation stops at the first error in caller order. Names in a valid result follow ASCII order. A valid but unknown name matches no row. `snapshot()` exports normalized rows, so rebuilding it counts the new input bytes. The budget describes each actual input, not an invariant of the set it denotes.
