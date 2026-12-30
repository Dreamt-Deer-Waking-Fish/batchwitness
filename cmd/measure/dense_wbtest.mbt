///|
test "all 254 masks both ways, full pair budget, deliberate one-byte overflow" {
  let a = dense_catalog(dense_rows(true))
  let right = dense_rows(false)
  let b = dense_catalog(right)
  assert_eq(a.identifier_bytes(), 524288)
  assert_eq(b.identifier_bytes(), 524288)
  for r in right {
    assert_eq(r.items.length(), 512)
  }
  guard @batchwitness.manifest(a, b) is Ok(m) else { fail("pair cap") }
  ignore(dense_trial(m.encode()))
  guard @batchwitness.differences(a, b)
    is Ok({ lost: Some(l), gained: Some(g), }) else {
    fail("two directions")
  }
  let p = String::make(124, 'p')
  assert_eq(l.request, [p + "1000", p + "1253"])
  assert_eq(g.request, [p + "2000", p + "2253"])
  assert_eq(l.origins.length(), 8)
  assert_eq(g.origins.length(), 8)
  assert_eq(l.rejected.length(), 8)
  assert_eq(g.rejected.length(), 8)
  right[0] = { id: "xx", items: right[0].items, }
  let c = dense_catalog(right)
  assert_true(@batchwitness.differences(a, c) is Err(PairTooLarge(1048577)))
  assert_true(
    @batchwitness.verify(a, c, None)
    is Err(ComparisonRefused(PairTooLarge(1048577))),
  )
  right[0] = { id: "0", items: right[0].items, }
  assert_true(@batchwitness.manifest(a, c) is Err(PairTooLarge(1048577)))
  right[0].items[0] = String::make(127, 'p')
  assert_true(
    @batchwitness.manifest(a, dense_catalog(right))
    is Err(PairTooLarge(1048577)),
  )
  right[0].items[0] = String::make(125, 'p')
  let under = dense_catalog(right)
  assert_eq(under.identifier_bytes(), 524287)
  assert_true(@batchwitness.manifest(a, under) is Ok(_))
  guard @batchwitness.differences(a, under) is Ok(delta) else { fail("under") }
  assert_eq(@batchwitness.verify(a, under, delta.lost), Ok(()))
  assert_eq(@batchwitness.verify(under, a, delta.gained), Ok(()))
  assert_eq(b.identifier_bytes(), 524288)
  assert_eq(@batchwitness.verify(b, a, Some(g)), Ok(()))
}
