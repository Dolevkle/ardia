import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, openSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import { homedir } from "node:os";
import { join } from "node:path";
import { buildSessionSeed, CONTROL_PROTOCOL, connectControlSocket } from "../../../scripts/agent/film-flow-lib.mjs";

const [label, program, dylib, tries = "4", patience = "6"] = process.argv.slice(2);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const server = http.createServer((ask, reply) => {
  const name = new URL(ask.url, "http://x").pathname.slice(1) || "empty";
  reply.setHeader("content-type", "text/html; charset=utf-8");
  reply.end(`<!doctype html><title>Page ${name}</title><body style="margin:0;height:100vh;display:grid;place-items:center;font:700 72px -apple-system;color:#fff;background:${name === "one" ? "#1f7a4d" : "#30508c"}">Page ${name}`);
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
  const movie = tries;
  const made = await ask("new_tab", { url: `${one}/one` });
  const tab = made.tab ?? made.id ?? made;
  if (!(await comes(`${one}/one`, 30_000)).ok) throw new Error(`page one didn't open: ${JSON.stringify(await act("read"))}`);
  await ask("tabs.navigate", { tab, url: `${one}/two` });
  if (!(await comes(`${one}/two`, 20_000)).ok) throw new Error("page two didn't open");
  await until("Back to be offered", async () => JSON.stringify(await ask("tabs.get", { tab })).includes('"canGoBack":true'), 8000);
  await act("front"); await wait(2500);
  const [x, y, w, h] = (await act("read")).frame.map(Math.round);
  const recorder = spawn("screencapture", ["-v", "-C", "-k", "-x", "-V", "14", "-R", `${x},${y},${w},${h}`, movie], { stdio: "inherit" });
  const recorded = new Promise((done) => recorder.once("exit", done));
  await wait(3000);
  if (!(await act("arm", { loss: "memory", way: "back" })).hook) throw new Error("no hook");
  await ask("eval_command", { command: "back" });
  const got = await comes(`${one}/one`, 9000);
  console.log(`FILM ${label} | lost ${got.seen.lost} | ${got.ok ? `page one after ${got.ms} ms` : `still on ${got.seen.page.split("/").pop()} after 9 s, loading ${got.seen.loading}`}`);
  await Promise.race([recorded, wait(15_000)]); recorder.kill("SIGINT");
  if (!existsSync(movie)) { bad = 1; console.log("NOT RECORDED"); }
} catch (error) { bad = 1; console.log(`FAILED ${error.message}`); console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").slice(-14).join("\n")); }
child.kill("SIGKILL"); await wait(400); rmSync(data, { recursive: true, force: true }); server.close(); process.exit(bad);
