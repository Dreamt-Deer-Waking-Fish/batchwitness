///|
/// The wire budget counts raw ASCII JSON bytes, including punctuation and
/// whitespace. It is separate from the smaller budget on decoded identifiers.
pub const WIRE_BUDGET : Int32 = 3145728

///|
#derive(Eq, Debug)
pub(all) enum Side {
  Before
  After
}

///|
#derive(Eq, Debug)
pub(all) enum InputError {
  DocumentTooLarge(Int32)
  NonAsciiDocument
  InvalidJson
  ExcessStructure
  InvalidEnvelope
  UnknownFormat
  InvalidNamespace
  UnknownSemantics
  InvalidRow(Side, Int32)
  NonStringItem(Side, Int32, Int32)
  InvalidCatalog(Side, Problem)
  InvalidPair(CompareError)
}

///|
/// One common namespace and one common model are mandatory for both sides.
pub struct Manifest {
  before : Catalog
  after : Catalog
}

///|
fn decode_side(
  domain : String,
  body : Array[Json],
  which : Side,
) -> Result[Catalog, InputError] {
  if body.length() > MAX_ROWS {
    return Err(InvalidCatalog(which, TooManyRows(body.length())))
  }
  let rows : Array[Row] = []
  for i, entry in body {
    guard entry is Object(obj) && obj.length() == 2 else {
      return Err(InvalidRow(which, i))
    }
    guard obj.get("id") is Some(String(id)) &&
      obj.get("items") is Some(Array(items)) else {
      return Err(InvalidRow(which, i))
    }
    if !identifier(id) {
      return Err(InvalidCatalog(which, InvalidRowId(i)))
    }
    if items.length() > MAX_ITEMS {
      return Err(InvalidCatalog(which, TooManyItems(id)))
    }
    let names = []
    for j, x in items {
      guard x is String(item) else { return Err(NonStringItem(which, i, j)) }
      names.push(item)
    }
    rows.push({ id, items: names, })
  }
  match catalog(domain, rows, Independent) {
    Ok(c) => Ok(c)
    Err(e) => Err(InvalidCatalog(which, e))
  }
}

///|
/// Bound the parse tree before allocating it. Legal inputs have at most
/// 1 + 2 + 2*8*2 containers, depth four, and 65,554 separators (commas).
/// This is a shape budget, never a replacement for the JSON parser.
fn preflight(input : String) -> Result[Unit, InputError] {
  let mut escaped = false
  let mut quoted = false
  let mut depth = 0
  let mut containers = 0
  let mut commas = 0
  let mut fields = 0
  let mut span = 0
  for ch in input {
    if ch > '\u{007f}' {
      return Err(NonAsciiDocument)
    }
    if quoted {
      if ch == '"' && !escaped {
        quoted = false
        span = 0
      } else {
        span += 1
        // A printable ASCII byte can take up to six bytes as a JSON escape.
        if span > 768 {
          return Err(ExcessStructure)
        }
        escaped = !escaped && ch == '\\'
      }
      continue
    }
    match ch {
      '"' => {
        quoted = true
        span = 0
      }
      '{' | '[' | '}' | ']' | ':' | ',' | ' ' | '\r' | '\n' | '\t' => span = 0
      _ => {
        span += 1
        if span > 32 {
          return Err(ExcessStructure)
        }
      }
    }
    match ch {
      '{' | '[' => {
        depth += 1
        containers += 1
        if depth > 4 || containers > 35 {
          return Err(ExcessStructure)
        }
      }
      '}' | ']' => {
        depth -= 1
        if depth < 0 {
          return Err(InvalidJson)
        }
      }
      ':' => {
        fields += 1
        if fields > 37 {
          return Err(ExcessStructure)
        }
      }
      ',' => {
        commas += 1
        if commas > 65554 {
          return Err(ExcessStructure)
        }
      }
      _ => ()
    }
  }
  Ok(())
}

///|
/// Parse batchwitness/1. Reject duplicate keys (including escaped aliases),
/// unknown fields, missing declarations and any implicit coercion of IDs.
pub fn parse_manifest(input : String) -> Result[Manifest, InputError] {
  if input.length() > WIRE_BUDGET {
    return Err(DocumentTooLarge(input.length()))
  }
  if preflight(input) is Err(e) {
    return Err(e)
  }
  let data = @json.parse(input[:], reject_duplicate_keys=true) catch {
    _ => return Err(InvalidJson)
  }
  guard data is Object(obj) && obj.get("format") is Some(String(version)) else {
    return Err(InvalidEnvelope)
  }
  if version != "batchwitness/1" {
    return Err(UnknownFormat)
  }
  guard obj.length() == 5 &&
    obj.get("domain") is Some(String(domain)) &&
    obj.get("semantics") is Some(String(model)) &&
    obj.get("before") is Some(Array(left)) &&
    obj.get("after") is Some(Array(right)) else {
    return Err(InvalidEnvelope)
  }
  if model != "independent" {
    return Err(UnknownSemantics)
  }
  if !identifier(domain) {
    return Err(InvalidNamespace)
  }
  let before = match decode_side(domain, left, Before) {
    Err(e) => return Err(e)
    Ok(c) => c
  }
  let after = match decode_side(domain, right, After) {
    Err(e) => return Err(e)
    Ok(c) => c
  }
  match manifest(before, after) {
    Err(e) => Err(InvalidPair(e))
    Ok(m) => Ok(m)
  }
}

///|
/// Make a serializable pair directly from validated input snapshots.
pub fn manifest(
  before : Catalog,
  after : Catalog,
) -> Result[Manifest, CompareError] {
  if compatible_inputs(before, after) is Err(e) {
    return Err(e)
  }
  Ok({ before, after, })
}

///|
fn to_rows(c : Catalog) -> Json {
  Json::array(
    c.rows.map(row => {
      Json::object(
        Map([
          ("id", Json::string(row.id)),
          ("items", Json::array(row.items.map(Json::string))),
        ]),
      )
    }),
  )
}

///|
/// Normalize row and item order, deduplicate items and re-escape punctuation.
/// Re-parsing counts the new raw identifier bytes, not the old duplication.
pub fn Manifest::encode(self : Manifest) -> String {
  Json::object(
    Map([
      ("format", Json::string("batchwitness/1")),
      ("domain", Json::string(self.before.domain)),
      ("semantics", Json::string("independent")),
      ("before", to_rows(self.before)),
      ("after", to_rows(self.after)),
    ]),
  ).stringify()
}
