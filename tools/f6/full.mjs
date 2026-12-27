import { execFileSync, spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, openSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import { homedir } from "node:os";
import { join } from "node:path";
import { buildSessionSeed, CONTROL_PROTOCOL, connectControlSocket } from "../../scripts/agent/film-flow-lib.mjs";

const [side, program, dylib, clip, shots] = process.argv.slice(2);
mkdirSync(shots, { recursive: true });
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const html = `<!doctype html><title>full</title><style>html,body{margin:0;background:#000}body{height:3000px}video{position:absolute;left:0;top:0;width:100%;height:100%;object-fit:contain;background:#000;filter:brightness(.35)}</style>
<div id=p style="position:absolute;left:0;top:0;width:100%;height:100vh;background:#000"><video id=v src="/clip.webm" muted loop playsinline></video></div><script>
v.play().catch(()=>{});onclick=()=>{const on=document.fullscreenElement||document.webkitFullscreenElement;if(on)(document.exitFullscreen||document.webkitExitFullscreen).call(document);else {const el=location.hash==="#root"?document.documentElement:p;(el.requestFullscreen||el.webkitRequestFullscreen).call(el)}};
const tell=()=>fetch("/state",{method:"POST",body:JSON.stringify([!!(document.fullscreenElement||document.webkitFullscreenElement),innerWidth,innerHeight,screen.width,screen.height,devicePixelRatio])});
document.addEventListener("fullscreenchange",tell);document.addEventListener("webkitfullscreenchange",tell);addEventListener("resize",tell);tell();</script>`;
let state = null;
const server = http.createServer((ask, reply) => {
  if (ask.url === "/state") { let body = ""; ask.on("data", (part) => (body += part)); ask.on("end", () => { state = JSON.parse(body); reply.end(); }); return; }
  if (ask.url === "/clip.webm") {
    const file = readFileSync(clip), range = /bytes=(\d+)-(\d*)/.exec(ask.headers.range ?? "");
    const from = range ? +range[1] : 0, to = range && range[2] ? +range[2] : file.length - 1;
    reply.writeHead(range ? 206 : 200, { "content-type": "video/webm", "accept-ranges": "bytes", "content-length": to - from + 1, ...(range ? { "content-range": `bytes ${from}-${to}/${file.length}` } : {}) });
    return reply.end(file.subarray(from, to + 1));
  }
  reply.setHeader("content-type", "text/html");
  reply.end(html);
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const site = `http://127.0.0.1:${server.address().port}`;
const YT = "https://www.youtube.com/watch?v=aqz-KE-bpKQ";
const CASES = {
  "root-bars": { mode: "light", always: true, hash: "#root" },
  "root-bars-webkit": { mode: "light", always: true, hash: "#root", webkit: true },
  "root-thin": { mode: "light", hash: "#root" },
  "yt-bars": { mode: "light", always: true, yt: true },
  "yt-thin": { mode: "light", yt: true },
  bars: { always: true },
  "bars-webkit": { webkit: true, always: true },
  "bars-hidden": { open: false, settings: { pageFrameZeroInFullScreen: true }, always: true },
  "bars-light": { mode: "light", always: true },
  thin: {},
  system: { settings: { pageScrollBars: "system" } },
  small: { settings: { interfaceScale: 0.9 } },
  large: { open: false, settings: { interfaceScale: 1.1 } },
  docked: {},
  hidden: { open: false },
  right: { settings: { sidebarSide: "right" } },
  "hidden-right": { open: false, settings: { sidebarSide: "right" } },
  frameless: { open: false, settings: { pageFrameZeroInFullScreen: true } },
  webkit: { webkit: true },
  light: { mode: "light" },
};
const wanted = (process.env.F6_CASES ?? Object.keys(CASES).join(",")).split(",");
for (const name of wanted) {
  const { open = true, settings = {}, webkit = false, mode = "dark", always = false, hash = "", yt = false } = CASES[name];
  const data = mkdtempSync(join(homedir(), ".f6w-")), base = join(data, "slide"), log = openSync(join(data, "app.log"), "w");
  state = null;
  if (process.env.GITHUB_ACTIONS !== "true") throw new Error("only on CI");
  execFileSync("defaults", ["write", "-g", "AppleShowScrollBars", "-string", always ? "Always" : "Automatic"]);
  writeFileSync(join(data, "session.json"), JSON.stringify(buildSessionSeed({ scenario: { route: "about:blank", seed: { sidebarOpen: open, settings: { ...settings, ...(webkit ? { websiteEngines: { [site]: "webkit" } } : {}) } } }, mode })));
  writeFileSync(join(data, "onboarding.json"), JSON.stringify({ version: 1, completedAt: 1 }));
  writeFileSync(join(data, "telemetry.json"), JSON.stringify({ sharing: false, installId: null, decidedAt: 1, askDoneAt: 1 }));
  const exe = execFileSync("defaults", ["read", join(program, "Contents/Info"), "CFBundleExecutable"], { encoding: "utf8" }).trim();
  const child = spawn(join(program, "Contents/MacOS", exe), ["--no-onboarding", "--use-mock-keychain", "--data-dir", data], { stdio: ["ignore", log, log], env: { ...process.env, ARDIA_DATA_DIR: data, ARDIA_TEST_INPUT: "1", DYLD_INSERT_LIBRARIES: dylib, F6_SLIDE: base } });
  let ended = null, doing = 0;
  child.once("exit", (code, signal) => { ended = code ?? signal; });
  const until = async (what, probe, ms = 30_000) => { const end = Date.now() + ms; let last; while (Date.now() < end) { if (ended !== null) throw new Error(`the app ended (${ended}) before ${what}`); try { const got = await probe(); if (got) return got; } catch (error) { last = error.message; } await wait(15); } throw new Error(`${what}: ${last ?? "not in time"}`); };
  const act = async (what, more = {}) => { const id = ++doing; writeFileSync(`${base}-do.tmp`, JSON.stringify({ id, act: what, ...more })); renameSync(`${base}-do.tmp`, `${base}-do`); return until(`the answer to ${what}`, () => { const got = JSON.parse(readFileSync(`${base}-did`, "utf8")); return got.id === id && got; }, 10_000); };
  const shot = (what) => execFileSync("screencapture", ["-x", "-t", "png", join(shots, `${side}-${name}-${what}.png`)]);
  const look = async (what) => {
    shot(what);
    const got = await act("look");
    console.log(`## ${side} ${name} ${what}: page ${JSON.stringify(state)} screen ${got.screen} x${got.scale} active ${got.active}`);
    for (const w of got.windows) console.log(`   ${w.class} ${w.frame} level ${w.level} alpha ${w.alpha} opaque ${w.opaque} bg ${w.bg}${w.full ? " FULL" : ""}${w.layers.map((one) => `\n      ${one}`).join("")}`);
  };
  try {
    const control = await until("the socket", () => connectControlSocket(join(data, "ArdiaControl.sock")));
    let id = 1;
    const ask = (method, params = {}) => control.request(id++, method, params, 30_000);
    await ask("hello", { protocol: CONTROL_PROTOCOL });
    await until("a window", async () => (await ask("status")).windows >= 1);
    const list = await ask("windows"), window = (Array.isArray(list) ? list : list.windows).map((one) => one.id ?? one.window)[0];
    await ask("new_tab", { window, url: yt ? YT : `${site}/${hash}` });
    if (yt) {
      await wait(9000); await act("front"); await wait(500); await look("1-window");
      await act("key", { code: 3, x: 0.5, y: 0.4 }); await wait(4000); await look("3-page-full");
      await act("move", { x: 0.5, y: 0.45 }); await wait(700); await look("4-moved");
      await act("key", { code: 53, x: 0.5, y: 0.4 }); await wait(3000);
      await ask("windows.setFullScreen", { window, on: true }); await wait(2000); await look("8-window-full");
      throw new Error("done");
    }
    await until("the page", () => state);
    await act("front"); await wait(1500);
    await look("1-window");
    await act("press", { x: 0.6, y: 0.5 });
    for (let i = 0; i < 5; i += 1) { shot(`2-entering${i}`); await wait(120); }
    await wait(2500); await look("3-page-full");
    await act("move", { x: 0.0005, y: 0.5 }); await wait(900); await look("4-left-edge");
    await act("move", { x: 0.55, y: 0.6 }); await wait(1300); await look("5-after-left-edge");
    await act("move", { x: 0.9995, y: 0.5 }); await wait(900); await act("move", { x: 0.55, y: 0.6 }); await wait(1300); await look("6-after-right-edge");
    await act("press", { x: 0.55, y: 0.5 }); await wait(3000); await look("7-left-full");
    await ask("windows.setFullScreen", { window, on: true }); await wait(1500); await look("8-window-full");
    await act("press", { x: 0.6, y: 0.5 }); await wait(2500); await look("9-page-in-full-window");
  } catch (error) { if (error.message !== "done") console.log(`FAILED ${side} ${name}: ${error.message}`); if (error.message !== "done") { console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").slice(-6).join("\n")); try { shot("failed"); } catch {} } }
  child.kill("SIGTERM");
  for (let i = 0; i < 40 && ended === null; i += 1) await wait(100);
  if (ended === null) child.kill("SIGKILL");
  await wait(1200);
  rmSync(data, { recursive: true, force: true });
}
server.close();
process.exit(0);
