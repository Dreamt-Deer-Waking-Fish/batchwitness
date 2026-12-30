///|
/// A placement assigns each nonempty source row to exactly one destination.
/// A vacant destination may receive additions. Targets are never created.
#derive(Eq, Debug)
pub struct Placement {
  target : String
  assigned : ReadOnlyArray[String]
  add : ReadOnlyArray[String]
}

///|
/// The minimum number of absent (target, name) cells to fill, without
/// charging for real installation or imposing output capacity constraints.
#derive(Eq, Debug)
pub struct Plan {
  additions : Int32
  placements : ReadOnlyArray[Placement]
  max_items : Int32
  normalized_bytes : Int32
}

///|
pub fn Plan::fits_rows(self : Plan) -> Bool {
  self.max_items <= MAX_ITEMS
}

///|
pub fn Plan::fits_bytes(self : Plan) -> Bool {
  self.normalized_bytes <= PAIR_BUDGET
}

///|
/// Replay uses normalized snapshots on both sides.
pub fn Plan::fits_limits(self : Plan) -> Bool {
  self.fits_rows() && self.fits_bytes()
}

///|
#derive(Eq, Debug)
pub(all) enum Restoration {
  NoDestination
  Minimum(Plan)
}

///|
/// Lexicographically minimize edits, then oversized rows, then extra bytes.
#derive(Eq)
priv struct Cost {
  entries : Int32
  overflow : Int32
  bytes : Int32
}

///|
fn cheaper(x : Cost, y : Cost) -> Bool {
  if x.entries != y.entries {
    return x.entries < y.entries
  }
  if x.overflow != y.overflow {
    return x.overflow < y.overflow
  }
  x.bytes < y.bytes
}

///|
/// Count the names and bytes contributed by each assigned subset of sources.
/// A name is free if present or if every owning row is unassigned.
fn subset_costs(
  histogram : Array[Int32],
  weights : Array[Int32],
  owners : Map[String, Int32],
  target : Row,
) -> Array[Cost] {
  let sums = histogram.copy()
  let mass = weights.copy()
  for name in target.items {
    if owners.get(name) is Some(mask) {
      sums[mask] -= 1
      mass[mask] -= name.length()
    }
  }
  let limit = sums.length()
  for bit = 1; bit < limit; bit = bit << 1 {
    for s in 0..<limit {
      if (s & bit) != 0 {
        sums[s] += sums[s ^ bit]
        mass[s] += mass[s ^ bit]
      }
    }
  }
  let all = limit - 1
  Array::makei(limit, s => {
    let entries = sums[all] - sums[all ^ s]
    let overflow = if target.items.length() + entries > MAX_ITEMS {
      1
    } else {
      0
    }
    { entries, overflow, bytes: mass[all] - mass[all ^ s], }
  })
}

///|
fn normalized_size(c : Catalog) -> Int32 {
  let mut n = c.domain.length()
  for r in c.rows {
    n += r.id.length()
    for x in r.items {
      n += x.length()
    }
  }
  n
}

///|
/// Minimize additions, oversized row count, then added bytes. A tie uses the smallest
/// last-target bit mask, then the smallest penultimate mask, and so on.
pub fn restore(
  before : Catalog,
  after : Catalog,
) -> Result[Restoration, CompareError] {
  if compatible_inputs(before, after) is Err(e) {
    return Err(e)
  }
  let src = before.rows.filter(r => !r.items.is_empty())
  if after.rows.is_empty() && !src.is_empty() {
    return Ok(NoDestination)
  }
  // This algorithm has an independent exponential budget even if the
  // container's capacity is increased in a future format.
  guard src.length() <= 8 && after.rows.length() <= 8 else { panic() }
  let limit = 1 << src.length()
  let owners : Map[String, Int32] = Map([])
  for i, r in src {
    for x in r.items {
      owners[x] = owners.get_or_default(x, 0) | (1 << i)
    }
  }
  let hist = Array::make(limit, 0)
  let weights = Array::make(limit, 0)
  for name, mask in owners {
    hist[mask] += 1
    weights[mask] += name.length()
  }
  // Assigning everything to one row is always an option for our primary
  // objective, so at most the entire distinct universe need be added.
  let infinity : Cost = { entries: owners.length() + 1, overflow: 0, bytes: 0, }
  let mut best = Array::make(limit, infinity)
  best[0] = { entries: 0, overflow: 0, bytes: 0, }
  let prev = []
  for d in after.rows {
    let costs = subset_costs(hist, weights, owners, d)
    let next = Array::make(limit, infinity)
    let choice = Array::make(limit, 0)
    for covered in 0..<limit {
      let mut sub = covered
      while true {
        let old = best[covered ^ sub]
        let here = costs[sub]
        let candidate : Cost = {
          entries: old.entries + here.entries,
          overflow: old.overflow + here.overflow,
          bytes: old.bytes + here.bytes,
        }
        if cheaper(candidate, next[covered]) ||
          (candidate == next[covered] && sub < choice[covered]) {
          next[covered] = candidate
          choice[covered] = sub
        }
        if sub == 0 {
          break
        }
        sub = (sub - 1) & covered
      }
    }
    prev.push(choice)
    best = next
  }
  let assignment = Array::make(after.rows.length(), 0)
  let mut rest = limit - 1
  for i = after.rows.length() - 1; i >= 0; i = i - 1 {
    let sub = prev[i][rest]
    assignment[i] = sub
    rest = rest ^ sub
  }
  let base_bytes = normalized_size(before) + normalized_size(after)
  let mut normalized_bytes = base_bytes
  let mut wide = 0
  let mut max_items = 0
  let placements = []
  let mut count = 0
  for i, d in after.rows {
    let sub = assignment[i]
    let ids = []
    for j, r in src {
      if (sub & (1 << j)) != 0 {
        ids.push(r.id)
      }
    }
    let names = []
    if sub != 0 {
      for x, mask in owners {
        if (mask & sub) != 0 && !holds(d, x) {
          names.push(x)
          normalized_bytes += x.length()
        }
      }
    }
    names.sort_by(String::lexical_compare)
    count += names.length()
    let width = d.items.length() + names.length()
    if width > MAX_ITEMS {
      wide += 1
    }
    if width > max_items {
      max_items = width
    }
    placements.push(Placement::{
      target: d.id,
      assigned: ReadOnlyArray::from_array(ids),
      add: ReadOnlyArray::from_array(names),
    })
  }
  // No search truncation. Every nonempty source is assigned exactly once.
  let actual : Cost = {
    entries: count,
    overflow: wide,
    bytes: normalized_bytes - base_bytes,
  }
  guard rest == 0 && actual == best[limit - 1] else { panic() }
  Ok(
    Minimum({
      additions: count,
      placements: ReadOnlyArray::from_array(placements),
      max_items,
      normalized_bytes,
    }),
  )
}
