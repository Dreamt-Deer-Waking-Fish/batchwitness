///|
/// Stable protocol. Error output never echoes raw input or suspect identifiers.
const REPORT : String = "batchwitness/report/1"

///|
fn failure(status : String, code : String, format~ : String = REPORT) -> String {
  Json::object(
    Map([
      ("format", Json::string(format)),
      ("status", Json::string(status)),
      ("code", Json::string(code)),
    ]),
  ).stringify()
}

///|
fn error_code(error : InputError) -> String {
  match error {
    DocumentTooLarge(_) => "wire_limit"
    NonAsciiDocument => "non_ascii"
    InvalidJson => "invalid_json"
    ExcessStructure => "structure_limit"
    InvalidEnvelope => "invalid_envelope"
    UnknownFormat => "unknown_format"
    InvalidNamespace => "invalid_domain"
    UnknownSemantics => "unknown_semantics"
    InvalidRow(_, _) => "invalid_row"
    NonStringItem(_, _, _) => "non_string_item"
    InvalidCatalog(_, error) =>
      match error {
        UnsupportedSemantics => "unknown_semantics"
        InvalidDomain => "invalid_domain"
        TooManyRows(_) => "row_limit"
        InvalidRowId(_) => "invalid_row_id"
        DuplicateRowId(_) => "duplicate_row_id"
        TooManyItems(_) => "item_limit"
        InvalidItem(_, _) => "invalid_item"
        SizeLimit => "catalog_budget"
      }
    InvalidPair(e) =>
      match e {
        DifferentDomains(_, _) => "different_domains"
        PairTooLarge(_) => "pair_budget"
        MatrixTooWide(_) => "row_limit"
      }
  }
}

///|
fn strings(ids : ReadOnlyArray[String]) -> Json {
  Json::array(ids.iter().map(Json::string).to_array())
}

///|
fn route_json(r : Route) -> Json {
  let (id, status, targets) = match r {
    Fits(id, ds) => (id, "fits", strings(ds))
    Stranded(id) => (id, "stranded", Json::array([]))
    Vacant(id) => (id, "vacant", Json::array([]))
  }
  Json::object(
    Map([
      ("source", Json::string(id)),
      ("status", Json::string(status)),
      ("targets", targets),
    ]),
  )
}

///|
fn witness_json(claim : Witness?) -> Json {
  guard claim is Some(w) else { return Json::null() }
  let rejected = w.rejected
    .iter()
    .map(r => {
      Json::object(
        Map([
          ("target", Json::string(r.target)),
          ("missing", strings(r.missing)),
        ]),
      )
    })
    .to_array()
  Json::object(
    Map([
      ("request", strings(w.request)),
      ("origins", strings(w.origins)),
      ("rejected", Json::array(rejected)),
    ]),
  )
}

///|
fn restoration_json(result : Restoration) -> Json {
  guard result is Minimum(plan) else {
    return Json::object(Map([("status", Json::string("no_destination"))]))
  }
  let edits = plan.placements
    .iter()
    .map(p => {
      Json::object(
        Map([
          ("target", Json::string(p.target)),
          ("assigned", strings(p.assigned)),
          ("add", strings(p.add)),
        ]),
      )
    })
    .to_array()
  Json::object(
    Map([
      ("status", Json::string("unconstrained_minimum")),
      ("additions", @json.to_json(plan.additions)),
      ("maxItems", @json.to_json(plan.max_items)),
      ("normalizedPairBytes", @json.to_json(plan.normalized_bytes)),
      ("fitsRows", Json::boolean(plan.fits_rows())),
      ("fitsBytes", Json::boolean(plan.fits_bytes())),
      ("fitsLimits", Json::boolean(plan.fits_limits())),
      ("placements", Json::array(edits)),
    ]),
  )
}

///|
/// Check every announced target patch, including advice too large to encode.
/// This certifies that the assignment preserves all old rows. Optimality is
/// a separate property of the planner, tested against enumeration.
fn replay_placement(a : Catalog, b : Catalog, result : Restoration) -> Bool {
  let nonempty = a.rows.filter(r => !r.items.is_empty())
  guard result is Minimum(p) else {
    return b.rows.is_empty() && !nonempty.is_empty()
  }
  if p.placements.length() != b.rows.length() {
    return false
  }
  let remaining : Map[String, Row] = Map([])
  for row in nonempty {
    remaining[row.id] = row
  }
  let mut count = 0
  let mut width = 0
  let mut bytes = a.domain.length() + b.domain.length()
  for row in a.rows {
    bytes += row.id.length()
    for x in row.items {
      bytes += x.length()
    }
  }
  for i, patch in p.placements {
    let target = b.rows[i]
    if target.id != patch.target {
      return false
    }
    bytes += target.id.length()
    let n = target.items.length() + patch.add.length()
    if n > width {
      width = n
    }
    let mut last = ""
    let needed : Map[String, Bool] = Map([])
    for id in patch.assigned {
      if last.lexical_compare(id) >= 0 {
        return false
      }
      last = id
      guard remaining.get(id) is Some(row) else { return false }
      remaining.remove(id)
      for x in row.items {
        needed[x] = true
      }
    }
    for x in target.items {
      needed.remove(x)
      bytes += x.length()
    }
    last = ""
    for x in patch.add {
      if last.lexical_compare(x) >= 0 || !needed.contains(x) {
        return false
      }
      bytes += x.length()
      last = x
      needed.remove(x)
      count += 1
    }
    if !needed.is_empty() {
      return false
    }
  }
  remaining.is_empty() &&
  count == p.additions &&
  width == p.max_items &&
  bytes == p.normalized_bytes
}

///|
/// Read a versioned manifest and return a deterministic audit report.
/// A valid comparison can contain both a loss and a gain. Verify both
/// witness directions before serializing any semantic conclusion.
pub fn audit_json(input : String) -> String {
  let m = match parse_manifest(input) {
    Err(e) => return failure("invalid", error_code(e))
    Ok(m) => m
  }
  let a = m.before
  let b = m.after
  guard coverage(a, b) is Ok(routes) &&
    differences(a, b) is Ok(delta) &&
    restore(a, b) is Ok(advice) else {
    return failure("internal", "inconsistent_pair")
  }
  if verify(a, b, delta.lost) is Err(_) || verify(b, a, delta.gained) is Err(_) {
    return failure("internal", "witness_disagreement")
  }
  if complete(routes.forward) != (delta.lost is None) ||
    complete(routes.backward) != (delta.gained is None) {
    return failure("internal", "coverage_disagreement")
  }
  if !replay_placement(a, b, advice) {
    return failure("internal", "placement_disagreement")
  }
  let expected : Relation = match (delta.lost, delta.gained) {
    (None, None) => Equivalent
    (Some(_), None) => Reduced
    (None, Some(_)) => Expanded
    (Some(_), Some(_)) => Incomparable
  }
  let no_edits = match advice {
    Minimum(p) => p.additions == 0
    NoDestination => false
  }
  if expected != routes.relation || no_edits != (delta.lost is None) {
    return failure("internal", "report_disagreement")
  }
  let relation = match routes.relation {
    Equivalent => "equivalent"
    Reduced => "reduced"
    Expanded => "expanded"
    Incomparable => "incomparable"
  }
  Json::object(
    Map([
      ("format", Json::string(REPORT)),
      ("status", Json::string("ok")),
      ("domain", Json::string(a.domain_id())),
      ("semantics", Json::string("independent")),
      ("relation", Json::string(relation)),
      ("forward", Json::array(routes.forward.iter().map(route_json).to_array())),
      (
        "backward",
        Json::array(routes.backward.iter().map(route_json).to_array()),
      ),
      ("lost", witness_json(delta.lost)),
      ("gained", witness_json(delta.gained)),
      ("witnessesVerified", Json::boolean(true)),
      ("placementChecked", Json::boolean(true)),
      ("restoration", restoration_json(advice)),
    ]),
  ).stringify()
}
