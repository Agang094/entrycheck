// Browser and Node share this input layer. Pattern matching, ZIP directory
// parsing, assignment, shortage evidence and Unicode counting live in MoonBit.
export const MAX_BYTES = 64 * 1024 * 1024;
const trimSpaces = text => text.replace(/^[ \t]+|[ \t]+$/g, "");

export function parseChecklist(input) {
  if (typeof input !== "string" || input.length > 32768) throw new Error("清单最多 32,768 个字符单位。");
  const seen = new Map(), roles = [];
  let total = 0;
  input.replace(/^\uFEFF/, "").split(/\r\n?|\n/).forEach((raw, index) => {
    const line = trimSpaces(raw);
    if (!line) return;
    const error = message => { throw new Error("清单第 " + (index + 1) + " 行，" + message); };
    const parts = line.split("|").map(trimSpaces);
    if (parts.length !== 3) error(line.includes("｜") ? "请用半角竖线 | 分隔三个字段。" : "格式应为“材料名 | 份数 | 路径”。");
    const [label, count, patterns] = parts;
    if (!label.trim() || label.length > 128 || /[\x00-\x1f\x7f]/.test(label)) error("请填写简短的材料名称。");
    if (seen.has(label)) error("与第 " + seen.get(label) + " 行同名。请合并份数或改用不同名称。");
    seen.set(label, index + 1);
    if (!/^[1-9][0-9]{0,2}$/.test(count) || +count > 256) error("份数须为 1 到 256 的整数，请使用半角数字，去掉开头的零。");
    if ((total += +count) > 256) error("必交份数合计超过了 256。");
    if (patterns.includes("；")) error("多个可选路径请用半角分号 ; 隔开。");
    const list = patterns.split(";").map(trimSpaces);
    if (list.length > 8) error("每种材料最多设置 8 个备选路径。");
    for (const path of list) {
      if (!path) error("有一个路径为空，请补上或移除多余的分号。");
      if (path.includes("**")) error("请用单个 *，它不能跨目录。子目录示例为 图片/*.jpg。");
      if (path.length > 256 || /[\0-\x1f\x7f\\:<">]/.test(path) || path.split("/").some(p => !p || p==="." || p===".." || /[. ]$/.test(p))) {
        error("路径无效。请用相对路径，层级之间写 /，每条路径最多 256 个字符单位。");
      }
    }
    roles.push({ label, count: +count, patterns: list });
  });
  if (!roles.length) throw new Error("请至少填写一行必交材料。");
  return roles;
}

export function review(engine, bytes, input) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength > MAX_BYTES) throw new Error("请选择不超过 64 MiB 的 ZIP。");
  const roles = parseChecklist(input.rules);
  const report = JSON.parse(engine.inspect_zip(bytes, JSON.stringify(roles), input.strip, !input.caseSensitive));
  if (report.error) throw new Error(report.error);
  const differences = [];
  const compare = (field, expected, actual) => {
    const d = JSON.parse(engine.compare_text(expected, actual));
    if (d) differences.push({ field, ...d });
  };
  if (input.expected) {
    compare("邮件主题", input.expected, input.actual);
    if (input.checkName) compare("压缩包名", input.expected, input.filename.replace(/\.zip$/i, ""));
  }
  const cap = input.limit;
  if (cap !== "" && !/^(?:0|[1-9][0-9]{0,5})$/.test(cap)) throw new Error("说明字数上限应为 0 到 999999 内的整数，也可以留空。");
  if (cap !== "" && !input.copy.trim()) throw new Error("设置了字数上限，请粘贴要核对的说明，或留空两项跳过。");
  const counts = input.copy ? JSON.parse(engine.text_count(input.copy, cap === "" ? -1 : Number(cap))) : null;
  const issues = differences.length + report.findings.filter(f => f.blocking).length +
    Number(!!report.allocation.shortage) + Number(counts?.within_limit === false);
  const messages = report.findings.filter(f => !f.blocking).length;
  return { report, roles, differences, counts, issues, messages };
}

// Only one job owns the output. A failed read, cancellation or finishing an
// older read cannot replace the current result, even on a reused filename.
export function scheduler({launch, success, failure}) {
  let generation = 0, active;
  function cancel() {
    ++generation;
    if (active) active.terminate();
    active = undefined;
  }
  async function run(read, request) {
    cancel();
    const current = generation;
    const finish = (fn, value) => {
      if (generation !== current) return;
      cancel();
      fn(value);
    };
    try {
      const bytes = await read();
      if (current !== generation) return;
      const worker = launch();
      active = worker;
      worker.onmessage = ({data}) => data.error ? finish(failure, data.error) : finish(success, data.result);
      worker.onerror = event => {
        event.preventDefault?.();
        finish(failure, "浏览器未能启动本地检查。请用新版 Edge、Chrome 或 Firefox 直接打开完整的 HTML 文件。");
      };
      worker.onmessageerror = () => finish(failure, "本地检查结果无法读取，请重新选择文件。");
      worker.postMessage({ ...request, bytes }, bytes ? [bytes] : []);
    } catch {
      finish(failure, "无法读取文件或启动本地检查。请确认文件仍在原处，并使用支持本地 Worker 的浏览器。");
    }
  }
  return { cancel, run };
}
