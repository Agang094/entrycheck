///|
/// A bounded, whole-path wildcard matcher. '*' consumes zero or more scalars,
/// '?' consumes one, and neither can cross a slash. Only the segment after
/// the last literal dot of the pattern's basename may fold ASCII case.
priv struct Selector {
  pattern : Array[Char]
  fold_from : Int32
}

///|
priv struct Budget {
  mut left : Int32
}

///|
/// Check relative portable paths before any attempt to match them. The caller
/// removes just the trailing slash on a directory entry. Never clean a path.
fn regular_path(path : String, pattern~ : Bool) -> Bool {
  if path.is_empty() || path.length() > 2048 {
    return false
  }
  let mut depth = 0
  for part in path.split("/") {
    depth += 1
    if depth > 64 ||
      part.is_empty() ||
      part == "." ||
      part == ".." ||
      part.has_suffix(".") ||
      part.has_suffix(" ") {
      return false
    }
  }
  for c in path {
    if c.is_control() ||
      c == '\\' ||
      c == ':' ||
      c == '<' ||
      c == '>' ||
      c == '"' ||
      c == '|' ||
      (!pattern && (c == '*' || c == '?')) {
      return false
    }
  }
  true
}

///|
fn compile_selector(path : String, fold_extension : Bool) -> Selector? {
  if path.length() > 256 ||
    !regular_path(path, pattern=true) ||
    path.contains("**") {
    return None
  }
  let pattern = path.to_array()
  let mut fold_from = pattern.length()
  if fold_extension {
    for i, c in pattern {
      if c == '/' {
        fold_from = pattern.length()
      }
      if c == '.' && i > 0 && pattern[i - 1] != '/' {
        fold_from = i + 1
      }
    }
  }
  Some({ pattern, fold_from, })
}

///|
/// Match by retrying the most recent star with one extra scalar. Once a
/// slash was consumed, backtracking to an earlier segment cannot help.
/// The step budget is shared across the entire audit. Exhaustion is an
/// explicit error, not a failure to match or a partial success.
fn matches(selector : Selector, text : Array[Char], budget : Budget) -> Bool? {
  let p = selector.pattern
  let mut i = 0
  let mut j = 0
  let mut star = -1
  let mut retry = 0
  while j < text.length() {
    if budget.left <= 0 {
      return None
    }
    budget.left -= 1
    if i < p.length() && p[i] == '*' {
      star = i
      retry = j
      i += 1
    } else if i < p.length() &&
      (
        p[i] == text[j] ||
        (p[i] == '?' && text[j] != '/') ||
        (
          i >= selector.fold_from &&
          p[i].to_ascii_lowercase() == text[j].to_ascii_lowercase()
        )
      ) {
      if text[j] == '/' {
        star = -1
      }
      j += 1
      i += 1
    } else if star >= 0 && text[retry] != '/' {
      retry += 1
      j = retry
      i = star + 1
    } else {
      return Some(false)
    }
  }
  while i < p.length() && p[i] == '*' {
    i += 1
  }
  Some(i == p.length())
}
