import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, openSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import { homedir } from "node:os";
import { join } from "node:path";
import { buildSessionSeed, CONTROL_PROTOCOL, connectControlSocket } from "../../../scripts/agent/film-flow-lib.mjs";

const [label, program, dylib, tries = "4", patience = "6"] = process.argv.slice(2);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const hits = new Map(), held = [];
const server = http.createServer((ask, reply) => {
  const path = new URL(ask.url, "http://x").pathname;
  hits.set(path, (hits.get(path) ?? 0) + 1);
  if (path === "/hold") return held.push(reply);
  if (path.startsWith("/slow-") && hits.get(path) > 1 && !ask.waited) { ask.waited = true; return setTimeout(() => { reply.writeHead(200, { "content-type": "text/html", "cache-control": "no-store" }); reply.end("<title>slow</title><h1>Slow page"); }, 5000); }
  if (path.startsWith("/slow-")) reply.setHeader("cache-control", "no-store");
  if (path.startsWith("/push-")) { reply.setHeader("content-type", "text/html"); return reply.end(`<title>push</title><h1>Push<img src="/hold"><script>setTimeout(() => history.pushState(0, "", "?b"), 500); setTimeout(() => history.back(), 1200)</script>`); }
  const name = new URL(ask.url, "http://x").pathname.slice(1) || "empty";
  reply.setHeader("content-type", "text/html; charset=utf-8");
  reply.end(`<!doctype html><title>${name}</title><body style="font:40px sans-serif;margin:60px"><h1>Page ${name}</h1><p>${"Some text. ".repeat(40)}</p>`);
});
await new Promise((done) => server.listen(0, done));
const port = server.address().port, one = `http://127.0.0.1:${port}`, other = `http://localhost:${port}`;
const data = mkdtempSync(join(homedir(), ".f6b-")), base = join(data, "slide"), log = openSync(join(data, "app.log"), "w");
writeFileSync(join(data, "session.json"), JSON.stringify(buildSessionSeed({ scenario: { route: "about:blank", seed: { settings: { cliControl: true, websiteEngines: { [one]: "webkit", [other]: "webkit" } } } }, mode: "light" })));
writeFileSync(join(data, "onboarding.json"), JSON.stringify({ version: 1, completedAt: 1 }));
writeFileSync(join(data, "telemetry.json"), JSON.stringify({ sharing: false, installId: null, decidedAt: 1, askDoneAt: 1 }));
const name = execFileSync("defaults", ["read", join(program, "Contents/Info"), "CFBundleExecutable"], { encoding: "utf8" }).trim();
const child = spawn(join(program, "Contents/MacOS", name), ["--no-onboarding", "--use-mock-keychain", "--data-dir", data], { stdio: ["ignore", log, log], env: { ...process.env, ARDIA_DATA_DIR: data, ARDIA_TEST_INPUT: "1", DYLD_INSERT_LIBRARIES: dylib, F6_SLIDE: base } });
let ended = null, bad = 0, doing = 0;
child.once("exit", (code, signal) => { ended = code ?? signal; });
const until = async (what, probe, ms = 40_000) => { const end = Date.now() + ms; let last; while (Date.now() < end) { if (ended !== null) throw new Error(`the app ended (${ended}) before ${what}`); try { const got = await probe(); if (got) return got; } catch (error) { last = error.message; } await wait(20); } throw new Error(`${what}: ${last ?? "not in time"}`); };
const act = async (what, more = {}) => { const id = ++doing; writeFileSync(`${base}-do.tmp`, JSON.stringify({ id, act: what, ...more })); renameSync(`${base}-do.tmp`, `${base}-do`); return until(`the answer to ${what}`, () => { const got = JSON.parse(readFileSync(`${base}-did`, "utf8")); return got.id === id && got; }, 8000); };
const at = (url) => (seen) => seen.page === url && !seen.loading;
const comes = async (url, ms) => { const from = Date.now(); let seen; while (Date.now() - from < ms) { seen = await act("read"); if (at(url)(seen)) return { ok: true, ms: Date.now() - from, seen }; await wait(40); } return { ok: false, ms, seen }; };
try {
  const control = await until("the socket", () => connectControlSocket(join(data, "ArdiaControl.sock")));
  let id = 1;
  const ask = (method, params = {}) => control.request(id++, method, params, 30_000);
  await ask("hello", { protocol: CONTROL_PROTOCOL });
  await until("a window", async () => (await ask("status")).windows >= 1);
  const open = async (first, second) => {
    let tab;
    for (let go = 1; ; go += 1) {
      const made = await ask("new_tab", { url: first });
      tab = made.tab ?? made.id ?? made;
      if ((await comes(first, 20_000)).ok) break;
      console.log(`NOTE a new tab stayed empty (${go}): ${JSON.stringify(await act("read"))} ${JSON.stringify(await ask("tabs.get", { tab })).slice(0, 400)}`);
      if (go === 3) throw new Error("the first page didn't open three times");
      await ask("close_tab", { tab }).catch(() => {});
      await act("front"); await wait(1500);
    }
    await ask("tabs.navigate", { tab, url: second });
    if (!(await comes(second, 15_000)).ok) throw new Error(`the second page didn't open: ${JSON.stringify(await act("read"))}`);
    await wait(400);
    return tab;
  };
  let row;
  const offers = async (tab, way) => { try { await until(`${way} to be offered`, async () => { row = await ask("tabs.get", { tab }); return JSON.stringify(row).includes(`"canGo${way === "back" ? "Back" : "Forward"}":true`); }, 8000); return true; } catch { console.log(`NOTE ${way} isn't offered: ${JSON.stringify(row).slice(0, 700)} | ${JSON.stringify(await act("read"))}`); return false; } };
  let n = 0;
  if (process.env.F6_EXTRA) {
    for (const [sites, there] of [["one site", one], ["two sites", other]]) for (let i = 0; i < 3; i += 1) {
      const slow = `${one}/slow-${sites[0]}${i}`; const tab = await open(slow, `${there}/after-${sites[0]}${i}`); await offers(tab, "back");
      await act("lose", { loss: "clear" }); await wait(1200); await act("arm", { loss: "none", way: "back" }); await ask("eval_command", { command: "back" }); const got = await comes(slow, 12_000); await wait(1500);
      console.log(`EXTRA ${label} | slow server, ${sites} | ${got.ok ? `came after ${got.ms} ms` : "DIDN'T COME"} | asked ${hits.get(new URL(slow).pathname) - 1} time(s) for Back | ${got.seen.trace.join("; ")}`);
      await ask("close_tab", { tab }).catch(() => {});
    }
    for (let i = 0; i < 2; i += 1) {
      const url = `${one}/push-${i}`; await act("arm", { loss: "none", way: "back" }); const made = await ask("new_tab", { url }); await wait(7000); const seen = await act("read");
      console.log(`EXTRA ${label} | step inside a page that still loads | asked ${hits.get(`/push-${i}`)} time(s) | page ${seen.page.split("/").pop()} | ${seen.trace.join("; ")}`);
      await ask("close_tab", { tab: made.tab ?? made.id ?? made }).catch(() => {});
    }
    for (const how of ["back", "same entry", "new address", "reload"]) for (let i = 0; i < 2; i += 1) {
      const first = `${one}/stop-${++n}`, second = `${one}/stay-${n}`; const tab = await open(first, second); await offers(tab, "back");
      await act("arm", { loss: "memory", way: "back" }); await ask("eval_command", { command: "back" }); await wait(500); const before = await act("read");
      await ask("eval_command", { command: "stop" }); await wait(4500); const after = await act("read"), told = await ask("tabs.get", { tab });
      if (how === "back") await ask("eval_command", { command: "back" }); if (how === "same entry") await act("again"); if (how === "new address") await ask("tabs.navigate", { tab, url: `${one}/new-${n}` }); if (how === "reload") await ask("eval_command", { command: "reload" });
      const got = await comes(how === "new address" ? `${one}/new-${n}` : how === "reload" ? second : first, 8000);
      console.log(`EXTRA ${label} | Stop, then ${how} | at Stop: loading ${before.loading} ${before.progress.toFixed(2)} | 4.5 s later: WebKit loading ${after.loading}, tab ${JSON.stringify(told).match(/"loading":\w+|"isLoading":\w+/)?.[0]}, page ${after.page.split("/").pop()} | ${got.ok ? `works, ${got.ms} ms` : "STILL STUCK"} | ${got.seen.trace.join("; ")}`);
      await ask("close_tab", { tab }).catch(() => {});
    }
  }
  for (const [sites, there] of [["one site", one], ["two sites", other]]) for (const loss of ["none", "clear", "memory"]) for (const way of ["back", "forward"]) {
    if (process.env.F6_EXTRA) continue;
    if (process.env.F6_ONLY && process.env.F6_ONLY !== `${sites}|${loss}`) continue;
    const told = [], spent = []; let example = "";
    for (let i = 0; i < +tries; i += 1) {
      const first = `${one}/first-${++n}`, second = `${there}/second-${n}`;
      const tab = await open(first, second);
      if (!(await offers(tab, "back"))) throw new Error("Back isn't offered");
      if (way === "forward") { await ask("eval_command", { command: "back" }); if (!(await comes(first, 15_000)).ok) { told.push("setup back hung"); continue; } await wait(300); if (!(await offers(tab, "forward"))) throw new Error("Forward isn't offered"); }
      const armed = await act("arm", { loss, way });
      if (!armed.hook) throw new Error("no hook");
      await ask("eval_command", { command: way });
      const goal = way === "back" ? first : second, got = await comes(goal, +patience * 1000);
      if (loss !== "none" && got.seen.lost !== 1) told.push(`loss not placed (${got.seen.lost}, asked ${got.seen.asked})`);
      else if (got.ok) { told.push("ok"); spent.push(got.ms); if (process.env.F6_ONLY && (spent.length === 1 || got.ms > 900)) console.log(`TRACE ok ${way} ${got.ms} ms | ${got.seen.trace.join("; ")}`); }
      else { example = `url ${got.seen.url.split("/").pop()} page ${got.seen.page.split("/").pop()} loading ${got.seen.loading} progress ${got.seen.progress.toFixed(2)}`; console.log(`TRACE hung ${way} | ${got.seen.trace.join("; ")}`); await act("again"); const back = await comes(goal, 6000); told.push(back.ok ? `HUNG, rescued by going again` : "HUNG, not rescued"); }
      await ask("close_tab", { tab }).catch(() => {});
    }
    const counts = {}; for (const one of told) counts[one] = (counts[one] ?? 0) + 1;
    console.log(`RESULT ${label} | ${sites} | ${way} | ${loss} | ${Object.entries(counts).map(([k, v]) => `${k}: ${v}`).join(", ")}${spent.length ? ` | slowest ok ${Math.max(...spent)} ms` : ""}${example ? ` | ${example}` : ""}`);
  }
} catch (error) { bad = 1; console.log(`FAILED ${error.message}`); console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").slice(-14).join("\n")); }
child.kill("SIGKILL"); await wait(400); rmSync(data, { recursive: true, force: true }); server.close(); process.exit(bad);
