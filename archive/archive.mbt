///|
/// One ZIP central-directory record. The index is zero-based, including
/// directories. The path is the decoded name, without case folding, separator
/// rewriting or path normalization. Sizes and encryption come from declarations.
#derive(Eq, @debug.Debug)
pub struct Entry {
  index : Int32
  path : String
  is_directory : Bool
  declared_bytes : UInt64
  compressed_bytes : UInt64
  is_encrypted : Bool
  /// Index of the first earlier record with the exact same decoded path.
  duplicate_of : Int32?
}

///|
/// List metadata from an immutable ZIP in memory, in central-directory order.
/// By default, bound directory data to 8 MiB and records to 10,000. Both
/// limits include directory records. A limit of zero permits zero of that
/// resource. The input byte buffer is already resident and is not size-limited.
///
/// Preserves duplicate records, directory names and encryption flags for policy
/// checks. The ZIP reader's typed errors propagate, including invalid UTF-8
/// and limit violations. Success does not validate local headers, CRCs, file
/// types or payloads, and does not imply that an archive can be extracted.
pub fn parse(
  bytes : Bytes,
  max_directory_bytes~ : UInt64 = 8388608UL,
  max_entries~ : UInt64 = 10000UL,
) -> Array[Entry] raise @zip.ZipError {
  let limits = @zip.DirectoryLimits(max_directory_bytes~, max_entries~)
  let size = bytes.length().to_uint64()
  let reader = @zip.DirectoryReader(size, limits~)
  let directory = for step = reader.advance(b"") {
    match step {
      Done(listing) => break listing
      NeedRead(request) => {
        // The core reader bounds requests by the supplied archive size.
        // Here that size is a Bytes length, so both ends fit an Int index.
        let start = request.offset().to_int()
        let end = start + request.length()
        continue reader.advance(bytes[start:end])
      }
    }
  }
  let first : Map[String, Int32] = Map([])
  let result : Array[Entry] = []
  for index, item in directory.entries() {
    let path = item.name()
    let duplicate_of = first.get(path)
    if duplicate_of is None {
      first[path] = index
    }
    result.push({
      index,
      path,
      is_directory: item.is_directory(),
      declared_bytes: item.uncompressed_size(),
      compressed_bytes: item.compressed_size(),
      is_encrypted: item.is_encrypted(),
      duplicate_of,
    })
  }
  result
}
