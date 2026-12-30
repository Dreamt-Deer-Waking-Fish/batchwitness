///|
/// One alternative, such as an image or a wheel target. The ID names the
/// alternative and never participates in capability comparisons.
#derive(Eq, Debug)
pub(all) struct Row {
  id : String
  items : Array[String]
}

///|
/// Only arbitrary nonempty subsets are supported. Use Constrained to
/// identify a domain with hidden rules, such as mutually exclusive packages.
#derive(Eq, Debug)
pub(all) enum Semantics {
  Independent
  Constrained
}

///|
#derive(Eq, Debug)
pub(all) enum Problem {
  UnsupportedSemantics
  InvalidDomain
  TooManyRows(Int32)
  InvalidRowId(Int32)
  DuplicateRowId(String)
  TooManyItems(String)
  InvalidItem(String, Int32)
  SizeLimit
}

///|
#derive(Eq, Debug)
pub(all) enum RequestError {
  EmptyRequest
  RequestTooLarge(Int32)
  InvalidRequestItem(Int32)
}

///|
const MAX_ROWS : Int32 = 5

///|
const MAX_ITEMS : Int32 = 4096

///|
const MAX_BYTES : Int32 = 1048576

///|
/// An immutable snapshot. Row order and duplicate capabilities are immaterial.
/// Separate row IDs survive even when they carry identical items.
struct Catalog {
  domain : String
  rows : Array[Row]
  bytes : Int32
}

///|
fn identifier(s : String) -> Bool {
  if s.is_empty() || s.length() > 128 {
    return false
  }
  for c in s {
    if c < '!' || c > '~' {
      return false
    }
  }
  true
}

///|
/// Validate *before* removing duplicates. A repeated raw token still costs
/// input space. Error indices refer to the caller's zero-based input.
pub fn catalog(
  domain : String,
  rows : Array[Row],
  semantics : Semantics,
) -> Result[Catalog, Problem] {
  if semantics != Independent {
    return Err(UnsupportedSemantics)
  }
  if !identifier(domain) {
    return Err(InvalidDomain)
  }
  if rows.length() > MAX_ROWS {
    return Err(TooManyRows(rows.length()))
  }
  let seen : Map[String, Bool] = Map([])
  let snapshot : Array[Row] = []
  let mut bytes = domain.length()
  for i, row in rows {
    if !identifier(row.id) {
      return Err(InvalidRowId(i))
    }
    if seen.contains(row.id) {
      return Err(DuplicateRowId(row.id))
    }
    seen[row.id] = true
    bytes += row.id.length()
    if bytes > MAX_BYTES {
      return Err(SizeLimit)
    }
    if row.items.length() > MAX_ITEMS {
      return Err(TooManyItems(row.id))
    }
    let unique : Map[String, Bool] = Map([])
    for j, name in row.items {
      if !identifier(name) {
        return Err(InvalidItem(row.id, j))
      }
      bytes += name.length()
      if bytes > MAX_BYTES {
        return Err(SizeLimit)
      }
      unique[name] = true
    }
    let items = unique.keys().to_array()
    items.sort_by(String::lexical_compare)
    snapshot.push({ id: row.id, items, })
  }
  snapshot.sort_by((a, b) => a.id.lexical_compare(b.id))
  Ok({ domain, rows: snapshot, bytes, })
}

///|
/// Return a deep copy in ascending ASCII order for display or serialization.
pub fn Catalog::snapshot(self : Catalog) -> Array[Row] {
  self.rows.map(r => { id: r.id, items: r.items.copy(), })
}

///|
pub fn Catalog::domain_id(self : Catalog) -> String {
  self.domain
}

///|
/// Count raw identifier bytes, including the domain and row IDs.
pub fn Catalog::identifier_bytes(self : Catalog) -> Int32 {
  self.bytes
}

///|
fn holds(row : Row, item : String) -> Bool {
  row.items.binary_search_by(value => value.lexical_compare(item)) is Ok(_)
}

///|
fn accepts(row : Row, request : Array[String]) -> Bool {
  request.all(item => holds(row, item))
}

///|
/// Return every alternative that can handle this whole request on its own,
/// sorted by ASCII row ID. Valid but unknown names match no rows.
/// An empty result means no row matches. An empty request is invalid.
pub fn Catalog::matching(
  self : Catalog,
  request : Array[String],
) -> Result[Array[String], RequestError] {
  if request.is_empty() {
    return Err(EmptyRequest)
  }
  if request.length() > MAX_ITEMS {
    return Err(RequestTooLarge(request.length()))
  }
  let unique : Map[String, Bool] = Map([])
  for i, name in request {
    if !identifier(name) {
      return Err(InvalidRequestItem(i))
    }
    unique[name] = true
  }
  let names = unique.keys().to_array()
  Ok(self.rows.filter(r => accepts(r, names)).map(r => r.id))
}
