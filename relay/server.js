// Race2Jesus relay server
// ----------------------------------------------------------------------------
// The big screen (Godot) is the "host" and owns all the game rules.
// Phones are "controllers". This server only:
//   * hands out 4-letter room codes,
//   * passes messages between phones and the host instantly (WebSocket),
//   * serves the phone controller page and a QR code for joining.
//
// Run locally:   cd relay && npm install && npm start     (port 8080)
// Env vars:      PORT        port to listen on (default 8080)
//                PUBLIC_URL  base URL phones should open, e.g. https://race2jesus.onrender.com
//                            (optional: worked out automatically otherwise)
//                HOST_DIR    folder with the Godot web export, served at /host
//                            (default ../build/web, made by tools/build_web.sh)
// ----------------------------------------------------------------------------
"use strict";

const http = require("http");
const fs = require("fs");
const os = require("os");
const path = require("path");
const crypto = require("crypto");
const { WebSocketServer } = require("ws");
const QRCode = require("qrcode");

const PORT = Number(process.env.PORT) || 8080;
const PUBLIC_URL = (process.env.PUBLIC_URL || "").replace(/\/+$/, "");
const MAX_PLAYERS = 24;
const ROOM_IDLE_MS = 30 * 60 * 1000; // drop a room 30 min after its host vanished
const SLOT_KEEP_MS = 10 * 60 * 1000; // keep a disconnected phone's seat for 10 min
const CODE_LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // no I or O (look like 1 / 0)

/** @type {Map<string, Room>} */
const rooms = new Map();

/**
 * @typedef {{ pid: string, token: string, name: string, ws: import("ws").WebSocket|null, lastSeen: number }} Slot
 * @typedef {{ code: string, secret: string, host: import("ws").WebSocket|null, hostGoneAt: number,
 *             slots: Map<string, Slot>, baseUrl: string, nextPid: number, restored?: boolean }} Room
 */

// ---------------------------------------------------------------- helpers --
function randomCode() {
  for (let attempt = 0; attempt < 1000; attempt++) {
    let code = "";
    for (let i = 0; i < 4; i++) code += CODE_LETTERS[crypto.randomInt(CODE_LETTERS.length)];
    if (!rooms.has(code)) return code;
  }
  throw new Error("No free room codes");
}

function send(ws, obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}

function lanIp() {
  for (const list of Object.values(os.networkInterfaces())) {
    for (const a of list || []) {
      if (a.family === "IPv4" && !a.internal) return a.address;
    }
  }
  return "localhost";
}

/** Work out the URL phones should open, from how the host reached us. */
function baseUrlFor(req) {
  if (PUBLIC_URL) return PUBLIC_URL;
  const proto = (req.headers["x-forwarded-proto"] || "http").split(",")[0].trim();
  let host = req.headers["x-forwarded-host"] || req.headers.host || `localhost:${PORT}`;
  // The big screen often connects via localhost; phones need the computer's Wi-Fi address.
  host = host.replace(/^(localhost|127\.0\.0\.1|\[::1\])/, lanIp());
  return `${proto}://${host}`;
}

function joinUrl(room) {
  return `${room.baseUrl}/?room=${room.code}`;
}

function cleanName(name) {
  return String(name || "")
    .replace(/[\u0000-\u001f<>]/g, "")
    .trim()
    .slice(0, 15) || "Runner";
}

// ------------------------------------------------------------ HTTP server --
const PUBLIC_DIR = path.join(__dirname, "public");
const HOST_DIR = path.resolve(process.env.HOST_DIR || path.join(__dirname, "..", "build", "web"));
const MIME = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css",
  ".png": "image/png", ".svg": "image/svg+xml", ".ico": "image/x-icon", ".webmanifest": "application/manifest+json",
  ".wasm": "application/wasm", ".pck": "application/octet-stream", ".ttf": "font/ttf" };

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, "http://x");
  res.setHeader("Access-Control-Allow-Origin", "*");

  if (url.pathname === "/health") {
    res.writeHead(200, { "Content-Type": "application/json" });
    return res.end(JSON.stringify({ ok: true, rooms: rooms.size }));
  }

  // QR code that points phones at the controller page for a room
  const qr = url.pathname.match(/^\/qr\/([A-Z]{4})\.png$/);
  if (qr) {
    const room = rooms.get(qr[1]);
    if (!room) { res.writeHead(404); return res.end("No such room"); }
    try {
      const png = await QRCode.toBuffer(joinUrl(room), { width: 480, margin: 1, errorCorrectionLevel: "M" });
      res.writeHead(200, { "Content-Type": "image/png", "Cache-Control": "no-store" });
      return res.end(png);
    } catch (e) {
      res.writeHead(500); return res.end("QR failed");
    }
  }

  // Static files: /host/... = the big screen (Godot web export), everything else = phone controller
  let dir = PUBLIC_DIR;
  let file = url.pathname;
  if (file === "/host") { res.writeHead(302, { Location: "/host/" + url.search }); return res.end(); }
  if (file.startsWith("/host/")) { dir = HOST_DIR; file = file.slice(5); }
  if (file === "/") file = "/index.html";
  file = path.normalize(file).replace(/^(\.\.[/\\])+/, "");
  const full = path.join(dir, file);
  if (!full.startsWith(dir)) { res.writeHead(403); return res.end(); }
  fs.readFile(full, (err, data) => {
    if (err) { res.writeHead(404); return res.end("Not found"); }
    res.writeHead(200, { "Content-Type": MIME[path.extname(full)] || "application/octet-stream", "Cache-Control": "no-cache" });
    res.end(data);
  });
});

// ------------------------------------------------------- WebSocket server --
const wss = new WebSocketServer({ server, perMessageDeflate: false, maxPayload: 16 * 1024 });

wss.on("connection", (ws, req) => {
  ws.isAlive = true;
  ws.on("pong", () => { ws.isAlive = true; });
  if (ws._socket && ws._socket.setNoDelay) ws._socket.setNoDelay(true); // no Nagle delay on steps

  /** @type {{kind: "host"|"phone"|null, room: Room|null, slot: Slot|null}} */
  const me = { kind: null, room: null, slot: null };

  ws.on("message", (raw) => {
    let msg;
    try { msg = JSON.parse(raw.toString()); } catch { return; }
    if (!msg || typeof msg.type !== "string") return;

    // ----- first message decides who you are -----
    if (!me.kind) {
      if (msg.type === "host_hello") return onHostHello(ws, req, me, msg);
      if (msg.type === "join") return onJoin(ws, me, msg);
      return send(ws, { type: "error", message: "Say hello first" });
    }

    if (me.kind === "host") return onHostMessage(me.room, msg);
    if (me.kind === "phone") return onPhoneMessage(me, msg);
  });

  ws.on("close", () => {
    const room = me.room;
    if (!room) return;
    if (me.kind === "host" && room.host === ws) {
      room.host = null;
      room.hostGoneAt = Date.now();
      for (const s of room.slots.values()) send(s.ws, { type: "host_gone" });
    } else if (me.kind === "phone" && me.slot && me.slot.ws === ws) {
      me.slot.ws = null;
      me.slot.lastSeen = Date.now();
      send(room.host, { type: "leave", pid: me.slot.pid });
    }
  });
});

function onHostHello(ws, req, me, msg) {
  let room = msg.room ? rooms.get(String(msg.room).toUpperCase()) : null;
  if (room && room.secret !== msg.secret) room = null; // can't steal someone else's room

  if (room) {
    // The big screen reconnected (Wi-Fi blip, tab reload): give it its room back.
    if (room.host && room.host !== ws) room.host.close(4000, "Replaced by a newer host connection");
    room.host = ws;
    room.hostGoneAt = 0;
    for (const s of room.slots.values()) send(s.ws, { type: "host_back" });
  } else {
    // The relay restarted (and forgot its rooms) but the big screen still has its code:
    // recreate the room under the same code so phones can find it again.
    const wanted = String(msg.room || "").toUpperCase();
    const restore = /^[A-Z]{4}$/.test(wanted) && !rooms.has(wanted) && typeof msg.secret === "string" && msg.secret.length >= 16;
    room = { code: restore ? wanted : randomCode(), secret: restore ? msg.secret : crypto.randomBytes(12).toString("hex"),
      host: ws, hostGoneAt: 0, slots: new Map(), baseUrl: baseUrlFor(req), nextPid: 1, restored: restore };
    rooms.set(room.code, room);
  }
  me.kind = "host";
  me.room = room;
  send(ws, {
    type: "room",
    room: room.code,
    secret: room.secret,
    join_url: joinUrl(room),
    qr_path: `/qr/${room.code}.png`,
    players: [...room.slots.values()].map((s) => ({ pid: s.pid, name: s.name, connected: !!s.ws })),
  });
}

function onJoin(ws, me, msg) {
  const room = rooms.get(String(msg.room || "").toUpperCase().trim());
  if (!room) return send(ws, { type: "error", code: "no_room", message: "No game with that code. Check the big screen." });

  // Rejoining after a refresh / lost signal: same seat, same runner.
  let slot = msg.pid ? room.slots.get(String(msg.pid)) : null;
  let rejoin = false;
  if (!slot && room.restored && /^p\d+$/.test(String(msg.pid)) && typeof msg.token === "string") {
    // Phone from before the relay restarted: give it back its old seat.
    const n = Number(String(msg.pid).slice(1));
    slot = { pid: String(msg.pid), token: msg.token, name: cleanName(msg.name), ws: null, lastSeen: Date.now() };
    room.slots.set(slot.pid, slot);
    room.nextPid = Math.max(room.nextPid, n + 1);
  }
  if (slot && slot.token === msg.token) {
    if (slot.ws && slot.ws !== ws) slot.ws.close(4001, "Opened in another tab");
    rejoin = true;
  } else {
    const live = [...room.slots.values()].length;
    if (live >= MAX_PLAYERS) return send(ws, { type: "error", code: "full", message: "This race is full." });
    const pid = "p" + room.nextPid++;
    slot = { pid, token: crypto.randomBytes(8).toString("hex"), name: cleanName(msg.name), ws: null, lastSeen: Date.now() };
    room.slots.set(pid, slot);
  }
  slot.ws = ws;
  slot.lastSeen = Date.now();
  me.kind = "phone";
  me.room = room;
  me.slot = slot;

  send(ws, { type: "joined", room: room.code, pid: slot.pid, token: slot.token, name: slot.name, host_online: !!room.host });
  send(room.host, { type: "join", pid: slot.pid, name: slot.name, rejoin });
}

function onHostMessage(room, msg) {
  switch (msg.type) {
    case "to": { // one phone
      const slot = room.slots.get(String(msg.pid));
      if (slot) send(slot.ws, { type: "msg", data: msg.data });
      break;
    }
    case "all": // every phone
      for (const s of room.slots.values()) send(s.ws, { type: "msg", data: msg.data });
      break;
    case "kick": { // host removed a player
      const slot = room.slots.get(String(msg.pid));
      if (slot) {
        const phone = slot.ws;
        slot.ws = null; // so its close event doesn't report a "leave"
        room.slots.delete(slot.pid);
        send(phone, { type: "kicked", message: msg.message || "You were removed from the race." });
        if (phone) phone.close(4002, "kicked");
      }
      break;
    }
    case "ping":
      send(room.host, { type: "pong", t: msg.t });
      break;
  }
}

function onPhoneMessage(me, msg) {
  const room = me.room;
  if (msg.type === "msg") {
    send(room.host, { type: "msg", pid: me.slot.pid, data: msg.data });
  } else if (msg.type === "leave") { // pressed "Leave game"
    room.slots.delete(me.slot.pid);
    send(room.host, { type: "quit", pid: me.slot.pid });
    me.slot.ws = null;
    me.room = null;
  } else if (msg.type === "ping") {
    send(me.slot.ws, { type: "pong", t: msg.t });
  }
}

// ------------------------------------------------- keep-alive & cleanup ----
setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.isAlive) { ws.terminate(); continue; }
    ws.isAlive = false;
    ws.ping();
  }
  const now = Date.now();
  for (const [code, room] of rooms) {
    if (!room.host && room.hostGoneAt && now - room.hostGoneAt > ROOM_IDLE_MS) {
      for (const s of room.slots.values()) if (s.ws) s.ws.close(4003, "Game closed");
      rooms.delete(code);
      continue;
    }
    for (const [pid, s] of room.slots) {
      if (!s.ws && now - s.lastSeen > SLOT_KEEP_MS) {
        room.slots.delete(pid);
        send(room.host, { type: "quit", pid });
      }
    }
  }
}, 15000);

server.listen(PORT, () => {
  console.log(`Race2Jesus relay on port ${PORT}`);
  console.log(`  Phones on this Wi-Fi: http://${lanIp()}:${PORT}/`);
  console.log(`  Big screen relay URL: ws://localhost:${PORT}`);
  if (fs.existsSync(path.join(HOST_DIR, "index.html"))) console.log(`  Big screen in a browser: http://localhost:${PORT}/host`);
});
