///|
/// Admissibility is separate from the relation. A valid input over 512 KiB
/// cannot be paired with itself under this two-input resource limit.
pub const PAIR_BUDGET : Int32 = 1048576

///|
/// Comparisons charge both raw snapshots, including both domain names.
#derive(Eq, Debug)
pub(all) enum CompareError {
  DifferentDomains(String, String)
  PairTooLarge(Int32)
  MatrixTooWide(Int32)
}

///|
fn compatible_inputs(a : Catalog, b : Catalog) -> Result[Unit, CompareError] {
  if a.domain != b.domain {
    return Err(DifferentDomains(a.domain, b.domain))
  }
  if a.bytes > PAIR_BUDGET - b.bytes {
    return Err(PairTooLarge(a.bytes + b.bytes))
  }
  // Also defend the solver if the catalog storage limit ever increases.
  if a.rows.length() > 8 || b.rows.length() > 8 {
    return Err(MatrixTooWide(8))
  }
  Ok(())
}

///|
/// All destination rows covering a source row, or a reason no match is listed.
/// A vacant source contributes no nonempty request, even with no destination.
#derive(Eq, Debug)
pub(all) enum Route {
  Vacant(String)
  Fits(String, ReadOnlyArray[String])
  Stranded(String)
}

///|
#derive(Eq, Debug)
pub(all) enum Relation {
  Equivalent
  Expanded
  Reduced
  Incomparable
}

///|
/// A detached record of both directions in ASCII row order.
#derive(Eq, Debug)
pub struct Coverage {
  relation : Relation
  forward : ReadOnlyArray[Route]
  backward : ReadOnlyArray[Route]
}

///|
/// Both rows are in strict lexical order, so a single forward scan suffices.
fn covered_by(src : Row, dst : Row) -> Bool {
  let mut j = 0
  for i, name in src.items {
    if dst.items.length() - j < src.items.length() - i {
      return false
    }
    while j < dst.items.length() && dst.items[j].lexical_compare(name) < 0 {
      j += 1
    }
    if j == dst.items.length() || dst.items[j] != name {
      return false
    }
    j += 1
  }
  true
}

///|
fn routes(src : Catalog, dst : Catalog) -> ReadOnlyArray[Route] {
  ReadOnlyArray::from_iter(
    src.rows
    .iter()
    .map(r => {
      if r.items.is_empty() {
        Vacant(r.id)
      } else {
        let ids = ReadOnlyArray::from_iter(
          dst.rows.iter().filter(d => covered_by(r, d)).map(d => d.id),
        )
        if ids.is_empty() {
          Stranded(r.id)
        } else {
          Fits(r.id, ids)
        }
      }
    }),
  )
}

///|
fn complete(rs : ReadOnlyArray[Route]) -> Bool {
  rs.all(r => !(r is Stranded(_)))
}

///|
/// Compare the accepted requests of old and new inventories. Every nonempty
/// source row is itself a legal request and includes its own subrequests.
/// Thus testing full rows decides inclusion without enumerating subsets.
pub fn coverage(
  before : Catalog,
  after : Catalog,
) -> Result[Coverage, CompareError] {
  if compatible_inputs(before, after) is Err(err) {
    return Err(err)
  }
  let forward = routes(before, after)
  let backward = routes(after, before)
  let relation : Relation = match (complete(forward), complete(backward)) {
    (true, true) => Equivalent
    (true, false) => Expanded
    (false, true) => Reduced
    (false, false) => Incomparable
  }
  Ok({ relation, forward, backward, })
}
