// Loads the extension in a real Chromium browser with a throwaway profile and
// clicks a Launch button on the live site.
// Usage: node test_extension.mjs <browser.exe> [ask]
// "ask" turns on the browser setting "Ask where to save each file" and checks
// that the extension explains the problem.
import { spawn } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";

const ext = resolve(dirname(fileURLToPath(import.meta.url)), "../browser-extension");
const profile = mkdtempSync(join(tmpdir(), "prejump-test-"));
const downloads = join(profile, "dl");
mkdirSync(join(profile, "Default"), { recursive: true }); mkdirSync(downloads);
const ask = process.argv[3] === "ask";
writeFileSync(join(profile, "Default", "Preferences"), JSON.stringify({ download: { default_directory: downloads, prompt_for_download: ask } }));

const browser = spawn(process.argv[2], [`--user-data-dir=${profile}`, "--headless=new", "--no-first-run", "--window-size=1400,1000",
  "--remote-debugging-pipe", "--enable-unsafe-extension-debugging", "about:blank"], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const watchdog = setTimeout(() => { console.log("FAIL timeout"); browser.kill(); process.exit(1); }, 55000);
let n = 0, buffer = ""; const waiting = new Map();
browser.stdio[4].on("data", (d) => {
  buffer += d; const parts = buffer.split("\0"); buffer = parts.pop();
  for (const p of parts) { const m = JSON.parse(p); const w = waiting.get(m.id); if (w) { waiting.delete(m.id); m.error ? w[1](new Error(m.error.message)) : w[0](m.result); } }
});
const send = (method, params = {}, sessionId) => new Promise((a, b) => { waiting.set(++n, [a, b]); browser.stdio[3].write(JSON.stringify({ id: n, method, params, sessionId }) + "\0"); });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(what, fn) { for (let i = 0; i < 60; i++) { const v = await fn(); if (v) return v; await sleep(250); } throw new Error("never happened: " + what); }
async function open(url) {
  const { targetId } = await send("Target.createTarget", { url });
  const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
  return async (expression) => {
    const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true }, sessionId);
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? "eval failed");
    return r.result.value;
  };
}
const file = join(downloads, "HebnixPrejump", "launch.json");
const read = () => existsSync(file) ? JSON.parse(readFileSync(file, "utf8")) : null;
let failed = 0;
try {
  const { id } = await send("Extensions.loadUnpacked", { path: ext });
  console.log("ok   extension loads");
  const page = await open("https://prejump.com/training-packs?search=flip+reset");
  // remember a server-rendered node: if it survives, we did not force a rebuild
  await until("page html", () => page(`!!(window.__first = document.querySelector("#app table p"))`));
  await until("buttons", () => page(`document.querySelectorAll(".hebnix-launch").length`));
  await sleep(1500);
  const codes = await page(`[...document.querySelectorAll("p")].filter(p => /^([0-9A-F]{4}-){3}[0-9A-F]{4}$/.test(p.textContent)).length`);
  assert.equal(await page(`document.querySelectorAll(".hebnix-launch").length`), codes);
  assert.ok(await page(`window.__first.isConnected`), "React rebuilt the page");
  console.log(`ok   one button per code, page not rebuilt (${codes})`);
  if (ask) {
    await page(`document.querySelector(".hebnix-launch").click()`);
    await until("explanation", () => page(`document.querySelector(".hebnix-launch").textContent.includes("Ask where to save")`));
    console.log("ok   explains the ask-where-to-save setting");
    throw null;
  }
  const first = await page(`document.querySelector(".hebnix-launch").previousElementSibling.textContent`);
  await page(`document.querySelector(".hebnix-launch").click()`);
  const request = await until("launch.json", read);
  assert.equal(request.code, first); assert.ok(request.name && request.name !== first); assert.ok(Date.now() - request.sentAt < 20000);
  console.log("ok   click writes", JSON.stringify(request));
  await until("sent label", () => page(`document.querySelector(".hebnix-launch").textContent.startsWith("Sent")`));
  const second = await page(`document.querySelectorAll(".hebnix-launch")[1].previousElementSibling.textContent`);
  await page(`document.querySelectorAll(".hebnix-launch")[1].click()`);
  await until("overwrite", () => { try { return read()?.code === second; } catch { return false; } });
  assert.ok(!existsSync(join(downloads, "HebnixPrejump", "launch (1).json")));
  console.log("ok   second click overwrites the same file");
  // in-app navigation: buttons follow the new content
  await page(`[...document.querySelectorAll("a")].find(a => a.href.includes("/training-packs/") && a.textContent.trim()).click()`);
  await until("detail page", () => page(`/training-packs\\/[0-9A-F-]{19}/.test(location.pathname)`));
  await sleep(2000);
  const detail = await page(`({buttons: [...document.querySelectorAll(".hebnix-launch")].map(b => b.previousElementSibling.textContent), path: location.pathname, h1: document.querySelector("h1")?.textContent})`);
  assert.ok(detail.buttons.some((c) => detail.path.includes(c)), JSON.stringify(detail));
  console.log("ok   pack page has a button after in-app navigation");
  const popup = await open(`chrome-extension://${id}/popup.html`);
  await until("popup recents", () => popup(`document.querySelectorAll("#list button").length === 2`));
  await popup(`document.getElementById("code").value = "zz"; document.getElementById("form").requestSubmit()`);
  assert.match(await popup(`document.getElementById("status").textContent`), /16 characters/);
  await popup(`document.getElementById("code").value = "71b1828e5036f338"; document.getElementById("form").requestSubmit()`);
  await until("popup launch", () => { try { return read()?.code === "71B1-828E-5036-F338"; } catch { return false; } });
  await until("popup status", () => popup(`document.getElementById("status").textContent.startsWith("Sent")`));
  assert.equal(await popup(`chrome.downloads.search({}).then(l => l.length)`), 0);
  console.log("ok   popup launches a typed code, rejects a bad one, leaves no download history");
} catch (e) { if (e) { failed = 1; console.log("FAIL", e.message); } }
await send("Browser.close").catch(() => {});
await Promise.race([new Promise((r) => browser.on("exit", r)), sleep(5000)]);
clearTimeout(watchdog);
try { rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }); } catch {}
process.exit(failed);
