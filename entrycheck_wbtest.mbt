///|
/// Small independent oracle: enumerate partial assignments, no augmenting paths.
fn oracle(g : Array[Array[Int32]], slot : Int32, used : Int32) -> Int32 {
  if slot == g.length() {
    return 0
  }
  let mut best = oracle(g, slot + 1, used)
  for f in g[slot] {
    let bit = 1 << f
    if (used & bit) == 0 {
      let candidate = 1 + oracle(g, slot + 1, used | bit)
      if candidate > best {
        best = candidate
      }
    }
  }
  best
}

///|
test "exhaustive comparison with all partial matchings on small graphs" {
  let mut checked = 0
  for n in 0..<=3 {
    for m in 0..<=3 {
      for bits in 0..<(1 << (n * m)) {
        let g : Array[Array[Int32]] = []
        for i in 0..<n {
          let row = []
          for j in 0..<m {
            if (bits & (1 << (i * m + j))) != 0 {
              row.push(j)
            }
          }
          g.push(row)
        }
        guard allocate(g, m) is Ok(a) else { fail("valid graph declined") }
        assert_eq(a.matched, oracle(g, 0, 0))
        let mut count = 0
        let used = Array::make(m, false)
        assert_eq(a.file_by_slot.length(), n)
        for i, j in a.file_by_slot {
          if j == -1 {
            continue
          }
          assert_true(g[i].contains(j))
          assert_false(used[j])
          used[j] = true
          count += 1
        }
        assert_eq(count, a.matched)
        match a.shortage {
          None => assert_eq(count, n)
          Some(s) => {
            let reached = Array::make(m, false)
            let mut prev = -1
            for i in s.slots {
              assert_true(i > prev)
              prev = i
              for f in g[i] {
                reached[f] = true
              }
            }
            let actual = []
            for j, b in reached {
              if b {
                actual.push(j)
              }
            }
            assert_eq(s.files, actual)
            assert_true(s.files.length() < s.slots.length())
            assert_eq(n - count, s.slots.length() - s.files.length())
          }
        }
        checked += 1
      }
    }
  }
  assert_eq(checked, 689)
}
