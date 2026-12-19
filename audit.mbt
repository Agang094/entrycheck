///|
/// Require count distinct files. Each may match ANY of patterns. All roles
/// draw from the same pool, with at most one use of each central record.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct Role {
  label : String
  count : Int32
  patterns : Array[String]
}

///|
/// Input errors are distinct from a well-formed audit that found problems.
/// Rule and pattern positions are zero-based.
#derive(Eq, @debug.Debug)
pub(all) enum AuditError {
  EmptyChecklist
  InvalidLabel(Int32)
  InvalidCount(Int32)
  InvalidPatterns(Int32)
  InvalidSelector(Int32, Int32)
  MixedRoots
  NoCommonFolder
  ArchiveTooLarge
  MatchBudgetExceeded
  Graph(GraphError)
}

///|
/// Only metadata and unused entries are advisory. Other findings exclude
/// that entry from the candidate graph. 'related' is another record index.
#derive(Eq, @debug.Debug, ToJson)
pub(all) enum Reason {
  Metadata
  Unused
  UnsupportedPath
  Duplicate
  CaseCollision
  FileAsFolder
  Empty
  Encrypted
}

///|
#derive(Eq, @debug.Debug, ToJson)
pub struct Finding {
  index : Int32
  reason : Reason
  related : Int32?
  blocking : Bool
}

///|
/// Every file index (including the shortage witness) refers to paths, in
/// unmodified directory order. role_by_slot refers to the input Role array.
/// 'complete' covers this directory policy only. It says nothing about file
/// contents, authorship or a competition's other requirements.
#derive(Eq, @debug.Debug, ToJson)
pub struct Report {
  paths : Array[String]
  role_by_slot : Array[Int32]
  candidates_by_role : Array[Array[Int32]]
  root : String?
  findings : Array[Finding]
  allocation : Allocation
  complete : Bool
}

///|
fn compile_rules(
  roles : Array[Role],
  fold : Bool,
) -> Result[Array[Array[Selector]], AuditError] {
  if roles.is_empty() {
    return Err(EmptyChecklist)
  }
  if roles.length() > 256 {
    return Err(Graph(TooManySlots))
  }
  let labels : Map[String, Bool] = Map([])
  let result = []
  let mut capacity = 256
  for i, role in roles {
    if role.label.length() > 128 ||
      role.label.is_blank() ||
      labels.contains(role.label) {
      return Err(InvalidLabel(i))
    }
    labels[role.label] = true
    if role.count <= 0 {
      return Err(InvalidCount(i))
    }
    if role.count > capacity {
      return Err(Graph(TooManySlots))
    }
    capacity -= role.count
    if role.patterns.is_empty() || role.patterns.length() > 8 {
      return Err(InvalidPatterns(i))
    }
    let row = []
    for j, pattern in role.patterns {
      guard compile_selector(pattern, fold) is Some(s) else {
        return Err(InvalidSelector(i, j))
      }
      row.push(s)
    }
    result.push(row)
  }
  Ok(result)
}

///|
fn system_path(name : String) -> Bool {
  for part in name.split("/") {
    if part == "__MACOSX" ||
      part == "Thumbs.db" ||
      part == ".DS_Store" ||
      part.has_prefix("._") {
      return true
    }
  }
  false
}

///|
fn ascii_key(name : String) -> String {
  String::from_iter(name.iter().map(c => c.to_ascii_lowercase()))
}

///|
/// Restrict the graph conservatively: do not silently accept one of several
/// conflicting files, even if the others are encrypted or empty. A tree
/// conflict is evaluated on the full path before any common root is stripped.
fn examine(
  entries : Array[@archive.Entry],
  strip_root : Bool,
  findings : Array[Finding],
) -> Result[(String?, Array[Array[Char]?]), AuditError] {
  let blocked = Array::make(entries.length(), false)
  let metadata = Array::make(entries.length(), false)
  let names : Array[String?] = Array::make(entries.length(), None)
  let by_name : Map[String, Int32] = Map([])
  let mut root : String? = None
  let mut mixed = false
  fn record(i : Int32, reason : Reason, related : Int32?) -> Unit {
    let blocking = reason != Metadata && reason != Unused
    if blocking {
      blocked[i] = true
    }
    findings.push({ index: i, reason, related, blocking, })
  }
  for i, entry in entries {
    let name = if entry.is_directory && entry.path.has_suffix("/") {
      entry.path[:entry.path.length() - 1].to_owned()
    } else {
      entry.path
    }
    if !regular_path(name, pattern=false) {
      record(i, UnsupportedPath, None)
      continue
    }
    names[i] = Some(name)
    let key = ascii_key(name)
    if by_name.get(key) is Some(j) {
      let reason = if entries[j].is_directory != entry.is_directory {
        FileAsFolder
      } else if entries[j].path == entry.path {
        Duplicate
      } else {
        CaseCollision
      }
      // Mark the initial record as well as each later record.
      if !blocked[j] {
        record(j, reason, Some(i))
      }
      record(i, reason, Some(j))
    } else {
      by_name[key] = i
    }
    if system_path(name) {
      metadata[i] = true
      record(i, Metadata, None)
      continue
    }
    if strip_root {
      let first = match entry.path.split_once("/") {
        Some((head, _)) => head.to_owned()
        None => {
          mixed = true
          continue
        }
      }
      if root is Some(current) && current != first {
        mixed = true
      }
      root = Some(first)
    }
    if !entry.is_directory {
      if entry.is_encrypted {
        record(i, Encrypted, None)
      }
      if entry.declared_bytes == 0UL {
        record(i, Empty, None)
      }
    }
  }
  if mixed {
    return Err(MixedRoots)
  }
  if strip_root && root is None {
    return Err(NoCommonFolder)
  }
  let result : Array[Array[Char]?] = Array::make(entries.length(), None)
  for i, item in names {
    guard item is Some(name) else { continue }
    // Detect implicit parent directories as well as explicit ones.
    let key = ascii_key(name)
    for j = 0; j < key.length(); j = j + 1 {
      if key[j] == 47 &&
        by_name.get_from_string(key[:j]) is Some(parent) &&
        !entries[parent].is_directory {
        if !blocked[parent] {
          record(parent, FileAsFolder, Some(i))
        }
        record(i, FileAsFolder, Some(parent))
        break
      }
    }
  }
  for i, item in names {
    if blocked[i] || metadata[i] || entries[i].is_directory {
      continue
    }
    guard item is Some(name) else { continue }
    result[i] = Some(
      match root {
        Some(folder) => name[folder.length() + 1:].to_array()
        None => name.to_array()
      },
    )
  }
  Ok((root, result))
}

///|
/// Check up to 64 MiB of ZIP data without inflating the entries. Limits
/// include 10,000 directory records, 8 MiB of directory data and 20 million
/// matching steps. An error never produces a partial Report. Selector
/// alternatives are a union: each file appears at most once in a role's row.
pub fn audit(
  bytes : Bytes,
  roles : Array[Role],
  strip_root~ : Bool = false,
  fold_extension~ : Bool = true,
) -> Result[Report, AuditError] raise @zip.ZipError {
  if bytes.length() > 67108864 {
    return Err(ArchiveTooLarge)
  }
  let selectors = match compile_rules(roles, fold_extension) {
    Ok(value) => value
    Err(e) => return Err(e)
  }
  let entries = @archive.parse(bytes)
  let findings = []
  let (root, files) = match examine(entries, strip_root, findings) {
    Ok(value) => value
    Err(e) => return Err(e)
  }
  let budget : Budget = { left: 20000000, }
  let role_by_slot = []
  let candidates_by_role = []
  let slots = []
  let mut edges_left = 131072
  for i, row in selectors {
    let candidates = []
    for j, file in files {
      guard file is Some(chars) else { continue }
      for s in row {
        guard matches(s, chars, budget) is Some(accepted) else {
          return Err(MatchBudgetExceeded)
        }
        if accepted {
          candidates.push(j)
          break
        }
      }
    }
    if candidates.length() * roles[i].count > edges_left {
      return Err(Graph(TooManyEdges))
    }
    edges_left -= candidates.length() * roles[i].count
    candidates_by_role.push(candidates)
    for _ in 0..<roles[i].count {
      role_by_slot.push(i)
      slots.push(candidates)
    }
  }
  let allocation = match allocate(slots, entries.length()) {
    Ok(value) => value
    Err(e) => return Err(Graph(e))
  }
  let used = Array::make(entries.length(), false)
  for i in allocation.file_by_slot {
    if i >= 0 {
      used[i] = true
    }
  }
  for i, file in files {
    if file is Some(_) && !used[i] {
      findings.push({
        index: i,
        reason: Unused,
        related: None,
        blocking: false,
      })
    }
  }
  let complete = allocation.shortage is None && !findings.any(f => f.blocking)
  Ok({
    paths: entries.map(e => e.path),
    role_by_slot,
    candidates_by_role,
    root,
    findings,
    allocation,
    complete,
  })
}
