///|
fn counting_fixture(rows : Array[Array[String]]) -> Catalog raise {
  let input = Array::makei(rows.length(), i => Row::{
    id: i.to_string(),
    items: rows[i],
  })
  guard catalog("v", input, Independent) is Ok(c) else { fail("fixture") }
  c
}

///|
test "overlap, duplicate content, empty rows and names retained on both sides" {
  let a = counting_fixture([["a", "b", "a"], ["a", "b"], ["b"], []])
  let b = counting_fixture([["b", "c"], ["b", "c"], ["a"], ["c"]])
  let x = count_scope(a, b)
  assert_eq(x.names, 3)
  assert_eq(x.accepted[0], { kept: wide(2), lost: wide(1), gained: wide(2), })
  assert_eq(x.accepted[1], { kept: wide(2), lost: wide(0), gained: wide(1), })
  assert_eq(x.accepted[2], { kept: wide(0), lost: wide(1), gained: wide(1), })
  assert_eq(x.possible[2], wide(3))
  let shared = retained_catalog(b, a)
  assert_eq(shared.snapshot()[3], { id: "3", items: [], })
  let y = count_scope(retained_catalog(a, b), shared)
  assert_eq(y.names, 2)
  assert_eq(y.accepted[0], { kept: wide(2), lost: wide(1), gained: wide(0), })
  assert_eq(y.possible[3], wide(0))
}

///|
test "zero rows and rows without names give no nonempty request" {
  let a = counting_fixture([])
  for b in [a, counting_fixture([[], []])] {
    let counts = count_scope(a, b)
    for k in 0..<9 {
      let t = counts.accepted[k]
      assert_eq(t, { kept: wide(0), lost: wide(0), gained: wide(0), })
      if k > 0 {
        assert_eq(counts.possible[k], wide(0))
      }
    }
  }
}

///|
test "sixteen disjoint rows count all 65536 names without truncating C(n,8)" {
  let rows = Array::makei(16, i => {
    Array::makei(4096, j => (i * 4096 + j).to_string())
  })
  let a = counting_fixture(Array::makei(8, i => rows[i]))
  let b = counting_fixture(Array::makei(8, i => rows[8 + i]))
  let c = count_scope(a, b)
  assert_eq(c.names, 65536)
  assert_eq(c.possible[8].to_string(), "8435937701339247225663743728803840")
  let limit = ((wide(1) << 4096) - wide(1)) * wide(8)
  assert_eq(c.accepted[0], { kept: wide(0), lost: limit, gained: limit, })
  assert_eq(limit.to_string().length(), 1234)
  assert_eq(c.accepted[2].lost, wide(8 * 4096 * 4095 / 2))
  assert_eq(c.accepted[2].gained, c.accepted[2].lost)
}

///|
test "sixteen overlapping rows count each request just once, including sizes above eight" {
  let row = Array::makei(4096, i => i.to_string())
  let a = counting_fixture(Array::make(8, row))
  let c = count_scope(a, a)
  assert_eq(c.names, 4096)
  assert_eq(c.accepted[0].kept, (wide(1) << 4096) - wide(1))
  assert_eq(c.accepted[0].lost, wide(0))
  assert_eq(c.accepted[0].gained, wide(0))
  for k in 1..<9 {
    assert_eq(c.accepted[k].kept, c.possible[k])
  }
}

///|
test "eight independent gaps allow 512^8 distinct smallest losses" {
  let a = counting_fixture([Array::makei(4096, i => i.to_string())])
  let b = counting_fixture(
    Array::makei(8, i => {
      let row = []
      for j in 0..<4096 {
        if j / 512 != i {
          row.push(j.to_string())
        }
      }
      row
    }),
  )
  let c = count_scope(a, b)
  let mut all = wide(1)
  for k in 1..<9 {
    all = all * ((wide(1) << 512) - wide(1))
    if k < 8 {
      assert_eq(c.accepted[k].lost, wide(0))
    }
    assert_eq(c.accepted[k].gained, wide(0))
  }
  assert_eq(c.accepted[8].lost.to_string(), "4722366482869645213696")
  assert_eq(c.accepted[0].lost, all)
}

///|
test "filtering disjoint sides preserves empty alternatives and only charges remaining bytes" {
  let a = counting_fixture([["left", "left"], ["other"]])
  let b = counting_fixture([["right"]])
  let x = retained_catalog(a, b)
  let y = retained_catalog(b, a)
  assert_eq(x.snapshot(), [{ id: "0", items: [], }, { id: "1", items: [], }])
  assert_eq(y.snapshot(), [{ id: "0", items: [], }])
  assert_eq(x.identifier_bytes(), 3)
  assert_eq(y.identifier_bytes(), 2)
  let c = count_scope(x, y)
  assert_eq(c.names, 0)
  assert_eq(c.accepted[0], { kept: wide(0), lost: wide(0), gained: wide(0), })
  let none = counting_fixture([])
  assert_eq(count_scope(none, a).accepted[0].gained, wide(2))
  assert_eq(count_scope(a, none).accepted[0].lost, wide(2))
}

///|
test "all 4095 positive intersection sizes below 4096 with alternating signs" {
  // Row i lacks its own block of 2^i names. One name is present everywhere.
  // Binary subset sums make all 4095 nonempty intersections different.
  let rows = Array::makei(12, i => {
    let names = []
    for j in 0..<4096 {
      if j < 1 << i || j >= 2 << i {
        names.push(j.to_string())
      }
    }
    names
  })
  let a = counting_fixture(Array::makei(6, i => rows[i]))
  let b = counting_fixture(Array::makei(6, i => rows[i + 6]))
  let result = count_scope(a, b)
  // An independent product rule: rejection requires a nonempty choice
  // from every missing block on that side and any subset outside them.
  let mut left = wide(1)
  let mut right = wide(1)
  for i in 0..<6 {
    left = left * ((wide(1) << (1 << i)) - wide(1))
    right = right * ((wide(1) << (1 << (i + 6))) - wide(1))
  }
  let rejected_a = left << (4096 - 63)
  let rejected_b = right << 64
  let neither = left * right * wide(2)
  let totals = result.accepted[0]
  assert_eq(totals.lost, rejected_b - neither)
  assert_eq(totals.gained, rejected_a - neither)
  assert_eq(
    totals.kept,
    (wide(1) << 4096) - wide(1) - rejected_a - rejected_b + neither,
  )
  assert_eq(result.accepted[6].lost, wide(1) << 51)
  assert_eq(result.accepted[6].gained, wide(1) << 15)
}
