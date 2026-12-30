///|
test "report distinguishes expansion, replacement and empty inputs" {
  let a =
    #|[{"id":"o","items":["x"]}]
  let b =
    #|[{"id":"n","items":["y"]}]
  let expanded = report(document("[]", a))
  assert_eq(expanded.get("relation"), Some(Json::string("expanded")))
  assert_true(expanded.get("lost") is Some(Null))
  assert_true(expanded.get("gained") is Some(Object(_)))
  let both = report(document(a, b))
  assert_eq(both.get("relation"), Some(Json::string("incomparable")))
  assert_true(both.get("placementChecked") is Some(True))
  assert_true(both.get("witnessesVerified") is Some(True))
  assert_true(both.get("lost") is Some(Object(_)))
  assert_true(both.get("gained") is Some(Object(_)))
  assert_eq(
    report(document("[]", "[]")).get("relation"),
    Some(Json::string("equivalent")),
  )
}

///|
fn report(raw : String) -> Map[String, Json] raise {
  let result = @batchwitness.audit_json(raw)
  guard @json.parse(result[:]) is Object(obj) else { fail("report shape") }
  assert_true(obj.get("format") is Some(String("batchwitness/report/1")))
  obj
}

///|
test "report separates a verified loss and a valid zero change" {
  let left =
    #|[{"id":"t","items":["b","a"]}]
  let right =
    #|[{"id":"x","items":["a"]},{"id":"y","items":["b"]}]
  let obj = report(document(left, right))
  assert_true(obj.get("status") is Some(String("ok")))
  assert_true(obj.get("relation") is Some(String("reduced")))
  assert_true(obj.get("gained") is Some(Null))
  guard obj.get("lost") is Some(Object(l)) else { fail("lost") }
  assert_eq(
    l.get("request"),
    Some(Json::array([Json::string("a"), Json::string("b")])),
  )
  assert_true(obj.get("witnessesVerified") is Some(True))
  guard obj.get("restoration") is Some(Object(p)) else { fail("repair") }
  assert_eq(p.get("additions"), Some(Json::number(1.0)))
  let eq = report(document(right, right))
  assert_true(eq.get("lost") is Some(Null))
  assert_true(eq.get("gained") is Some(Null))
  assert_true(eq.get("relation") is Some(String("equivalent")))
}

///|
test "stable semantic output and explicit restoration impossibility" {
  let a =
    #|[{"id":"x","items":["b","a","b"]},{"id":"y","items":[]}]
  let b =
    #|[{"items":[],"id":"y"},{"items":["a","b"],"id":"x"}]
  assert_eq(
    @batchwitness.audit_json(document(a, b)),
    @batchwitness.audit_json(document(b, a)),
  )
  let obj = report(document(a, "[]"))
  guard obj.get("restoration") is Some(Object(p)) else { fail("plan") }
  assert_true(p.get("status") is Some(String("no_destination")))
}

///|
test "errors give a stable code without echoing token text or false negatives" {
  let bad =
    #|[{"id":"private-value","items":[]},{"id":"private-value","items":[]}]
  let obj = report(document(bad, "[]"))
  assert_eq(obj.length(), 3)
  assert_true(obj.get("code") is Some(String("duplicate_row_id")))
  assert_true(obj.get("status") is Some(String("invalid")))
  assert_false(
    @batchwitness.audit_json(document(bad, "[]")).contains("private-value"),
  )
  assert_true(report("not a file").get("code") is Some(String("invalid_json")))
}

///|
test "library reports enforce the wire limit without a CLI reader" {
  let raw = document("[]", "[]")
  let exact = raw + String::make(@batchwitness.WIRE_BUDGET - raw.length(), ' ')
  assert_true(report(exact).get("status") is Some(String("ok")))
  let over = report(exact + " ")
  assert_eq(over.length(), 3)
  assert_true(over.get("status") is Some(String("invalid")))
  assert_true(over.get("code") is Some(String("wire_limit")))
  assert_true(over.get("relation") is None)
  for invalid in ["é", "😀", "\u{feff}" + raw] {
    let bad = report(invalid)
    assert_eq(bad.length(), 3)
    assert_true(bad.get("status") is Some(String("invalid")))
    assert_true(bad.get("code") is Some(String("non_ascii")))
    assert_true(bad.get("relation") is None)
  }
  // A non-ASCII document is invalid regardless of how the caller counts bytes.
  let mixed = raw +
    String::make(@batchwitness.WIRE_BUDGET - raw.length() - 1, ' ') +
    "é"
  assert_true(report(mixed).get("status") is Some(String("invalid")))
}
