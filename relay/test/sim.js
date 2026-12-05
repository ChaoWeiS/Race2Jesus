// Pretends to be several phones, for testing without real devices.
//   node test/sim.js ROOM [players=3] [relay=ws://localhost:8080]
// Each fake phone joins, waits for "GO", then taps left/right at its own speed.
// One of them also tries to cheat (same foot twice, tapping too fast).
const WebSocket = require("ws");
const [room, count = "3", relay = "ws://localhost:8080"] = process.argv.slice(2);
if (!room) { console.error("usage: node test/sim.js ROOM [players] [relay]"); process.exit(1); }

const names = ["Anna", "Ben", "Chao", "Dina", "Eli", "Faith", "Gabe", "Hope"];
for (let i = 0; i < Number(count); i++) {
  const name = names[i % names.length];
  const ws = new WebSocket(relay);
  const rate = Number(process.env.BASE_RATE || 7) + i * 2; // taps per second
  let foot = "L", timer = null, sent = 0, last = null, phases = [];
  ws.on("open", () => setTimeout(() => ws.send(JSON.stringify({ type: "join", room, name })), i * Number(process.env.JOIN_GAP || 0)));
  ws.on("message", (raw) => {
    const m = JSON.parse(raw);
    if (m.type === "joined") console.log(`${name}: joined as ${m.pid}`);
    if (m.type === "error") { console.log(`${name}: error ${m.message}`); process.exit(2); }
    if (m.type !== "msg" || m.data.k !== "st") return;
    last = m.data;
    if (phases[phases.length - 1] !== last.ph + (last.ph === "countdown" ? last.n : "")) phases.push(last.ph + (last.ph === "countdown" ? last.n : ""));
    if (last.ph === "howto" && !last.practiced) ws.send(JSON.stringify({ type: "msg", data: { k: "practice" } }));
    if (last.ph === "racing" && !timer && !last.place) {
      if (i === 0) { // cheater: same foot twice + burst
        ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: "L" } }));
        ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: "L" } }));
        foot = "R"; sent += 1;
      }
      let tripped = false;
      timer = setInterval(() => {
        const atHurdle = last.mode === "hurdles" && (last.hurdles || []).includes(last.steps);
        if (atHurdle && (i !== 1 || tripped)) {          // phone 2 trips once on purpose
          if (process.env.PAIRED_STEPS) {                // like an older phone page: LEFT + RIGHT taps
            ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: "L" } }));
            ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: "R" } }));
          } else {
            ws.send(JSON.stringify({ type: "msg", data: { k: "jump" } }));
          }
          foot = "L"; return;
        }
        if (atHurdle) tripped = true;
        ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: foot } }));
        foot = foot === "L" ? "R" : "L"; sent++;
      }, 1000 / rate);
    }
    if (last.place && timer && process.env.LEAVE_AFTER_FINISH && i === Number(count) - 1) {
      clearInterval(timer); timer = null;
      console.log(`${name}: finished ${last.place}, then pressed LEAVE`);
      ws.send(JSON.stringify({ type: "leave" })); ws.close(); return;
    }
    if (last.place && timer) { clearInterval(timer); timer = null; console.log(`${name}: finished ${last.place} (host says ${last.steps} steps, sent ${sent}, trips ${last.trips})`); }
    if (last.ph === "finished") { console.log(`${name}: phases ${phases.join(" > ")}`); ws.close(); }
  });
}
