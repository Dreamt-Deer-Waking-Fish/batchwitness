///|
test "one oversized row wins over two even if both insertions are longer" {
  let left = Array::makei(4094, i => i.to_string())
  let center = Array::makei(4095, i => i.to_string())
  let right = center.copy()
  left.push("a")
  left.push("b")
  center.push("alpha")
  right.push("bravo")
  let a = inventory([row("A", ["a", "alpha"]), row("B", ["b", "bravo"])])
  let b = inventory([row("x", left), row("y", center), row("z", right)])
  let p = plan(a, b)
  assert_eq(p.additions, 2)
  assert_eq(p.max_items, 4098)
  assert_eq(p.placements[0].add, ["alpha", "bravo"])
  assert_false(p.fits_rows())
}

///|
test "a raw duplicate frees the last two replay bytes after normalization" {
  let a = inventory([row("s", ["zz", "zz"])])
  let xs = Array::makei(4096, i => {
    String::make(123, 'p') + (10000 + i).to_string()
  })
  let ys = xs.copy()
  ys[0] = String::make(110, 'q')
  let b = inventory([row("v", []), row("x", xs), row("y", ys)])
  assert_eq(a.identifier_bytes() + b.identifier_bytes(), 1048576)
  let p = plan(a, b)
  assert_eq(p.placements[0].add, ["zz"])
  assert_eq(p.normalized_bytes, 1048576)
  assert_true(p.fits_limits())
  let fixed = b.snapshot()
  fixed[0].items.push("zz")
  let c = inventory(fixed)
  assert_true(@batchwitness.coverage(a, c) is Err(_))
  check_loss(inventory(a.snapshot()), c, None)
}

///|
test "a 4098-cell tie splits across rows, then fewer bytes win" {
  let a = Array::makei(2049, i => "a\{i}")
  let b = Array::makei(2049, i => "b\{i}")
  let old = inventory([row("A", a), row("B", b)])
  let now = inventory([row("x", []), row("y", [])])
  let p = plan(old, now)
  assert_eq(p.additions, 4098)
  assert_true(p.fits_rows() && p.fits_bytes())
  assert_eq(p.max_items, 2049)
  assert_eq(p.placements[1].assigned, ["A"])
  replay_small(old, now, p)
  let one = inventory([row("s", ["a", "longname"])])
  let two = inventory([row("x", ["a"]), row("y", ["longname"])])
  let q = plan(one, two)
  assert_eq(q.additions, 1)
  assert_eq(q.placements[1].add, ["a"])
  assert_eq(
    q.normalized_bytes,
    one.identifier_bytes() + two.identifier_bytes() + 1,
  )
}

///|
test "empty rows, duplicate items, and the number of overfull destinations" {
  let a = inventory([
    row("A", []),
    row("B", ["one", "one"]),
    row("C", []),
    row("D", ["two"]),
  ])
  let b = inventory([row("z", ["outside"]), row("a", ["outside"])])
  replay_small(a, b, plan(a, b))
  let p = plan(inventory([]), b)
  assert_eq(p.max_items, 1)
  assert_eq(p.additions, 0)
  let items = Array::makei(4096, i => i.to_string())
  let full = inventory([row("x", items), row("y", items)])
  let result = plan(a, full)
  assert_eq(result.max_items, 4098)
  assert_eq(result.placements[0].assigned, ["B", "D"])
  assert_eq(result.placements[1].assigned, [])
}

///|
test "a more expensive plan can also rescue the byte budget" {
  let long_name = String::make(128, 'z')
  let a = inventory([row("s", ["a", "b", long_name])])
  let xs = Array::makei(4096, i => {
    String::make(123, 'p') + (10000 + i).to_string()
  })
  let ys = Array::makei(4093, i => xs[i])
  ys.push(String::make(106, 'q'))
  let b = inventory([
    row("x", ["a", "b"]),
    row("y", [long_name]),
    row("v", []),
    row("r", xs),
    row("s", ys),
  ])
  assert_eq(a.identifier_bytes() + b.identifier_bytes(), 1048574)
  let p = plan(a, b)
  assert_eq(p.additions, 1)
  assert_true(p.fits_rows())
  assert_false(p.fits_bytes())
  assert_eq(p.normalized_bytes, 1048702)
  let alternative = b.snapshot()
  alternative[4].items.push("a")
  alternative[4].items.push("b")
  check_loss(a, inventory(alternative), None)
}

///|
test "a one-byte tie breaker saves the normalized pair at exactly one MiB" {
  // 10 domain bytes + 6 row IDs (including the empty destination) + 18
  // named item bytes + 8191*128 filler bytes + 93 = 1048575 input bytes.
  let a = inventory([row("s", ["a", "longname"])])
  let xs = Array::makei(4096, i => {
    String::make(123, 'p') + (10000 + i).to_string()
  })
  let ys = xs.copy()
  for length in [93, 94] {
    ys[0] = String::make(length, 'q')
    let b = inventory([
      row("x", ["a"]),
      row("y", ["longname"]),
      row("v", []),
      row("r", xs),
      row("s", ys),
    ])
    let p = plan(a, b)
    assert_eq(p.additions, 1)
    assert_eq(p.normalized_bytes, 1048576 + length - 93)
    assert_true(p.fits_rows())
    assert_eq(p.fits_bytes(), length == 93)
    assert_eq(p.placements[4].target, "y")
    assert_eq(p.placements[4].add, ["a"])
    if length == 93 {
      replay_small(a, b, p)
    }
  }
}

///|
test "all nonzero source membership masks preserve distinct overlapping rows" {
  let rows = []
  for i in 0..<8 {
    let items = []
    for mask in 1..<256 {
      if (mask & (1 << i)) != 0 {
        items.push(mask.to_string())
      }
    }
    rows.push(row((8 - i).to_string(), items))
  }
  let old = inventory(rows)
  let now = inventory([row("x", ["255", "outside"]), row("y", ["outside"])])
  let p = plan(old, now)
  assert_eq(p.additions, 254)
  assert_eq(p.placements[0].assigned.length(), 8)
  replay_small(old, now, p)
}

///|
test "avoiding an oversized row beats inserting a shorter name" {
  let full = Array::makei(4095, i => i.to_string())
  let spare = Array::makei(4094, i => i.to_string())
  full.push("zzzz")
  spare.push("a")
  let a = inventory([row("s", ["zzzz", "a"])])
  let b = inventory([row("x", full), row("y", spare)])
  let p = plan(a, b)
  assert_eq(p.additions, 1)
  assert_true(p.fits_limits())
  assert_eq(p.placements[1].add, ["zzzz"])
  replay_small(a, b, p)
}

///|
test "duplicates are distinct obligations but missing cells count once" {
  let input = Array::makei(8, i => row(i.to_string(), ["same", "same"]))
  let a = inventory(input)
  let b = inventory([row("a", []), row("b", []), row("c", [])])
  let p = plan(a, b)
  assert_eq(p.additions, 1)
  assert_eq(p.placements[0].assigned.length(), 8)
  assert_eq(p.placements[0].add, ["same"])
  assert_eq(p.normalized_bytes, 57)
  assert_eq(p.placements[2].assigned, [])
}

///|
test "all 512 three-destination tables against all 81 explicit assignments" {
  let src = [3, 5, 6, 3]
  let a = inventory(
    Array::makei(4, i => row(i.to_string(), tiny_names(src[i]))),
  )
  for code in 0..<512 {
    let dst = [code & 7, (code >> 3) & 7, code >> 6]
    let b = inventory(
      Array::makei(3, i => row(i.to_string(), tiny_names(dst[i]))),
    )
    let mut score = 10000000
    let mut winners = []
    for allocation in 0..<81 {
      let mut t = allocation
      let mask = [0, 0, 0]
      let required = [0, 0, 0]
      for i, r in src {
        let j = t % 3
        t = t / 3
        mask[j] = mask[j] | (1 << i)
        required[j] = required[j] | r
      }
      let mut edits = 0
      let mut bytes = 0
      for j, d in dst {
        let missing = required[j] & d.lnot()
        edits += missing.popcnt()
        bytes += missing.popcnt() + ((missing & 2) >> 1)
      }
      // At most 9 edits, 12 bytes. Reverse target priority in base 16.
      let candidate = (((edits * 16 + bytes) * 16 + mask[2]) * 16 + mask[1]) *
        16 +
        mask[0]
      if candidate < score {
        score = candidate
        winners = mask
      }
    }
    let result = plan(a, b)
    for i, p in result.placements {
      let ids = picks(["0", "1", "2", "3"], winners[i])
      assert_eq(p.assigned, ReadOnlyArray::from_array(ids))
    }
    replay_small(a, b, result)
  }
}

///|
test "cell minimum still wins if a costlier split would be reusable" {
  let common = ["shared"]
  let x = Array::makei(2048, i => "a\{i}")
  let y = Array::makei(2048, i => "b\{i}")
  x.push(common[0])
  y.push(common[0])
  let a = inventory([row("x", x), row("y", y)])
  let b = inventory([row("a", []), row("b", [])])
  let p = plan(a, b)
  assert_eq(p.additions, 4097)
  assert_false(p.fits_rows())
  assert_true(p.fits_bytes())
  assert_eq(p.max_items, 4097)
  // A two-row split with 4098 additions preserves everything.
  let split = inventory([row("a", x), row("b", y)])
  check_loss(a, split, None)
}
