// Jesus Run – phone controller
// Talks to the relay over a WebSocket. The big screen (Godot) decides everything;
// this page just sends footsteps and shows what the big screen tells it.
(() => {
  "use strict";

  const $ = (id) => document.getElementById(id);
  const screens = ["join", "wait", "howto", "count", "race", "done", "msg"];
  const JUMP_WINDOW = 250;         // ms: both feet pressed within this = a jump
  const params = new URLSearchParams(location.search);

  // ------------------------------------------------------------- state --
  let ws = null;
  let wantConnection = false;      // false after leaving / being kicked
  let retryDelay = 500;
  let retryTimer = null;
  let session = null;              // { room, pid, token, name }
  let phase = "";                  // lobby | countdown | racing | finished
  let nextFoot = "L";
  let localSteps = 0;
  let track = 50;
  let lastCount = null;
  let mode = "sprint";
  let hurdles = [];
  let seq = 0;                     // every tap gets a number...
  let unacked = [];                // ...and these counted taps aren't confirmed by the big screen yet
  let wakeLock = null;

  // ------------------------------------------------------------ helpers --
  function show(name) {
    for (const s of screens) $("screen-" + s).classList.toggle("hidden", s !== name);
  }
  function banner(text) {
    $("banner").textContent = text || "";
    $("banner").classList.toggle("hidden", !text);
  }
  function ordinal(n) {
    const s = ["th", "st", "nd", "rd"], v = n % 100;
    return n + (s[(v - 20) % 10] || s[v] || s[0]);
  }
  function setPlayerColor(hex) {
    if (hex) document.documentElement.style.setProperty("--player", hex);
  }
  function saveSession() {
    try { localStorage.setItem("r2j-session", JSON.stringify(session)); } catch {}
  }
  function loadSession() {
    try { return JSON.parse(localStorage.getItem("r2j-session") || "null"); } catch { return null; }
  }
  function clearSession() {
    session = null;
    try { localStorage.removeItem("r2j-session"); } catch {}
  }
  function message(emoji, title, text, withButton) {
    $("msg-emoji").textContent = emoji;
    $("msg-title").textContent = title;
    $("msg-text").textContent = text || "";
    $("msg-btn").classList.toggle("hidden", !withButton);
    show("msg");
  }
  const DEFAULT_RELAY = "wss://race2jesus-relay.onrender.com";
  const BUILD = "dev";   // replaced with the git commit by the GitHub build
  function wsUrl() {
    const relay = params.get("relay");
    if (relay) return relay;
    if (location.hostname.endsWith("github.io")) return DEFAULT_RELAY;  // page on GitHub Pages
    return (location.protocol === "https:" ? "wss://" : "ws://") + location.host + "/ws";
  }

  // ------------------------------------------------------------- sound --
  let audio = null;
  function unlockAudio() {
    try {
      if (!audio) audio = new (window.AudioContext || window.webkitAudioContext)();
      if (audio.state === "suspended") audio.resume();
    } catch {}
  }
  function tone(freq, dur, type = "sine", vol = 0.5, slideTo = 0) {
    if (!audio) return;
    const t = audio.currentTime;
    const o = audio.createOscillator(), g = audio.createGain();
    o.type = type;
    o.frequency.setValueAtTime(freq, t);
    if (slideTo) o.frequency.exponentialRampToValueAtTime(slideTo, t + dur);
    g.gain.setValueAtTime(0.0001, t);
    g.gain.linearRampToValueAtTime(vol, t + 0.005);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g).connect(audio.destination);
    o.start(t); o.stop(t + dur + 0.02);
  }
  const stepSound = () => { const f = 170 + Math.random() * 120; tone(f, 0.07, "sine", 0.8, f * 0.45); };
  const buzz = () => tone(110, 0.15, "square", 0.25);
  const beep = (go) => go ? tone(880, 0.45, "triangle", 0.6) : tone(520, 0.18, "triangle", 0.5);
  const jumpSound = () => tone(300, 0.3, "sine", 0.7, 950);
  const tripSound = () => { tone(140, 0.25, "square", 0.35, 60); };
  const vibrate = (ms) => { try { navigator.vibrate && navigator.vibrate(ms); } catch {} };

  async function keepAwake() {
    try { if ("wakeLock" in navigator && !wakeLock) { wakeLock = await navigator.wakeLock.request("screen"); wakeLock.addEventListener("release", () => { wakeLock = null; }); } } catch {}
  }
  document.addEventListener("visibilitychange", () => { if (document.visibilityState === "visible" && session) keepAwake(); });

  // -------------------------------------------------------- connection --
  function connect() {
    clearTimeout(retryTimer);
    if (ws) { ws.onclose = null; ws.close(); }
    ws = new WebSocket(wsUrl());
    ws.onopen = () => {
      retryDelay = 500;
      seq = 0; unacked = [];
      banner("");
      ws.send(JSON.stringify({ type: "join", room: session.room, name: session.name, pid: session.pid, token: session.token }));
    };
    ws.onmessage = (e) => {
      let m; try { m = JSON.parse(e.data); } catch { return; }
      handle(m);
    };
    ws.onclose = () => {
      ws = null;
      if (!wantConnection) return;
      banner("Reconnecting…");
      retryTimer = setTimeout(connect, retryDelay);
      retryDelay = Math.min(retryDelay * 2, 4000);
    };
  }

  function sendToHost(data) {
    if (ws && ws.readyState === 1) ws.send(JSON.stringify({ type: "msg", data }));
  }
  /** A step or jump. counted = we expect it to move us forward (shown straight away). */
  function sendMove(data, counted) {
    data.n = ++seq;
    if (counted) unacked.push(seq);
    sendToHost(data);
  }

  function handle(m) {
    switch (m.type) {
      case "joined":
        session.pid = m.pid; session.token = m.token; session.name = m.name;
        saveSession();
        $("race-name").textContent = m.name;
        $("wait-badge").textContent = m.name;
        if (!phase) show("wait");
        if (!m.host_online) message("📺", "Hold on…", "The big screen is reconnecting.");
        break;
      case "error":
        wantConnection = false;
        if (ws) ws.close();
        if (m.code === "no_room") clearSession();
        resetJoinButton();
        $("join-error").textContent = m.message || "Could not join.";
        $("join-error").classList.remove("hidden");
        show("join");
        break;
      case "kicked":
        wantConnection = false;
        clearSession();
        message("👋", "Removed", m.message || "You were removed from the race.", true);
        break;
      case "host_gone":
        message("📺", "Hold on…", "The big screen lost its connection. Hang tight!");
        break;
      case "host_back":
        render(); // the host will also send a fresh state
        break;
      case "msg":
        if (m.data && m.data.k === "st") applyState(m.data);
        break;
    }
  }

  // -------------------------------------------------- state from host --
  let st = null;
  function applyState(s) {
    const prevPhase = phase;
    st = s;
    phase = s.ph;
    track = s.track || track;
    mode = s.mode || "sprint";
    const newHurdles = s.hurdles || [];
    if (newHurdles.join() !== hurdles.join()) { hurdles = newHurdles; drawHurdleTicks(); }

    setPlayerColor(s.color);
    if (s.name) { $("race-name").textContent = s.name; $("wait-badge").textContent = s.name; }

    if (prevPhase === "countdown" && phase === "racing") { beep(true); vibrate(200); }
    if (phase === "howto" && prevPhase !== "howto") {
      $("practice-msg").textContent = "Practice now: press BOTH!";
      $("practice-msg").classList.remove("good");
    }
    if (phase !== "racing" || prevPhase !== "racing") {
      unacked = [];
      localSteps = s.steps || 0;
      if (phase !== "racing") nextFoot = "L";
      else if (s.next) nextFoot = s.next;
    } else {
      // The big screen is the referee. Our count = its count + taps it hasn't seen yet,
      // so a tap it rejected (too fast, wrong foot, at a hurdle) never keeps counting here.
      if (typeof s.ack === "number") unacked = unacked.filter((n) => n > s.ack);
      localSteps = (s.steps || 0) + unacked.length;
      if (unacked.length === 0 && s.next) nextFoot = s.next;
    }
    render();
  }

  function render() {
    if (!st) return;
    switch (phase) {
      case "lobby":
        $("wait-note").textContent = (mode === "hurdles" ? "Mode: HURDLES. " : "") +
          ((st.rounds || 1) > 1 ? `Best of ${st.rounds}: lowest total time wins. ` : "") +
          (st.players > 1 ? `${st.players} runners ready. Waiting for the host to start…` : "Waiting for more runners…");
        show("wait");
        break;
      case "howto":
        show("howto");
        break;
      case "countdown": {
        const el = $("count-num");
        const n = st.n;
        if (n !== lastCount) {
          lastCount = n;
          el.textContent = n > 0 ? n : "GO!";
          el.classList.toggle("go", n <= 0);
          el.classList.remove("pop"); void el.offsetWidth; el.classList.add("pop");
          beep(n <= 0);
          vibrate(n > 0 ? 40 : 200);
        }
        show("count");
        break;
      }
      case "racing":
        lastCount = null;
        if (st.place) { renderDone(); break; }
        updateProgress();
        updatePedals();
        updateIdle();
        show("race");
        break;
      case "finished":
        lastCount = null;
        renderDone();
        break;
    }
  }

  function renderDone() {
    const place = st.place || 0;
    const rounds = st.rounds || 1;
    const series = rounds > 1;
    const over = phase === "finished";
    const final = !series || st.final;
    let badge, emoji, note, total = "";
    if (!series) {
      badge = place ? `${ordinal(place)} place!` : "Race over";
      emoji = place === 1 ? "🏆" : place ? "🤗" : "🏁";
      note = over ? "Race over! Look at the big screen." : "Waiting for the others…";
    } else {
      // Best of 3 / 5: this race's place, then the running total and overall position.
      const raceTxt = place ? `${ordinal(place)} in race ${st.round}` : `Race ${st.round}: ${st.dnf ? "didn't finish" : "over"}`;
      if (over && final) {
        badge = st.srank ? `${ordinal(st.srank)} overall!` : "Game over";
        emoji = st.srank === 1 ? "🏆" : "🤗";
        total = `Total time ${Number(st.total).toFixed(1)}s`;
        note = st.srank === 1 ? "You won the whole game!" : "Final results on the big screen.";
      } else {
        badge = raceTxt;
        emoji = place === 1 ? "🥇" : place ? "🤗" : "🏁";
        if (over) {
          total = `Total ${Number(st.total).toFixed(1)}s · ${ordinal(st.srank || 0)} overall`;
          note = st.next_in > 0 ? `Race ${st.round + 1} of ${rounds} starts in ${st.next_in}…` : "Next race starting…";
        } else {
          note = "Waiting for the others…";
        }
      }
    }
    $("done-place").textContent = badge;
    $("done-emoji").textContent = emoji;
    $("done-total").textContent = total;
    $("done-total").classList.toggle("hidden", !total);
    $("done-note").textContent = note;
    // LEAVE only once the whole game is over, and not tappable straight away, so a last
    // excited tap on the foot buttons can't land on it and throw you out of the results.
    const leave = $("leave-btn");
    if (!(over && final)) { leave.classList.add("hidden"); leave.disabled = true; }
    else if (leave.classList.contains("hidden")) {
      leave.classList.remove("hidden"); leave.disabled = true;
      setTimeout(() => { leave.disabled = false; }, 2000);
    }
    show("done");
  }

  let lastIdle = 0;
  function updateIdle() {
    const n = phase === "racing" && st && !st.place ? (st.idle || 0) : 0;
    $("idle-banner").classList.toggle("hidden", n <= 0);
    $("idle-n").textContent = n;
    if (n > 0 && n !== lastIdle) { vibrate([200, 80, 200]); buzz(); }
    lastIdle = n;
  }

  function atHurdle() {
    return phase === "racing" && mode === "hurdles" && hurdles.includes(localSteps);
  }

  function updateProgress() {
    $("steps").textContent = Math.min(localSteps, track);
    $("track").textContent = track;
    $("progress-fill").style.width = Math.min(100, (localSteps / track) * 100) + "%";
  }
  function drawHurdleTicks() {
    for (const t of document.querySelectorAll(".hurdle-tick")) t.remove();
    for (const h of hurdles) {
      const t = document.createElement("div");
      t.className = "hurdle-tick";
      t.style.left = ((h + 0.5) / track) * 100 + "%";
      $("progress").appendChild(t);
    }
  }
  function updatePedals() {
    const jump = atHurdle();
    $("pedal-L").classList.toggle("active", jump || nextFoot === "L");
    $("pedal-R").classList.toggle("active", jump || nextFoot === "R");
    $("pedal-L").classList.toggle("jump", jump);
    $("pedal-R").classList.toggle("jump", jump);
    $("pedal-L").querySelector(".lbl").textContent = jump ? "JUMP!" : "LEFT";
    $("pedal-R").querySelector(".lbl").textContent = jump ? "JUMP!" : "RIGHT";
    if (!jump) $("trip-banner").classList.add("hidden");
    $("jump-banner").classList.toggle("hidden", !jump || !$("trip-banner").classList.contains("hidden"));
  }
  let tripTimer = null;
  function showTrip() {   // one foot at a hurdle: stuck until BOTH are pressed
    tripSound(); vibrate([60, 40, 120]);
    for (const id of ["pedal-L", "pedal-R"]) {
      const el = $(id); el.classList.remove("shake"); void el.offsetWidth; el.classList.add("shake");
    }
    $("trip-banner").classList.remove("hidden");
    $("jump-banner").classList.add("hidden");
    clearTimeout(tripTimer);
    tripTimer = setTimeout(() => { $("trip-banner").classList.add("hidden"); updatePedals(); }, 900);
  }

  // ----------------------------------------------------------- pedals --
  // Each foot press goes through here. At a hurdle (or on the practice screen) we wait up
  // to JUMP_WINDOW ms for the other foot: both = JUMP, only one = a normal tap (trips you).
  const held = { L: false, R: false };
  const downAt = { L: 0, R: 0 };
  let pending = null;

  function pedalDown(foot, el, practice) {
    unlockAudio();
    held[foot] = true;
    el.classList.add("pressed");
    const other = foot === "L" ? "R" : "L";
    const now = performance.now();
    const jumpMode = practice || atHurdle();
    if (!jumpMode) { downAt.L = downAt.R = 0; tap(foot, el); return; }
    if (held[other] || now - downAt[other] < JUMP_WINDOW) {
      clearTimeout(pending); pending = null;
      downAt.L = downAt.R = 0;
      practice ? practiceGood() : jump();
      return;
    }
    downAt[foot] = now;
    clearTimeout(pending);
    pending = setTimeout(() => {
      pending = null;
      if (practice) {
        $("practice-msg").textContent = "Both at the SAME time!";
        buzz(); vibrate(80);
      } else if (atHurdle()) {
        tap(foot, el);   // only one foot: the big screen will make you trip
      }
    }, JUMP_WINDOW);
  }
  function pedalUp(foot, el) {
    held[foot] = false;
    el.classList.remove("pressed");
  }

  function tap(foot, el) {
    if (phase !== "racing" || (st && st.place)) return;
    if (atHurdle()) {   // one foot at a hurdle: no step, you're stuck (the big screen shows a stumble)
      sendMove({ k: "step", f: foot }, false);
      showTrip();
      return;
    }
    if (foot !== nextFoot) {
      el.classList.remove("shake"); void el.offsetWidth; el.classList.add("shake");
      buzz(); vibrate(80);
      return;
    }
    sendMove({ k: "step", f: foot }, true);
    nextFoot = foot === "L" ? "R" : "L";
    localSteps++;
    stepSound();
    vibrate(12);
    updatePedals();
    updateProgress();
  }

  function jump() {
    if (phase !== "racing" || (st && st.place)) return;
    sendMove({ k: "jump" }, true);
    localSteps++;
    nextFoot = "L";
    jumpSound(); vibrate(40);
    updatePedals();
    updateProgress();
  }

  function practiceGood() {
    const m = $("practice-msg");
    m.textContent = "Nice jump! You're ready!";
    m.classList.remove("good"); void m.offsetWidth; m.classList.add("good");
    jumpSound(); vibrate(40);
    if (!(st && st.practiced)) sendToHost({ k: "practice" });
  }

  for (const [id, practice] of [["pedal-L", false], ["pedal-R", false], ["prac-L", true], ["prac-R", true]]) {
    const el = $(id);
    const foot = el.dataset.foot;
    el.addEventListener("pointerdown", (e) => { e.preventDefault(); pedalDown(foot, el, practice); });
    for (const ev of ["pointerup", "pointercancel", "pointerleave"]) el.addEventListener(ev, () => pedalUp(foot, el));
    el.addEventListener("animationend", () => el.classList.remove("shake"));
    el.addEventListener("contextmenu", (e) => e.preventDefault());
  }
  // Keyboard too, for testing on a laptop (press both arrows together to jump)
  document.addEventListener("keydown", (e) => {
    if (e.repeat) return;
    const practice = phase === "howto";
    const pre = practice ? "prac-" : "pedal-";
    if (e.key === "ArrowLeft" || e.key === "a" || e.key === "A") pedalDown("L", $(pre + "L"), practice);
    if (e.key === "ArrowRight" || e.key === "d" || e.key === "D") pedalDown("R", $(pre + "R"), practice);
  });
  document.addEventListener("keyup", (e) => {
    const pre = phase === "howto" ? "prac-" : "pedal-";
    if (e.key === "ArrowLeft" || e.key === "a" || e.key === "A") pedalUp("L", $(pre + "L"));
    if (e.key === "ArrowRight" || e.key === "d" || e.key === "D") pedalUp("R", $(pre + "R"));
  });

  // ------------------------------------------------------------- join --
  function resetJoinButton() {
    $("join-btn").disabled = false;
    $("join-btn").textContent = "JOIN RACE";
  }

  $("room").addEventListener("input", (e) => { e.target.value = e.target.value.toUpperCase().replace(/[^A-Z]/g, ""); });

  $("join-form").addEventListener("submit", (e) => {
    e.preventDefault();
    unlockAudio();
    keepAwake();
    const room = $("room").value.trim().toUpperCase();
    const name = $("name").value.trim();
    if (room.length !== 4) return showJoinError("The game code has 4 letters.");
    if (!name) return showJoinError("Please type your name.");
    try { localStorage.setItem("r2j-name", name); } catch {}
    const old = loadSession();
    session = old && old.room === room ? { ...old, name } : { room, name, pid: null, token: null };
    $("join-error").classList.add("hidden");
    $("join-btn").disabled = true;
    $("join-btn").textContent = "JOINING…";
    phase = ""; st = null;
    wantConnection = true;
    connect();
  });
  function showJoinError(t) {
    $("join-error").textContent = t;
    $("join-error").classList.remove("hidden");
  }

  $("leave-btn").addEventListener("click", () => {
    if (ws && ws.readyState === 1) ws.send(JSON.stringify({ type: "leave" }));
    wantConnection = false;
    clearSession();
    phase = ""; st = null;
    if (ws) ws.close();
    resetJoinButton();
    show("join");
  });
  $("msg-btn").addEventListener("click", () => { resetJoinButton(); show("join"); });

  // ------------------------------------------------------------ start --
  $("version").textContent = "version " + BUILD;
  const roomParam = (params.get("room") || "").toUpperCase().replace(/[^A-Z]/g, "").slice(0, 4);
  $("room").value = roomParam;
  try { $("name").value = localStorage.getItem("r2j-name") || ""; } catch {}

  // Came back to the same game (refresh, phone locked)? Jump straight back in.
  const saved = loadSession();
  if (saved && saved.pid && (!roomParam || saved.room === roomParam)) {
    session = saved;
    $("room").value = saved.room;
    wantConnection = true;
    banner("Reconnecting…");
    show("wait");
    connect();
  } else {
    show("join");
    (roomParam ? $("name") : $("room")).focus();
  }
})();
