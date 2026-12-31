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
/// Within a source row, increasing integer positions are already lexical ranks.
/// On equal total lengths only the prefix can improve a tie. After identical
/// prefixes the appended name is the latest processed name, hence never earlier.
fn earlier_prefix(
  paths : Array[Int32],
  a : Int32,
  b : Int32,
  n : Int32,
) -> Bool {
  for i in 0..<n {
    if paths[a + i] != paths[b + i] {
      return paths[a + i] < paths[b + i]
    }
  }
  false
}

///|
/// Only called after compatible_inputs, which caps the target at eight rows.
/// The slice at s * width holds the best prefix for exact rejection mask s.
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
  guard dst.rows.length() <= 8 else { panic() }
  let full = (1 << dst.rows.length()) - 1
  let width = dst.rows.length()
  let paths = Array::make((full + 1) * width, 0)
  let lengths = Array::make(full + 1, width + 1)
  lengths[0] = 0
  let seen = Array::make(full + 1, false)
  // Each cursor advances at most once per target item across this source.
  let cursors = Array::make(dst.rows.length(), 0)
  for rank, name in row.items {
    let mut mask = 0
    for i, d in dst.rows {
      let mut j = cursors[i]
      let mut present = false
      while j < d.items.length() {
        let cmp = d.items[j].lexical_compare(name)
        if cmp >= 0 {
          present = cmp == 0
          break
        }
        j += 1
      }
      cursors[i] = if present { j + 1 } else { j }
      if !present {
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
      let n = lengths[s]
      if n >= width || n + 1 > lengths[next] {
        continue
      }
      // An incomplete path as long as an existing solution needs another item.
      if next != full && n + 1 >= lengths[full] {
        continue
      }
      let from = s * width
      let dest = next * width
      if n + 1 == lengths[next] && !earlier_prefix(paths, from, dest, n) {
        continue
      }
      for i in 0..<n {
        paths[dest + i] = paths[from + i]
      }
      paths[dest + n] = rank
      lengths[next] = n + 1
    }
  }
  if lengths[full] > width {
    return None
  }
  Some(Array::makei(lengths[full], i => row.items[paths[full * width + i]]))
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
  Some(describe_request(src, dst, request))
}

///|
/// Evidence always names every supporting source and every destination,
/// even for a request found in a projection of the original catalogs.
fn describe_request(
  src : Catalog,
  dst : Catalog,
  request : Array[String],
) -> Witness {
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
  { request: ReadOnlyArray::from_array(request), origins, rejected, }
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
