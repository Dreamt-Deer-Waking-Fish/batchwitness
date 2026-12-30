///|
fn main {
  // Validate once. Measure solver and verifier separately, without transport.
  let names = Array::makei(4096, i => (i + 10000).to_string() + "0123456789")
  let left : Array[@batchwitness.Row] = Array::makei(8, i => {
    id: i.to_string(),
    items: names,
  })
  let right : Array[@batchwitness.Row] = Array::makei(8, i => {
    let items = names.copy()
    items[i] = "other-\{i}"
    { id: i.to_string(), items, }
  })
  guard @batchwitness.catalog("ci", left, Independent) is Ok(a) else { panic() }
  guard @batchwitness.catalog("ci", right, Independent) is Ok(b) else {
    panic()
  }
  guard @batchwitness.differences(a, b)
    is Ok({ lost: Some(w), gained: Some(v), }) else {
    panic()
  }
  guard w.request.length() == 8 && v.request.length() == 1 else { panic() }
  guard @batchwitness.verify(a, b, Some(w)) is Ok(_) else { panic() }
  guard @batchwitness.verify(b, a, Some(v)) is Ok(_) else { panic() }
  for i, x in w.request {
    guard x == names[i] else { panic() }
  }
  guard v.request[0] == "other-0" else { panic() }
  let rounds = 12
  let start = @bench.monotonic_clock_start()
  let mut count = 0
  for _ in 0..<rounds {
    guard @batchwitness.differences(a, b)
      is Ok({ lost: Some(x), gained: Some(y), }) else {
      panic()
    }
    count += x.request.length() + y.request.length()
  }
  let solve = @bench.monotonic_clock_end(start) / 1000.0
  let middle = @bench.monotonic_clock_start()
  for _ in 0..<rounds {
    guard @batchwitness.verify(a, b, Some(w)) is Ok(_) else { panic() }
    guard @batchwitness.verify(b, a, Some(v)) is Ok(_) else { panic() }
  }
  let verify_time = @bench.monotonic_clock_end(middle) / 1000.0
  guard count == 9 * rounds else { panic() }
  println(
    "rounds=\{rounds} lengths=8,1 checksum=\{count} solve_ms=\{solve} verify_ms=\{verify_time}",
  )
  measure_dense()
}
