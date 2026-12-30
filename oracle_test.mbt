///|
/// A separate representation. Five bits per row, repeated rows permitted.
fn picks(xs : Array[String], bits : Int32) -> Array[String] {
  let out = []
  for i, x in xs {
    if (bits & (1 << i)) != 0 {
      out.push(x)
    }
  }
  out
}

///|
fn direct_five(
  src : Array[Int32],
  dst : Array[Int32],
) -> ReadOnlyArray[String]? {
  let mut best = 0
  for req in 1..<32 {
    if !src.any(r => (r & req) == req) || dst.any(r => (r & req) == req) {
      continue
    }
    if best == 0 || req.popcnt() < best.popcnt() {
      best = req
    } else if req.popcnt() == best.popcnt() {
      // The set containing the first differing name wins the lexical tie.
      let diff = req ^ best
      if (req & (diff & -diff)) != 0 {
        best = req
      }
    }
  }
  if best == 0 {
    None
  } else {
    Some(ReadOnlyArray::from_array(picks(["!", "a", "aa", "z", "~"], best)))
  }
}

///|
fn sampled(rows : Array[Int32]) -> @batchwitness.Catalog raise {
  let input = []
  for i, r in rows {
    let items = picks(["!", "a", "aa", "z", "~"], r)
    items.sort_by((x, y) => y.lexical_compare(x))
    if !items.is_empty() {
      items.push(items[0])
    }
    input.push(row((10 - i).to_string(), items))
  }
  inventory(input)
}

///|
test "2048 pairs of eight rows against direct enumeration with five names" {
  let mut state = 5293
  for _ in 0..<2048 {
    let x = []
    let y = []
    for j in 0..<16 {
      state = state * 16807 % 65537
      if j < 8 {
        x.push(state % 32)
      } else {
        y.push(state % 32)
      }
    }
    let a = sampled(x)
    let b = sampled(y)
    check_loss(a, b, direct_five(x, y))
    check_loss(b, a, direct_five(y, x))
  }
}
