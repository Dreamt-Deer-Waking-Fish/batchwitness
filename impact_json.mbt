///|
const IMPACT_FORMAT : String = "batchwitness/impact/1"

///|
/// Do not pass through Double, even when the current count would fit.
fn count_json(n : @bigint.BigInt) -> Json {
  Json::string(n.to_string())
}

///|
fn sample_json(request : ReadOnlyArray[String]?) -> Json {
  match request {
    Some(items) => strings(items)
    None => Json::null()
  }
}

///|
fn size_json(s : SizeImpact) -> Json {
  Json::object(
    Map([
      ("size", @json.to_json(s.size)),
      ("possible", count_json(s.possible)),
      ("kept", count_json(s.kept)),
      ("lost", count_json(s.lost)),
      ("gained", count_json(s.gained)),
      ("neither", count_json(s.neither)),
      ("lostExample", sample_json(s.lost_example)),
      ("gainedExample", sample_json(s.gained_example)),
    ]),
  )
}

///|
fn scope_json(s : ImpactScope) -> Json {
  let totals = Json::object(
    Map([
      ("kept", count_json(s.totals.kept)),
      ("lost", count_json(s.totals.lost)),
      ("gained", count_json(s.totals.gained)),
    ]),
  )
  Json::object(
    Map([
      ("names", @json.to_json(s.names)),
      ("totals", totals),
      ("lost", witness_json(s.lost)),
      ("gained", witness_json(s.gained)),
      ("bySize", Json::array(s.by_size.iter().map(size_json).to_array())),
    ]),
  )
}

///|
/// Read a batchwitness/1 manifest and return batchwitness/impact/1.
/// Request counts are exact decimal strings. Only names and size are JSON
/// numbers. The original audit report remains available via audit_json.
pub fn impact_json(input : String) -> String {
  let m = match parse_manifest(input) {
    Err(e) => return failure("invalid", error_code(e), format=IMPACT_FORMAT)
    Ok(pair) => pair
  }
  guard impact(m.before, m.after) is Ok(result) else {
    // The parser already checked the pair, so even a second refusal is
    // an internal disagreement, never a claim about the user's input.
    return failure("internal", "impact_disagreement", format=IMPACT_FORMAT)
  }
  Json::object(
    Map([
      ("format", Json::string(IMPACT_FORMAT)),
      ("status", Json::string("ok")),
      ("domain", Json::string(m.before.domain_id())),
      ("semantics", Json::string("independent")),
      ("full", scope_json(result.full)),
      ("retained", scope_json(result.retained)),
    ]),
  ).stringify()
}
