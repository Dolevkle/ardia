import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, openSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import http from "node:http";
import { homedir } from "node:os";
import { join } from "node:path";
import { buildSessionSeed, CONTROL_PROTOCOL, connectControlSocket } from "../../../scripts/agent/film-flow-lib.mjs";

const [side, program, look, out] = process.argv.slice(2);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
let bad = 0;
const server = http.createServer((ask, reply) => {
  if (!ask.url.startsWith("/slow.bin")) { reply.setHeader("content-type", "text/html"); return reply.end("<title>A page</title><h1>A page</h1>"); }
  reply.writeHead(200, { "content-type": "application/octet-stream", "content-disposition": "attachment; filename=slow.bin", "content-length": 200 << 20 });
  const more = setInterval(() => reply.write(Buffer.alloc(65536)), 100);
  reply.on("close", () => clearInterval(more));
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const site = `http://127.0.0.1:${server.address().port}`;
const tool = (...args) => execFileSync(look, args.map(String), { encoding: "utf8" }).trimEnd();

async function run(name, { warn, download, how }) {
  const row = (what, value) => console.log(`${side} ${name} | ${what}: ${value}`);
  const data = mkdtempSync(join(homedir(), ".f6q-"));
  const log = openSync(join(data, "app.log"), "w");
  writeFileSync(join(data, "session.json"), JSON.stringify(buildSessionSeed({ scenario: { route: `${site}/`, seed: { settings: { warnBeforeQuitting: warn, cliControl: true } } }, mode: "light" })));
  writeFileSync(join(data, "onboarding.json"), JSON.stringify({ version: 1, completedAt: 1 }));
  writeFileSync(join(data, "telemetry.json"), JSON.stringify({ sharing: false, installId: null, decidedAt: 1, askDoneAt: 1 }));
  const binary = execFileSync("defaults", ["read", join(program, "Contents/Info"), "CFBundleExecutable"], { encoding: "utf8" }).trim();
  const child = spawn(join(program, "Contents/MacOS", binary), ["--no-onboarding", "--use-mock-keychain", "--data-dir", data], { stdio: ["ignore", log, log], env: { ...process.env, ARDIA_DATA_DIR: data, ARDIA_TEST_INPUT: "1" } });
  let ended = null, recorder = null;
  child.once("exit", (code, signal) => { ended = code ?? signal; });
  const until = async (what, probe, ms = 40_000) => { const end = Date.now() + ms; let last; while (Date.now() < end) { if (ended !== null) throw new Error(`the app ended (${ended}) before ${what}`); try { const got = await probe(); if (got) return got; } catch (error) { last = error.message; } await wait(50); } throw new Error(`${what}: ${last ?? "not in time"}`); };
  const shot = (what) => execFileSync("screencapture", ["-x", join(out, `${side}-${name}-${what}.png`)]);
  const state = (when) => { row(when, `Ardia ${ended === null ? "runs" : `ended (${ended})`}, in front: ${tool("front")}`); console.log(tool("windows")); };
  try {
    const control = await until("the socket", () => connectControlSocket(join(data, "ArdiaControl.sock")));
    let id = 1;
    const ask = (method, params = {}) => control.request(id++, method, params, 30_000);
    await ask("hello", { protocol: CONTROL_PROTOCOL });
    await until("a window", async () => (await ask("status")).windows >= 1);
    if (download) {
      await ask("new_tab", { url: `${site}/slow.bin` });
      await until("a running download", async () => JSON.stringify(await ask("downloads.list")).includes("downloading"));
    }
    await wait(1500);
    execFileSync("open", ["-e", join(out, "note.txt")]);
    await until("TextEdit in front", () => tool("front") === "TextEdit", 20_000);
    await wait(1500);
    state("before quitting"); shot("1-before");
    const movie = join(out, `${side}-${name}.mov`);
    recorder = spawn("screencapture", ["-v", "-x", "-V", "14", movie], { stdio: "inherit" });
    const recorded = new Promise((done) => recorder.once("exit", done));
    await wait(3000);
    const quit = async () => how === "dock" ? tool("quit", child.pid) : JSON.stringify(await ask("quit").catch((error) => error.message));
    row("quit", await quit()); await wait(3500); state("3.5 s after quitting"); shot("2-after");
    if (ended === null) {
      execFileSync("open", ["-a", "TextEdit"]); await wait(1500); row("TextEdit again", tool("front"));
      row("second quit", await quit()); await wait(3000); state("3 s after the second quit"); shot("3-again");
    }
    await Promise.race([recorded, wait(12_000)]);
    row("film", existsSync(movie) ? `${statSync(movie).size} bytes` : "NOT RECORDED");
  } catch (error) { bad = 1; row("FAILED", error.message); }
  console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").filter((line) => /quit|alert|asking|question/i.test(line)).slice(-8).map((line) => `    ${line.slice(0, 220)}`).join("\n"));
  child.kill("SIGKILL"); recorder?.kill("SIGINT");
  await wait(600);
  rmSync(data, { recursive: true, force: true });
}
writeFileSync(join(out, "note.txt"), "Another app is in front of Ardia.\n");
for (const [name, options] of Object.entries({
  "warn-dock": { warn: true, download: false, how: "dock" },
  "download-dock": { warn: true, download: true, how: "dock" },
  "download-cli": { warn: true, download: true, how: "cli" },
})) await run(name, options);
server.close();
process.exit(bad);
