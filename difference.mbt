///|
/// Every target row, with *all* requested names missing from that row.
#derive(Eq, Debug)
pub(all) struct Rejection {
  target : String
  missing : ReadOnlyArray[String]
}

///|
/// A portable, untrusted claim. Names and row IDs are in lexical order.
/// Every destination must have a nonempty list of all missing names.
#derive(Eq, Debug)
pub(all) struct Witness {
  request : ReadOnlyArray[String]
  origins : ReadOnlyArray[String]
  rejected : ReadOnlyArray[Rejection]
}

///|
/// A generated result is read-only. Individual Witness values remain
/// constructible so consumers can independently replay a claim.
#derive(Eq, Debug)
pub struct Changes {
  lost : Witness?
  gained : Witness?
}

///|
/// Prefer smaller cardinality, breaking ties by lexicographic tuple order.
fn improves(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return a.length() < b.length()
  }
  for i, x in a {
    let d = x.lexical_compare(b[i])
    if d != 0 {
      return d < 0
    }
  }
  false
}

///|
/// Test the extended tuple before copying a potentially losing prefix.
fn better_extension(
  previous : Array[String],
  item : String,
  best : Array[String],
) -> Bool {
  if previous.length() + 1 != best.length() {
    return previous.length() + 1 < best.length()
  }
  for i, x in previous {
    let cmp = x.lexical_compare(best[i])
    if cmp != 0 {
      return cmp < 0
    }
  }
  item.lexical_compare(best[previous.length()]) < 0
}

///|
/// Only called after compatible_inputs, which caps the target at eight rows.
/// dp[s] is the best sorted prefix reaching the exact rejection mask s.
/// A new mask includes all old bits, so a descending loop visits each item
/// at most once per solution. Within a mask only its first name is needed.
fn shortest(row : Row, dst : Catalog) -> Array[String]? {
  if row.items.is_empty() {
    return None
  }
  if dst.rows.is_empty() {
    return Some([row.items[0]])
  }
  if dst.rows.any(d => covered_by(row, d)) {
    return None
  }
  let full = (1 << dst.rows.length()) - 1
  let dp : Array[Array[String]?] = Array::make(full + 1, None)
  dp[0] = Some([])
  let seen = Array::make(full + 1, false)
  for name in row.items {
    let mut mask = 0
    for i, d in dst.rows {
      if !holds(d, name) {
        mask = mask | (1 << i)
      }
    }
    if mask == 0 || seen[mask] {
      continue
    }
    if mask == full {
      return Some([name])
    }
    seen[mask] = true
    for s = full - 1; s >= 0; s = s - 1 {
      let next = s | mask
      if next == s {
        continue
      }
      guard dp[s] is Some(previous) else { continue }
      if dp[next] is Some(best) && !better_extension(previous, name, best) {
        continue
      }
      let path = previous.copy()
      path.push(name)
      dp[next] = Some(path)
    }
  }
  dp[full]
}

///|
fn difference(src : Catalog, dst : Catalog) -> Witness? {
  let mut answer : Array[String]? = None
  for row in src.rows {
    guard shortest(row, dst) is Some(candidate) else { continue }
    if answer is Some(best) && !improves(candidate, best) {
      continue
    }
    answer = Some(candidate)
  }
  guard answer is Some(request) else { return None }
  let origins = ReadOnlyArray::from_iter(
    src.rows.iter().filter(r => accepts(r, request)).map(r => r.id),
  )
  let rejected : ReadOnlyArray[Rejection] = ReadOnlyArray::from_iter(
    dst.rows
    .iter()
    .map(d => {
      let missing = ReadOnlyArray::from_iter(
        request.iter().filter(x => !holds(d, x)),
      )
      { target: d.id, missing, }
    }),
  )
  Some({ request: ReadOnlyArray::from_array(request), origins, rejected, })
}

///|
/// Return one globally shortest request per changed direction, never a sample
/// of arbitrarily chosen rows. None means inclusion in the indicated direction.
pub fn differences(
  before : Catalog,
  after : Catalog,
) -> Result[Changes, CompareError] {
  if compatible_inputs(before, after) is Err(err) {
    return Err(err)
  }
  Ok({ lost: difference(before, after), gained: difference(after, before), })
}
