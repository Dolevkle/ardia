import http from "node:http";
const open = new Set();
const page = (title, body) => `<!doctype html><title>${title}</title><style>body{font:28px sans-serif;margin:48px}</style><h1>${title}</h1>${body}`;
http.createServer((ask, reply) => {
  if (ask.url === "/slow.bin") {
    reply.writeHead(200, { "content-type": "application/octet-stream", "content-disposition": "attachment; filename=slow.bin" });
    const more = setInterval(() => reply.write(Buffer.alloc(4096)), 1000);
    open.add(reply);
    reply.on("close", () => { clearInterval(more); open.delete(reply); });
    return;
  }
  if (ask.url === "/finish") { reply.setHeader("content-type", "text/plain"); const count = open.size; for (const one of open) one.end(); reply.end(String(count)); return; }
  reply.setHeader("content-type", "text/html");
  if (ask.url === "/plain") reply.end(page("Plain page", "<p>Nothing keeps this tab awake.</p>"));
  else if (ask.url === "/download") reply.end(page("Download page", "<p>This page started a download.</p><a id=a href=/slow.bin download>slow.bin</a><script>onload=()=>setTimeout(()=>a.click(),1500)</script>"));
  else if (ask.url === "/front") reply.end(page("Front page", "<p>This tab stays in front.</p>"));
  else { reply.statusCode = 404; reply.end(); }
}).listen(8099, "127.0.0.1", () => console.log("serving"));
