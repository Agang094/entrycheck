///|
/// Independent reference: dynamic programming on all pattern/text prefixes.
/// Deliberately limited to the case-sensitive grammar for this oracle.
fn reference(pattern : Array[Char], text : Array[Char]) -> Bool {
  let mut row = Array::make(text.length() + 1, false)
  row[0] = true
  for token in pattern {
    let next = Array::make(text.length() + 1, false)
    next[0] = row[0] && token == '*'
    for j, scalar in text {
      next[j + 1] = if token == '*' {
        row[j + 1] || (next[j] && scalar != '/')
      } else {
        row[j] && (token == scalar || (token == '?' && scalar != '/'))
      }
    }
    row = next
  }
  row[text.length()]
}

///|
fn words(alphabet : Array[String], depth : Int32) -> Array[String] {
  let queue = [""]
  let mut begin = 0
  for _ in 0..<depth {
    let end = queue.length()
    for i in begin..<end {
      for c in alphabet {
        queue.push(queue[i] + c)
      }
    }
    begin = end
  }
  queue
}

///|
test "compare the non-recursive selector to an independent prefix DP" {
  let texts = words(["a", "🐬", "/"], 4).map(s => s.to_array())
  let budget : Budget = { left: 20000000, }
  let mut checked = 0
  for pattern in words(["a", "🐬", "?", "*", "/"], 5) {
    guard compile_selector(pattern, false) is Some(selector) else { continue }
    for text in texts {
      let actual = matches(selector, text, budget)
      let expected = reference(selector.pattern, text)
      if actual != Some(expected) {
        fail("mismatch for \{pattern} and \{String::from_array(text)}")
      }
      checked += 1
    }
  }
  assert_true(checked > 200000)
}

///|
test "each backtrack costs budget, and exhaustion never looks like false" {
  guard compile_selector("*aaaab", true) is Some(s) else { fail("invalid") }
  let b : Budget = { left: 5, }
  assert_true(matches(s, "aaaaab".to_array(), b) is None)
  assert_eq(b.left, 0)
  assert_true(matches(s, "aaaab".to_array(), b) is None)
}
