import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, openSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import http from "node:http";
import { homedir } from "node:os";
import { join } from "node:path";
import { buildSessionSeed, CONTROL_PROTOCOL, connectControlSocket } from "../../scripts/agent/film-flow-lib.mjs";

const [side, program, dylib, clip, movie] = process.argv.slice(2);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const row = (what, value) => console.log(`${side} ${what}: ${value}`);
const data = mkdtempSync(join(homedir(), ".f6v-"));
const base = join(data, "slide");
const html = `<!doctype html><title>Little Video Site</title><meta name=viewport content="width=device-width"><style>
body{margin:0;padding:22px 26px;font:15px -apple-system,sans-serif;color:#1d1d1f;background:#fff}h1{font-size:20px;margin:0 0 14px}
a{display:block;width:230px;padding:12px 14px;margin:0 0 10px;border-radius:10px;background:#f1f1f4;color:inherit;text-decoration:none;font-weight:600}a small{display:block;font-weight:400;color:#6e6e73;margin-top:2px}
#box{position:absolute;left:310px;top:62px;width:480px}video{width:480px;height:270px;background:#000;border-radius:10px;display:block}
#row{display:flex;align-items:center;gap:14px;margin-top:14px}button{font:600 15px -apple-system;padding:9px 22px;border:0;border-radius:9px;background:#0a66ff;color:#fff}
#state{font-size:21px;font-weight:700}#next{margin-top:12px;color:#6e6e73;min-height:20px}.on{color:#d3261b}.off{color:#6e6e73}
</style><h1>Little Video Site</h1><a id=one href="/watch?v=1">Harbour<small>Click to open in the page</small></a><a id=two href="/watch?v=2">Mountains<small>Starts by itself after Harbour</small></a>
<div id=box><video id=v playsinline loop></video><div id=row><button id=play>Play</button><span id=state class=off>No video open</span></div><div id=next></div></div><script>
const show=()=>{state.textContent=!v.src?"No video open":v.paused?"Paused at "+v.currentTime.toFixed(1)+" s":"Playing "+v.currentTime.toFixed(1)+" s";state.className=v.src&&!v.paused?"on":"off";requestAnimationFrame(show)};show();
const open=(id)=>{history.pushState(null,"","/watch?v="+id);v.style.filter=id===2?"hue-rotate(140deg)":"";v.src="/clip.webm?v="+id;document.title=id===2?"Mountains":"Harbour";v.play().catch(()=>{})};
one.onclick=(e)=>{e.preventDefault();open(1)};two.onclick=(e)=>{e.preventDefault();open(2)};play.onclick=()=>v.play();
self.count=()=>{let left=7;const tick=()=>{next.textContent=left?"Next video in "+left+"…":"";left--?setTimeout(tick,1000):open(2)};tick()};
fetch("/ready");
</script>`;
let ready = false;
const server = http.createServer((ask, reply) => {
  if (ask.url === "/ready") { ready = true; return reply.end(); }
  if (ask.url.startsWith("/clip.webm")) {
    const file = readFileSync(clip);
    const range = /bytes=(\d+)-(\d*)/.exec(ask.headers.range ?? "");
    const from = range ? +range[1] : 0, to = range && range[2] ? +range[2] : file.length - 1;
    reply.writeHead(range ? 206 : 200, { "content-type": "video/webm", "accept-ranges": "bytes", "content-length": to - from + 1, ...(range ? { "content-range": `bytes ${from}-${to}/${file.length}` } : {}) });
    return reply.end(file.subarray(from, to + 1));
  }
  reply.setHeader("content-type", "text/html; charset=utf-8");
  reply.end(html);
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const site = `http://127.0.0.1:${server.address().port}`;
const log = openSync(join(data, "app.log"), "w");
writeFileSync(join(data, "session.json"), JSON.stringify(buildSessionSeed({ scenario: { route: "about:blank", seed: { settings: { websiteEngines: { [site]: "webkit" } } } }, mode: "light" })));
writeFileSync(join(data, "onboarding.json"), JSON.stringify({ version: 1, completedAt: 1 }));
writeFileSync(join(data, "telemetry.json"), JSON.stringify({ sharing: false, installId: null, decidedAt: 1, askDoneAt: 1 }));
const name = execFileSync("defaults", ["read", join(program, "Contents/Info"), "CFBundleExecutable"], { encoding: "utf8" }).trim();
const child = spawn(join(program, "Contents/MacOS", name), ["--no-onboarding", "--use-mock-keychain", "--data-dir", data], { stdio: ["ignore", log, log], env: { ...process.env, ARDIA_DATA_DIR: data, ARDIA_TEST_INPUT: "1", DYLD_INSERT_LIBRARIES: dylib, F6_SLIDE: base } });
let ended = null, failed = 0;
child.once("exit", (code, signal) => { ended = code ?? signal; });
const enough = setTimeout(() => { console.log("FAILED gave up after 150 s"); child.kill("SIGKILL"); process.exit(1); }, 150_000);
const until = async (what, probe, ms = 40_000) => { const end = Date.now() + ms; let last; while (Date.now() < end) { if (ended !== null) throw new Error(`the app ended (${ended}) before ${what}`); try { const got = await probe(); if (got) return got; } catch (error) { last = error.message; } await wait(10); } throw new Error(`${what}: ${last ?? "not in time"}`); };
let doing = 0;
const act = async (what, more = {}) => { const id = ++doing; writeFileSync(`${base}-do.tmp`, JSON.stringify({ id, act: what, ...more })); renameSync(`${base}-do.tmp`, `${base}-do`); return until(`the answer to ${what}`, () => { const got = JSON.parse(readFileSync(`${base}-did`, "utf8")); return got.id === id && got; }); };
try {
  const control = await until("the socket", () => connectControlSocket(join(data, "ArdiaControl.sock")));
  let id = 1;
  const ask = (method, params = {}) => control.request(id++, method, params, 30_000);
  await ask("hello", { protocol: CONTROL_PROTOCOL });
  await until("a window", async () => (await ask("status")).windows >= 1);
  row("autoplay setting", JSON.stringify((await ask("sites.set", { origin: site, type: "autoplay", value: "block" })).autoplay));
  const list = await ask("windows");
  await ask("new_tab", { window: (Array.isArray(list) ? list : list.windows).map((one) => one.id ?? one.window)[0], url: `${site}/` });
  await until("the page", () => ready);
  await act("place");
  await act("front");
  await wait(2500);
  const seen = await act("read");
  row("view", JSON.stringify({ web: seen.web, key: seen.key, active: seen.active, size: seen.size, frame: seen.frame }));
  const js = async (code) => (await act("js", { code })).said;
  const now = () => js("(v.src?(v.paused?'paused':'playing')+' '+v.currentTime.toFixed(1):'none')+' '+location.search");
  const press = async (what) => { const [x, y] = JSON.parse(await js(`(()=>{const b=${what}.getBoundingClientRect();return JSON.stringify([b.x+b.width/2,b.y+b.height/2])})()`)); await act("press", { x, y }); };
  const [x, y, w, h] = seen.frame.map(Math.round);
  const recorder = spawn("screencapture", ["-v", "-C", "-k", "-x", "-V", "31", "-R", `${x},${y},${w},${h}`, movie], { stdio: "inherit" });
  const recorded = new Promise((done) => recorder.once("exit", done));
  await wait(3000);
  await press("one"); await wait(4500); row("4.5 s after the link", await now());
  await press("play"); await wait(1500); row("1.5 s after Play", await now());
  await js("count();1"); await wait(12500); row("5 s after the next video", await now());
  await Promise.race([recorded, wait(20_000)]);
  recorder.kill("SIGINT");
  row("film", existsSync(movie) ? `${statSync(movie).size} bytes` : "NOT RECORDED");
  if (!existsSync(movie)) failed = 1;
} catch (error) { failed = 1; console.log(`FAILED ${error.message}`); console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").slice(-12).join("\n")); }
clearTimeout(enough);
child.kill("SIGTERM");
for (let i = 0; i < 50 && ended === null; i += 1) await wait(100);
if (ended === null) child.kill("SIGKILL");
await wait(300);
rmSync(data, { recursive: true, force: true });
server.close();
process.exit(failed);
