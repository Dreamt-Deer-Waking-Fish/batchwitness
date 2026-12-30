///|
/// Each source contains every name of its own half, with the other half
/// filtered by all 254 proper nonzero masks. Both directions are dense.
fn dense_rows(first : Bool) -> Array[@batchwitness.Row] {
  let masks = Array::makei(254, i => i + 1)
  masks.sort_by((x, y) => {
    let diff = x.popcnt() - y.popcnt()
    if diff == 0 {
      x - y
    } else {
      diff
    }
  })
  let prefix = String::make(124, 'p')
  let common = Array::makei(131, i => prefix + (3000 + i).to_string())
  common[0] = String::make(122, 'p') + "3000"
  Array::makei(8, i => {
    let items = common.copy()
    for j, mask in masks {
      let present = (mask & (1 << i)) == 0
      if first || present {
        items.push(prefix + (1000 + j).to_string())
      }
      if !first || present {
        items.push(prefix + (2000 + j).to_string())
      }
    }
    { id: i.to_string(), items, }
  })
}

///|
fn dense_catalog(rows : Array[@batchwitness.Row]) -> @batchwitness.Catalog {
  guard @batchwitness.catalog("dense-v1", rows, Independent) is Ok(c) else {
    panic()
  }
  c
}

///|
fn dense_trial(raw : String) -> (Double, Double, Double, Double) {
  let start = @bench.monotonic_clock_start()
  guard @batchwitness.parse_manifest(raw) is Ok(m) else { panic() }
  let parsed = @bench.monotonic_clock_end(start)
  guard @batchwitness.differences(m.before, m.after)
    is Ok({ lost: Some(l), gained: Some(g), }) else {
    panic()
  }
  let solved = @bench.monotonic_clock_end(start)
  guard l.request.length() == 2 && g.request.length() == 2 else { panic() }
  guard @batchwitness.verify(m.before, m.after, Some(l)) is Ok(_) else {
    panic()
  }
  guard @batchwitness.verify(m.after, m.before, Some(g)) is Ok(_) else {
    panic()
  }
  let elapsed = @bench.monotonic_clock_end(start)
  (parsed, solved - parsed, elapsed - solved, elapsed)
}

///|
fn summarize(label : String, us : Array[Double]) -> Unit {
  us.sort()
  println(
    "dense \{label} warmup=20 n=25 median_us=\{us[12]} p95_us=\{us[23]} min_us=\{us[0]} max_us=\{us[24]}",
  )
}

///|
fn measure_dense() -> Unit {
  let a = dense_catalog(dense_rows(true))
  let b = dense_catalog(dense_rows(false))
  guard @batchwitness.manifest(a, b) is Ok(m) else { panic() }
  let raw = m.encode()
  for _ in 0..<20 {
    ignore(dense_trial(raw))
  }
  let samples = Array::makei(25, _ => dense_trial(raw))
  println("wire=\{raw.length()}")
  summarize("parse", samples.map(x => x.0))
  summarize("solve", samples.map(x => x.1))
  summarize("verify", samples.map(x => x.2))
  summarize("total", samples.map(x => x.3))
}
