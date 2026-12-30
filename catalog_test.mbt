///|
fn row(id : String, items : Array[String]) -> @batchwitness.Row {
  { id, items, }
}

///|
test "one row must cover the whole request, never a union of hosts" {
  guard @batchwitness.catalog(
      "ci",
      [row("mac", ["clang"]), row("linux", ["gcc"])],
      Independent,
    )
    is Ok(c) else {
    fail("valid matrix")
  }
  assert_true(c.matching(["clang"]) == Ok(["mac"]))
  assert_true(c.matching(["gcc", "clang"]) == Ok([]))
  assert_true(c.matching(["Clang"]) == Ok([]))
  assert_true(c.matching(["unknown"]) == Ok([]))
}

///|
test "distinct IDs, deep copies, deterministic names and set semantics" {
  let items = ["z", "a", "a"]
  let input = [row("z", items), row("a", ["a", "z"])]
  guard @batchwitness.catalog("ci", input, Independent) is Ok(c) else {
    fail("valid rows")
  }
  items[0] = "modified"
  input[1] = row("fake", [])
  let view = c.snapshot()
  view[0].items[0] = "modified"
  view[1] = row("other", [])
  assert_true(c.snapshot() == [row("a", ["a", "z"]), row("z", ["a", "z"])])
  assert_true(c.matching(["a", "a", "z"]) == Ok(["a", "z"]))
  assert_true(c.domain_id() == "ci" && c.identifier_bytes() == 9)
}

///|
test "an empty catalog and an empty row are distinct, neither accepts a request" {
  for rows in [[], [row("empty", [])]] {
    guard @batchwitness.catalog("ci", rows, Independent) is Ok(c) else {
      fail("legal empty input")
    }
    assert_true(c.matching(["x"]) == Ok([]))
    assert_true(c.matching([]) is Err(EmptyRequest))
    assert_true(c.matching(["x", " "]) is Err(InvalidRequestItem(1)))
    assert_true(c.snapshot() == rows)
  }
}

///|
test "reject unsupported semantics, ambiguous identity, and malformed identifiers" {
  assert_true(
    @batchwitness.catalog("ci", [], Constrained) is Err(UnsupportedSemantics),
  )
  assert_true(@batchwitness.catalog("", [], Independent) is Err(InvalidDomain))
  assert_true(
    @batchwitness.catalog("ci", [row("bad id", [])], Independent)
    is Err(InvalidRowId(0)),
  )
  assert_true(
    @batchwitness.catalog("ci", [row("X", []), row("X", ["x"])], Independent)
    is Err(DuplicateRowId("X")),
  )
  for x in ["", "a b", "a\nb", "中", "a\u{007F}"] {
    assert_true(
      @batchwitness.catalog("ci", [row("a", ["ok", x])], Independent)
      is Err(InvalidItem("a", 1)),
    )
  }
}

///|
test "limit raw rows and tokens before dropping duplicates" {
  let too_many = Array::make(4097, "a")
  assert_true(
    @batchwitness.catalog("ci", [row("1", too_many)], Independent)
    is Err(TooManyItems("1")),
  )
  assert_true(
    @batchwitness.catalog("ci", Array::make(9, row("a", [])), Independent)
    is Err(TooManyRows(9)),
  )
  guard @batchwitness.catalog(
      "ci",
      [row("r", Array::make(4096, "!~"))],
      Independent,
    )
    is Ok(c) else {
    fail("limit inclusive")
  }
  assert_true(c.matching(too_many) is Err(RequestTooLarge(4097)))
  assert_true(c.matching(["!~"]) == Ok(["r"]))
  assert_true(c.matching(Array::make(4096, "!~")) == Ok(["r"]))
}

///|
test "a caller can name the opaque catalog and consume ASCII-sorted rows" {
  let token = String::make(128, '!')
  let input = [row("a", [token]), row("Z", [token])]
  let result : Result[@batchwitness.Catalog, @batchwitness.Problem] = @batchwitness.catalog(
    "d",
    input,
    Independent,
  )
  guard result is Ok(c) else { fail("128 bytes is legal") }
  assert_true(c.matching([token]) == Ok(["Z", "a"]))
  assert_true(
    c.matching([token, token, token + "a"]) is Err(InvalidRequestItem(2)),
  )
  assert_true(c.matching(["🌔"]) is Err(InvalidRequestItem(0)))
  assert_true(
    @batchwitness.catalog(
      "d",
      [row("x", ["a", "a", " "]), row("", [])],
      Independent,
    )
    is Err(InvalidItem("x", 2)),
  )
}

///|
test "raw byte bound is inclusive even when two huge rows collapse" {
  let token = String::make(128, 'x')
  let a = Array::make(4096, token)
  let b = Array::make(4096, token)
  b[0] = String::make(125, 'x')
  let input = [row("a", a), row("b", b)]
  guard @batchwitness.catalog("d", input, Independent) is Ok(c) else {
    fail("one MiB")
  }
  assert_true(c.identifier_bytes() == 1048576)
  b[0] = String::make(126, 'x')
  assert_true(@batchwitness.catalog("d", input, Independent) is Err(SizeLimit))
  guard @batchwitness.catalog("d", c.snapshot(), Independent) is Ok(normal) else {
    fail("export")
  }
  assert_true(normal.identifier_bytes() == 384)
}
