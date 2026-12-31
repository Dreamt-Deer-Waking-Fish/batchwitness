///|
/// A deliberately different model: each bit names one item, not one row.
/// Enumerate requests directly and test containment against every raw row.
fn item_vocabulary() -> Array[String] {
  ["!", "A", "B", "a", "aa", "ab", "v", "x", "~", "~!", "~a", "~~"]
}

///|
fn as_inventory(rows : Array[Int32]) -> @batchwitness.Catalog raise {
  let vocab = item_vocabulary()
  let input = []
  for i, bits in rows {
    let names = picks(vocab, bits)
    names.rev_in_place()
    if !names.is_empty() {
      names.push(names[0])
    }
    input.push(row(i.to_string(), names))
  }
  input.rev_in_place()
  inventory(input)
}

///|
fn earlier_bits(best : Int32, req : Int32) -> Int32 {
  if best == 0 || req.popcnt() < best.popcnt() {
    return req
  }
  let differing = req ^ best
  if req.popcnt() == best.popcnt() && (req & (differing & -differing)) != 0 {
    return req
  }
  best
}

///|
fn check_direct_example(
  src : Array[Int32],
  dst : Array[Int32],
  universe : Int32,
  k : Int32,
  count : Int32,
  example : ReadOnlyArray[String]?,
) -> Unit raise {
  if count == 0 {
    assert_eq(example, None)
    return
  }
  guard example is Some(request) else { fail("missing example") }
  let vocab = item_vocabulary()
  let mut bits = 0
  for i, name in vocab {
    if request.contains(name) {
      bits = bits | (1 << i)
    }
  }
  assert_eq(request, ReadOnlyArray::from_array(picks(vocab, bits)))
  assert_eq(bits.popcnt(), k)
  assert_eq(bits & universe, bits)
  assert_true(src.any(row => (row & bits) == bits))
  assert_false(dst.any(row => (row & bits) == bits))
}

///|
fn check_direct_witness(
  src : Array[Int32],
  dst : Array[Int32],
  bits : Int32,
  claim : @batchwitness.Witness?,
  example : ReadOnlyArray[String]?,
) -> Unit raise {
  if bits == 0 {
    assert_eq(claim, None)
    return
  }
  guard claim is Some(w) else { fail("missing first witness") }
  let vocab = item_vocabulary()
  assert_eq(w.request, ReadOnlyArray::from_array(picks(vocab, bits)))
  assert_eq(example, Some(w.request))
  let origins = []
  for i, row in src {
    if (row & bits) == bits {
      origins.push(i.to_string())
    }
  }
  assert_eq(w.origins, ReadOnlyArray::from_array(origins))
  assert_eq(w.rejected.length(), dst.length())
  for i, row in dst {
    let missing = bits ^ (bits & row)
    assert_true(missing != 0)
    assert_eq(w.rejected[i].target, i.to_string())
    assert_eq(
      w.rejected[i].missing,
      ReadOnlyArray::from_array(picks(vocab, missing)),
    )
  }
}

///|
fn check_direct_scope(
  a : Array[Int32],
  b : Array[Int32],
  universe : Int32,
  scope : @batchwitness.ImpactScope,
) -> Unit raise {
  assert_eq(scope.names, universe.popcnt())
  let buckets = Array::makei(item_vocabulary().length() + 1, _ => {
    Array::make(4, 0)
  })
  let mut lost = 0
  let mut gained = 0
  // Enumerate every nonempty subset, including those accepted by neither.
  for req = universe; req > 0; req = (req - 1) & universe {
    let old = a.any(row => (row & req) == req)
    let now = b.any(row => (row & req) == req)
    let bucket = (if old { 1 } else { 0 }) + (if now { 2 } else { 0 })
    buckets[req.popcnt()][bucket] += 1
    buckets[0][bucket] += 1
    if bucket == 1 {
      lost = earlier_bits(lost, req)
    } else if bucket == 2 {
      gained = earlier_bits(gained, req)
    }
  }
  assert_eq(scope.by_size.length(), 8)
  check_direct_witness(
    a,
    b,
    lost,
    scope.lost,
    if lost == 0 {
      None
    } else {
      scope.by_size[lost.popcnt() - 1].lost_example
    },
  )
  check_direct_witness(
    b,
    a,
    gained,
    scope.gained,
    if gained == 0 {
      None
    } else {
      scope.by_size[gained.popcnt() - 1].gained_example
    },
  )
  assert_true(scope.totals.kept.equal_int(buckets[0][3]))
  assert_true(scope.totals.lost.equal_int(buckets[0][1]))
  assert_true(scope.totals.gained.equal_int(buckets[0][2]))
  for i, s in scope.by_size {
    let k = i + 1
    let v = buckets[k]
    assert_eq(s.size, k)
    assert_true(s.possible.equal_int(v[0] + v[1] + v[2] + v[3]))
    assert_true(s.neither.equal_int(v[0]))
    assert_true(s.lost.equal_int(v[1]))
    assert_true(s.gained.equal_int(v[2]))
    assert_true(s.kept.equal_int(v[3]))
    check_direct_example(a, b, universe, k, v[1], s.lost_example)
    check_direct_example(b, a, universe, k, v[2], s.gained_example)
  }
}

///|
fn check_direct_pair(a : Array[Int32], b : Array[Int32]) -> Unit raise {
  let result = impact_result(as_inventory(a), as_inventory(b))
  let left = a.fold(init=0, (acc, x) => acc | x)
  let right = b.fold(init=0, (acc, x) => acc | x)
  check_direct_scope(a, b, left | right, result.full)
  check_direct_scope(a, b, left & right, result.retained)
}

///|
test "all 256 ordered pairs of two-name row families" {
  let family = (mask : Int32) => {
    [0, 1, 2, 3].filter(i => (mask & (1 << i)) != 0)
  }
  for x in 0..<16 {
    for y in 0..<16 {
      check_direct_pair(family(x), family(y))
    }
  }
}

///|
test "all 81 row counts, empty and duplicate rows, and a first change at size eight" {
  for i in 0..<9 {
    for j in 0..<9 {
      let a = Array::makei(i, k => (k * 73 + j * 29) % 512)
      let b = Array::makei(j, k => (k * 17 + i * 31) % 512)
      check_direct_pair(a, b)
    }
  }
  let all = [0, 255, 0, 255, 0, 255, 0, 255]
  let split = Array::makei(8, i => 255 ^ (1 << i))
  check_direct_pair(all, split)
  check_direct_pair(split, all)
  check_direct_pair([511, 511, 128, 0, 0, 0, 0, 0], split)
}

///|
test "all nonempty subsets through size twelve, including tails beyond eight" {
  // 4095 is the complete twelve-name row. One side can lose only its
  // private names, or both sides can split shared names in different ways.
  check_direct_pair([4095], [255])
  check_direct_pair([255], [4095])
  check_direct_pair([4094, 4093], [4091, 4087])
  check_direct_pair([4095, 4095], [4095, 0])
}

///|
test "5000 distinct seeded pairs, up to nine names, versus direct containment" {
  let mut state = 5293
  let next = fn() {
    state = state * 16807 % 65537
    state
  }
  let seen : Map[String, Bool] = Map([])
  for _ in 0..<6000 {
    let limit = 1 << (5 + next() % 5)
    let a = Array::makei(1 + next() % 4, _ => next() % limit)
    let b = Array::makei(1 + next() % 4, _ => next() % limit)
    let key = a.map(x => x.to_string()).join(",") +
      "/" +
      b.map(x => x.to_string()).join(",")
    if seen.contains(key) {
      continue
    }
    seen[key] = true
    check_direct_pair(a, b)
    if seen.length() == 5000 {
      break
    }
  }
  assert_eq(seen.length(), 5000)
}
