///|
fn sample(names : Array[String]) -> Bytes raise @zip.ZipError {
  let zip = @zip.Archive()
  for name in names {
    zip.insert(
      name,
      if name.has_suffix("/") {
        b""
      } else {
        b"x"
      },
      compression=Store,
    )
  }
  @zip.write(zip)
}

///|
fn need(
  label : String,
  patterns : Array[String],
  count~ : Int32 = 1,
) -> @entrycheck.Role {
  { label, patterns, count, }
}

///|
test "literal title differences and three distinct lengths" {
  let text = "稿😀e\u{301}!"
  let measured = @entrycheck.measure(text, limit=5)
  assert_eq(measured.scalars, 5)
  assert_eq(measured.utf8_bytes, 11)
  assert_eq(measured.utf16_units, 6)
  assert_eq(measured.within_limit, Some(true))
  assert_eq(@entrycheck.measure(text, limit=4).within_limit, Some(false))
  assert_eq(@entrycheck.measure("").within_limit, None)
  guard @entrycheck.difference("😁＋稿", "😁+稿") is Some(diff) else {
    fail("lost width")
  }
  assert_eq(diff.position, 2)
  assert_eq(diff.expected, Some("＋"))
  assert_eq(diff.actual, Some("+"))
  guard @entrycheck.difference("a", "a ") is Some(d) else {
    fail("lost trailing space")
  }
  assert_eq(d.expected, None)
  assert_eq(d.actual, Some(" "))
  assert_true(@entrycheck.difference("A", "A") is None)
  assert_true(@entrycheck.difference("e\u{301}", "é") is Some(_))
}

///|
test "one shared folder, macOS extras and reassignment of a greedy first pick" {
  let zip = sample([
    "套件/", "套件/封面.JPG", "__MACOSX/._稿.jpg", "套件/图稿.jpg", "套件/说明.pdf",
  ])
  let roles = [
    need("图", ["*.jpg", "封面.jpg"]),
    need("封面", ["封面.jpg"]),
  ]
  guard @entrycheck.audit(zip, roles, strip_root=true) is Ok(r) else {
    fail("expected a report")
  }
  assert_true(r.complete)
  assert_eq(r.root, Some("套件"))
  assert_eq(r.paths[1], "套件/封面.JPG")
  assert_eq(r.candidates_by_role, [[1, 3], [1]])
  assert_eq(r.allocation.file_by_slot, [3, 1])
  assert_eq(r.findings.map(f => f.index), [2, 4])
  assert_true(r.findings[0].reason is Metadata)
  assert_true(r.findings[1].reason is Unused)
  assert_true(r.findings.all(f => !f.blocking))
}

///|
test "a witness for three roles contending for two files, not a prescribed extension" {
  let zip = sample(["a.jpg", "b.png", "无关.pdf"])
  let roles = [
    need("主图", ["*.jpg"]),
    need("细节", ["*.png", "*.jpg"], count=2),
  ]
  guard @entrycheck.audit(zip, roles) is Ok(r) else { fail("bad rules") }
  assert_false(r.complete)
  assert_eq(r.role_by_slot, [0, 1, 1])
  guard r.allocation.shortage is Some(s) else { fail("missing shortage") }
  assert_eq(s.slots, [0, 1, 2])
  assert_eq(s.files, [0, 1])
}

///|
test "all confusable duplicates are withheld, even if other records suffice" {
  let zip = sample(["稿.png", "稿.png", "稿.PNG", "备用.png"])
  guard @entrycheck.audit(zip, [need("稿", ["*.png"])]) is Ok(r) else {
    fail("audit")
  }
  assert_eq(r.candidates_by_role, [[3]])
  assert_eq(r.allocation.matched, 1)
  assert_false(r.complete)
  assert_true(r.findings[0].reason is Duplicate)
  assert_true(r.findings[2].reason is CaseCollision)
  assert_eq(r.findings[2].related, Some(0))
}

///|
test "literal path case, scalar ? and no matching through a slash" {
  let zip = sample([
    "A/🐸.PNG", "a/nested/2.png", "A/xx.png", "A/青.ｐｎｇ",
  ])
  let roles = [
    need("a", ["A/?.png"]),
    need("b", ["a/*.png"]),
    need("c", ["*.png"]),
  ]
  guard @entrycheck.audit(zip, roles) is Ok(r) else { fail("bad input") }
  assert_eq(r.candidates_by_role, [[0], [], []])
  guard @entrycheck.audit(zip, roles, fold_extension=false) is Ok(s) else {
    fail("unexpected")
  }
  assert_eq(s.candidates_by_role, [[], [], []])
}

///|
test "both explicit and implicit file-folder collisions, traversal and blank contents" {
  for
    names in [
      ["manual", "manual/p.pdf"],
      ["manual/p.pdf", "manual"],
      ["manual", "manual/", "manual/p.pdf"],
    ] {
    let zip = sample(names)
    guard @entrycheck.audit(zip, [need("item", ["*", "*/*"])]) is Ok(r) else {
      fail("no report")
    }
    assert_true(r.findings.all(f => f.reason is FileAsFolder))
    assert_eq(r.candidates_by_role, [[]])
  }
  let zip = @zip.Archive()
  zip.insert("empty.png", b"", compression=Store)
  zip.insert("../稿.png", b"x", compression=Store)
  zip.insert("a\\稿.png", b"x", compression=Store)
  guard @entrycheck.audit(@zip.write(zip), [need("图", ["*.png"])]) is Ok(r) else {
    fail("not audited")
  }
  assert_true(r.findings[0].reason is Empty)
  assert_true(r.findings[1].reason is UnsupportedPath)
  assert_true(r.findings[2].reason is UnsupportedPath)
  assert_eq(r.allocation.matched, 0)
}

///|
test "encrypted central records are not usable and payload integrity isn't asserted" {
  let data = sample(["a"]).to_array()
  data[40] = b'\x01'
  guard @entrycheck.audit(Bytes::from_array(data), [need("file", ["a"])])
    is Ok(r) else {
    fail("encrypted")
  }
  assert_true(r.findings[0].reason is Encrypted)
  assert_eq(r.allocation.matched, 0)
  // A changed payload with intact metadata must not be described as CRC-checked.
  let other = sample(["a"]).to_array()
  other[31] = b'y'
  guard @entrycheck.audit(Bytes::from_array(other), [need("file", ["a"])])
    is Ok(s) else {
    fail("payload")
  }
  assert_true(s.complete)
}

///|
test "do not guess a common root or ignore empty folders" {
  let roles = [need("poster", ["*.png"])]
  for
    names in [
      ["A/1.png", "2.png"],
      ["A/1.png", "B/"],
      ["A/1.png", "a/2.png"],
      ["plain.png"],
    ] {
    assert_true(
      @entrycheck.audit(sample(names), roles, strip_root=true)
      is Err(MixedRoots),
    )
  }
  assert_true(
    @entrycheck.audit(sample([]), roles, strip_root=true) is Err(NoCommonFolder),
  )
}

///|
test "reject bad rules before inspecting even a malformed archive" {
  assert_true(@entrycheck.audit(b"", []) is Err(EmptyChecklist))
  let a = need("a", ["*"])
  assert_true(@entrycheck.audit(b"", [a, a]) is Err(InvalidLabel(1)))
  assert_true(
    @entrycheck.audit(b"", [need("  ", ["*"])]) is Err(InvalidLabel(0)),
  )
  assert_true(
    @entrycheck.audit(b"", [need("a", ["*"], count=0)]) is Err(InvalidCount(0)),
  )
  assert_true(
    @entrycheck.audit(b"", [need("a", ["*"], count=257)])
    is Err(Graph(TooManySlots)),
  )
  assert_true(
    @entrycheck.audit(b"", [need("a", [])]) is Err(InvalidPatterns(0)),
  )
  for
    pattern in [
      "/a",
      "a//b",
      "b/../a",
      "a.",
      "C:*.jpg",
      "a/**.jpg",
      "a\\b",
      String::make(257, 'x'),
    ] {
    assert_true(
      @entrycheck.audit(b"", [need("a", ["*", pattern])])
      is Err(InvalidSelector(0, 1)),
    )
  }
}
