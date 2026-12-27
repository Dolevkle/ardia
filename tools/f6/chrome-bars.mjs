import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
const out = process.argv[2], wait = (ms) => new Promise((done) => setTimeout(done, ms));
const data = mkdtempSync(join(homedir(), ".f6c-"));
const page = "data:text/html," + encodeURIComponent(`<title>full</title><style>html,body{margin:0;background:#000}body{height:3000px}#p{position:absolute;left:0;top:0;width:100%;height:100vh;background:#034}</style><div id=p></div>`);
for (const url of [page, "https://www.youtube.com/watch?v=aqz-KE-bpKQ"]) {
  const what = url === page ? "root" : "yt";
  const child = spawn("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", [`--user-data-dir=${data}-${what}`, "--remote-debugging-port=9333", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", url], { stdio: "ignore" });
  try {
    let tab;
    for (let i = 0; i < 60 && !tab; i += 1) { await wait(500); tab = await fetch("http://127.0.0.1:9333/json").then((r) => r.json()).then((all) => all.find((one) => one.type === "page"), () => null); }
    const socket = new WebSocket(tab.webSocketDebuggerUrl);
    await new Promise((done) => (socket.onopen = done));
    await wait(what === "yt" ? 8000 : 1500);
    const run = (expression) => new Promise((done) => { socket.onmessage = (m) => done(JSON.stringify(JSON.parse(m.data).result?.result?.value)); socket.send(JSON.stringify({ id: 1, method: "Runtime.evaluate", params: { expression, userGesture: true, awaitPromise: true, returnByValue: true } })); });
    const facts = "[document.fullscreenElement?.nodeName,document.fullscreenElement?.id,innerWidth,document.documentElement.clientWidth,screen.width].join()";
    await run(what === "yt" ? "document.querySelector('.ytp-fullscreen-button').click()" : "document.documentElement.requestFullscreen().then(()=>1)");
    await wait(4000);
    console.log(`chrome ${what}: ${await run(facts)}`);
    execFileSync("screencapture", ["-x", "-t", "png", join(out, `chrome-${what}-3-page-full.png`)]);
  } catch (error) { console.log(`FAILED chrome ${what}: ${error.message}`); }
  child.kill("SIGTERM");
  await wait(2000);
}
process.exit(0);
