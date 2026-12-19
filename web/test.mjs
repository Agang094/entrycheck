import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { Worker } from "node:worker_threads";
import { once } from "node:events";
import { parseChecklist, review, scheduler } from "./rules.mjs";

const get = path => readFile(new URL(path, import.meta.url), "utf8");
const asModule = src => "data:text/javascript;base64," + Buffer.from(src).toString("base64");
const js = await get("../_build/js/release/build/web/web.js");
const engine = await import(asModule(js));
const input = {
  filename: "样稿.zip", strip: true, caseSensitive: false, expected: "", actual: "",
  checkName: false, copy: "", limit: "",
  rules: "封面 | 1 | 封面.jpg\n作品图 | 1 | *.jpg;*.png\n设计说明 | 1 | *.pdf"
};
const example = (extra, changes = {}) =>
  review(engine, engine.demo_zip(extra), { ...input, ...changes });

test("one cover cannot satisfy two mandatory roles", () => {
  const { report, issues } = example(false);
  assert.equal(report.root, "样稿");
  assert.equal(issues, 1);
  assert.deepEqual(report.allocation.file_by_slot, [0, -1, 1]);
  assert.deepEqual(report.allocation.shortage, { slots: [0, 1], files: [0] });
  const complete = example(true);
  assert.equal(complete.issues, 0);
  assert.equal(complete.report.allocation.matched, 3);
  assert.equal(new Set(complete.report.allocation.file_by_slot).size, 3);
});

test("case and root handling are deliberate", () => {
  assert.equal(example(true, { caseSensitive: true }).report.allocation.matched, 2);
  assert.equal(example(true, { strip: false }).report.allocation.matched, 0);
  assert.equal(example(true, {
    rules: "图片|2|样稿/*.jpg;样稿/*.png\n说明|1|样稿/*.pdf", strip: false
  }).issues, 0);
  assert.throws(() => review(engine, new Uint8Array([12, 30]), input), /ZIP/);
});

test("checklist grammar accepts spreadsheet line endings but no ambiguous counts", () => {
  const parsed = parseChecklist("\uFEFF\t 作品 | 2 | *.png ; *.jpg \r\n\r\n说明 |1| 稿件/说明.pdf\r");
  assert.deepEqual(parsed[0], { label: "作品", count: 2, patterns: ["*.png", "*.jpg"] });
  assert.equal(parsed.length, 2);
  for (const bad of ["+1","1e2","01","１","1.0","0","257","", "-1"]) {
    assert.throws(() => parseChecklist("稿|" + bad + "|*.png"), /份数/);
  }
  assert.equal(parseChecklist("稿|256|*.jpg")[0].count, 256);
  assert.throws(() => parseChecklist("图|256|*.png\n字|1|a.txt"), /合计/);
  assert.throws(() => parseChecklist("封面|1|a\n\n封面|1|b"), /第 3 行.*第 1 行/);
  assert.throws(() => parseChecklist("图｜1｜*.png"), /半角竖线/);
  assert.throws(() => parseChecklist("图|1|a；b"), /半角分号/);
  for (const pattern of ["", "../a", "/a", "a//b", "a/b/", "a;", "**", "C:\\x"]) {
    assert.throws(() => parseChecklist("图|1|" + pattern), /第 1 行/);
  }
});

test("text differences and caps are independent of matched files", () => {
  const { differences, counts, issues } = example(true, {
    expected: "参赛+样稿", actual: "参赛＋样稿", checkName: true,
    filename: "参赛+.ZIP", copy: "稿😀", limit: "1"
  });
  assert.deepEqual(differences, [
    { field: "邮件主题", position: 3, expected: "+", actual: "＋" },
    { field: "压缩包名", position: 4, expected: "样" }
  ]);
  assert.deepEqual(counts, { scalars: 2, utf8_bytes: 7, utf16_units: 3, within_limit: false });
  assert.equal(issues, 3);
  assert.equal(example(true, { copy: "稿😀", limit: "2" }).issues, 0);
  assert.equal(example(true, { expected: "样稿", actual: "样稿", checkName: true }).issues, 0);
  assert.throws(() => example(true, { limit: "1" }), /粘贴/);
  assert.throws(() => example(true, { limit: "01" }), /整数/);
});

function deferred() {
  let ok, fail;
  const promise = new Promise((resolve, reject) => { ok = resolve; fail = reject; });
  return { promise, ok, fail };
}

const archive = () => new ArrayBuffer(4);
function harness() {
  const workers = [], outcomes = [];
  let broken = false;
  const q = scheduler({
    launch() {
      if (broken) throw Error("no worker");
      const w = {
        terminate() { this.stopped = true; },
        postMessage(data, transfer) {
          this.post = structuredClone(data, {transfer});
        }
      };
      workers.push(w);
      return w;
    },
    success: value => outcomes.push(["ok", value]),
    failure: error => outcomes.push(["error", error])
  });
  return { q, workers, outcomes, breakLaunch: flag => { broken = flag; } };
}

for (const late of ["resolve", "reject"]) {
  test("a slow read cannot " + late + " over a newer result", async () => {
    const { q, workers, outcomes } = harness(), d = deferred();
    const old = q.run(() => d.promise, { name: "same.zip", id: 1 });
    const bytes = archive();
    await q.run(() => bytes, { name: "same.zip", id: 2 });
    assert.equal(bytes.byteLength, 0);
    assert.equal(workers[0].post.id, 2);
    workers[0].onmessage({ data: { result: "second" } });
    if (late === "reject") d.fail(Error("late")); else d.ok(archive());
    await old;
    assert.equal(workers.length, 1);
    assert.deepEqual(outcomes, [["ok", "second"]]);
  });
}

test("queued stale events, cancellation during read and cancellation during work", async () => {
  const { q, workers, outcomes } = harness();
  await q.run(archive, {});
  const w = workers[0];
  await q.run(archive, {});
  assert.equal(w.stopped, true);
  w.onmessage({ data: { result: "stale" } });
  w.onmessage({ data: { error: "stale" } });
  w.onerror({});
  w.onmessageerror();
  assert.deepEqual(outcomes, []);
  assert.equal(workers[1].stopped, undefined);
  workers[1].onmessage({ data: { result: 1 } });
  await q.run(archive, {});
  q.cancel();
  assert.equal(workers[2].stopped, true);
  workers[2].onmessage({ data: { result: "cancelled" } });
  const d = deferred(), pending = q.run(() => d.promise, {});
  q.cancel();
  d.ok(archive());
  await pending;
  assert.equal(workers.length, 3);
  assert.deepEqual(outcomes, [["ok", 1]]);
});

test("read errors, failed launches and failed workers allow a clean retry", async () => {
  const { q, workers, outcomes, breakLaunch } = harness();
  await q.run(() => Promise.reject(Error("read")), {});
  breakLaunch(true);
  await q.run(archive, {});
  breakLaunch(false);
  await q.run(archive, {});
  workers[0].onerror({});
  await q.run(archive, {});
  workers[1].onmessageerror();
  await q.run(archive, {});
  workers[2].onmessage({ data: { error: "无效清单" } });
  await q.run(archive, {});
  workers[3].onmessage({ data: { result: "ready" } });
  assert.deepEqual(outcomes.map(row => row[0]), ["error", "error", "error", "error", "error", "ok"]);
  assert.deepEqual(outcomes.slice(-2), [["error", "无效清单"], ["ok", "ready"]]);
  assert.ok(workers.every(w => w.stopped));
});

test("the bundled worker answers offline, including a bad ZIP followed by a valid one", {timeout: 15000}, async () => {
  const html = await get("../_build/EntryCheck.html");
  const extract = key => JSON.parse(html.split("const " + key + " = ")[1].split(";\n")[0]);
  assert.ok(!/<script\b[^>]*\bsrc\s*=/i.test(html));
  assert.ok(html.includes("connect-src 'none'"));
  const source = extract("workerSource");
  assert.equal(extract("engineSource"), js);
  const stub = [
    "import {parentPort} from 'node:worker_threads';",
    "import * as engine from " + JSON.stringify(asModule(js)) + ";",
    "const self = {postMessage: data => parentPort.postMessage(data)};",
    source,
    "parentPort.on('message', data => self.onmessage({data}));"
  ].join("\n");
  const w = new Worker(new URL(asModule(stub)));
  async function ask(bytes) {
    const result = once(w, "message");
    w.postMessage({ demo: null, input, bytes }, [bytes]);
    assert.equal(bytes.byteLength, 0);
    return (await result)[0];
  }
  try {
    assert.match((await ask(archive())).error, /未能读取 ZIP 目录/);
    const good = await ask(new Uint8Array(engine.demo_zip(true)).buffer);
    assert.equal(good.result.issues, 0);
    assert.equal(good.result.report.allocation.matched, 3);
  } finally {
    await w.terminate();
  }
});
