///|
fn check_loss(
  a : @batchwitness.Catalog,
  b : @batchwitness.Catalog,
  names : ReadOnlyArray[String]?,
) -> Unit raise {
  guard @batchwitness.differences(a, b) is Ok(changes) else {
    fail("comparison")
  }
  assert_eq(changes.lost.map(x => x.request), names)
  assert_eq(@batchwitness.verify(a, b, changes.lost), Ok(()))
  assert_eq(@batchwitness.verify(b, a, changes.gained), Ok(()))
}

///|
test "equal prefixes and later distinct masks cannot undo a lexical tie" {
  let names = ["r0", "r1", "r2", "r3"]
  let masks = [3, 5, 8, 9]
  let targets = Array::makei(4, i => {
    let keep = []
    for j, m in masks {
      if (m & (1 << i)) == 0 {
        keep.push(names[j])
      }
    }
    row(i.to_string(), keep)
  })
  check_loss(
    inventory([row("src", names)]),
    inventory(targets),
    Some(["r0", "r1", "r2"]),
  )
}

///|
test "eight destinations with competing long answers and descending masks" {
  for k in 4..<9 {
    let masks = []
    // First k-1 destinations require distinct names. The remaining block
    // requires one shared name, or a longer set of individual names.
    let group = 256 - (1 << (k - 1))
    masks.push(group)
    for i in 0..<8 {
      masks.push(1 << i)
    }
    let names = Array::makei(masks.length(), i => "a\{i}")
    let dst = Array::makei(8, i => {
      let keep = []
      for j, mask in masks {
        if (mask & (1 << i)) == 0 {
          keep.push(names[j])
        }
      }
      row(i.to_string(), keep)
    })
    let best = ReadOnlyArray::from_array(Array::makei(k, i => names[i]))
    check_loss(inventory([row("src", names)]), inventory(dst), Some(best))
  }
}

///|
test "a later triple wins at the middle name under a common prefix" {
  let names = ["a", "b", "c", "d", "e"]
  let masks = [1, 6, 10, 52, 56]
  let rows = Array::makei(6, i => {
    let xs = []
    for j, mask in masks {
      if (mask & (1 << i)) == 0 {
        xs.push(names[j])
      }
    }
    row(i.to_string(), xs)
  })
  check_loss(
    inventory([row("all", names)]),
    inventory(rows),
    Some(["a", "b", "e"]),
  )
}

///|
test "unique maximum item count with exact pair size" {
  let names = Array::makei(4096, i => (i + 10000).to_string() + "0123456789a")
  names[0] = "10000012345678"
  let rows = Array::makei(8, i => row(i.to_string(), names))
  let a = inventory(rows, domain="bytes-v1")
  assert_eq(a.identifier_bytes(), 524288)
  guard @batchwitness.manifest(a, a) is Ok(m) else { fail("pair") }
  guard @batchwitness.parse_manifest(m.encode()) is Ok(pair) else {
    fail("wire")
  }
  check_loss(pair.before, pair.after, None)
  let result = impact_result(pair.before, pair.after)
  assert_eq(result.full, result.retained)
  assert_eq(result.full.names, 4096)
  assert_eq(result.full.totals.kept.to_string().length(), 1234)
  assert_true(result.full.totals.lost.is_zero())
  assert_true(result.full.totals.gained.is_zero())
  rows[0] = row("00", names)
  let b = inventory(rows, domain="bytes-v1")
  assert_true(@batchwitness.coverage(a, b) is Err(PairTooLarge(1048577)))
  assert_eq(
    @batchwitness.impact(a, b),
    Err(ComparisonRejected(PairTooLarge(1048577))),
  )
}

///|
test "a unique greedy winner needs three picks while two suffice" {
  // g misses 0, 1, 3 and 4. Only a and b can cover all six in two picks.
  let items = ["a", "b", "g", "p", "q", "r", "s", "t", "u"]
  let old = inventory([row("old", items)])
  let rows = []
  for i in 0..<6 {
    let keep = items.filter(x => {
      x != items[i + 3] &&
      x != (if i < 3 { "a" } else { "b" }) &&
      (x != "g" || i == 2 || i == 5)
    })
    rows.push(row(i.to_string(), keep))
  }
  check_loss(old, inventory(rows), Some(["a", "b"]))
  rows.push(row("complete", items))
  check_loss(old, inventory(rows), None)
}

///|
test "shortest length can attain every bound from one through eight" {
  for k in 1..<9 {
    let items = Array::makei(k, i => i.to_string())
    let rows = items.map(x => row(x, items.filter(y => y != x)))
    check_loss(
      inventory([row("all", items)]),
      inventory(rows),
      Some(ReadOnlyArray::from_array(items)),
    )
  }
}

///|
test "254 distinct nontrivial masks and their duplicate names" {
  let items = Array::makei(508, i => (1000 + i).to_string())
  let targets = Array::makei(8, i => {
    let accepted = []
    for j, x in items {
      if ((j % 254 + 1) & (1 << i)) == 0 {
        accepted.push(x)
      }
    }
    row(i.to_string(), accepted)
  })
  check_loss(
    inventory([row("all", items)]),
    inventory(targets),
    Some(["1000", "1253"]),
  )
}

///|
fn wheels(ids : Array[String], newer : Bool) -> @batchwitness.Catalog raise {
  inventory(
    ids.map(id => {
      let items = []
      if id.has_prefix("W") {
        items.push("pywin32")
      }
      if id == "W13" || id == "L13" {
        items.push("pyyaml-ft")
      }
      if newer || (id != "W13" && id != "W14") {
        items.push("ray")
      }
      row(id, items)
    }),
  )
}

///|
test "sampling three targets can shrink a real witness or erase it" {
  let all = ["L11", "L12", "L13", "L14", "W11", "W12", "W13", "W14"]
  let old = wheels(all, false)
  let now = wheels(all, true)
  check_loss(old, now, None)
  check_loss(now, old, Some(["pywin32", "pyyaml-ft", "ray"]))
  guard @batchwitness.differences(old, now) is Ok({ gained: Some(w), .. }) else {
    fail("addition")
  }
  assert_eq(w.origins, ["W13"])
  assert_eq(w.rejected.length(), 8)
  let cut1 = ["L11", "L13", "W13"]
  let cut2 = ["L13", "W12", "W14"]
  check_loss(wheels(cut1, true), wheels(cut1, false), Some(["pywin32", "ray"]))
  check_loss(wheels(cut2, true), wheels(cut2, false), None)
}

///|
test "all structural limits attained together and ninth row refused" {
  let items = "\";\",".repeat(4095) + "\";\""
  let bodies = Array::makei(8, i => {
    "{\"id\":\"\{i}\",\"items\":[" + items + "]}"
  })
  let rows = "[" + bodies.join(",") + "]"
  guard @batchwitness.parse_manifest(document(rows, rows)) is Ok(m) else {
    fail("raw limits")
  }
  assert_eq(m.before.snapshot().length(), 8)
  assert_eq(m.after.snapshot()[7].items, [";"])
  bodies.push("{\"id\":\"8\",\"items\":[]}")
  let ninth = "[" + bodies.join(",") + "]"
  assert_true(
    @batchwitness.parse_manifest(document(ninth, "[]"))
    is Err(InvalidCatalog(Before, TooManyRows(9))),
  )
}

///|
test "packed 8-by-8 catalogs with 4096 distinct names per row" {
  let items = Array::makei(4096, i => (10000 + i).to_string() + "0123456789")
  let a = inventory(Array::makei(8, i => row(i.to_string(), items)))
  let b = inventory(
    Array::makei(8, i => {
      let dst = items.copy()
      dst[i] = "other-\{i}"
      row(i.to_string(), dst)
    }),
  )
  let request = ReadOnlyArray::from_array(Array::makei(8, i => items[i]))
  check_loss(a, b, Some(request))
  check_loss(b, a, Some(["other-0"]))
}
