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
  let pausedUntil = 0, pauseDone = false, stopped = false, pickedTeam = false;   // IDLE_TEST: phone 2 pauses in race 1 until warned
  const idleTest = !!process.env.IDLE_TEST;
  ws.on("open", () => setTimeout(() => ws.send(JSON.stringify({ type: "join", room, name })), i * Number(process.env.JOIN_GAP || 0)));
  ws.on("message", (raw) => {
    const m = JSON.parse(raw);
    if (m.type === "joined") console.log(`${name}: joined as ${m.pid}`);
    if (m.type === "error") { console.log(`${name}: error ${m.message}`); process.exit(2); }
    if (m.type === "kicked") { console.log(`${name}: KICKED - ${m.message}`); clearInterval(timer); timer = null; return; }
    if (m.type !== "msg" || m.data.k !== "st") return;
    last = m.data;
    if (phases[phases.length - 1] !== last.ph + (last.ph === "countdown" ? last.n : "")) phases.push(last.ph + (last.ph === "countdown" ? last.n : ""));
    if (last.ph === "howto" && !last.practiced) ws.send(JSON.stringify({ type: "msg", data: { k: "practice" } }));
    // Tug of war: phone 1 is RED, the others BLUE (so BLUE pulls harder on average)
    if (last.mode === "tug" && last.ph === "lobby" && !last.team && !pickedTeam) {
      pickedTeam = true;
      ws.send(JSON.stringify({ type: "msg", data: { k: "team", t: i === 0 ? "red" : "blue" } }));
    }
    if (idleTest && last.ph === "racing" && last.idle > 0 && !pauseDone && pausedUntil > Date.now()) {
      console.log(`${name}: big screen says MOVE! (${last.idle}s left) - tapping again`);
      pausedUntil = Date.now() + 1200; pauseDone = true;     // resume a moment later
    }
    if (m.data.k === "rope") return;
    if (last.ph === "racing" && !timer && !last.place) {
      if (i === 0) { // cheater: same foot twice + burst
        ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: "L" } }));
        ws.send(JSON.stringify({ type: "msg", data: { k: "step", f: "L" } }));
        foot = "R"; sent += 1;
      }
      let tripped = false;
      timer = setInterval(() => {
        if (last.mode === "tug") { ws.send(JSON.stringify({ type: "msg", data: { k: "pull" } })); return; }
        if (idleTest && i === 1 && last.round === 1 && last.steps === 10 && !pauseDone && pausedUntil === 0) {
          pausedUntil = Date.now() + 60000; console.log(`${name}: pausing in race 1 at step 10`);
        }
        if (idleTest && i === 0 && last.round === 2 && last.steps >= 5) {
          if (!stopped) console.log(`${name}: stopped for good in race 2 at step ${last.steps}`);
          stopped = true; return;
        }
        if (Date.now() < pausedUntil) return;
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
    if (last.ph === "finished" && timer) { clearInterval(timer); timer = null; }
    if (last.ph === "finished" && last.final) { console.log(`${name}: phases ${phases.join(" > ")} | total ${last.total}s, overall #${last.srank}`); ws.close(); }
  });
}
