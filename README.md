# EntryCheck

One PNG can match both “preview” and “cover”. If the call requires two separate
files, independent presence checks would pass a submission that is one file short.

EntryCheck is a MoonBit library for local submission checks. Its first building
blocks are a bounded ZIP directory reader and a maximum matching solver. Nothing
in these packages sends mail, extracts files or contacts a network service.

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

## How to inspect a result

Use `allocate([[0, 1], [0]], 2)` when an image may be either file and a
cover must be file 0. Each row is a required slot. Candidate indices are
zero-based and keep their input order. Each slot receives one distinct index or
-1. A shortage lists a set of slots and their complete set of neighboring
files. Recompute that union from the input rows and count it. If three slots
share two files, no assignment can fill all three.

Search uses breadth-first alternating paths. After maximizing the assignment,
a second traversal starts at every unmatched slot. It finds a witness whose
deficit equals the global shortfall, including disjoint conflicts. A witness
is not necessarily minimal. Bounds: 256 slots, 10,000 files and 131,072 edges.

`archive.parse` lists declared metadata from ZIP bytes in memory. Its default
directory limits are 8 MiB and 10,000 records. The adapter preserves duplicate
names and original indices. Passing directory checks tells you nothing about
payload readability, CRCs, image quality or a contest's acceptance decision.

## 验证方法

先运行 `moon run cmd/main`。第一组只有一张图，两项要求都能用这张图，
总共还缺一份。第二组补入 b.png 后，普通图片让出 a.png 给封面，两项都满足。
测试穷举左右两侧各零至三个点的全部 689 个小图，独立枚举可行分配，
核对最大数量、文件独占、候选关系和缺额证据。示例全部为合成数据。

## License

[Apache-2.0](LICENSE).
