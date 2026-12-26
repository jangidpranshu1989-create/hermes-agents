// One public port, two apps. Altare gives the app one port but up to 5 HTTPS names
// (Network -> Domains). This sends each request to an app by the name it came in on:
//   paperclip name (PAPERCLIP_DOMAIN, or any name starting with "paperclip") -> Paperclip
//   everything else (hermes-agents.go.altare.global)                           -> Hermes
// WebSockets are passed through too. No dependencies: plain Node http/net.
"use strict";
const http = require("http");
const net = require("net");

const PORT = Number(process.env.ROUTER_PORT || process.env.PORT || process.env.SERVER_PORT || 9120);
const HERMES_PORT = Number(process.env.HERMES_INTERNAL_PORT || 9121);
const PAPERCLIP_PORT = Number(process.env.PAPERCLIP_INTERNAL_PORT || 3100);
const PC_DOMAIN = (process.env.PAPERCLIP_DOMAIN || "").toLowerCase().replace(/^https?:\/\//, "").replace(/\/.*$/, "");

function hostOf(req) {
  const h = String(req.headers["x-forwarded-host"] || req.headers.host || "").split(",")[0].trim().toLowerCase();
  return h.replace(/:\d+$/, "");
}
const ALL_PAPERCLIP = process.env.ROUTE_ALL_TO_PAPERCLIP === "1";
function isPaperclip(req) {
  if (ALL_PAPERCLIP) return true;
  const h = hostOf(req);
  if (PC_DOMAIN && h === PC_DOMAIN) return true;
  return h.startsWith("paperclip");
}
function target(req) {
  return isPaperclip(req) ? { port: PAPERCLIP_PORT, name: "Paperclip" } : { port: HERMES_PORT, name: "Hermes" };
}
function forwardedHeaders(req) {
  const headers = { ...req.headers };
  const proto = req.headers["x-forwarded-proto"] || (req.socket.encrypted ? "https" : "http");
  headers["x-forwarded-proto"] = proto;
  headers["x-forwarded-host"] = req.headers["x-forwarded-host"] || req.headers.host || "";
  const prior = req.headers["x-forwarded-for"];
  const ip = req.socket.remoteAddress || "";
  headers["x-forwarded-for"] = prior ? `${prior}, ${ip}` : ip;
  return headers;
}
function waitPage(res, name) {
  res.writeHead(503, { "content-type": "text/html; charset=utf-8", "retry-after": "10", "cache-control": "no-store" });
  res.end(`<!doctype html><meta name=viewport content="width=device-width,initial-scale=1">
<meta http-equiv=refresh content=10><title>${name} is starting</title>
<body style="font:16px system-ui;display:grid;place-items:center;height:90vh;margin:0;background:#0b0b0c;color:#eee">
<div style="text-align:center"><h2>${name} is starting</h2><p>This page refreshes by itself. First start can take a few minutes.</p></div>`);
}

const server = http.createServer((req, res) => {
  const t = target(req);
  const up = http.request(
    { host: "127.0.0.1", port: t.port, method: req.method, path: req.url, headers: forwardedHeaders(req) },
    (r) => {
      res.writeHead(r.statusCode || 502, r.rawHeaders.length ? rawToObj(r.rawHeaders) : r.headers);
      r.pipe(res);
    },
  );
  up.on("error", () => { if (!res.headersSent) waitPage(res, t.name); else res.destroy(); });
  req.pipe(up);
});

// Keep repeated headers like set-cookie intact.
function rawToObj(raw) {
  const out = {};
  for (let i = 0; i < raw.length; i += 2) {
    const k = raw[i], v = raw[i + 1];
    if (out[k] === undefined) out[k] = v;
    else out[k] = [].concat(out[k], v);
  }
  return out;
}

server.on("upgrade", (req, socket, head) => {
  const t = target(req);
  const up = net.connect(t.port, "127.0.0.1", () => {
    const h = forwardedHeaders(req);
    let s = `${req.method} ${req.url} HTTP/1.1\r\n`;
    for (const [k, v] of Object.entries(h)) for (const one of [].concat(v)) s += `${k}: ${one}\r\n`;
    up.write(s + "\r\n");
    if (head && head.length) up.write(head);
    up.pipe(socket); socket.pipe(up);
  });
  const close = () => { socket.destroy(); up.destroy(); };
  up.on("error", close); socket.on("error", close);
});

server.keepAliveTimeout = 65000;
server.headersTimeout = 70000;
server.listen(PORT, "0.0.0.0", () => {
  console.log(ALL_PAPERCLIP
    ? `[router] :${PORT}  all names -> Paperclip :${PAPERCLIP_PORT} (Hermes off)`
    : `[router] :${PORT}  ${PC_DOMAIN || "paperclip*"} -> Paperclip :${PAPERCLIP_PORT}, other names -> Hermes :${HERMES_PORT}`);
});
