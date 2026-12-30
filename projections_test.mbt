///|
test "a three-tool projection checks seven subsets and distinguishes versions" {
  let a = "CMake%203.31.6"
  let b = "GNU%20C++%2014.x"
  let c = "Gradle%209.9.1"
  let before = inventory([
    row("2204", [a, c]),
    row("2404", [a, b, c]),
    row("2604", [b, c]),
  ])
  let after = inventory([
    row("2204", [a, c]),
    row("2404", [a, b]),
    row("2604", [b, c]),
  ])
  for req in [[a], [b], [c], [a, b], [a, c], [b, c]] {
    guard before.matching(req) is Ok(x) && after.matching(req) is Ok(y) else {
      fail("request")
    }
    assert_false(x.is_empty())
    assert_false(y.is_empty())
  }
  assert_eq(before.matching([a, b, c]), Ok(["2404"]))
  assert_eq(after.matching([a, b, c]), Ok([]))
  let restore = plan(before, after)
  assert_eq(restore.additions, 1)
  assert_eq(restore.placements[1].target, "2404")
  assert_eq(restore.placements[1].add, [c])
  let other = inventory([row("2404", [a, b, "Gradle%209.9.2"])])
  assert_eq(other.matching([a, b, c]), Ok([]))
}

///|
test "a fixed W13 query and an existential target have different minimum changes" {
  let p = "pywin32"
  let y = "pyyaml-ft"
  let r = "ray"
  let old = [
    row("L11", [r]),
    row("L12", [r]),
    row("L13", [y, r]),
    row("L14", [r]),
    row("W11", [p, r]),
    row("W12", [p, r]),
    row("W13", [p, y]),
    row("W14", [p]),
  ]
  let now = old.copy()
  now[6] = row("W13", [p, y, r])
  now[7] = row("W14", [p, r])
  let a = inventory(old)
  let b = inventory(now)
  guard @batchwitness.differences(a, b) is Ok({ lost: None, gained: Some(w), }) else {
    fail("gain")
  }
  assert_eq(w.request, [p, y, r])
  assert_eq(w.origins, ["W13"])
  let fixed_old = inventory([old[6]])
  let fixed_new = inventory([now[6]])
  guard @batchwitness.differences(fixed_old, fixed_new)
    is Ok({ gained: Some(f), .. }) else {
    fail("fixed")
  }
  assert_eq(f.request, [r])
  assert_eq(plan(b, a).additions, 1)
}

///|
test "a literal two-path policy split has no hidden glob rules" {
  let x = "integration-cli/docker_api_network_test.go"
  let y = "integration/network/network_linux_test.go"
  let a = inventory([row("combined", [x, y])])
  let b = inventory([row("integration", [y]), row("integration-cli", [x])])
  assert_eq(a.matching([x, y]), Ok(["combined"]))
  assert_eq(b.matching([x, y]), Ok([]))
  assert_eq(b.matching(["integration/**"]), Ok([]))
  assert_eq(plan(a, b).additions, 1)
  assert_eq(plan(b, a).additions, 0)
}
