///|
fn plan(
  old : @batchwitness.Catalog,
  now : @batchwitness.Catalog,
) -> @batchwitness.Plan raise {
  guard @batchwitness.restore(old, now) is Ok(Minimum(p)) else {
    fail("expected repair")
  }
  p
}

///|
test "prefer an optimum within the row limit even if a full row sorts first" {
  let old = inventory([row("s", ["one"])])
  let full = Array::makei(4096, i => i.to_string())
  let a = plan(old, inventory([row("b", []), row("a", full)]))
  let b = plan(old, inventory([row("a", full), row("b", [])]))
  assert_eq(a, b)
  assert_eq(a.additions, 1)
  assert_eq(a.placements[1].add, ["one"])
  assert_true(a.fits_limits())
  let alternative = inventory([row("a", full), row("b", ["one"])])
  assert_true(
    @batchwitness.differences(old, alternative) is Ok({ lost: None, .. }),
  )
}

///|
test "eight existing destinations can each prefer their own distinct owner" {
  let old = inventory(
    Array::makei(8, i => row("s\{i}", ["a\{i}", "b\{i}", "shared"])),
  )
  let now = inventory(Array::makei(8, i => row("t\{i}", ["a\{i}", "b\{i}"])))
  let p = plan(old, now)
  assert_eq(p.additions, 8)
  for i, placement in p.placements {
    assert_eq(placement.assigned, ["s\{i}"])
    assert_eq(placement.add, ["shared"])
  }
  replay_small(old, now, p)
}

///|
test "maximum distinct demand does not collide with the unreachable sentinel" {
  let old = inventory(
    Array::makei(8, i => {
      row("s\{i}", Array::makei(4096, j => (i * 4096 + j).to_string()))
    }),
  )
  let now = inventory([row("destination", [])])
  let p = plan(old, now)
  assert_eq(p.additions, 32768)
  assert_eq(p.placements[0].add.length(), 32768)
  assert_false(p.fits_limits())
}

///|
test "one missing cell repairs two requests that share a name" {
  let old = inventory([
    row("a", ["linux", "ssl"]),
    row("b", ["bsd", "ssl"]),
    row("empty", []),
  ])
  let now = inventory([row("b", ["ssl"]), row("a", ["linux", "bsd"])])
  let p = plan(old, now)
  assert_eq(p.additions, 1)
  assert_eq(p.max_items, 3)
  assert_true(p.fits_limits())
  assert_eq(p.placements[0].target, "a")
  assert_eq(p.placements[0].assigned, ["a", "b"])
  assert_eq(p.placements[0].add, ["ssl"])
  assert_eq(p.placements[1].add, [])
  assert_eq(p.placements[1].assigned, [])
  assert_eq(now.snapshot()[0].items, ["bsd", "linux"])
}

///|
test "repairing a whole catalog can cost more than fixing a witness" {
  let old = inventory([row("a", ["a", "c"]), row("b", ["b", "d"])])
  let now = inventory([row("x", ["a", "b"]), row("y", ["c", "d"])])
  let p = plan(old, now)
  assert_eq(p.additions, 2)
  assert_eq(p.placements[0].add, ["c", "d"])
  assert_eq(p.placements[1].assigned, [])
  assert_eq(p.normalized_bytes, 24)
}

///|
test "an empty destination differs from a destination with one vacant row" {
  let none = inventory([])
  let vacant = inventory([row("v", [])])
  let src = inventory([row("s", ["b", "c", "a"])])
  assert_true(@batchwitness.restore(src, none) is Ok(NoDestination))
  assert_eq(plan(vacant, none).additions, 0)
  assert_eq(plan(none, none).placements, [])
  assert_eq(plan(src, vacant).placements[0].add, ["a", "b", "c"])
  assert_eq(plan(src, src).additions, 0)
  assert_true(
    @batchwitness.restore(none, inventory([], domain="else"))
    is Err(DifferentDomains("tools", "else")),
  )
}

///|
test "unbounded advice exposes exact row and byte constraints" {
  let items = Array::makei(4096, i => i.to_string())
  let c = inventory([row("t", items)])
  let p = plan(inventory([row("s", ["missing"])]), c)
  assert_eq(p.max_items, 4097)
  assert_false(p.fits_limits())
  let large = Array::makei(4096, i => {
    String::make(123, 'a') + (10000 + i).to_string()
  })
  let d = inventory([row("r", large)])
  let e = inventory([row("d", [])])
  let q = plan(d, e)
  assert_eq(q.max_items, 4096)
  assert_eq(q.normalized_bytes, 1048588)
  assert_false(q.fits_limits())
  assert_true(@batchwitness.restore(d, d) is Err(PairTooLarge(1048588)))
}

///|
fn replay_small(
  a : @batchwitness.Catalog,
  b : @batchwitness.Catalog,
  p : @batchwitness.Plan,
) -> Unit raise {
  let rows = b.snapshot()
  let mut edits = 0
  let assigned = []
  assert_eq(rows.length(), p.placements.length())
  for i, patch in p.placements {
    assert_eq(rows[i].id, patch.target)
    for x in patch.add {
      assert_false(rows[i].items.contains(x))
      rows[i].items.push(x)
      edits += 1
    }
    for id in patch.assigned {
      assert_false(assigned.contains(id))
      assigned.push(id)
      guard a.snapshot().filter(r => r.id == id) is [s] else {
        fail("unknown source")
      }
      assert_true(s.items.all(x => rows[i].items.contains(x)))
    }
  }
  assert_eq(
    assigned.length(),
    a.snapshot().filter(r => !r.items.is_empty()).length(),
  )
  assert_eq(edits, p.additions)
  let fixed = inventory(rows)
  let normalized = inventory(a.snapshot())
  assert_eq(
    normalized.identifier_bytes() + fixed.identifier_bytes(),
    p.normalized_bytes,
  )
  assert_true(@batchwitness.differences(a, fixed) is Ok({ lost: None, .. }))
}

///|
test "all three-name families and two targets against direct absent-cell enumeration" {
  let mut count = 0
  for family in 0..<256 {
    let source = []
    let masks = []
    for i in 0..<8 {
      if (family & (1 << i)) != 0 {
        masks.push(i)
        source.push(row(i.to_string(), tiny_names(i)))
      }
    }
    let old = inventory(source)
    for pair in 0..<64 {
      let now = inventory([
        row("x", tiny_names(pair & 7)),
        row("y", tiny_names(pair >> 3)),
      ])
      let mut minimum = 7
      for edit in 0..<64 {
        if (edit & pair) != 0 || edit.popcnt() >= minimum {
          continue
        }
        let union = edit | pair
        if masks.all(m => (m & union) == m || (m & (union >> 3)) == m) {
          minimum = edit.popcnt()
        }
      }
      let p = plan(old, now)
      assert_eq(p.additions, minimum)
      replay_small(old, now, p)
      count += 1
    }
  }
  assert_eq(count, 16384)
}
