///|
test "replay rejects missing, duplicated, mispriced and impossible assignments" {
  guard catalog("t", [{ id: "s", items: ["a", "b"], }], Independent) is Ok(a) else {
    fail("source")
  }
  guard catalog("t", [{ id: "d", items: ["a"], }], Independent) is Ok(b) else {
    fail("target")
  }
  guard restore(a, b) is Ok(Minimum(p)) else { fail("planner") }
  let v = p.placements[0]
  assert_true(replay_placement(a, b, Minimum(p)))
  assert_false(replay_placement(a, b, NoDestination))
  for
    invalid in [
      Plan::{ ..p, additions: 2, },
      Plan::{ ..p, max_items: 0, },
      Plan::{ ..p, normalized_bytes: 0, },
      Plan::{ ..p, placements: [], },
      Plan::{ ..p, placements: [{ ..v, assigned: [], }], },
      Plan::{ ..p, placements: [{ ..v, assigned: ["s", "s"], }], },
      Plan::{ ..p, placements: [{ ..v, assigned: ["wrong"], }], },
      Plan::{ ..p, placements: [{ ..v, add: ["a"], }], },
      Plan::{ ..p, placements: [{ ..v, add: [], }], },
      Plan::{ ..p, placements: [{ ..v, add: ["b", "b"], }], },
      Plan::{ ..p, placements: [{ ..v, target: "other", }], },
    ] {
    assert_false(replay_placement(a, b, Minimum(invalid)))
  }
}
