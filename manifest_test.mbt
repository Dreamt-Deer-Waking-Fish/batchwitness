///|
fn document(left : String, right : String) -> String {
  "{\"format\":\"batchwitness/1\",\"semantics\":\"independent\",\"domain\":\"tools\",\"before\":" +
  left +
  ",\"after\":" +
  right +
  "}"
}

///|
test "bounded flat objects, strings, bare tokens and full length escapes" {
  let too_many = "{" + "\"a\":0,".repeat(37) + "\"b\":0}"
  for
    raw in [
      too_many,
      "\"" + String::make(769, ':') + "\"",
      String::make(33, '9'),
    ] {
    assert_true(@batchwitness.parse_manifest(raw) is Err(ExcessStructure))
  }
  let full = "[{\"id\":\"r\",\"items\":[\"" + "\\u003a".repeat(128) + "\"]}]"
  guard @batchwitness.parse_manifest(document(full, "[]")) is Ok(m) else {
    fail("full escapes")
  }
  assert_eq(m.before.snapshot()[0].items, [String::make(128, ':')])
}

///|
test "envelope diagnostics precede catalog diagnostics" {
  let future =
    #|{"format":"batchwitness/2","payload":false}
  let bad_domain =
    #|{"format":"batchwitness/1","semantics":"independent","domain":" ","before":[null],"after":[]}
  assert_true(@batchwitness.parse_manifest(future) is Err(UnknownFormat))
  assert_true(@batchwitness.parse_manifest(bad_domain) is Err(InvalidNamespace))
}

///|
test "wire and programmatic pairs share domain and size guards" {
  guard @batchwitness.catalog("x", [], Independent) is Ok(c) else { fail("x") }
  guard @batchwitness.catalog("y", [], Independent) is Ok(d) else { fail("y") }
  assert_true(@batchwitness.manifest(c, d) is Err(DifferentDomains("x", "y")))
  guard @batchwitness.manifest(c, c) is Ok(m) else { fail("same domain") }
  assert_true(@batchwitness.parse_manifest(m.encode()) is Ok(_))
  let name = String::make(128, 'r')
  let row = "[{\"id\":\"x\",\"items\":[" +
    ("\"" + name + "\",").repeat(4095) +
    "\"" +
    name +
    "\"]}]"
  assert_true(
    @batchwitness.parse_manifest(document(row, row))
    is Err(InvalidPair(PairTooLarge(1048588))),
  )
}

///|
test "strict parsing, punctuation, duplicate normalization and stable round trips" {
  let members =
    #|[{"items":["z","aa","aa","a","--","%","a/b","b\"c","x\\y"],"id":"main"}]
  let next =
    #|[{"id":"after","items":["z","aa","a","--","%","a/b","b\"c","x\\y"]}]
  guard @batchwitness.parse_manifest(document(members, next)) is Ok(m) else {
    fail("valid punctuation")
  }
  assert_eq(m.before.snapshot()[0].items, [
    "%", "--", "a", "a/b", "aa", "b\"c", "x\\y", "z",
  ])
  guard @batchwitness.parse_manifest(m.encode()) is Ok(second) else {
    fail("decode normalized")
  }
  assert_eq(second.encode(), m.encode())
  assert_true(
    @batchwitness.coverage(second.before, second.after)
    is Ok({ relation: Equivalent, .. }),
  )
  assert_eq(m.before.identifier_bytes() - second.before.identifier_bytes(), 2)
}

///|
test "duplicate keys are invalid even with escaped aliases" {
  let duplicate =
    #|[{"id":"a","\u0069d":"b","items":[]}]
  let outer =
    #|{"format":"batchwitness/1","domain":"a","semantics":"independent","domain":"b","before":[],"after":[]}
  for input in [outer, document("[]", duplicate), document("[]", "[]") + "[]"] {
    assert_true(@batchwitness.parse_manifest(input) is Err(InvalidJson))
  }
  assert_true(
    @batchwitness.parse_manifest(String::make(18, '[') + String::make(18, ']'))
    is Err(ExcessStructure),
  )
}

///|
test "preflight ignores brackets and commas inside escaped names" {
  let input =
    #|[{"id":"\"[\\","items":["a\"[[,]]","[]{}","\\\\","\\\""]}]
  guard @batchwitness.parse_manifest(document(input, "[]")) is Ok(m) else {
    fail("punctuation")
  }
  assert_true(@batchwitness.parse_manifest(m.encode()) is Ok(_))
  let noisy = "[" + "0,".repeat(65555) + "0]"
  assert_true(@batchwitness.parse_manifest(noisy) is Err(ExcessStructure))
}

///|
test "reject unknown fields, missing model, new versions and forbidden semantics" {
  let extra =
    #|{"format":"batchwitness/1","semantics":"independent","domain":"x","before":[],"after":[],"limit":0}
  let bad =
    #|{"format":"batchwitness/2","semantics":"independent","domain":"x","before":[],"after":[]}
  let semantics =
    #|{"format":"batchwitness/1","semantics":"one-of","domain":"x","before":[],"after":[]}
  assert_true(@batchwitness.parse_manifest("{}") is Err(InvalidEnvelope))
  assert_true(@batchwitness.parse_manifest(extra) is Err(InvalidEnvelope))
  assert_true(@batchwitness.parse_manifest(bad) is Err(UnknownFormat))
  assert_true(@batchwitness.parse_manifest(semantics) is Err(UnknownSemantics))
}

///|
test "invalid sides retain origin, zero based row and item positions" {
  let bad_item =
    #|[{"id":"x","items":["gpu",2]}]
  let bad_row =
    #|[{"id":"y","items":[]},{"id":"x","items":[],"capacity":1}]
  let duplicated =
    #|[{"id":"x","items":[]},{"id":"x","items":[]}]
  let bad_char =
    #|[{"id":"x","items":["\u00e9"]}]
  assert_true(
    @batchwitness.parse_manifest(document(bad_row, "[]"))
    is Err(InvalidRow(Before, 1)),
  )
  assert_true(
    @batchwitness.parse_manifest(document("[]", bad_item))
    is Err(NonStringItem(After, 0, 1)),
  )
  assert_true(
    @batchwitness.parse_manifest(document("[]", duplicated))
    is Err(InvalidCatalog(After, DuplicateRowId("x"))),
  )
  assert_true(
    @batchwitness.parse_manifest(document(bad_char, "[]"))
    is Err(InvalidCatalog(Before, InvalidItem("x", 0))),
  )
}

///|
test "enforce the raw wire cap before parsing and reject non ASCII transport" {
  let small = document("[]", "[]")
  let exact = small +
    String::make(@batchwitness.WIRE_BUDGET - small.length(), ' ')
  assert_true(@batchwitness.parse_manifest(exact) is Ok(_))
  assert_true(
    @batchwitness.parse_manifest(exact + " ") is Err(DocumentTooLarge(3145729)),
  )
  assert_true(@batchwitness.parse_manifest("é") is Err(NonAsciiDocument))
}
