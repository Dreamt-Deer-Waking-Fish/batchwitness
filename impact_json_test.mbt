///|
fn impact_document(raw : String) -> Map[String, Json] raise {
  let result = @batchwitness.impact_json(raw)
  guard @json.parse(result[:]) is Object(obj) else { fail("impact shape") }
  assert_true(obj.get("format") is Some(String("batchwitness/impact/1")))
  obj
}

///|
test "impact JSON distinguishes all names from names on both sides" {
  let a =
    #|[{"id":"old","items":["x","a","b","a"]}]
  let b =
    #|[{"id":"n","items":["b"]},{"id":"m","items":["a"]}]
  let raw = document(a, b)
  let obj = impact_document(raw)
  assert_eq(obj.length(), 6)
  assert_true(obj.get("status") is Some(String("ok")))
  assert_true(obj.get("domain") is Some(String("tools")))
  assert_true(obj.get("semantics") is Some(String("independent")))
  guard obj.get("full") is Some(Object(full)) &&
    obj.get("retained") is Some(Object(common)) else {
    fail("scopes")
  }
  assert_eq(full.length(), 5)
  assert_eq(common.length(), 5)
  assert_eq(full.get("names"), Some(Json::number(3.0)))
  assert_eq(common.get("names"), Some(Json::number(2.0)))
  assert_eq(full.get("lost"), report(raw).get("lost"))
  assert_eq(full.get("gained"), Some(Json::null()))
  guard common.get("lost") is Some(Object(w)) &&
    common.get("totals") is Some(Object(totals)) &&
    common.get("bySize") is Some(Array(rows)) else {
    fail("fields")
  }
  assert_eq(totals.length(), 3)
  assert_true(totals.get("kept") is Some(String("2")))
  assert_true(totals.get("lost") is Some(String("1")))
  assert_true(totals.get("gained") is Some(String("0")))
  let pair = Json::array([Json::string("a"), Json::string("b")])
  assert_eq(w.get("request"), Some(pair))
  assert_eq(rows.length(), 8)
  for i, r in rows {
    guard r is Object(s) else { fail("size") }
    assert_eq(s.length(), 8)
    assert_eq(s.get("size"), Some(@json.to_json(i + 1)))
    assert_eq(
      s.get("lostExample"),
      Some(if i == 1 { pair } else { Json::null() }),
    )
    assert_true(s.get("gainedExample") is Some(Null))
    assert_true(s.get("neither") is Some(String("0")))
    if i >= 2 {
      assert_true(s.get("possible") is Some(String("0")))
    }
  }
}

///|
test "both change directions and a pair that neither row supports" {
  let a =
    #|[{"id":"old","items":["a","b"]}]
  let b =
    #|[{"id":"new","items":["b","c"]}]
  let raw = document(a, b)
  let obj = impact_document(raw)
  guard obj.get("full") is Some(Object(f)) &&
    f.get("bySize") is Some(Array(rows)) &&
    rows[1] is Object(pairs) else {
    fail("full sizes")
  }
  assert_eq(rows.length(), 8)
  assert_eq(f.get("gained"), report(raw).get("gained"))
  assert_true(pairs.get("possible") is Some(String("3")))
  assert_true(pairs.get("kept") is Some(String("0")))
  assert_true(pairs.get("lost") is Some(String("1")))
  assert_true(pairs.get("gained") is Some(String("1")))
  assert_true(pairs.get("neither") is Some(String("1")))
  assert_eq(
    pairs.get("lostExample"),
    Some(Json::array([Json::string("a"), Json::string("b")])),
  )
  assert_eq(
    pairs.get("gainedExample"),
    Some(Json::array([Json::string("b"), Json::string("c")])),
  )
}

///|
test "impact uses exact decimal strings even above the safe JSON integer range" {
  let items = Array::makei(4096, i => i.to_string())
  let a = inventory([row("x", items)])
  guard @batchwitness.manifest(inventory([]), a) is Ok(m) else { fail("input") }
  let obj = impact_document(m.encode())
  guard obj.get("full") is Some(Object(full)) &&
    full.get("totals") is Some(Object(totals)) &&
    totals.get("gained") is Some(String(all)) &&
    full.get("bySize") is Some(Array(sizes)) &&
    sizes[7] is Object(eight) else {
    fail("decimal counts")
  }
  assert_eq(all.length(), 1234)
  assert_true(all.has_suffix("243804708340403154190335"))
  assert_true(
    eight.get("possible") is Some(String("1951589337580920650595840")),
  )
  assert_eq(eight.get("possible"), eight.get("gained"))
}

///|
test "the public impact wire counts all sixteen disjoint full rows" {
  let side = (offset : Int32) => {
    Array::makei(8, i => {
      let items = Array::makei(4096, j => ((i + offset) * 4096 + j).to_string())
      row(i.to_string(), items)
    })
  }
  guard @batchwitness.manifest(inventory(side(0)), inventory(side(8))) is Ok(m) else {
    fail("input")
  }
  let obj = impact_document(m.encode())
  guard obj.get("full") is Some(Object(full)) &&
    full.get("totals") is Some(Object(totals)) &&
    totals.get("lost") is Some(String(lost)) &&
    full.get("bySize") is Some(Array(sizes)) &&
    sizes[7] is Object(eight) else {
    fail("full size impact")
  }
  assert_eq(full.get("names"), Some(Json::number(65536.0)))
  assert_eq(lost.length(), 1234)
  assert_eq(totals.get("lost"), totals.get("gained"))
  assert_true(totals.get("kept") is Some(String("0")))
  assert_true(
    eight.get("possible") is Some(String("8435937701339247225663743728803840")),
  )
  assert_true(eight.get("lost") is Some(String("15612714700647365204766720")))
  assert_eq(eight.get("lost"), eight.get("gained"))
}

///|
test "impact invalid responses have only the original input code and their own tag" {
  let a =
    #|[{"id":"z","items":["name"]},{"id":"z","items":[]}]
  for invalid in ["{}", "{", "é", document(a, "[]"), document("[0]", "[]")] {
    let obj = impact_document(invalid)
    assert_eq(obj.length(), 3)
    assert_true(obj.get("status") is Some(String("invalid")))
    assert_true(obj.get("code") is Some(String(_)))
    assert_eq(obj.get("code"), report(invalid).get("code"))
  }
}
