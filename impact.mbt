///|
/// An exact partition of all distinct size-k requests over this vocabulary.
/// Each nonzero change has a reproducible example of this size. Only the
/// first nonzero size in each direction guarantees the earliest request.
#derive(Eq, Debug)
pub struct SizeImpact {
  size : Int32
  possible : @bigint.BigInt
  kept : @bigint.BigInt
  lost : @bigint.BigInt
  gained : @bigint.BigInt
  neither : @bigint.BigInt
  lost_example : ReadOnlyArray[String]?
  gained_example : ReadOnlyArray[String]?
}

///|
/// The eight slices are ordered by size. Totals include all nonempty
/// accepted sizes, up to 4096, even if a slice for that size is absent.
#derive(Eq, Debug)
pub struct ImpactScope {
  names : Int32
  totals : RequestTotals
  lost : Witness?
  gained : Witness?
  by_size : ReadOnlyArray[SizeImpact]
}

///|
/// Full uses the union of observed names. Retained uses their intersection.
/// The latter can expose a split that a single disappearing name obscures.
#derive(Eq, Debug)
pub struct Impact {
  full : ImpactScope
  retained : ImpactScope
}

///|
#derive(Eq, Debug)
pub(all) enum ImpactError {
  ComparisonRejected(CompareError)
  ImpactDisagreement
}

///|
/// A row with a smallest loss of size p supplies a loss at every size from
/// p through its own width. A superset still fails every destination. Use
/// all the names of this projected row, before any mask compression.
fn examples_by_size(src : Catalog, dst : Catalog) -> Array[Array[String]?] {
  let examples : Array[Array[String]?] = Array::make(9, None)
  for row in src.rows {
    guard shortest(row, dst) is Some(seed) else { continue }
    let candidate = seed.copy()
    let mut next = 0
    for k = seed.length(); k <= 8 && k <= row.items.length(); k = k + 1 {
      if k > seed.length() {
        while seed.contains(row.items[next]) {
          next += 1
        }
        candidate.push(row.items[next])
        candidate.sort_by(String::lexical_compare)
        next += 1
      }
      if examples[k] is Some(prev) && !improves(candidate, prev) {
        continue
      }
      examples[k] = Some(candidate.copy())
    }
  }
  examples
}

///|
fn first_example(
  src : Catalog,
  dst : Catalog,
  examples : Array[Array[String]?],
) -> Witness? {
  for example in examples {
    if example is Some(request) {
      return Some(describe_request(src, dst, request))
    }
  }
  None
}

///|
/// Recheck against the original rows. In the retained view, every single
/// requested name must also occur somewhere on the rejecting side.
fn example_matches(
  src : Catalog,
  dst : Catalog,
  common : Bool,
  size : Int32,
  count : @bigint.BigInt,
  candidate : Array[String]?,
) -> Bool {
  guard candidate is Some(items) else { return count.is_zero() }
  if count.compare_int(0) <= 0 || items.length() != size {
    return false
  }
  for i, item in items {
    if (i > 0 && items[i - 1].lexical_compare(item) >= 0) ||
      (common && !dst.rows.any(r => holds(r, item))) {
      return false
    }
  }
  src.rows.any(r => accepts(r, items)) && !dst.rows.any(r => accepts(r, items))
}

///|
fn scope_impact(
  before : Catalog,
  after : Catalog,
  common : Bool,
) -> ImpactScope? {
  let a = if common { retained_catalog(before, after) } else { before }
  let b = if common { retained_catalog(after, before) } else { after }
  let c = count_scope(a, b)
  let totals = c.accepted[0]
  let losses = examples_by_size(a, b)
  let gains = examples_by_size(b, a)
  let lost = first_example(before, after, losses)
  let gained = first_example(after, before, gains)
  if verify(a, b, lost) is Err(_) ||
    verify(b, a, gained) is Err(_) ||
    totals.lost.is_zero() != (lost is None) ||
    totals.gained.is_zero() != (gained is None) {
    return None
  }
  let mut kept_rest = totals.kept
  let mut lost_rest = totals.lost
  let mut gained_rest = totals.gained
  let slices : Array[SizeImpact] = []
  for k in 1..<9 {
    let t = c.accepted[k]
    let neither = c.possible[k] - t.kept - t.lost - t.gained
    if neither.compare_int(0) < 0 ||
      t.kept.compare_int(0) < 0 ||
      (k == 1 && !neither.is_zero()) ||
      !example_matches(before, after, common, k, t.lost, losses[k]) ||
      !example_matches(after, before, common, k, t.gained, gains[k]) {
      return None
    }
    kept_rest -= t.kept
    lost_rest -= t.lost
    gained_rest -= t.gained
    slices.push({
      size: k,
      possible: c.possible[k],
      kept: t.kept,
      lost: t.lost,
      gained: t.gained,
      neither,
      lost_example: losses[k].map(xs => ReadOnlyArray::from_array(xs)),
      gained_example: gains[k].map(xs => ReadOnlyArray::from_array(xs)),
    })
  }
  // A request wider than eight must fit at least one wide row on its
  // accepting side. A request accepted by both needs one on each side.
  let small_a = a.rows.all(r => r.items.length() <= 8)
  let small_b = b.rows.all(r => r.items.length() <= 8)
  if kept_rest.compare_int(0) < 0 ||
    lost_rest.compare_int(0) < 0 ||
    gained_rest.compare_int(0) < 0 ||
    ((small_a || small_b) && !kept_rest.is_zero()) ||
    (small_a && !lost_rest.is_zero()) ||
    (small_b && !gained_rest.is_zero()) {
    return None
  }
  Some({
    names: c.names,
    totals,
    lost,
    gained,
    by_size: ReadOnlyArray::from_array(slices),
  })
}

///|
fn consistent_totals(full : RequestTotals, retained : RequestTotals) -> Bool {
  full.kept == retained.kept &&
  full.lost >= retained.lost &&
  full.gained >= retained.gained
}

///|
/// Count distinct requests and show which changes survive when new and
/// disappearing names are set aside. Neither input is modified. The same
/// validation and raw pair budget as differences apply before filtering.
pub fn impact(before : Catalog, after : Catalog) -> Result[Impact, ImpactError] {
  if compatible_inputs(before, after) is Err(e) {
    return Err(ComparisonRejected(e))
  }
  guard scope_impact(before, after, false) is Some(full) &&
    scope_impact(before, after, true) is Some(retained) else {
    return Err(ImpactDisagreement)
  }
  if !consistent_totals(full.totals, retained.totals) ||
    full.by_size[0].kept != wide(retained.names) ||
    !retained.by_size[0].lost.is_zero() ||
    !retained.by_size[0].gained.is_zero() {
    return Err(ImpactDisagreement)
  }
  for i, x in full.by_size {
    let y = retained.by_size[i]
    if x.kept != y.kept || x.lost < y.lost || x.gained < y.gained {
      return Err(ImpactDisagreement)
    }
  }
  Ok({ full, retained, })
}
