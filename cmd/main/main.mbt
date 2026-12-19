///|
/// A general image slot accepts a.png and b.png. The cover requires a.png.
fn main {
  for count in [1, 2] {
    let files = if count == 1 { ["a.png"] } else { ["a.png", "b.png"] }
    let images = if count == 1 { [0] } else { [0, 1] }
    let roles = ["image", "cover"]
    guard @entrycheck.allocate([images, [0]], count) is Ok(a) else {
      println("Invalid rules.")
      continue
    }
    println("\{count} file(s), \{a.matched}/2 roles filled")
    if a.shortage is Some(s) {
      println("  \{s.slots.length()} roles share \{s.files.length()} file(s).")
    } else {
      for i, j in a.file_by_slot {
        println("  \{roles[i]} -> \{files[j]}")
      }
    }
  }
}
