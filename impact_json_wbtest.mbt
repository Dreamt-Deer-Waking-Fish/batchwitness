///|
test "a disagreement reports only the protocol, status and code" {
  let response = failure(
    "internal",
    "impact_disagreement",
    format=IMPACT_FORMAT,
  )
  let expected =
    #|{"format":"batchwitness/impact/1","status":"internal","code":"impact_disagreement"}
  assert_eq(response, expected)
}
