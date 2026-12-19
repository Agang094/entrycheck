///|
/// Problems with the candidate graph. All indices are zero-based.
#derive(Eq, @debug.Debug)
pub(all) enum GraphError {
  TooManySlots
  InvalidFileCount
  TooManyEdges
  UnknownFile(Int32, Int32)
}

///|
/// A set of required slots and their complete neighborhood in a candidate graph.
/// When present, the shortfall equals slots.length() - files.length().
#derive(Eq, @debug.Debug, ToJson)
pub struct Shortage {
  slots : Array[Int32]
  files : Array[Int32]
}

///|
/// file_by_slot[i] is the file index assigned to slot i, or -1 if unmatched.
/// The solution is deterministic for a given traversal order. It need not be
/// the only possible assignment or the only witness.
#derive(Eq, @debug.Debug, ToJson)
pub struct Allocation {
  file_by_slot : Array[Int32]
  matched : Int32
  shortage : Shortage?
}

///|
/// Breadth-first alternating search. Reconstruct the path from its free file
/// backwards. A failed search leaves both maps untouched.
fn augment(
  start : Int32,
  edges : Array[Array[Int32]],
  file_by_slot : Array[Int32],
  owner : Array[Int32],
) -> Bool {
  let parent = Array::make(owner.length(), -1)
  let queue = [start]
  let mut head = 0
  while head < queue.length() {
    let slot = queue[head]
    head += 1
    for file in edges[slot] {
      if parent[file] >= 0 {
        continue
      }
      parent[file] = slot
      if owner[file] == -1 {
        let mut cursor = file
        while cursor != -1 {
          let at = parent[cursor]
          let previous = file_by_slot[at]
          owner[cursor] = at
          file_by_slot[at] = cursor
          cursor = previous
        }
        return true
      }
      queue.push(owner[file])
    }
  }
  false
}

///|
/// Begin from *all* unmatched slots in the final matching. Every file we
/// reach has an owner, or an augmenting path would still exist. Including
/// each such owner makes the deficit of this set equal to the global deficit.
fn explain(
  edges : Array[Array[Int32]],
  file_by_slot : Array[Int32],
  owner : Array[Int32],
) -> Shortage {
  let seen_l = Array::make(edges.length(), false)
  let seen_r = Array::make(owner.length(), false)
  let queue : Array[Int32] = []
  for i, f in file_by_slot {
    if f < 0 {
      queue.push(i)
      seen_l[i] = true
    }
  }
  let mut head = 0
  while head < queue.length() {
    let slot = queue[head]
    head += 1
    for file in edges[slot] {
      if seen_r[file] {
        continue
      }
      seen_r[file] = true
      let at = owner[file]
      if at >= 0 && !seen_l[at] {
        seen_l[at] = true
        queue.push(at)
      }
    }
  }
  let slots : Array[Int32] = []
  let files : Array[Int32] = []
  for i, seen in seen_l {
    if seen {
      slots.push(i)
    }
  }
  for i, seen in seen_r {
    if seen {
      files.push(i)
    }
  }
  { slots, files, }
}

///|
/// Assign distinct file indices to as many slots as possible. edges[i] lists
/// all candidates for slot i, ordered by preference. Repeated indices in
/// one row are harmless. Validate the entire input before any search.
/// Work is capped by 256 slots, 10,000 files and 131,072 candidate edges.
/// A graph over a limit is an error, never a partial pass.
pub fn allocate(
  edges : Array[Array[Int32]],
  file_count : Int32,
) -> Result[Allocation, GraphError] {
  if edges.length() > 256 {
    return Err(TooManySlots)
  }
  if file_count < 0 || file_count > 10000 {
    return Err(InvalidFileCount)
  }
  let mut capacity = 131072
  for i, row in edges {
    if row.length() > capacity {
      return Err(TooManyEdges)
    }
    capacity -= row.length()
    for f in row {
      if f < 0 || f >= file_count {
        return Err(UnknownFile(i, f))
      }
    }
  }
  let file_by_slot = Array::make(edges.length(), -1)
  let owner = Array::make(file_count, -1)
  let mut matched = 0
  for i in 0..<edges.length() {
    if augment(i, edges, file_by_slot, owner) {
      matched += 1
    }
  }
  let shortage = if matched == edges.length() {
    None
  } else {
    Some(explain(edges, file_by_slot, owner))
  }
  Ok({ file_by_slot, matched, shortage, })
}
