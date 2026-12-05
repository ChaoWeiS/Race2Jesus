// Jesus Run – phone controller
// Talks to the relay over a WebSocket. The big screen (Godot) decides everything;
// this page just sends footsteps and shows what the big screen tells it.
(() => {
  "use strict";

  const $ = (id) => document.getElementById(id);
  const screens = ["join", "wait", "count", "race", "done", "msg"];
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
  function wsUrl() {
    const relay = params.get("relay");
    if (relay) return relay;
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
    setPlayerColor(s.color);
    if (s.name) { $("race-name").textContent = s.name; $("wait-badge").textContent = s.name; }

    if (prevPhase === "countdown" && phase === "racing") { beep(true); vibrate(200); }
    if (phase !== "racing") {
      localSteps = s.steps || 0;
      if (phase === "lobby" || phase === "countdown") nextFoot = "L";
    } else {
      // Host is the referee; we only run ahead of it, never behind.
      if (prevPhase !== "racing") localSteps = s.steps || 0;
      else localSteps = Math.max(localSteps, s.steps || 0);
      if (s.next) nextFoot = s.next;
    }
    render();
  }

  function render() {
    if (!st) return;
    switch (phase) {
      case "lobby":
        $("wait-note").textContent = st.players > 1 ? `${st.players} runners ready. Waiting for the host to start…` : "Waiting for more runners…";
        show("wait");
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
    $("done-place").textContent = place ? `${ordinal(place)} place!` : "Race over";
    $("done-emoji").textContent = place === 1 ? "🏆" : place ? "🤗" : "🏁";
    $("done-note").textContent = phase === "finished" ? "Race over! Look at the big screen." : "Waiting for the others…";
    show("done");
  }

  function updateProgress() {
    $("steps").textContent = Math.min(localSteps, track);
    $("track").textContent = track;
    $("progress-fill").style.width = Math.min(100, (localSteps / track) * 100) + "%";
  }
  function updatePedals() {
    $("pedal-L").classList.toggle("active", nextFoot === "L");
    $("pedal-R").classList.toggle("active", nextFoot === "R");
  }

  // ----------------------------------------------------------- pedals --
  function press(foot, el) {
    unlockAudio();
    if (phase !== "racing" || (st && st.place)) return;
    if (foot !== nextFoot) {
      el.classList.remove("shake"); void el.offsetWidth; el.classList.add("shake");
      buzz(); vibrate(80);
      return;
    }
    sendToHost({ k: "step", f: foot });
    nextFoot = foot === "L" ? "R" : "L";
    localSteps++;
    stepSound();
    vibrate(12);
    el.classList.add("pressed");
    updatePedals();
    updateProgress();
  }
  for (const id of ["pedal-L", "pedal-R"]) {
    const el = $(id);
    el.addEventListener("pointerdown", (e) => { e.preventDefault(); press(el.dataset.foot, el); });
    const up = () => el.classList.remove("pressed");
    el.addEventListener("pointerup", up);
    el.addEventListener("pointercancel", up);
    el.addEventListener("pointerleave", up);
    el.addEventListener("animationend", () => el.classList.remove("shake"));
    el.addEventListener("contextmenu", (e) => e.preventDefault());
  }
  // Keyboard too, for testing on a laptop
  document.addEventListener("keydown", (e) => {
    if (e.repeat) return;
    if (e.key === "ArrowLeft" || e.key === "a" || e.key === "A") press("L", $("pedal-L"));
    if (e.key === "ArrowRight" || e.key === "d" || e.key === "D") press("R", $("pedal-R"));
  });
  document.addEventListener("keyup", () => { $("pedal-L").classList.remove("pressed"); $("pedal-R").classList.remove("pressed"); });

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
