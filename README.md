# EntryCheck

One PNG can match both “preview” and “cover”. If the call requires two separate
files, independent presence checks would pass a submission that is one file short.

EntryCheck is a MoonBit library for local submission checks. Give it ZIP bytes and a
checklist. It returns one possible file assignment, a reason for any shortfall
and the original path for each record. No extraction or network access is needed.

## 离线检查页面

[中文使用说明](web/README.md)包括清单语法、限制和可自行验证的缺件示例。
在仓库根目录运行以下命令，然后用桌面浏览器打开 `_build/EntryCheck.html`。
页面在本机核对 ZIP 目录、邮件标题和说明字数。无需上传材料。

```sh
moon build --target js --release
node web/build.mjs
node web/test.mjs
```

Use Node.js 20 or later for the browser build and the worker tests.
The resulting HTML works on its own. It does not inspect file contents.

## Run the example

Install the [MoonBit toolchain](https://www.moonbitlang.com/download/).
Tested with moon 0.1.20261207. The ZIP adapter uses an experimental core API.

```sh
git clone https://github.com/Agang094/entrycheck.git
cd entrycheck
moon check --deny-warn
moon build
moon test
moon run cmd/main
```

```text
1 file(s), 1/2 roles filled
  2 roles share 1 file(s).
2 file(s), 2/2 roles filled
  image -> b.png
  cover -> a.png
```

## Check a ZIP

Import `Agang094/entrycheck` as `@entrycheck` in a consuming package.
The following function accepts a ZIP already in memory. Handle a malformed
archive separately from a valid checklist that cannot be satisfied.

```moonbit nocheck
///|
fn preflight(bytes : Bytes) -> Unit raise {
  let roles : Array[@entrycheck.Role] = [
    { label: "image", count: 1, patterns: ["*.jpg", "*.png"], },
    { label: "cover", count: 1, patterns: ["cover.png"], },
  ]
  match @entrycheck.audit(bytes, roles) {
    Err(_) => println("Check the rules, limits and folder layout.")
    Ok(r) => {
      println(r.allocation.matched)
      if r.allocation.shortage is Some(s) {
        for i in s.files {
          println(r.paths[i])
        }
        for i in s.slots {
          println(roles[r.role_by_slot[i]].label)
        }
      }
    }
  }
}
```

Each role lists alternative patterns. Its count expands into independent slots.
An asterisk matches zero or more Unicode scalars in a path segment, a question
mark matches one. No globstar or escaping. Only ASCII case in the final pattern
extension is folded by default. Set `fold_extension=false` for literal case.
The optional `strip_root=true` requires one common outer folder, including any
explicit empty directories. A loose top-level file causes an error.

Check `complete` and inspect `findings`. Every issue except an unused extra
or a recognized system file blocks the report. The policy excludes every copy
of a conflicting path, including ASCII case collisions, and excludes empty,
encrypted and unsupported entries. It does not emulate a particular filesystem,
deduplicate file contents or normalize Unicode. Use `difference` to locate a
title mismatch and `measure` for scalar, UTF-16 and UTF-8 lengths.

Limits include 64 MiB of ZIP input, 8 MiB of directory data, 10,000 records,
256 slots, 8 alternative patterns per role, 20 million selector steps and
131,072 candidate edges after expanding counts. Paths must be relative and at
most 64 segments. The UTF-16 limits are 128 units per label, 256 per pattern
and 2,048 per entry path. See [the policy](patterns.mbt) for precise exclusions.

## How to inspect a result

Use `allocate([[0, 1], [0]], 2)` when an image may be either file and a
cover must be file 0. Each row is a required slot. Candidate indices are
zero-based and keep their input order. Each slot receives one distinct index or
-1. A shortage lists a set of slots and their complete set of neighboring
files. Recompute that union from the input rows and count it. If three slots
share two files, no assignment can fill all three.

Search uses breadth-first alternating paths. After maximizing the assignment,
a second traversal starts at every unmatched slot. It finds a witness whose
deficit equals the global shortfall, including disjoint conflicts. Maximizing
the number of matches does not optimize the number of first choices. For
custom graphs, file identity is exactly the index supplied by the caller.

`archive.parse` lists declared metadata from ZIP bytes in memory. Its default
directory limits are 8 MiB and 10,000 records. The adapter preserves duplicate
names and original indices. Passing directory checks tells you nothing about
payload readability, CRCs, image quality or a contest's acceptance decision.

## 验证方法

先运行 `moon run cmd/main`。第一组只有一张图，两项要求都能用这张图，
总共还缺一份。第二组补入 b.png 后，普通图片让出 a.png 给封面，两项都满足。
另见 [压缩包测试](audit_test.mbt)，演示同名冲突、共用外层目录和文字差异。
文件名模式的测试用动态规划逐一核对了二十多万组输入。
分配测试穷举左右两侧各零至三个点的全部 689 个小图，独立枚举可行分配，
核对最大数量、文件独占、候选关系和缺额证据。示例全部为合成数据。

## License

[Apache-2.0](LICENSE).
