///|
/// Exact numbers of distinct nonempty requests. A request with many
/// supporting rows still contributes only once.
#derive(Eq, Debug)
pub struct RequestTotals {
  kept : @bigint.BigInt
  lost : @bigint.BigInt
  gained : @bigint.BigInt
}

///|
/// Slot 0 of accepted holds totals over *all* nonempty sizes.
/// Slots 1..8 are the individual sizes. possible[0] is never a denominator.
priv struct Counts {
  names : Int32
  accepted : Array[RequestTotals]
  possible : Array[@bigint.BigInt]
}

///|
fn wide(n : Int32) -> @bigint.BigInt {
  @bigint.BigInt::from_int(n)
}

///|
/// First eight binomial coefficients, including zeroes beyond the row.
/// Multiply in arbitrary precision before the exact division by k.
fn choose_sizes(n : Int32) -> Array[@bigint.BigInt] {
  let values = Array::make(9, wide(0))
  values[0] = wide(1)
  for k in 1..<9 {
    if k > n {
      break
    }
    values[k] = values[k - 1] * wide(n - k + 1) / wide(k)
  }
  values
}

///|
/// Each row is one bit, even when its ID also occurs on the other side.
/// The empty subset gives the vocabulary size. Every other entry is at most
/// the size of a single validated row. Only call after compatible_inputs.
fn intersections(a : Catalog, b : Catalog) -> Array[Int32] {
  let rows = a.rows + b.rows
  let seen : Map[String, Int32] = Map([])
  for i, row in rows {
    for token in row.items {
      seen[token] = seen.get_or_default(token, 0) | (1 << i)
    }
  }
  let limit = 1 << rows.length()
  let sizes = Array::make(limit, 0)
  for _, mask in seen {
    sizes[mask] += 1
  }
  // Superset sums count the tokens present on every row in each subset.
  for bit = 1; bit < limit; bit = bit << 1 {
    for subset in 0..<limit {
      if (subset & bit) == 0 {
        sizes[subset] += sizes[subset | bit]
      }
    }
  }
  sizes
}

///|
/// Group intersections of the same size before doing any big-integer work.
/// A coefficient has magnitude below 2^16. Intermediate sums can be negative.
fn union_counts(coeff : Array[Int32]) -> Array[@bigint.BigInt] {
  let sums = Array::make(9, wide(0))
  for m in 1..<coeff.length() {
    if coeff[m] == 0 {
      continue
    }
    let terms = choose_sizes(m)
    terms[0] = (wide(1) << m) - wide(1)
    let weight = wide(coeff[m])
    for k in 0..<9 {
      sums[k] += weight * terms[k]
    }
  }
  sums
}

///|
/// Inclusion-exclusion over the old rows, new rows and combined family.
/// If a request has t supporting rows its weight is 1 - (1 - 1)^t.
fn count_scope(a : Catalog, b : Catalog) -> Counts {
  let sizes = intersections(a, b)
  let old_bits = (1 << a.rows.length()) - 1
  let width = if sizes[0] < MAX_ITEMS { sizes[0] } else { MAX_ITEMS }
  let left = Array::make(width + 1, 0)
  let right = Array::make(width + 1, 0)
  let combined = Array::make(width + 1, 0)
  for subset in 1..<sizes.length() {
    let m = sizes[subset]
    if m == 0 {
      continue
    }
    let sign = if subset.popcnt() % 2 == 1 { 1 } else { -1 }
    combined[m] += sign
    if subset <= old_bits {
      left[m] += sign
    } else if (subset & old_bits) == 0 {
      right[m] += sign
    }
  }
  let before = union_counts(left)
  let after = union_counts(right)
  let either = union_counts(combined)
  let accepted = Array::makei(9, k => RequestTotals::{
    kept: before[k] + after[k] - either[k],
    lost: either[k] - after[k],
    gained: either[k] - before[k],
  })
  { names: sizes[0], accepted, possible: choose_sizes(sizes[0]), }
}

///|
/// Filter already sorted, deduplicated items. Keep row identity, order and
/// even empty rows. The original pair's raw budget must be checked first.
fn retained_catalog(src : Catalog, other : Catalog) -> Catalog {
  let available : Map[String, Bool] = Map([])
  for row in other.rows {
    for name in row.items {
      available[name] = true
    }
  }
  let rows = src.rows.map(r => Row::{
    id: r.id,
    items: r.items.filter(x => available.contains(x)),
  })
  let result = Catalog::{ ..src, rows, }
  { ..result, bytes: normalized_size(result), }
}
