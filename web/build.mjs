// Build a single offline HTML. The worker imports ESM from an in-memory blob.
// No import traverses the user's filesystem at runtime. No build dependencies.
import {readFile, writeFile, mkdir} from "node:fs/promises";
import {fileURLToPath} from "node:url";
import {resolve, dirname} from "node:path";
const here = dirname(fileURLToPath(import.meta.url));
const load = path => readFile(resolve(here, path), "utf8");
const [page, css, app, logic, worker, engine] = await Promise.all([
  load("page.html"), load("style.css"), load("app.js"), load("rules.mjs"),
  load("worker.js"), load("../_build/js/release/build/web/web.js")
]);
if (/^\s*import\s/m.test(engine)) throw new Error("Compile a standalone JS module before bundling.");
const stringify = code => JSON.stringify(code).replaceAll("<","\\u003c");
const output = resolve(process.argv[2] || resolve(here,"../_build/EntryCheck.html"));
const inline = [logic.replace(/^export /gm, ""), "const engineSource = " + stringify(engine) + ";",
  "const workerSource = " + stringify(logic + "\n" + worker) + ";", app].join("\n");
const html = page.replace("/*__STYLE__*/", () => css).replace("/*__APP__*/", () => inline);
if (html.includes("/*__") || /<script\b[^>]*\bsrc\s*=/i.test(html) || !html.includes("inspect_zip")) throw new Error("Incomplete offline bundle");
await mkdir(dirname(output), {recursive: true});
await writeFile(output, html);
console.log("Offline HTML written to",output);
