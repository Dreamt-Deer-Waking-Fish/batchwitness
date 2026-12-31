///|
fn impact_result(
  before : @batchwitness.Catalog,
  after : @batchwitness.Catalog,
) -> @batchwitness.Impact raise {
  guard @batchwitness.impact(before, after) is Ok(result) else {
    fail("impact disagreement")
  }
  return result
}

///|
test "a removed singleton does not hide a split or leak into larger retained examples" {
  let a = inventory([row("r", ["d", "b", "a", "c", "a"])])
  let b = inventory([
    row("r", ["b", "c"]),
    row("s", ["c", "d"]),
    row("t", ["e"]),
  ])
  let before = a.snapshot()
  let after = b.snapshot()
  let result = impact_result(a, b)
  assert_eq(result.full.names, 5)
  assert_eq(result.full.lost.map(w => w.request), Some(["a"]))
  assert_eq(result.full.gained.map(w => w.request), Some(["e"]))
  let r = result.retained
  assert_eq(r.names, 3)
  guard r.lost is Some(loss) else { fail("missing loss") }
  assert_eq(loss.request, ["b", "d"])
  assert_eq(loss.origins, ["r"])
  assert_eq(loss.rejected[2].target, "t")
  assert_eq(loss.rejected[2].missing, ["b", "d"])
  assert_eq(r.by_size[1].lost_example, Some(["b", "d"]))
  assert_eq(r.by_size[2].lost_example, Some(["b", "c", "d"]))
  assert_eq(r.by_size[3].lost_example, None)
  assert_eq(r.gained, None)
  assert_eq(r.totals.lost.to_string(), "2")
  assert_eq(a.snapshot(), before)
  assert_eq(b.snapshot(), after)
  let reverse = impact_result(b, a)
  assert_eq(reverse.retained.gained, r.lost)
  assert_eq(reverse.full.gained, result.full.lost)
  assert_eq(reverse.full.lost, result.full.gained)
}

///|
test "nonzero sizes can have a gap and require different sources" {
  let a = inventory([row("x", ["a", "b"]), row("y", ["c", "d", "e", "f"])])
  let b = inventory([
    row("1", ["a"]),
    row("2", ["b"]),
    row("3", ["c", "d", "e"]),
    row("4", ["c", "d", "f"]),
    row("5", ["c", "e", "f"]),
    row("6", ["d", "e", "f"]),
  ])
  let r = impact_result(a, b)
  assert_eq(r.full, r.retained)
  let sizes = r.full.by_size
  assert_eq(sizes[1].lost_example, Some(["a", "b"]))
  assert_eq(sizes[2].lost_example, None)
  assert_eq(sizes[3].lost_example, Some(["c", "d", "e", "f"]))
  assert_eq(r.full.totals.lost.to_string(), "2")
}

///|
test "larger examples are deterministic extensions, not the earliest of that size" {
  let a = inventory([row("s", ["a", "b", "z"])])
  let b = inventory([row("x", ["a"]), row("y", ["b"])])
  let r = impact_result(a, b)
  assert_eq(r.full.by_size[0].lost_example, Some(["z"]))
  assert_eq(r.full.by_size[1].lost_example, Some(["a", "z"]))
  assert_eq(r.retained.by_size[1].lost_example, Some(["a", "b"]))
  assert_eq(r.full.by_size[1].lost.to_string(), "3")
}

///|
test "retain an earlier name even when another missing mask is a strict superset" {
  let a = inventory([row("s", ["a", "b", "c"])])
  let b = inventory([row("x", ["c"]), row("y", ["a"]), row("z", ["a", "b"])])
  let r = impact_result(a, b)
  assert_eq(r.full.lost.map(w => w.request), Some(["a", "c"]))
  assert_eq(r.full.by_size[1].lost.to_string(), "2")
}

///|
test "an empty target has no shared names but a complete loss on the full input" {
  let a = inventory([row("s", ["b", "a"])])
  let b = inventory([])
  let r = impact_result(a, b)
  assert_eq(r.full.lost.map(w => w.request), Some(["a"]))
  assert_eq(r.full.totals.lost.to_string(), "3")
  assert_eq(r.retained.names, 0)
  assert_eq(r.retained.lost, None)
  assert_eq(r.retained.totals.lost.to_string(), "0")
  let vacant = impact_result(inventory([row("s", [])]), b)
  assert_eq(vacant.full, vacant.retained)
  assert_eq(vacant.full.lost, None)
}

///|
test "a ninth item changes totals beyond the eight displayed sizes" {
  let eight = Array::makei(8, i => i.to_string())
  let a = inventory([row("r", eight)])
  let b = inventory([row("r", eight + ["8"])])
  let r = impact_result(a, b)
  assert_eq(r.full.totals.kept.to_string(), "255")
  assert_eq(r.full.totals.gained.to_string(), "256")
  assert_eq(r.full.by_size[7].gained.to_string(), "8")
  assert_eq(r.retained.totals.gained.to_string(), "0")
  assert_eq(r.retained.totals.kept, r.full.totals.kept)
}

///|
test "budget and namespace checks precede name intersection and deduplication" {
  let a = inventory([], domain="x")
  let b = inventory([], domain="X")
  assert_eq(
    @batchwitness.impact(a, b),
    Err(ComparisonRejected(DifferentDomains("x", "X"))),
  )
  let name = "abcdefghijklmnop".repeat(8)
  let raw = inventory([row("r", Array::make(4096, name))])
  assert_eq(
    @batchwitness.impact(raw, raw),
    Err(ComparisonRejected(PairTooLarge(2 * raw.identifier_bytes()))),
  )
}

///|
test "the public impact API exposes exact eight-name results above 64 bits" {
  let names = Array::makei(4096, i => i.to_string())
  let a = inventory([row("source", names)])
  let b = inventory(
    Array::makei(8, i => {
      let items = []
      for j, token in names {
        if j % 8 != i {
          items.push(token)
        }
      }
      row(i.to_string(), items)
    }),
  )
  let r = impact_result(a, b)
  assert_eq(r.full, r.retained)
  let x = r.full.by_size[7]
  assert_eq(x.lost.to_string(), "4722366482869645213696")
  assert_eq(
    x.lost_example,
    Some(["0", "1", "10", "100", "1003", "1005", "1006", "1007"]),
  )
  assert_true(r.full.totals.lost > x.lost)
  assert_eq(r.full.totals.lost.to_string().length(), 1234)
}

///|
test "all 255 nonempty missing masks include exactly one singleton loss" {
  let a = inventory([row("all", Array::makei(255, i => (i + 1).to_string()))])
  let b = inventory(
    Array::makei(8, i => {
      let names = []
      for mask in 1..<256 {
        if (mask & (1 << i)) == 0 {
          names.push(mask.to_string())
        }
      }
      row(i.to_string(), names)
    }),
  )
  let r = impact_result(a, b)
  assert_eq(r.full.by_size[0].lost.to_string(), "1")
  assert_eq(r.full.by_size[0].lost_example, Some(["255"]))
  assert_eq(r.retained.names, 254)
  assert_eq(r.retained.by_size[0].lost_example, None)
  assert_eq(r.retained.by_size[1].lost_example, Some(["1", "254"]))
  // Ordered mask pairs covering all 8 bits have three choices per bit.
  // Remove pairs using the full mask, then forget the order of the pair.
  assert_eq(r.retained.by_size[1].lost.to_string(), "3025")
}
