///|
/// All eight original rows contain the same n names. Each replacement
/// removes a different name and introduces one private to that target.
fn choose(n : Int32, k : Int32) -> @bigint.BigInt {
  if k < 0 || k > n {
    return @bigint.BigInt::from_int(0)
  }
  let mut out = @bigint.BigInt::from_int(1)
  for i in 1..<=k {
    out = out *
      @bigint.BigInt::from_int(n - i + 1) /
      @bigint.BigInt::from_int(i)
  }
  out
}

///|
fn exact_exchange(change : @batchwitness.Impact, n : Int32) -> Bool {
  let one = @bigint.BigInt::from_int(1)
  let lost = one << (n - 8)
  let kept = (one << n) - one - lost
  let gained = one << (n + 2)
  let all = change.full
  let common = change.retained
  let by_size_ok = Array::makei(8, i => {
    let k = i + 1
    let lost_k = if k < 8 {
      @bigint.BigInt::from_int(0)
    } else {
      choose(n - 8, k - 8)
    }
    let kept_k = choose(n, k) - lost_k
    let gained_k = @bigint.BigInt::from_int(8) * choose(n - 1, k - 1)
    let full = all.by_size[i]
    let retained = common.by_size[i]
    full.possible == choose(n + 8, k) &&
    full.kept == kept_k &&
    full.lost == lost_k &&
    full.gained == gained_k &&
    retained.possible == choose(n, k) &&
    retained.kept == kept_k &&
    retained.lost == lost_k &&
    retained.gained.is_zero()
  }).all(x => x)
  all.names == n + 8 &&
  by_size_ok &&
  common.names == n &&
  all.totals.kept == kept &&
  common.totals.kept == kept &&
  all.totals.lost == lost &&
  common.totals.lost == lost &&
  all.totals.gained == gained &&
  common.totals.gained.is_zero() &&
  all.by_size[0].gained.equal_int(8) &&
  common.by_size[7].lost.equal_int(1) &&
  all.by_size[7].lost.equal_int(1)
}

///|
fn measure_impact(a : @batchwitness.Catalog, b : @batchwitness.Catalog) -> Unit {
  let us = []
  for i in 0..<29 {
    let start = @bench.monotonic_clock_start()
    guard @batchwitness.impact(a, b) is Ok(change) else { panic() }
    let elapsed = @bench.monotonic_clock_end(start)
    guard exact_exchange(change, 4096) else { panic() }
    if i >= 4 {
      us.push(elapsed)
    }
  }
  us.sort()
  println(
    "impact names=4104 shared=4096 lost_at_eight=1 warmup=4 n=25 median_us=\{us[12]} p95_us=\{us[23]}",
  )
}
