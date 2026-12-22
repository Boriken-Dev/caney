// Why a page got no views, as the app reads it: the page is started in a real browser in each way the bootstrap decides, and the
// reason it leaves (`window.caneyViewsReason`) and the one `AppWindows.webFallback` gives are read back. The page is `app/` (build it
// first), served as it is, except where a case says what it changes.
//
//   cd app && flutter build web --release
//   CANEY_BROWSER=path/to/chrome CANEY_PAGE=app/build/web node views_reason.mjs
//
// The exit code is 1 when any item failed.
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import http from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";

import { Session } from "./cdp.mjs";

const { CANEY_BROWSER: browser, CANEY_PAGE: pageDir } = process.env;
if (!browser || !pageDir) throw new Error("set CANEY_BROWSER and CANEY_PAGE");
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".json": "application/json", ".wasm": "application/wasm", ".otf": "font/otf", ".ttf": "font/ttf", ".png": "image/png", ".css": "text/css" };

// What the server changes for the case being run.
let variant = {};
const server = http.createServer((request, response) => {
  const name = decodeURIComponent(new URL(request.url, "http://x").pathname).replace(/^\/+/, "") || "index.html";
  if (name === "framed.html") {
    response.writeHead(200, { "content-type": "text/html" }).end('<!doctype html><iframe src="/index.html" style="width:900px;height:600px"></iframe>');
    return;
  }
  const file = path.join(path.resolve(pageDir), name);
  let body = file.startsWith(path.resolve(pageDir)) && existsSync(file) ? readFileSync(file) : null;
  if (!body) {
    response.writeHead(404).end();
    return;
  }
  if (name === "index.html") body = Buffer.from(body.toString("utf8").replace("<head>", '<head><meta name="caney-engine-source" content="cdn">'));
  // A bootstrap that decides nothing about views and leaves nothing: an app's own, or one from before the check.
  if (name === "flutter_bootstrap.js" && variant.bootstrapWithoutViews) {
    const text = body.toString("utf8");
    const check = /const reason = viewsReason\(\);\s+const views = reason === null;\s+window\.caneyViewsReason = [^;]*;/;
    if (!check.test(text)) throw new Error("the bootstrap changed: the case cannot cut its check out");
    body = Buffer.from(text.replace(check, "const views = false;"));
  }
  response.writeHead(200, { "content-type": TYPES[path.extname(name)] ?? "application/octet-stream", "cache-control": "no-store" });
  response.end(body);
});
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const origin = `http://127.0.0.1:${server.address().port}`;

const work = mkdtempSync(path.join(tmpdir(), "caney-views-reason-"));
let chrome;
let exitCode = 1;
const watchdog = setTimeout(() => {
  console.log("FAILED: the run took too long");
  chrome?.kill();
  process.exit(1);
}, 300_000);

const emptied = "window.caneyViewEngines = [];";
const cases = [
  { item: "a Chromium browser starts views: the page says views and the app reads none", expect: { reason: "views", multiView: true, fallback: null, available: true } },
  { item: "with the engine list emptied by the page, the browser starts without views, open refuses unavailable and the app reads engine", init: emptied, clickOpen: true, expect: { reason: "engine", multiView: false, fallback: "engine", available: false } },
  { item: "?caney_windows=views starts views whatever the list says", init: emptied, url: "/index.html?caney_windows=views", expect: { reason: "views", multiView: true, fallback: null, available: true } },
  { item: "?caney_windows=copies is an ordinary address: a Chromium browser starts views", url: "/index.html?caney_windows=copies", expect: { reason: "views", multiView: true, fallback: null, available: true } },
  { item: "in a frame, open refuses unavailable and the app reads frame", url: "/framed.html", framed: true, clickOpen: true, expect: { reason: "frame", multiView: false, fallback: "frame", available: false } },
  { item: "a bootstrap that does not start views, open refuses unavailable and the app reads start", variant: { bootstrapWithoutViews: true }, clickOpen: true, expect: { reason: null, multiView: false, fallback: "start", available: false } },
];

const results = [];
try {
  const profile = path.join(work, "profile");
  chrome = spawn(browser, [
    "--headless=new", `--user-data-dir=${profile}`, "--remote-debugging-port=0", "--no-first-run", "--no-default-browser-check",
    "--window-size=1000,720", "--no-sandbox", "about:blank",
  ], { stdio: "ignore" });
  let debug;
  for (let i = 0; !debug && i < 600; i++) {
    try {
      debug = readFileSync(path.join(profile, "DevToolsActivePort"), "utf8").split("\n")[0];
    } catch {
      await sleep(100);
    }
  }
  if (!debug) throw new Error("the browser did not start");

  for (const each of cases) {
    variant = each.variant ?? {};
    let record;
    let target;
    try {
      target = await (await fetch(`http://127.0.0.1:${debug}/json/new?about:blank`, { method: "PUT" })).json();
      const page = new Session(target.webSocketDebuggerUrl);
      await page.call("Page.enable");
      await page.call("Runtime.enable");
      await page.call("Page.bringToFront");
      if (each.init) await page.call("Page.addScriptToEvaluateOnNewDocument", { source: each.init });
      await page.call("Page.navigate", { url: `${origin}${each.url ?? "/index.html"}` });
      const world = each.framed ? "document.querySelector('iframe').contentWindow" : "window";
      const read = `(() => { const w = ${world}; return JSON.stringify({ reason: w.caneyViewsReason ?? null, multiView: w.caneyMultiView ?? null, ready: typeof w.probeState === 'function' ? JSON.parse(w.probeState()).available : null, state: typeof w.probeState === 'function' ? JSON.parse(w.probeState()) : null }); })()`;
      const openRect = (state) => {
        for (const view of Object.values(state?.views ?? {})) {
          if (view.rects?.open) return view.rects.open;
        }
        return null;
      };
      let seen = {};
      const until = Date.now() + 60_000;
      while (Date.now() < until) {
        try {
          seen = JSON.parse(await page.run(read));
        } catch {
          seen = {};
        }
        if (seen.ready !== null && seen.ready !== undefined && (!each.clickOpen || openRect(seen.state))) break;
        await sleep(200);
      }
      const got = { reason: seen.reason, multiView: seen.multiView, fallback: seen.state?.fallback ?? null, available: seen.state?.available ?? null };
      if (JSON.stringify(got) !== JSON.stringify(each.expect)) throw new Error(`expected ${JSON.stringify(each.expect)}, got ${JSON.stringify(got)}; console: ${page.logs.slice(-3).join(" // ")}`);
      if (each.clickOpen) {
        const listTargets = async () => (await (await fetch(`http://127.0.0.1:${debug}/json/list`)).json()).filter((t) => t.type === "page");
        const beforeTargets = (await listTargets()).length;
        const rect = openRect(seen.state);
        const offset = each.framed ? JSON.parse(await page.run("(() => { const r = document.querySelector('iframe').getBoundingClientRect(); return JSON.stringify({ x: r.left, y: r.top }); })()")) : { x: 0, y: 0 };
        const [x, y] = [offset.x + rect.x + rect.w / 2, offset.y + rect.y + rect.h / 2];
        await page.call("Input.dispatchMouseEvent", { type: "mouseMoved", x, y, button: "left", clickCount: 1, buttons: 0 });
        await page.call("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button: "left", clickCount: 1, buttons: 1 });
        await page.call("Input.dispatchMouseEvent", { type: "mouseReleased", x, y, button: "left", clickCount: 1, buttons: 0 });
        let after = seen;
        const waitClick = Date.now() + 5000;
        while (Date.now() < waitClick) {
          await sleep(150);
          after = JSON.parse(await page.run(read));
          if ((after.state?.inline ?? 0) > 0 || (after.state?.windows?.length ?? 0) > 0) break;
        }
        const afterTargets = (await listTargets()).length;
        if (afterTargets !== beforeTargets) throw new Error(`expected no second window, saw ${afterTargets} targets (was ${beforeTargets})`);
        if (after.state?.windows?.length !== 0) throw new Error(`expected no open handle, got ${JSON.stringify(after.state?.windows)}`);
        if (after.state?.inline !== 1) throw new Error(`expected open to fall back inline once, got inline=${after.state?.inline}`);
        if (after.state?.refusal !== "unavailable") throw new Error(`expected lastRefusal unavailable, got ${after.state?.refusal}`);
        if (after.state?.fallback !== each.expect.fallback) throw new Error(`expected fallback ${each.expect.fallback}, got ${after.state?.fallback}`);
      }
      record = { item: each.item, ok: true };
      page.close();
    } catch (error) {
      record = { item: each.item, ok: false, detail: String(error.message).slice(0, 700) };
    }
    if (target) await fetch(`http://127.0.0.1:${debug}/json/close/${target.id}`).catch(() => {});
    results.push(record);
    console.log(`${record.ok ? "ok  " : "FAIL"} ${record.item}${record.detail ? `: ${record.detail}` : ""}`);
  }
  console.log(`\n${results.filter((each) => each.ok).length} ok, ${results.filter((each) => !each.ok).length} failed`);
  exitCode = results.every((each) => each.ok) ? 0 : 1;
} catch (error) {
  console.log(`FAILED: ${error.stack ?? error}`);
} finally {
  clearTimeout(watchdog);
  chrome?.kill();
  server.close();
  await sleep(500);
  try {
    rmSync(work, { recursive: true, force: true });
  } catch {
    // The browser may still hold its profile; the folder is in the temporary directory.
  }
  console.log(exitCode === 0 ? "DONE" : "FAILED");
  process.exit(exitCode);
}
