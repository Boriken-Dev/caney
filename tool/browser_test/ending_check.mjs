// Checks that a run leaves no process of its browser, however it ends:
//
//   CANEY_BROWSER=path/to/browser node ending_check.mjs      (CANEY_DRIVER=bidi for Firefox)
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

/** The processes whose command line names [text]. */
function running(text) {
  const asked = process.platform === "win32"
    ? spawnSync("powershell.exe", ["-NoProfile", "-Command",
      "Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID } | ForEach-Object { '{0} {1}' -f $_.ProcessId, $_.CommandLine }"],
    { encoding: "utf8", windowsHide: true, maxBuffer: 1 << 26 })
    : spawnSync("ps", ["-axo", "pid=,args="], { encoding: "utf8", maxBuffer: 1 << 26 });
  return asked.stdout.split("\n").filter((line) => line.includes(text) && !line.includes("ending_check.mjs"));
}

/** The processes that still name [text] after [seconds]; none as soon as the last has gone, which takes longer on a busy machine. */
async function staying(text, seconds) {
  const until = Date.now() + seconds * 1000;
  for (;;) {
    const left = running(text);
    if (!left.length || Date.now() > until) return left;
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
}

const { launch } = await import(process.env.CANEY_DRIVER === "bidi" ? "./bidi.mjs" : "./cdp.mjs");
const [, script, how, profile] = process.argv;
if (how) {
  // One run: a browser with a page, ended as [how] says.
  const browser = await launch({ path: process.env.CANEY_BROWSER, profile });
  await browser.newPage();
  await new Promise((resolve) => setTimeout(resolve, 1500));
  if (how === "exit") process.exit(1);
  if (how === "error") throw new Error("a failure nobody catches");
  await browser.kill();
  process.exit(0);
}
let failed = 0;
// Edge stopped while it closed left processes in 6 of 15 runs, so one run says little.
for (const [way, runs] of [["close", 10], ["exit", 3], ["error", 3]]) {
  let bad = 0;
  for (let run = 0; run < runs; run++) {
    const work = mkdtempSync(path.join(tmpdir(), "caney-ending-"));
    spawnSync(process.execPath, [script, way, path.join(work, "profile")], { stdio: "ignore", windowsHide: true });
    const left = await staying(path.basename(work), 15);
    if (left.length) bad++;
    for (const line of left) console.log(`NOTE left: ${line.trim().slice(0, 60)} ... ${/--type=\S+/.exec(line)?.[0] ?? ""}`);
    for (const line of left) {
      try {
        process.kill(Number.parseInt(line, 10));
      } catch {
        // It went with another.
      }
    }
    try {
      rmSync(work, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
    } catch (error) {
      console.log(`NOTE ${work} could not be deleted: ${error.message}`);
    }
  }
  if (bad) failed++;
  console.log(`${bad ? "FAIL" : "PASS"} ${way}: browser processes left in ${bad} of ${runs} runs`);
}
console.log(`${3 - failed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
