///|
fn inventory(
  rows : Array[@batchwitness.Row],
  domain~ : String = "tools",
) -> @batchwitness.Catalog raise {
  guard @batchwitness.catalog(domain, rows, Independent) is Ok(c) else {
    fail("invalid test fixture")
  }
  c
}

///|
test "routes are lexical and a long prefix mismatch cannot skip to another row" {
  let x = String::make(126, 'x')
  let a = inventory([row("z", [x + "2", x + "9"]), row("aa", [x + "2"])])
  let b = inventory([
    row("r2", [x + "2", x + "8", x + "99"]),
    row("r10", [x + "1", x + "2", x + "9"]),
  ])
  guard @batchwitness.coverage(a, b) is Ok(r) else { fail("routes") }
  assert_eq(r.forward, [Fits("aa", ["r10", "r2"]), Fits("z", ["r10"])])
  assert_eq(r.backward, [Stranded("r10"), Stranded("r2")])
  assert_eq(@batchwitness.PAIR_BUDGET, 1048576)
}

///|
test "lexical ordering and lookup agree across lengths, prefixes and cases" {
  let names = ["z", "Zzz", "a", "abc", "ab", "Bbb", "b"]
  let r = inventory([row("z", names), row("aa", names), row("Zzz", names)])
  assert_eq(r.snapshot()[0].items, ["Bbb", "Zzz", "a", "ab", "abc", "b", "z"])
  assert_eq(r.matching(names), Ok(["Zzz", "aa", "z"]))
  assert_eq(r.matching(["abz"]), Ok([]))
  assert_true(@batchwitness.coverage(r, r) is Ok({ relation: Equivalent, .. }))
}

///|
test "split and merge have opposite directions, with all candidate row IDs" {
  let all = inventory([row("twin", ["x", "y"]), row("both", ["x", "y"])])
  let split = inventory([row("y", ["y"]), row("x", ["x"])])
  guard @batchwitness.coverage(all, split) is Ok(report) else {
    fail("coverage")
  }
  assert_true(report.relation is Reduced)
  assert_true(report.forward == [Stranded("both"), Stranded("twin")])
  assert_true(
    report.backward ==
    [Fits("x", ["both", "twin"]), Fits("y", ["both", "twin"])],
  )
  guard @batchwitness.coverage(split, all) is Ok(reverse) else {
    fail("reverse")
  }
  assert_true(reverse.relation is Expanded)
  assert_true(
    reverse.forward == report.backward && reverse.backward == report.forward,
  )
}

///|
test "a redundant alternative does not change the family of requests" {
  let a = inventory([
    row("empty", []),
    row("dup", ["x"]),
    row("one", ["x", "y"]),
  ])
  let b = inventory([row("renamed", ["y", "x"])])
  guard @batchwitness.coverage(a, b) is Ok(r) else { fail("same") }
  assert_true(r.relation is Equivalent)
  assert_eq(r.forward, [
    Fits("dup", ["renamed"]),
    Vacant("empty"),
    Fits("one", ["renamed"]),
  ])
  assert_true(r.backward == [Fits("renamed", ["one"])])
}

///|
test "empty rows contribute no empty request" {
  let a = inventory([row("unused", [])])
  let b = inventory([])
  let c = inventory([row("live", ["x"])])
  guard @batchwitness.coverage(a, b) is Ok(r) else { fail("vacant") }
  assert_true(r.forward == [Vacant("unused")] && r.backward.is_empty())
  assert_true(r.relation is Equivalent)
  assert_true(@batchwitness.coverage(c, b) is Ok({ relation: Reduced, .. }))
  assert_true(@batchwitness.coverage(b, c) is Ok({ relation: Expanded, .. }))
}

///|
test "same row ID cannot conceal changes on both sides" {
  let a = inventory([row("ci", ["a", "x"])])
  let b = inventory([row("ci", ["b", "x"])])
  assert_true(
    @batchwitness.coverage(a, b)
    is Ok(
      {
        relation: Incomparable,
        forward: [Stranded("ci")],
        backward: [Stranded("ci")],
      },
    ),
  )
}

///|
test "pair budget counts both raw domains and IDs and checks namespaces first" {
  let big = Array::make(4096, String::make(128, 'a'))
  let a = inventory([row("a", big)], domain="d")
  assert_true(@batchwitness.coverage(a, a) is Err(PairTooLarge(1048580)))
  let wrong = inventory([row("b", big)], domain="D")
  assert_true(
    @batchwitness.coverage(a, wrong) is Err(DifferentDomains("d", "D")),
  )
  big[0] = String::make(124, 'a')
  let b = inventory([row("b", big)], domain="d")
  assert_true(@batchwitness.coverage(a, b) is Ok({ relation: Expanded, .. }))
  big[0] = String::make(125, 'a')
  let c = inventory([row("c", big)], domain="d")
  assert_true(@batchwitness.coverage(a, c) is Err(PairTooLarge(1048577)))
}
