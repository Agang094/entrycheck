# EntryCheck 离线投稿检查器

一张封面图也满足图片格式要求。若通知要求另附一张图，同一份文件只能算一次。打开“查看缺件示例”，再选“补一张图再检查”，就能看到 2/3 到 3/3 的区别。

## 在项目根目录构建

使用 MoonBit 和 Node.js 20 或更新版本，无需安装 npm 依赖。

```sh
moon build --target js --release
node web/build.mjs
node web/test.mjs
```

直接用新版桌面浏览器打开 `_build/EntryCheck.html`。只有这个 HTML 文件需要带走。请允许本地运行 JavaScript 和 Blob 模块 Worker。不要直接打开源模板 `web/page.html`。

## 准备清单

每行写一种材料，字段间用半角竖线，几种可选格式间用半角分号。例如

```text
封面 | 1 | 封面.jpg
作品图 | 1 | *.jpg;*.png
设计说明 | 1 | *.pdf
```

- 份数是最低要求，合计不超过 256。多出的文件会提醒核对。只按名称和路径区分文件，不比较文件内容。
- 星号不跨目录。子目录可以写成 `图/*.jpg`。默认仅对扩展名忽略 ASCII 字母大小写。打包时多出一层总目录可勾选“略过一层共同文件夹”。
- 主题、压缩包名和说明字数按需填写。主题逐个 Unicode 标量比较，末尾空格也计入。字数按标量计，含标点和换行。具体口径以活动说明为准。
- 页面在本地读取不超过 64 MiB 的 ZIP。只解析目录，不解压文件、不发信。文字报告可能含文件名等个人信息，请在转发前复核。
- 仍需逐项检查文件正文、清晰度、尺寸、签章和参赛资格。目录可以与实际内容不一致。

## Implementation

The MoonBit bridge exposes ZIP inspection, Unicode comparison and counting. A fresh module worker handles each check. Replacing the file or editing a rule retires the old job. The tests exercise stale events, delayed reads and the actual worker code embedded in the offline bundle. All examples use synthetic data.
