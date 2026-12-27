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
  const name = (url) => url.split("/").pop();
  const say = (seen) => `shows ${name(seen.page)} (${seen.mark}) | list ${seen.list} | WebKit loading ${seen.loading} ${seen.progress.toFixed(2)}`;
  const offered = async (tab) => { const row = JSON.stringify(await ask("tabs.get", { tab })); return `back ${/"canGoBack":true/.test(row)} forward ${/"canGoForward":true/.test(row)} tab loading ${/"loading":true/.test(row)}`; };
  const settle = async (ms) => { const end = Date.now() + ms; let seen = await act("read"); while (Date.now() < end && seen.loading) { await wait(60); seen = await act("read"); } return seen; };
  let n = 0;
  const pages = async () => {
    n += 1; const [a, b, c, d] = ["a", "b", "c", "d"].map((x) => `${one}/${x}${n}`);
    const tab = await open(a, b); await ask("tabs.navigate", { tab, url: c }); if (!(await comes(c, 15_000)).ok) throw new Error("c"); await ask("tabs.navigate", { tab, url: d }); if (!(await comes(d, 15_000)).ok) throw new Error("d"); await wait(300);
    await ask("eval_command", { command: "back" }); if (!(await comes(c, 15_000)).ok) throw new Error("back to c"); await wait(400); await act("js", { code: "window.mark='kept'" }); return tab;
  };
  const cases = ["nothing", "back", "forward", "same entry", "shown entry", "new address", "push", "reload"];
  for (const way of ["back", "forward"]) for (const loss of ["memory", "clear"]) for (const then of cases) {
    if (loss === "clear" && !["nothing", "back"].includes(then)) continue;
    const tab = await pages(); await act("arm", { loss, way }); await ask("eval_command", { command: way }); await wait(500);
    const stuck = await act("read"); await ask("eval_command", { command: "stop" }); await wait(1500);
    const after = await act("read"), told = await offered(tab);
    if (then === "back" || then === "forward" || then === "reload") await ask("eval_command", { command: then });
    if (then === "same entry") await act("again"); if (then === "shown entry") await act("shown");
    if (then === "new address") await ask("tabs.navigate", { tab, url: `${one}/new${n}` }); if (then === "push") await act("js", { code: "history.pushState(0,'','pushed')" });
    await wait(700); const end = then === "nothing" ? after : await settle(4000);
    console.log(`STOP ${label} | ${loss}, stuck ${way} from c${n} | at Stop: ${say(stuck)} | 1.5 s later: ${say(after)} | offered ${told} | then ${then}: ${say(end)} | offered ${await offered(tab)}`);
    await ask("close_tab", { tab }).catch(() => {});
  }
  for (const then of ["nothing", "back"]) {
    const slow = `${one}/slow-s${then}`; const tab = await open(slow, `${one}/mid-${then}`); await act("lose", { loss: "clear" }); await wait(1000);
    await act("arm", { loss: "none", way: "back" }); await ask("eval_command", { command: "back" }); await wait(500); const at = await act("read"); await ask("eval_command", { command: "stop" }); await wait(1500); const after = await act("read");
    if (then === "back") { await ask("eval_command", { command: "back" }); await wait(6500); }
    console.log(`STOP ${label} | CONTROL slow server, nothing lost | at Stop: ${say(at)} | 1.5 s later: ${say(after)} | then ${then}: ${say(await act("read"))}`);
    await ask("close_tab", { tab }).catch(() => {});
  }
} catch (error) { bad = 1; console.log(`FAILED ${error.message}`); console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").slice(-14).join("\n")); }
child.kill("SIGKILL"); await wait(400); rmSync(data, { recursive: true, force: true }); server.close(); process.exit(bad);
