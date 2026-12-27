import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, openSync, readFileSync, rmSync, writeFileSync, renameSync } from "node:fs";
import http from "node:http";
import { homedir } from "node:os";
import { join } from "node:path";
import { buildSessionSeed, CONTROL_PROTOCOL, connectControlSocket } from "../../scripts/agent/film-flow-lib.mjs";

const [app, dylib] = process.argv.slice(2);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const data = mkdtempSync(join(homedir(), ".f6t-"));
const base = join(data, "three");
const port = 9400 + Math.floor(Math.random() * 400);
writeFileSync(join(data, "session.json"), JSON.stringify(buildSessionSeed({ scenario: { route: "about:blank" }, mode: "light" })));
writeFileSync(join(data, "onboarding.json"), JSON.stringify({ version: 1, completedAt: 1 }));
writeFileSync(join(data, "telemetry.json"), JSON.stringify({ sharing: false, installId: null, decidedAt: 1, askDoneAt: 1 }));
const html = `<!doctype html><title>three</title><body style="margin:0;font:20px sans-serif"><a id=link href="/next" style="position:absolute;left:0;top:0;width:33%;height:40%;background:#cde"><span id=inlink>ardiakeptzq</span></a><div id=text style="position:absolute;left:33%;top:0;width:33%;height:40%;background:#eed;cursor:text"><span id=kept>ardiakeptzq</span> <span id=other>ardiaotherzq</span></div><div style="position:absolute;left:66%;top:0;width:34%;height:40%;background:#fdd;cursor:col-resize"></div><textarea id=area style="position:absolute;left:0;top:45%;width:90%;height:45%;font-size:20px"></textarea><script>keys=[];seen="";for(const kind of ["mousedown","mouseup","contextmenu"])addEventListener(kind,(e)=>{seen+=kind+"@"+e.target.id+" "});area.addEventListener("input",()=>keys.push(performance.now()));frames=[];(function tick(t){frames.push(t);requestAnimationFrame(tick)})(0)</script>`;
const server = http.createServer((_, reply) => { reply.setHeader("content-type", "text/html"); reply.end(html); });
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const url = `http://127.0.0.1:${server.address().port}/`;
const name = execFileSync("defaults", ["read", join(app, "Contents/Info"), "CFBundleExecutable"], { encoding: "utf8" }).trim();
const log = openSync(join(data, "app.log"), "w");
const child = spawn(join(app, "Contents/MacOS", name), ["--no-onboarding", "--use-mock-keychain", "--data-dir", data], { stdio: ["ignore", log, log], env: { ...process.env, ARDIA_DATA_DIR: data, ARDIA_TEST_INPUT: "1", ARDIA_REMOTE_DEBUGGING_PORT: String(port), DYLD_INSERT_LIBRARIES: dylib, F6_THREE: base } });
let ended = null;
child.once("exit", (code, signal) => { ended = code ?? signal; });
const until = async (what, probe, ms = 60_000) => { const end = Date.now() + ms; let last; while (Date.now() < end) { if (ended !== null) throw new Error(`the app ended (${ended}) before ${what}`); try { const got = await probe(); if (got) return got; } catch (error) { last = error.message; } await wait(10); } throw new Error(`${what}: ${last}`); };
let doing = 0;
const app_ = async (act, more = {}) => {
  const id = ++doing;
  writeFileSync(`${base}-do.tmp`, JSON.stringify({ id, act, ...more }));
  renameSync(`${base}-do.tmp`, `${base}-do`);
  return until(`the answer to ${act}`, () => { const got = JSON.parse(readFileSync(`${base}-did`, "utf8")); return got.id === id && got; }, 20_000);
};
const row = (what, value) => console.log(`${what}: ${value}`);
let failed = false;
const where = () => { try { const text = execFileSync("sample", [String(child.pid), "1"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }); const from = text.indexOf("Call graph:"); console.log(text.slice(from, from + 60_000).split("\n").slice(0, 70).map((line) => line.replace(/^ +/, (gap) => " ".repeat(Math.min(gap.length, 40))).slice(0, 170)).join("\n")); } catch (error) { console.log(`no sample: ${error.message}`); } };
let shown = false;
const enough = setTimeout(() => { console.log("FAILED gave up after 240 s"); child.kill("SIGKILL"); process.exit(1); }, 240_000);
try {
  await until("remote debugging", async () => (await fetch(`http://127.0.0.1:${port}/json/version`, { signal: AbortSignal.timeout(3000) })).ok);
  const control = await until("the socket", () => connectControlSocket(join(data, "ArdiaControl.sock")));
  let id = 1;
  const ask = (method, params = {}) => control.request(id++, method, params, 30_000);
  await ask("hello", { protocol: CONTROL_PROTOCOL });
  await until("a window", async () => (await ask("status")).windows >= 1);
  const list = await ask("windows");
  const window = (Array.isArray(list) ? list : list.windows).map((one) => one.id ?? one.window)[0];
  await ask("new_tab", { window, url });
  let socket = null, sent = 0;
  const open = new Map();
  const connect = async () => {
    const target = await until("the page", async () => (await (await fetch(`http://127.0.0.1:${port}/json`, { signal: AbortSignal.timeout(3000) })).json()).find((one) => one.title === "three" && one.webSocketDebuggerUrl), 15_000);
    socket?.close();
    socket = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = () => reject(new Error("no page connection")); setTimeout(() => reject(new Error("page connection took too long")), 5000); });
    socket.onmessage = ({ data: text }) => { const message = JSON.parse(text); open.get(message.id)?.(message); open.delete(message.id); };
  };
  await connect();
  const once = (method, params) => new Promise((resolve) => { const mine = ++sent; const limit = setTimeout(() => { open.delete(mine); resolve(null); }, 4000); open.set(mine, (message) => { clearTimeout(limit); resolve(message); }); socket.send(JSON.stringify({ id: mine, method, params })); });
  const cdp = async (method, params = {}, again = true) => {
    for (let i = 0; i < (again ? 4 : 1); i += 1) { const got = await once(method, params); if (got) return got; if (again) { console.log(`page connection silent (${method}), connecting again`); if (!shown) { shown = true; where(); } await connect(); } }
    if (again) throw new Error(`${method}: the page doesn't answer`);
    return null;
  };
  const js = async (expression) => (await cdp("Runtime.evaluate", { expression, returnByValue: true })).result?.result?.value;
  const front = async () => { await app_("front"); await wait(400); };
  await front();
  await wait(2500);
  row("page answers", await js("document.title"));
  const start = await app_("read");
  row("setup", JSON.stringify(start));

  const native = (key) => app_("press", { key: key === "space" ? " " : key === "backspace" ? "back" : key === "cmd-z" ? "undo" : key });
  const clear = async () => { await js("area.value='';area.focus();keys=[];1"); await wait(200); await app_("zero"); };
  const type = async (text, every) => { for (const one of text) { await native(one === " " ? "space" : one); await wait(every); } };
  const settle = async (slow) => { await wait(1200 + slow * 4); };
  for (const [what, text] of [["with no bubble", "so omx"], ["while the bubble shows", "so omw"]]) {
  await clear();
  await js(`pings=[];turns=0;stop=false;(async()=>{while(!stop){const from=performance.now();await fetch("/ping?"+from);pings.push(performance.now()-from);await new Promise((done)=>setTimeout(done,50))}})();box=document.createElement("iframe");box.style="position:absolute;left:0;bottom:0;width:20px;height:9px";document.body.append(box);setTimeout(()=>{const from=performance.now();box.onload=()=>{loaded=performance.now()-from};box.src="/inner"},${text.length * 60 + 1900});loaded=null;from=frames.length;1`);
  await type(text, 60);
  await wait(1500);
  const asking = Date.now();
  const reply = once("Runtime.evaluate", { expression: "area.value", returnByValue: true }).then((got) => ({ after: Date.now() - asking, value: got?.result?.result?.value ?? null }));
  const status = Promise.race([ask("status").then(() => Date.now() - asking, () => -1), wait(3900).then(() => null)]);
  await wait(3000);
  await native("space");
  const [bubble, own] = [await reply, await status];
  row(`pause ${what}`, `a key comes 3000 ms after the question; the page answered after ${bubble.after} ms ("${bubble.value}"), Ardia's own socket after ${own} ms`);
  await wait(700);
  row("  meanwhile", await js(`stop=true;(()=>{const f=frames.slice(from+1);let gap=0;for(let i=1;i<f.length;i++)gap=Math.max(gap,f[i]-f[i-1]);const all="longest gap between frames "+gap.toFixed(0)+" ms, slowest request "+Math.max(...pings).toFixed(0)+" ms of "+pings.length+", a frame's page loaded after "+(loaded===null?"never":loaded.toFixed(0)+" ms");box.remove();return all})()`));
  }

  const show = async () => { await clear(); await type("so omw", 60); await until("the bubble", async () => (await app_("read")).up, 6000); };
  const look = async () => { const now = await app_("read"); const value = await js("area.value"); return `"${value.replaceAll("\n", "\\n").replaceAll("\t", "\\t")}" caret ${await js("area.selectionStart")}, focus ${await js("document.activeElement.id")}, up ${now.up}, answered ${now.answered}, bubbles ${now.bubbles}`; };
  for (const [what, keys] of [["space", [" "]], ["full stop", ["."]], ["a letter", ["x"]], ["return", ["return"]], ["tab", ["tab"]], ["escape", ["esc"]], ["escape, then space", ["esc", " "]], ["left arrow", ["left"]], ["right arrow", ["right"]], ["backspace", ["back"]], ["undo", ["undo"]], ["space, then undo", [" ", "undo"]], ["a click in the page", ["click"]], ["fast typing", [" ", "n", "o", "w", " ", "o", "m", "w", " ", "o", "k"]]]) {
    await show();
    for (const key of keys) { await native(key); await wait(keys.length > 5 ? 30 : 250); }
    await wait(700);
    row(`end with ${what}`, await look());
  }
  for (const [what, act] of [["a mouse move", () => native("mouse")], ["scrolling", () => native("scroll")]]) { await show(); await act(); await wait(800); row(`after ${what}`, `bubble still up ${(await app_("read")).up}`); await native("esc"); await wait(400); }
  for (const [what, code] of [["the page changes the word", "area.value='other text';area.setSelectionRange(5,5)"], ["the page adds text behind it", "area.setRangeText(' more',6,6,'preserve')"], ["the page takes the focus", "area.blur()"], ["the page removes the field", "area.remove()"]]) {
    await clear();
    await js(`setTimeout(()=>{${code}},2200);1`);
    await type("so omw", 60);
    await wait(2800);
    const during = (await app_("read")).up;
    await native("mouse"); await wait(200);
    await native(" "); await wait(700);
    row(what, `bubble still up ${during}, after a space ${await js("document.getElementById('area')?1:0") ? await look() : `no field, up ${(await app_("read")).up}`}`);
  }
} catch (error) { failed = true; console.log(`FAILED ${error.stack}`); if (ended !== null) { await wait(4000); try { console.log(execFileSync("bash", ["-c", "f=$(ls -t ~/Library/Logs/DiagnosticReports/*.ips | head -1); echo $f; python3 -c 'import json,sys; t=open(sys.argv[1]).read().split(chr(10),1)[1]; d=json.loads(t); th=d[\"threads\"][d[\"faultingThread\"]]; print(d[\"exception\"]); [print(d[\"usedImages\"][x[\"imageIndex\"]].get(\"name\"), x.get(\"symbol\"), x.get(\"imageOffset\")) for x in th[\"frames\"][:24]]' \"$f\""], { encoding: "utf8" })); } catch (problem) { console.log(`no crash report: ${problem.message.slice(0, 200)}`); } } console.log(readFileSync(join(data, "app.log"), "utf8").split("\n").slice(-12).join("\n")); }
child.kill("SIGTERM");
for (let i = 0; i < 60 && ended === null; i += 1) await wait(100);
if (ended === null) child.kill("SIGKILL");
await wait(300);
rmSync(data, { recursive: true, force: true });
server.close();
clearTimeout(enough);
process.exit(failed ? 1 : 0);
