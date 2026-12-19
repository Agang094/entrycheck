///|
test "a longer path moves two existing assignments" {
  let result = @entrycheck.allocate([[0, 1], [1, 2], [0]], 3)
  guard result is Ok(a) else { fail("unexpected input error") }
  assert_eq(a.file_by_slot, [1, 2, 0])
  assert_eq(a.matched, 3)
  assert_true(a.shortage is None)
}

///|
test "two independent shortages and one irrelevant fulfilled role" {
  let result = @entrycheck.allocate([[0], [0], [1, 2], [], [2]], 3)
  guard result is Ok(a) else { fail("bad graph") }
  guard a.shortage is Some(s) else { fail("missing witness") }
  assert_eq(a.matched, 3)
  assert_eq(s.slots, [0, 1, 3])
  assert_eq(s.files, [0])
}

///|
test "limits, duplicate edges and invalid indices even after a shortage" {
  assert_true(@entrycheck.allocate([[], [2]], 2) is Err(UnknownFile(1, 2)))
  assert_true(@entrycheck.allocate([[-1]], 1) is Err(UnknownFile(0, -1)))
  assert_true(@entrycheck.allocate([], -1) is Err(InvalidFileCount))
  assert_true(@entrycheck.allocate([], 10001) is Err(InvalidFileCount))
  assert_true(
    @entrycheck.allocate(Array::make(257, []), 1) is Err(TooManySlots),
  )
  assert_true(
    @entrycheck.allocate([Array::make(131073, 0)], 1) is Err(TooManyEdges),
  )
  let result = @entrycheck.allocate([[0, 0], [0, 0]], 1)
  guard result is Ok(a) else { fail("duplicate edge") }
  assert_eq(a.matched, 1)
}
