///|
test "all singles and pairs survive but the triple disappears" {
  let old = inventory([row("old", ["c", "a", "b"])])
  let now = inventory([
    row("ac", ["a", "c"]),
    row("ab", ["a", "b"]),
    row("bc", ["b", "c"]),
  ])
  guard @batchwitness.differences(old, now)
    is Ok({ lost: Some(w), gained: None, }) else {
    fail("expected a loss")
  }
  assert_eq(w.request, ["a", "b", "c"])
  assert_eq(w.origins, ["old"])
  assert_eq(w.rejected, [
    { target: "ab", missing: ["c"], },
    { target: "ac", missing: ["b"], },
    { target: "bc", missing: ["a"], },
  ])
  guard @batchwitness.differences(now, old) is Ok(reverse) else {
    fail("reverse")
  }
  assert_eq(reverse.lost, None)
  assert_eq(reverse.gained, Some(w))
}

///|
test "a later prefix must displace an earlier tie even with a smaller rejection mask" {
  let a = inventory([row("source", ["aa", "z", "z1", "z2", "z3"])])
  let b = inventory([
    row("0", ["z", "z2", "z3"]),
    row("1", ["aa", "z1", "z3"]),
    row("2", ["aa", "z", "z3"]),
    row("3", ["aa", "z", "z1", "z2"]),
  ])
  guard @batchwitness.differences(a, b) is Ok({ lost: Some(w), .. }) else {
    fail("loss")
  }
  assert_eq(w.request, ["aa", "z2", "z3"])
}

///|
test "a later missing singleton beats a pair and precedes other singletons" {
  let a = inventory([row("source", ["a", "b", "z", "yyy"])])
  let b = inventory([row("0", ["a"]), row("1", ["b"])])
  guard @batchwitness.differences(a, b) is Ok({ lost: Some(w), .. }) else {
    fail("loss")
  }
  assert_eq(w.request, ["yyy"])
}

///|
test "do not stop after the first stranded row, keep every origin and rejection" {
  let old = inventory([
    row("A", ["1", "2"]),
    row("B", ["a", "y"]),
    row("C", ["a"]),
  ])
  let now = inventory([
    row("d", ["1"]),
    row("e", ["2"]),
    row("f", ["2"]),
    row("g", []),
  ])
  guard @batchwitness.differences(old, now) is Ok({ lost: Some(w), .. }) else {
    fail("loss")
  }
  assert_eq(w.request, ["a"])
  assert_eq(w.origins, ["B", "C"])
  assert_eq(w.rejected.map(d => d.target), ["d", "e", "f", "g"])
  assert_true(w.rejected.all(d => d.missing == ["a"]))
}

///|
test "a deletion-minimal triple is not a minimum when greedy ties" {
  let a = inventory([row("all", ["e5", "e2", "e4", "e3", "e1"])])
  let b = inventory([
    row("1", ["e3", "e4", "e5"]),
    row("2", ["e3", "e4", "e5"]),
    row("3", ["e1", "e3", "e5"]),
    row("4", ["e2", "e4", "e5"]),
    row("5", ["e1", "e2", "e4"]),
  ])
  assert_eq(b.matching(["e1", "e4", "e5"]), Ok([]))
  for pair in [["e1", "e4"], ["e1", "e5"], ["e4", "e5"]] {
    guard b.matching(pair) is Ok(ids) else { fail("pairs") }
    assert_false(ids.is_empty())
  }
  guard @batchwitness.differences(a, b) is Ok({ lost: Some(w), .. }) else {
    fail("loss")
  }
  assert_eq(w.request, ["e2", "e3"])
}

///|
test "ties between masks and across rows use full lexical order" {
  let a = inventory([
    row("a", ["z", "y"]),
    row("z", ["b", "ab", "aa"]),
    row("empty", []),
  ])
  let b = inventory([
    row("1", ["aa", "ab", "y"]),
    row("2", ["b", "z"]),
    row("3", []),
  ])
  guard @batchwitness.differences(a, b)
    is Ok({ lost: Some(w), gained: Some(u), }) else {
    fail("both directions")
  }
  assert_eq(w.request, ["aa", "b"])
  assert_eq(w.rejected[2].missing, ["aa", "b"])
  assert_eq(u.request, ["aa", "y"])
}

///|
test "no destination still requires a nonempty request, no fake target" {
  let old = inventory([row("a", []), row("b", ["z", "abc"])])
  let now = inventory([])
  guard @batchwitness.differences(old, now)
    is Ok({ lost: Some(w), gained: None, }) else {
    fail("empty")
  }
  assert_eq(w.request, ["abc"])
  assert_eq(w.rejected, [])
  let empty = inventory([row("empty", [])])
  assert_true(
    @batchwitness.differences(empty, now) is Ok({ lost: None, gained: None, }),
  )
  assert_true(
    @batchwitness.differences(old, old) is Ok({ lost: None, gained: None, }),
  )
  assert_true(
    @batchwitness.differences(old, inventory([], domain="other"))
    is Err(DifferentDomains("tools", "other")),
  )
}
