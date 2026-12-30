///|
fn main {
  let sample =
    #|{"format":"batchwitness/1","domain":"tools","semantics":"independent","before":[{"id":"old","items":["cmake","g++","gradle"]}],"after":[{"id":"x","items":["cmake","gradle"]},{"id":"y","items":["cmake","g++"]},{"id":"z","items":["g++","gradle"]}]}
  println(@batchwitness.audit_json(sample))
}
