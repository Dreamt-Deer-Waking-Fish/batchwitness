///|
test "the probe is local to the conjunction and rejects an empty selection" {
  let input =
    #|{"format":"batchwitness/1","domain":"q","semantics":"independent","before":[{"id":"z","items":["x","y"]}],"after":[{"id":"b","items":["x"]},{"id":"a","items":["x","y"]}]}
  assert_eq(@bridge.probe(input, "x"), "[[\"z\"],[\"a\",\"b\"]]")
  assert_eq(@bridge.probe(input, "y x x"), "[[\"z\"],[\"a\"]]")
  assert_eq(@bridge.probe(input, "absent"), "[[],[]]")
  assert_eq(@bridge.probe(input, ""), "null")
  assert_eq(@bridge.probe(input, "x  y"), "null")
  assert_eq(@bridge.probe("{}", "x"), "null")
  assert_eq(@bridge.probe(input, String::make(129, 'x')), "null")
  assert_eq(@bridge.probe(input, Array::make(4097, "x").join(" ")), "null")
  assert_eq(
    @bridge.probe(input, Array::make(4096, "x").join(" ")),
    "[[\"z\"],[\"a\",\"b\"]]",
  )
}

///|
test "consumer probe accepts the longest valid query and rejects broken separators" {
  let input =
    #|{"format":"batchwitness/1","domain":"q","semantics":"independent","before":[],"after":[]}
  let query = Array::make(4096, String::make(128, 'x')).join(" ")
  assert_eq(query.length(), 4096 * 129 - 1)
  assert_eq(@bridge.probe(input, query), "[[],[]]")
  assert_eq(@bridge.probe(input, query + "x"), "null")
  for invalid in [" x", "x ", "x\ty", "x\ny", "x\ry", "é", "\u{00}", "\u{7f}"] {
    assert_eq(@bridge.probe(input, invalid), "null")
  }
}

///|
test "typed query preserves item boundaries and literal punctuation" {
  let input =
    #|{"format":"batchwitness/1","domain":"q","semantics":"independent","before":[{"id":"a","items":["cmake","g++","!","~","<&>"]}],"after":[]}
  let ok = "[[\"a\"],[]]"
  assert_eq(@bridge.probe_items(input, ["cmake", "g++"]), ok)
  assert_eq(@bridge.probe(input, "cmake g++"), ok)
  assert_eq(@bridge.probe_items(input, ["cmake g++"]), "null")
  assert_eq(@bridge.probe_items(input, ["!", "~", "<&>"]), ok)
  assert_eq(@bridge.probe_items(input, []), "null")
  assert_eq(@bridge.probe_items(input, FixedArray::make(4097, "cmake")), "null")
  assert_eq(@bridge.probe_items(input, FixedArray::make(4096, "cmake")), ok)
  assert_eq(@bridge.probe(input, String::make(4096 * 129 - 1, 'x')), "null")
  assert_eq(@bridge.probe("\u{feff}" + input, "cmake"), "null")
  let over = input +
    String::make(@batchwitness.WIRE_BUDGET - input.length() + 1, ' ')
  assert_eq(@bridge.probe_items(over, ["cmake"]), "null")
}
