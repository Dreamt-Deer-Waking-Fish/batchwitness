# Manifest version 1

```json
{
  "format": "batchwitness/1",
  "domain": "tools-v1",
  "semantics": "independent",
  "before": [{"id": "combined", "items": ["clang", "gcc"]}],
  "after": [
    {"id": "linux", "items": ["gcc"]},
    {"id": "mac", "items": ["clang"]}
  ]
}
```

`parse_manifest(text)` validates the envelope, builds both catalogs and applies the pair budget. The example loses the request `["clang", "gcc"]`. Each singleton still matches. The lack of version inference is deliberate. A caller that needs a major-version bucket should produce that bucket explicitly on **both** sides.

The document uses ASCII JSON without a byte-order mark. There are exactly five fields. Do not add notes, capacity, prices or extra per-row fields. The declaration `independent` means that every nonempty subset is a legal request. Units, hidden exclusions and cross-row assignments invalidate that model. Empty arrays on either side and empty item lists are legal. Row IDs are unique per side. Item order and duplicates have no semantic effect. A path or a label is always a literal identifier.

Identifiers use 1 to 128 bytes in the inclusive range 0x21 through 0x7e after JSON decoding. The wire budget is 3 MiB including all whitespace. A lexical pass rejects excessive nesting, containers and separators before the standard JSON parser runs. An accepted envelope fits within depth 4, 35 containers and 65,554 commas even at eight rows per side and 4,096 items per row. Adjacent punctuation inside a string never counts. Keys are checked for duplicates after decoding escapes. After the envelope checks, the parser decodes the old side and builds its catalog before decoding the new side. Row counts and identifiers can fail during decoding. Positions are zero-based. A diagnostic identifies one violation. Callers should not depend on error priority when multiple constraints fail. The CLI caps raw bytes before decoding. The library checks string length first and rejects non-ASCII text. These limits agree for all valid documents. A malformed input such as 3 MiB minus one ASCII byte followed by a two-byte non-ASCII character may result in different diagnostics.

`manifest.encode()` emits normalized JSON with lexically sorted rows and unique, sorted names. Decoding it reconstructs the same requests. Raw input metrics can shrink. With at most 1 MiB of identifier bytes, at worst two bytes per printable escaped character, fewer than 66,000 strings and compact structure, the normalized representation fits the 3 MiB wire limit. This is an application format, not a general JSON canonicalization method.

A flat object has a separate limit of 37 field separators (five top-level fields and at most 16 two-field rows). The preflight also limits any quoted token to 768 raw bytes, allowing all 128 ASCII bytes to use six-byte escapes, and any unquoted scalar to 32 characters. It may reject an over-budget shape before the parser diagnoses a syntax error. The length check runs first on UTF-16 code units. For any accepted ASCII transport this equals its byte length.

The bounded lexical checks and syntax parser run before any version dispatch, including for future formats. After these checks the version takes priority over the precise v1 shape. A malformed shared domain yields `InvalidNamespace`. Call `manifest(before, after)` to apply the same pairing checks without parsing a file.
