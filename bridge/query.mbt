///|
/// UI bridge for a space-separated conjunction of visible ASCII names.
/// Reject the empty selection. Never interpret it as universal acceptance.
#export_name("probe")
pub fn probe(input : String, query : String) -> String {
  if query.is_empty() || query.length() > 4096 * 129 - 1 {
    return "null"
  }
  guard @batchwitness.parse_manifest(input) is Ok(m) else { return "null" }
  let names = []
  for part in query.split(" ") {
    if part.is_empty() || names.length() >= 4096 {
      return "null"
    }
    names.push(part.to_owned())
  }
  guard m.before.matching(names) is Ok(x) && m.after.matching(names) is Ok(y) else {
    return "null"
  }
  Json::array([
    Json::array(x.map(Json::string)),
    Json::array(y.map(Json::string)),
  ]).stringify()
}
