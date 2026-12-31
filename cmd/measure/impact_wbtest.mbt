///|
test "closed form checks the two scopes of an eight-way exchange" {
  let items = Array::makei(12, i => i.to_string())
  let a = dense_catalog(Array::makei(8, i => { id: i.to_string(), items, }))
  let b = dense_catalog(
    Array::makei(8, i => {
      let next = items.copy()
      next[i] = "other-\{i}"
      { id: i.to_string(), items: next, }
    }),
  )
  guard @batchwitness.impact(a, b) is Ok(delta) else { fail("exchange") }
  assert_true(exact_exchange(delta, 12))
  assert_true(delta.full.totals.lost.equal_int(16))
  assert_true(delta.full.totals.gained.equal_int(16384))
  assert_true(delta.full.totals.kept.equal_int(4079))
  guard @batchwitness.impact(b, a) is Ok(back) else { fail("reverse") }
  assert_false(exact_exchange(back, 12))
}
