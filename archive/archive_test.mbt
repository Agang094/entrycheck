///|
test "list decoded names without path rewriting, in central-directory order" {
  let input = @zip.Archive()
  input.insert("交付/", b"", compression=Store)
  input.insert("交付/稿＋样片.png", b"payload", compression=Store)
  input.insert(" raw\\e\u{301} ", b"data", compression=Deflate)
  let entries = @archive.parse(@zip.write(input))
  @test.assert_eq(entries.length(), 3)
  @test.assert_eq(entries[0].path, "交付/")
  @test.assert_eq(entries[0].index, 0)
  assert_true(entries[0].is_directory)
  @test.assert_eq(entries[1].index, 1)
  @test.assert_eq(entries[1].path, "交付/稿＋样片.png")
  @test.assert_eq(entries[1].compressed_bytes, 7UL)
  @test.assert_eq(entries[1].declared_bytes, 7UL)
  assert_false(entries[1].is_encrypted)
  assert_false(entries[1].is_directory)
  @test.assert_eq(entries[2].path, " raw\\e\u{301} ")
  @test.assert_eq(entries[2].declared_bytes, 4UL)
}

///|
test "exact duplicate records point to the first, retaining every index" {
  let input = @zip.Archive()
  for name in ["A.pdf", "A.pdf", "a.pdf", "A.pdf", "a.pdf"] {
    input.insert(name, b"x", compression=Store)
  }
  let entries = @archive.parse(@zip.write(input))
  @test.assert_eq(entries.map(e => e.index), [0, 1, 2, 3, 4])
  @test.assert_eq(entries.map(e => e.duplicate_of), [
    None,
    Some(0),
    None,
    Some(0),
    Some(2),
  ])
}

///|
/// Store one byte under one ASCII character. No comments or extras, so the
/// central header begins at 30 + 1 + 1 and the directory occupies 46 + 1.
fn one_file() -> Bytes raise @zip.ZipError {
  let input = @zip.Archive()
  input.insert("x", b"!", compression=Store)
  @zip.write(input)
}

///|
test "limits include equality, zero and precise failure categories" {
  let empty = @zip.write(@zip.Archive())
  @test.assert_eq(
    @archive.parse(empty, max_entries=0UL, max_directory_bytes=0UL).length(),
    0,
  )
  let bytes = one_file()
  @test.assert_eq(
    @archive.parse(bytes, max_entries=1UL, max_directory_bytes=47UL).length(),
    1,
  )
  let @zip.ZipError(entries, _) = @test.expect_error(() => {
    @archive.parse(bytes, max_entries=0UL)
  })
  @test.assert_eq(entries, LimitExceeded(kind=Entries, limit=0UL, observed=1UL))
  let @zip.ZipError(directory, _) = @test.expect_error(() => {
    @archive.parse(bytes, max_directory_bytes=46UL)
  })
  @test.assert_eq(
    directory,
    LimitExceeded(kind=DirectoryBytes, limit=46UL, observed=47UL),
  )
}

///|
test "distinguish a missing end record, invalid signature and truncated payload range" {
  let bytes = one_file()
  let @zip.ZipError(missing, _) = @test.expect_error(() => {
    @archive.parse(bytes[:bytes.length() - 1].to_owned())
  })
  @test.assert_eq(missing, MissingEndOfCentral)
  let bad_signature = bytes.to_array()
  bad_signature[32] = b'?'
  let @zip.ZipError(invalid, _) = @test.expect_error(() => {
    @archive.parse(Bytes::from_array(bad_signature))
  })
  @test.assert_eq(invalid, InvalidSignature)
  let data = bytes.to_array()
  data[32 + 20] = b'\x08' // compressed data would run past the central directory
  let @zip.ZipError(truncated, _) = @test.expect_error(() => {
    @archive.parse(Bytes::from_array(data))
  })
  @test.assert_eq(truncated, Truncated)
}

///|
test "invalid UTF-8 in the central name is not silently replaced" {
  let data = one_file().to_array()
  data[32 + 46] = b'\xFF'
  let @zip.ZipError(kind, _) = @test.expect_error(() => {
    @archive.parse(Bytes::from_array(data))
  })
  @test.assert_eq(kind, InvalidUtf8)
}

///|
test "encrypted declaration survives without opening or trusting the payload" {
  let data = one_file().to_array()
  data[32 + 8] = b'\x01' // central flag, intentionally inconsistent with local header
  data[31] = b'?' // corrupt stored data, leaving the original CRC untouched
  let records = @archive.parse(Bytes::from_array(data))
  assert_true(records[0].is_encrypted)
  @test.assert_eq(records[0].path, "x")
}

///|
test "ZIP64 uncompressed size stays 64-bit even for a tiny archive" {
  // Change only the central declaration. Reading the entry would reject it.
  let bytes = one_file()
  let center = bytes[:79].to_array()
  for i in 0..<4 {
    center[32 + 24 + i] = b'\xFF'
  }
  center[32 + 30] = b'\x0c' // length of the ZIP64 extra field
  let extra = b"\x01\x00\x08\x00\x03\x00\x00\x00\x01\x00\x00\x00"
  let end = bytes[79:].to_array()
  end[12] = b'\x3b' // directory is now 47 + 12 bytes
  let large = Bytes::from_array(center) + extra + Bytes::from_array(end)
  let entries = @archive.parse(large)
  @test.assert_eq(entries[0].declared_bytes, 4294967299UL)
  @test.assert_eq(entries[0].compressed_bytes, 1UL)
}

///|
test "central names survive crossing the reader's chunk boundary" {
  let input = @zip.Archive()
  let name = String::make(65500, 'a') + ".pdf"
  input.insert(name, b"", compression=Store)
  input.insert("后记", b"", compression=Store)
  let entries = @archive.parse(@zip.write(input))
  @test.assert_eq(entries.length(), 2)
  assert_true(entries[0].path == name)
  @test.assert_eq(entries[1].path, "后记")
}

///|
/// Produced in memory by System.IO.Compression.ZipArchive, with UTF-8 names,
/// Deflate, and one synthetic 23-byte file. Independent of the MoonBit writer.
test "read a .NET ZIP and reject every proper prefix" {
  let bytes = b"\x50\x4B\x03\x04\x14\x00\x00\x08\x08\x00\x00\x00\x21\x5C\x4C\x84" +
    b"\xCC\x35\x19\x00\x00\x00\x17\x00\x00\x00\x10\x00\x00\x00\xE6\x8A" +
    b"\xA5\xE8\xA1\xA8\xEF\xBC\x8B\xE7\x94\xB2\x2E\x70\x64\x66\x2B\xAE" +
    b"\xCC\x2B\xC9\x48\x2D\xC9\x4C\x56\xC8\x4D\x2D\x49\x4C\x49\x2C\x49" +
    b"\x54\xC8\xCF\xCB\xA9\x04\x00\x50\x4B\x01\x02\x14\x00\x14\x00\x00" +
    b"\x08\x08\x00\x00\x00\x21\x5C\x4C\x84\xCC\x35\x19\x00\x00\x00\x17" +
    b"\x00\x00\x00\x10\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" +
    b"\x00\x00\x00\x00\x00\xE6\x8A\xA5\xE8\xA1\xA8\xEF\xBC\x8B\xE7\x94" +
    b"\xB2\x2E\x70\x64\x66\x50\x4B\x05\x06\x00\x00\x00\x00\x01\x00\x01" +
    b"\x00\x3E\x00\x00\x00\x47\x00\x00\x00\x00\x00"
  let records = @archive.parse(bytes)
  @test.assert_eq(records.length(), 1)
  @test.assert_eq(records[0].path, "报表＋甲.pdf")
  @test.assert_eq(records[0].compressed_bytes, 25UL)
  @test.assert_eq(records[0].declared_bytes, 23UL)
  for end in 0..<bytes.length() {
    let @zip.ZipError(kind, _) = @test.expect_error(() => {
      @archive.parse(bytes[:end].to_owned())
    })
    @test.assert_eq(kind, MissingEndOfCentral)
  }
}

///|
test "directories count towards the record limit before matching" {
  let input = @zip.Archive()
  input.insert("folder/", b"", compression=Store)
  input.insert("folder/a.png", b"", compression=Store)
  let bytes = @zip.write(input)
  let @zip.ZipError(kind, _) = @test.expect_error(() => {
    @archive.parse(bytes, max_entries=1UL)
  })
  @test.assert_eq(kind, LimitExceeded(kind=Entries, limit=1UL, observed=2UL))
}
