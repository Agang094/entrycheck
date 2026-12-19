///|
/// Counts include all code points in the supplied text, even line breaks.
/// Combining marks count separately. None means the caller didn't set a cap.
#derive(Eq, @debug.Debug, ToJson)
pub struct TextStats {
  scalars : Int32
  utf8_bytes : Int32
  utf16_units : Int32
  within_limit : Bool?
}

///|
pub fn measure(text : String, limit? : Int32) -> TextStats {
  let scalars = text.char_length()
  {
    scalars,
    utf8_bytes: @utf8.encode(text).length(),
    utf16_units: text.length(),
    within_limit: limit.map(maximum => scalars <= maximum),
  }
}

///|
/// One-based scalar position. A missing scalar denotes the end of a string.
#derive(Eq, @debug.Debug, ToJson)
pub struct Difference {
  position : Int32
  expected : String?
  actual : String?
}

///|
/// Find the first unequal scalar without trimming, normalization or folding.
pub fn difference(expected : String, actual : String) -> Difference? {
  let a = expected.iter()
  let b = actual.iter()
  for offset = 1 {
    let x = a.next()
    let y = b.next()
    if x != y {
      return Some({
        position: offset,
        expected: x.map(c => c.to_string()),
        actual: y.map(c => c.to_string()),
      })
    }
    if x is None {
      break None
    }
    continue offset + 1
  }
}
