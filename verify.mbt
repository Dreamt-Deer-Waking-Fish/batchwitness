///|
/// A verification replays one direction as "source accepts, target rejects".
#derive(Eq, Debug)
pub(all) enum VerificationError {
  ComparisonRefused(CompareError)
  MissingWitness
  FalseAlarm
  WrongRequest
  WrongOrigins
  WrongRejections
}

///|
/// Use an independent tuple comparison. Space sorts below every legal byte,
/// so joining equal-length tuples preserves even prefix ties ("a" vs "aa").
fn precedes(xs : Array[String], ys : Array[String]) -> Bool {
  if xs.length() != ys.length() {
    return xs.length() < ys.length()
  }
  xs.join(" ").lexical_compare(ys.join(" ")) < 0
}

///|
/// Compute a separate argument by partitioning destinations. A block is feasible
/// if there is a single source name absent from all its destinations. Assigning
/// each destination to a name that it lacks gives a partition and vice versa.
fn partition_minimum(src : Catalog, dst : Catalog) -> Array[String]? {
  let n = dst.rows.length()
  let limit = 1 << n
  let present : Map[String, Int32] = Map([])
  for i, d in dst.rows {
    for item in d.items {
      present[item] = present.get_or_default(item, 0) | (1 << i)
    }
  }
  let mut result : Array[String]? = None
  for source in src.rows {
    if source.items.is_empty() {
      continue
    }
    if n == 0 {
      let one = [source.items[0]]
      if result is Some(old) && !precedes(one, old) {
        continue
      }
      result = Some(one)
      continue
    }
    let name : Array[String?] = Array::make(limit, None)
    for x in source.items {
      let mask = (limit - 1) ^ present.get_or_default(x, 0)
      if name[mask] is Some(prev) && prev.lexical_compare(x) <= 0 {
        continue
      }
      name[mask] = Some(x)
    }
    // Minimum over all supersets. Loop invariant: the already processed bits
    // may be optional, all other bits have their exact current value.
    for bit in 0..<n {
      for mask in 1..<limit {
        if (mask & (1 << bit)) != 0 {
          continue
        }
        guard name[mask | (1 << bit)] is Some(value) else { continue }
        if name[mask] is Some(x) && x.lexical_compare(value) <= 0 {
          continue
        }
        name[mask] = Some(value)
      }
    }
    let best : Array[Array[String]?] = Array::make(limit, None)
    best[0] = Some([])
    for mask in 1..<limit {
      let pivot = mask & -mask
      for block = mask; block > 0; block = (block - 1) & mask {
        if (block & pivot) == 0 {
          continue
        }
        guard name[block] is Some(x) else { continue }
        guard best[mask ^ block] is Some(tail) else { continue }
        if best[mask] is Some(v) && v.length() < tail.length() + 1 {
          continue
        }
        let chosen = tail.copy()
        chosen.push(x)
        chosen.sort_by(String::lexical_compare)
        if best[mask] is Some(v) && !precedes(chosen, v) {
          continue
        }
        best[mask] = Some(chosen)
      }
    }
    guard best[limit - 1] is Some(chosen) else { continue }
    if result is Some(old) && !precedes(chosen, old) {
      continue
    }
    result = Some(chosen)
  }
  result
}

///|
/// Check a candidate, including a claimed absence, without calling differences,
/// coverage, matching or their membership routines. Require every ID and
/// every missing item in the same canonical order as the public contract.
pub fn verify(
  src : Catalog,
  dst : Catalog,
  candidate : Witness?,
) -> Result[Unit, VerificationError] {
  // Keep the check independent of the main algorithm's guard. Both inputs
  // are opaque catalogs with at most one MiB each, so the sum cannot wrap.
  if src.domain_id() != dst.domain_id() {
    return Err(
      ComparisonRefused(DifferentDomains(src.domain_id(), dst.domain_id())),
    )
  }
  let bytes = src.identifier_bytes() + dst.identifier_bytes()
  if bytes > PAIR_BUDGET {
    return Err(ComparisonRefused(PairTooLarge(bytes)))
  }
  if dst.rows.length() > 8 || src.rows.length() > 8 {
    return Err(ComparisonRefused(MatrixTooWide(8)))
  }
  match (partition_minimum(src, dst), candidate) {
    (None, None) => Ok(())
    (None, Some(_)) => Err(FalseAlarm)
    (Some(_), None) => Err(MissingWitness)
    (Some(items), Some({ request, origins: reported, rejected, })) => {
      if ReadOnlyArray::from_array(items) != request {
        return Err(WrongRequest)
      }
      let origins = src.rows
        .filter(row => items.all(x => row.items.contains(x)))
        .map(r => r.id)
      if origins.is_empty() || ReadOnlyArray::from_array(origins) != reported {
        return Err(WrongOrigins)
      }
      if rejected.length() != dst.rows.length() {
        return Err(WrongRejections)
      }
      for i, d in dst.rows {
        let gaps = items.filter(x => !d.items.contains(x))
        let { target, missing, } = rejected[i]
        if gaps.is_empty() ||
          d.id != target ||
          ReadOnlyArray::from_array(gaps) != missing {
          return Err(WrongRejections)
        }
      }
      Ok(())
    }
  }
}
