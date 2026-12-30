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
