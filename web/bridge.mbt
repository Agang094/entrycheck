///|
/// Only stable, displayable diagnostics cross the JS boundary. Input strings
/// and archive entries are data: no filenames are treated as HTML.
fn error_detail(err : @entrycheck.AuditError) -> String {
  match err {
    EmptyChecklist => "请先添加一种必交材料。"
    InvalidLabel(i) => "第\{i+1}种材料名称为空、重复或过长。"
    InvalidCount(i) => "第\{i+1}种材料的份数必须是正整数。"
    InvalidPatterns(i) => "第\{i+1}种材料应有 1 至 8 个匹配条件。"
    InvalidSelector(i, j) =>
      "第\{i+1}种材料的第\{j+1}个路径无效。请用相对路径，勿写连续星号。"
    MixedRoots =>
      "压缩包最外层有散放的文件或多个文件夹。请取消“略过一层”，或将材料放进同一个文件夹后再打包。"
    NoCommonFolder =>
      "找不到可略过的外层文件夹。请取消“略过一层”或检查压缩包是否为空。"
    ArchiveTooLarge => "压缩包超过 64 MiB。请减少不需要的材料。"
    MatchBudgetExceeded =>
      "文件和通配符组合过多。请先缩小路径范围，本次没有得出结论。"
    Graph(TooManySlots) => "材料合计超过 256 份。"
    Graph(TooManyEdges) =>
      "匹配范围过宽。请限定文件名或子目录后再试。"
    Graph(_) => "无法为材料分配文件，请核对压缩包与清单。"
  }
}

///|
fn failure(detail : String) -> String {
  let obj : Json = { "error": detail }
  obj.stringify()
}

///|
#export_name("inspect_zip")
pub fn inspect_zip(
  body : Bytes,
  rules : String,
  strip_root : Bool,
  fold_extension : Bool,
) -> String {
  if rules.length() > 262144 {
    return failure("清单过长，请缩短后重试。")
  }
  let roles : Array[@entrycheck.Role] = @json.from_json(
    @json.parse(rules, reject_duplicate_keys=true),
  ) catch {
    _ => return failure("无法读取清单，请检查各行格式。")
  }
  let result = @entrycheck.audit(body, roles, strip_root~, fold_extension~) catch {
    @zip.ZipError(InvalidUtf8, _) =>
      return failure(
        "文件名无法用 UTF-8 读取。请用支持 UTF-8 文件名的工具重新压缩。",
      )
    @zip.ZipError(LimitExceeded(..), _) =>
      return failure(
        "目录超过 8 MiB 或超过一万条记录。请精简后重试。",
      )
    _ =>
      return failure(
        "未能读取 ZIP 目录。请确认文件格式及下载是否完整，分卷包请先合并。",
      )
  }
  match result {
    Err(e) => failure(error_detail(e))
    Ok(r) => @json.Json(r).stringify()
  }
}

///|
#export_name("compare_text")
pub fn compare_text(expected : String, actual : String) -> String {
  match @entrycheck.difference(expected, actual) {
    Some(difference) => @json.Json(difference).stringify()
    None => "null"
  }
}

///|
#export_name("text_count")
pub fn text_count(text : String, maximum : Int32) -> String {
  let stats = if maximum < 0 {
    @entrycheck.measure(text)
  } else {
    @entrycheck.measure(text, limit=maximum)
  }
  @json.Json(stats).stringify()
}

///|
/// Synthetic archives test names only. Payloads are placeholders.
#export_name("demo_zip")
pub fn demo_zip(extra_image : Bool) -> Bytes {
  let archive = @zip.Archive()
  archive.insert("样稿/封面.JPG", b"example", compression=Store)
  archive.insert("样稿/设计说明.pdf", b"example", compression=Store)
  if extra_image {
    archive.insert("样稿/应用图.png", b"example", compression=Store)
  }
  @zip.write(archive) catch {
    _ => b""
  }
}
