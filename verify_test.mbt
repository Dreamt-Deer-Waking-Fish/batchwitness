///|
fn tiny_names(mask : Int32) -> Array[String] {
  let names = []
  for i, n in ["a", "aa", "z"] {
    if (mask & (1 << i)) != 0 {
      names.push(n)
    }
  }
  names
}

///|
fn language(family : Int32) -> Int32 {
  let mut bits = 0
  for r in 1..<8 {
    if (family & (1 << (r - 1))) != 0 {
      for s in 1..<8 {
        if (s & r) == s {
          bits = bits | (1 << (s - 1))
        }
      }
    }
  }
  bits
}

///|
fn expected(bits : Int32) -> ReadOnlyArray[String]? {
  // Enumerate by length, then tuple order. This is independent of the solver.
  for s in [1, 2, 4, 3, 5, 6, 7] {
    if (bits & (1 << (s - 1))) != 0 {
      return Some(ReadOnlyArray::from_array(tiny_names(s)))
    }
  }
  None
}

///|
test "exhaust ordered pairs of at most five distinct rows, including the empty row" {
  let families : Array[(@batchwitness.Catalog, Int32)] = []
  for f in 0..<256 {
    if f.popcnt() > 5 {
      continue
    }
    let rows = []
    if (f & 128) != 0 {
      rows.push(row("0", []))
    }
    for r in 1..<8 {
      if (f & (1 << (r - 1))) != 0 {
        rows.push(row(r.to_string(), tiny_names(r)))
      }
    }
    families.push((inventory(rows), language(f)))
  }
  assert_eq(families.length(), 219)
  let mut total = 0
  for (a, la) in families {
    for (b, lb) in families {
      let lost = expected(la & lb.lnot())
      let gained = expected(lb & la.lnot())
      guard @batchwitness.differences(a, b) is Ok(delta) else {
        fail("domains")
      }
      guard @batchwitness.coverage(a, b) is Ok(routes) else { fail("domains") }
      let relation : @batchwitness.Relation = match (lost, gained) {
        (None, None) => Equivalent
        (Some(_), None) => Reduced
        (None, Some(_)) => Expanded
        (Some(_), Some(_)) => Incomparable
      }
      assert_eq(routes.relation, relation)
      assert_eq(delta.lost.map(w => w.request), lost)
      assert_eq(delta.gained.map(w => w.request), gained)
      assert_eq(@batchwitness.verify(a, b, delta.lost), Ok(()))
      assert_eq(@batchwitness.verify(b, a, delta.gained), Ok(()))
      total += 1
    }
  }
  assert_eq(total, 47961)
}

///|
test "reject a plausible invented answer, wrong ties and missing or additional rows" {
  let old = inventory([row("A", ["z", "abc", "x"]), row("B", ["abc", "z"])])
  let now = inventory([row("X", ["x"]), row("empty", [])])
  guard @batchwitness.differences(old, now) is Ok({ lost: Some(w), .. }) else {
    fail("loss")
  }
  assert_eq(@batchwitness.verify(old, now, Some(w)), Ok(()))
  assert_eq(@batchwitness.verify(old, now, None), Err(MissingWitness))
  assert_eq(@batchwitness.verify(now, old, Some(w)), Err(FalseAlarm))
  let other : @batchwitness.Witness = {
    request: ["z"],
    origins: ["A", "B"],
    rejected: [
      { target: "X", missing: ["z"], },
      { target: "empty", missing: ["z"], },
    ],
  }
  assert_eq(@batchwitness.verify(old, now, Some(other)), Err(WrongRequest))
  assert_eq(
    @batchwitness.verify(old, now, Some({ ..w, request: ["abc", "x"], })),
    Err(WrongRequest),
  )
  assert_eq(
    @batchwitness.verify(old, now, Some({ ..w, origins: ["A"], })),
    Err(WrongOrigins),
  )
  assert_eq(
    @batchwitness.verify(old, now, Some({ ..w, rejected: [], })),
    Err(WrongRejections),
  )
  assert_eq(
    @batchwitness.verify(
      old,
      now,
      Some({ ..w, rejected: [w.rejected[0], w.rejected[0]], }),
    ),
    Err(WrongRejections),
  )
  assert_true(
    @batchwitness.verify(old, inventory([], domain="X"), None)
    is Err(ComparisonRefused(DifferentDomains("tools", "X"))),
  )
}

///|
test "a fully replayable but longer irreducible triple is rejected" {
  let a = inventory([row("all", ["a", "b", "c", "d", "e"])])
  let b = inventory([
    row("1", ["c", "d", "e"]),
    row("2", ["c", "d", "e"]),
    row("3", ["a", "c", "e"]),
    row("4", ["b", "d", "e"]),
    row("5", ["a", "b", "d"]),
  ])
  let longer : @batchwitness.Witness = {
    request: ["a", "d", "e"],
    origins: ["all"],
    rejected: [
      { target: "1", missing: ["a"], },
      { target: "2", missing: ["a"], },
      { target: "3", missing: ["d"], },
      { target: "4", missing: ["a"], },
      { target: "5", missing: ["e"], },
    ],
  }
  assert_eq(@batchwitness.verify(a, b, Some(longer)), Err(WrongRequest))
  guard @batchwitness.differences(a, b) is Ok(r) else { fail("loss") }
  assert_eq(@batchwitness.verify(a, b, r.lost), Ok(()))
}

///|
test "the verifier ranks cardinality before ASCII and handles tied triples" {
  let a = inventory([row("first", ["a", "b"]), row("last", ["c"])])
  let b = inventory([row("1", ["b"]), row("2", ["a"])])
  let correct : @batchwitness.Witness = {
    request: ["c"],
    origins: ["last"],
    rejected: [
      { target: "1", missing: ["c"], },
      { target: "2", missing: ["c"], },
    ],
  }
  assert_eq(@batchwitness.verify(a, b, Some(correct)), Ok(()))
  let c = inventory([row("all", ["a", "b", "c", "d"])])
  let d = inventory([
    row("1", ["b", "c", "d"]),
    row("2", ["a", "c", "d"]),
    row("3", ["a", "b"]),
    row("4", ["a", "d"]),
  ])
  guard @batchwitness.differences(c, d) is Ok({ lost: Some(w), .. }) else {
    fail("triple")
  }
  assert_eq(w.request, ["a", "b", "c"])
  assert_eq(@batchwitness.verify(c, d, Some(w)), Ok(()))
  assert_eq(
    @batchwitness.verify(c, d, Some({ ..w, request: ["a", "b", "d"], })),
    Err(WrongRequest),
  )
}

///|
test "replay demands every original row and the complete list of missing names" {
  let src = inventory([
    row("copy", ["a", "b"]),
    row("one", ["a", "b"]),
    row("idle", []),
  ])
  let dst = inventory([
    row("ab", []),
    row("onlyA", ["a"]),
    row("onlyB", ["b"]),
    row("extra", ["a"]),
  ])
  guard @batchwitness.differences(src, dst) is Ok({ lost: Some(w), .. }) else {
    fail("request")
  }
  assert_eq(@batchwitness.verify(src, dst, Some(w)), Ok(()))
  assert_eq(
    @batchwitness.verify(src, dst, Some({ ..w, request: [], })),
    Err(WrongRequest),
  )
  assert_eq(
    @batchwitness.verify(src, dst, Some({ ..w, origins: ["one", "copy"], })),
    Err(WrongOrigins),
  )
  let partial : @batchwitness.Rejection = { target: "ab", missing: ["a"], }
  let bad : @batchwitness.Witness = {
    ..w,
    rejected: [partial, w.rejected[1], w.rejected[2], w.rejected[3]],
  }
  assert_eq(@batchwitness.verify(src, dst, Some(bad)), Err(WrongRejections))
}

///|
test "the independent budget check refuses two individually valid large inputs" {
  let c = inventory(
    [row("r", Array::make(4096, String::make(128, 'x')))],
    domain="u",
  )
  assert_eq(
    @batchwitness.verify(c, c, None),
    Err(ComparisonRefused(PairTooLarge(1048580))),
  )
}
