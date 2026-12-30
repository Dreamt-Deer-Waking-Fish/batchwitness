///|
/// The text syntax uses one space between visible ASCII identifiers.
/// Use probe_items for an array of individual names. Never join unvalidated input.
/// Reject the empty selection. Never interpret it as universal acceptance.
#export_name("probe")
pub fn probe(input : String, query : String) -> String {
  if query.is_empty() || query.length() > 4096 * 129 - 1 {
    return "null"
  }
  let names = []
  for part in query.split(" ") {
    if part.is_empty() || part.length() > 128 || names.length() >= 4096 {
      return "null"
    }
    names.push(part.to_owned())
  }
  match_items(input, names)
}

///|
/// Typed UI bridge. A name containing a space is invalid, never a pair of names.
/// Both matching calls use the same validated manifest and request.
#export_name("probeItems")
pub fn probe_items(input : String, names : FixedArray[String]) -> String {
  if names.is_empty() || names.length() > 4096 {
    return "null"
  }
  match_items(input, Array::makei(names.length(), i => names[i]))
}

///|
fn match_items(input : String, names : Array[String]) -> String {
  guard @batchwitness.parse_manifest(input) is Ok(m) else { return "null" }
  guard m.before.matching(names) is Ok(x) && m.after.matching(names) is Ok(y) else {
    return "null"
  }
  Json::array([
    Json::array(x.map(Json::string)),
    Json::array(y.map(Json::string)),
  ]).stringify()
}
