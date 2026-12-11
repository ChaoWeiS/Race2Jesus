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
  function splashSound() {   // paddle in the water: a short burst of filtered noise
    if (!audio) return;
    const len = Math.floor(audio.sampleRate * 0.2), b = audio.createBuffer(1, len, audio.sampleRate), d = b.getChannelData(0);
    for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 3);
    const src = audio.createBufferSource(), f = audio.createBiquadFilter(), g = audio.createGain();
    src.buffer = b; f.type = "bandpass"; f.frequency.value = 900 + Math.random() * 600; g.gain.value = 0.9;
    src.connect(f).connect(g).connect(audio.destination); src.start();
  }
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
        else if (m.data && m.data.k === "rope") tugRope(m.data);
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

    setPlayerColor(s.mode === "tug" && s.team ? (s.team === "red" ? "#ff5a5f" : "#4d96ff") : s.color);
    if (s.name) { $("race-name").textContent = s.name; $("wait-badge").textContent = s.name; }

    if (prevPhase === "countdown" && phase === "racing") { beep(true); vibrate(200); tugPulls = 0; $("tug-count").textContent = "0 pulls"; $("tug-ribbon").style.left = "50%"; }
    if (phase === "howto" && prevPhase !== "howto") pracPulls = 0;
    if (phase === "howto" && prevPhase !== "howto") {
      practiceStrokes = 0;
      $("practice-msg").textContent = mode === "kayak" ? "Practice: tilt LEFT and RIGHT!" : mode === "tug" ? "Practice: tap PULL 10 times!" : "Practice now: press BOTH!";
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
        $("wait-note").textContent = (mode === "hurdles" ? "Mode: HURDLES. " : mode === "kayak" ? "Mode: KAYAK. " : mode === "tug" ? "TUG OF WAR WITH JESUS. " : "") +
          ((st.rounds || 1) > 1 ? `Best of ${st.rounds}: lowest total time wins. ` : "") +
          (st.players > 1 ? `${st.players} ${mode === "tug" ? "players" : "runners"} ready. Waiting for the host to start…` : `Waiting for more ${mode === "tug" ? "players" : "runners"}…`);
        if (mode === "kayak" && tiltState === "off") enableTilt(false);
        $("wait-emoji").textContent = mode === "kayak" ? "🛶" : mode === "tug" ? "💪" : "👟";
        renderTeamPick();
        $("wait-tilt").classList.toggle("hidden", !(mode === "kayak" && tiltState === "need-permission"));
        show("wait");
        break;
      case "howto":
        setupHowto();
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
        updateRaceControls();
        show("race");
        break;
      case "finished":
        lastCount = null;
        renderDone();
        break;
    }
  }

  function renderDone() {
    if (mode === "tug") return renderTugDone();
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
    const paddle = mode === "kayak";
    $("pedal-L").querySelector(".lbl").textContent = jump ? "JUMP!" : paddle ? "PADDLE LEFT" : "LEFT";
    $("pedal-R").querySelector(".lbl").textContent = jump ? "JUMP!" : paddle ? "PADDLE RIGHT" : "RIGHT";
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

  // ------------------------------------------------------ kayak: tilt --
  // Hold the phone upright and rock it left / right: each time it tips past TILT_DEG to the
  // other side, that's a paddle stroke (sent to the big screen like a footstep).
  const TILT_DEG = 18;
  let tiltState = "off";      // off | need-permission | waiting | on | none (no sensor) | denied
  let tiltVal = 0, tiltSide = "", practiceStrokes = 0, tiltListening = false;
  let tiltMin = 999, tiltMax = -999, tiltOnAt = 0;   // to spot a sensor that never moves
  const HURDLE_RULES = $("howto-rules").innerHTML;
  const KAYAK_RULES = "<li>Hold your phone <b>upright</b>, like a paddle handle.</li>" +
    "<li><b>Tilt LEFT</b>, then <b>RIGHT</b>, then LEFT… every tilt is a <b>paddle stroke</b>!</li>" +
    "<li>Tilt faster to paddle faster!</li>";
  const TILT_HTML = '<button class="btn btn-gold tilt-enable hidden">TAP TO TURN ON TILT</button>' +
    '<div class="tilt-view"><div class="tilt-arrow tl">&#9664; TILT LEFT</div>' +
    '<div class="tilt-phone"><div>&#128758;</div></div><div class="tilt-arrow tr">TILT RIGHT &#9654;</div></div>' +
    '<div class="tilt-meter"><div class="tilt-zone l"></div><div class="tilt-zone r"></div><div class="tilt-needle"></div></div>' +
    '<p class="tilt-msg"></p>';
  for (const id of ["tilt-race", "tilt-howto"]) {
    $(id).innerHTML = TILT_HTML;
    $(id).querySelector(".tilt-enable").addEventListener("click", () => {
      unlockAudio();
      if (tiltState !== "on") { tiltState = "off"; tiltMin = 999; tiltMax = -999; }
      enableTilt(true);
    });
  }
  $("wait-tilt").addEventListener("click", () => { unlockAudio(); enableTilt(true); });

  const needsPermission = () => typeof DeviceOrientationEvent !== "undefined" && typeof DeviceOrientationEvent.requestPermission === "function";
  const isLandscape = () => window.innerWidth > window.innerHeight * 1.1;
  // Kayak is tilt-only (buttons would be cheating), so there is no button fallback any more.
  const tiltFallback = () => false;

  async function enableTilt(fromTap) {
    if (tiltState === "on") return;
    if (typeof DeviceOrientationEvent === "undefined") { tiltState = "none"; return refreshTiltUi(); }
    // iPhone / iPad Safari only sends tilt readings after asking, and asking needs a tap.
    if (fromTap && needsPermission()) {
      try {
        const r = await DeviceOrientationEvent.requestPermission();
        if (r !== "granted") { tiltState = "denied"; return refreshTiltUi(); }
      } catch { /* not allowed here: keep listening anyway */ }
    }
    // Android and most others: readings just start arriving once we listen.
    if (!tiltListening) { window.addEventListener("deviceorientation", onOrient); tiltListening = true; }
    if (tiltState === "waiting") return;
    tiltState = "waiting";
    refreshTiltUi();
    setTimeout(() => {
      if (tiltState !== "waiting") return;
      // Nothing yet: on iPhone that means "tap to allow"; otherwise there's no sensor → tap buttons.
      tiltState = needsPermission() && !fromTap ? "need-permission" : "none";   // (still listening)
      refreshTiltUi();
    }, 1500);
  }

  function onOrient(e) {
    if (e.gamma == null) return;
    tiltMin = Math.min(tiltMin, e.gamma); tiltMax = Math.max(tiltMax, e.gamma);
    if (tiltState === "frozen" && tiltMax - tiltMin < 3) return;   // still not really moving
    if (tiltState !== "on") { tiltState = "on"; tiltOnAt = Date.now(); tiltMin = tiltMax = e.gamma; refreshTiltUi(); }
    tiltVal = tiltVal * 0.4 + e.gamma * 0.6;
    if (mode === "kayak" && !isLandscape()) {
      const side = tiltVal <= -TILT_DEG ? "L" : tiltVal >= TILT_DEG ? "R" : "";
      if (side && side !== tiltSide) { tiltSide = side; paddleStroke(side); }
    }
    renderTilt();
  }

  function paddleStroke(side) {
    if (phase === "howto") {
      if (st && st.practiced) return;
      practiceStrokes++;
      splashSound(); vibrate(15);
      if (practiceStrokes >= 4) practiceGood();
      else $("practice-msg").textContent = `Nice! ${4 - practiceStrokes} more…`;
      return;
    }
    if (phase !== "racing" || (st && st.place)) return;
    sendMove({ k: "step", f: side }, true);
    nextFoot = side === "L" ? "R" : "L";
    localSteps++;
    splashSound(); vibrate(15);
    updateProgress();
  }

  // A sensor that reports EXACTLY the same angle for 6 s is fake (some laptops / tablets give a
  // fixed 0): switch to the tap buttons. A real phone always wobbles a little, even lying flat,
  // so a phone resting on the table during the instructions keeps tilt on.
  setInterval(() => {
    if (mode !== "kayak" || tiltState !== "on" || (phase !== "racing" && phase !== "howto")) return;
    if (Date.now() - tiltOnAt > 6000 && tiltMax - tiltMin < 0.01) { tiltState = "frozen"; refreshTiltUi(); }
  }, 1000);

  /** Feet for running, paddles for the kayak race (when it falls back to buttons). */
  function setPedalIcons() {
    const icon = mode === "kayak" ? "#paddle-shape" : "#foot-shape";
    for (const use of document.querySelectorAll(".pedal use")) {
      if (use.getAttribute("href") !== icon) use.setAttribute("href", icon);
    }
  }

  window.r2jDebug = () => ({ tiltState, tiltVal, tiltMin, tiltMax, mode, phase });

  function renderTilt() {
    const next = tiltSide === "L" ? "R" : tiltSide === "R" ? "L" : "";
    const deg = Math.max(-45, Math.min(45, tiltVal));
    let msg = "";
    let button = "";
    if (tiltState === "need-permission") { msg = "Tap the button so your phone can feel the tilt."; button = "TAP TO TURN ON TILT"; }
    else if (tiltState === "waiting" || tiltState === "off") msg = "Tilt your phone…";
    else if (tiltState === "denied") { msg = "Tilt was blocked. Tap TRY AGAIN and choose Allow (or reload this page)."; button = "TRY AGAIN"; }
    else if (tiltState === "none" || tiltState === "frozen") {
      msg = "Your phone isn't sending tilt. Hold it upright and rock it left and right. Still nothing? Check Settings → motion sensors for your browser, or join on another phone.";
      button = "TRY AGAIN";
    }
    else if (tiltState === "on" && isLandscape()) msg = "Turn your phone UPRIGHT!";
    for (const id of ["tilt-race", "tilt-howto"]) {
      const w = $(id);
      const en = w.querySelector(".tilt-enable");
      en.classList.toggle("hidden", !button);
      if (button) en.textContent = button;
      w.querySelector(".tl").classList.toggle("on", next === "L" || next === "");
      w.querySelector(".tr").classList.toggle("on", next === "R" || next === "");
      w.querySelector(".tilt-needle").style.left = (50 + (deg / 45) * 46) + "%";
      w.querySelector(".tilt-phone").style.transform = `rotate(${deg}deg)`;
      w.querySelector(".tilt-msg").textContent = msg;
    }
  }

  /** Which controls to show: tilt (kayak with a working sensor) or the tap buttons. */
  function refreshTiltUi() {
    renderTilt();
    if (phase === "racing") updateRaceControls();
    if (phase === "howto") setupHowto();
    if (phase === "lobby") $("wait-tilt").classList.toggle("hidden", !(mode === "kayak" && tiltState === "need-permission"));
  }

  function updateRaceControls() {
    const isTug = mode === "tug";
    $("tug-pad").classList.toggle("hidden", !isTug);
    document.querySelector("#screen-race .race-head").classList.toggle("hidden", isTug);
    if (isTug) {
      $("tilt-race").classList.add("hidden");
      $("race-pedals").classList.add("hidden");
      $("tug-score").textContent = st && st.rounds > 1 ? `RED ${st.score.red} – ${st.score.blue} BLUE` : (st && st.team === "red" ? "You're on RED" : "You're on BLUE");
      return;
    }
    const kayak = mode === "kayak";
    const tilt = kayak && !tiltFallback();
    setPedalIcons();
    $("tilt-race").classList.toggle("hidden", !tilt);
    $("race-pedals").classList.toggle("hidden", tilt);

    $("unit").textContent = kayak ? "strokes" : "steps";
    if (kayak) {
      if (tiltState === "off") enableTilt(false);
      $("idle-banner").firstChild.textContent = "STILL THERE? KEEP PADDLING! ";
      renderTilt();
    } else {
      $("idle-banner").firstChild.textContent = "STILL THERE? KEEP TAPPING! ";
    }
  }

  function setupHowto() {
    const isTug = mode === "tug";
    $("prac-pull").classList.toggle("hidden", !isTug);
    $("howto-team").classList.toggle("hidden", !isTug);
    if (isTug) {
      $("switch-red").classList.toggle("chosen", st && st.team === "red");
      $("switch-blue").classList.toggle("chosen", st && st.team === "blue");
      $("howto-title").textContent = "TUG OF WAR!";
      $("howto-rules").innerHTML = "<li>You're on the <b>" + (st && st.team === "blue" ? "BLUE" : "RED") + " team</b>. Jesus is the referee!</li>" +
        "<li>When it says <b>PULL!</b>, tap the PULL button <b>as fast as you can</b>!</li>" +
        "<li>Drag the ribbon past your team's line to win. <b>Everyone counts!</b></li>";
      $("tilt-howto").classList.add("hidden");
      $("prac-pedals").classList.add("hidden");
      return;
    }
    const kayak = mode === "kayak";
    $("howto-title").textContent = kayak ? "KAYAK RACE!" : "HURDLES!";
    $("howto-rules").innerHTML = kayak ? KAYAK_RULES : HURDLE_RULES;
    const tilt = kayak && !tiltFallback();
    setPedalIcons();
    $("tilt-howto").classList.toggle("hidden", !tilt);
    $("prac-pedals").classList.toggle("hidden", tilt);

    if (kayak && tiltState === "off") enableTilt(false);
    renderTilt();
  }

  // --------------------------------------------------------- tug of war --
  let tugPulls = 0, pracPulls = 0;
  for (const team of ["red", "blue"]) {   // switching team on the instructions screen
    $("switch-" + team).addEventListener("click", () => { unlockAudio(); vibrate(20); sendToHost({ k: "team", t: team }); });
  }
  function renderTeamPick() {
    const isTug = mode === "tug";
    $("team-pick").classList.toggle("hidden", !isTug);
    if (!isTug || !st) return;
    const t = st.teams || { red: 0, blue: 0 };
    $("cnt-red").textContent = `${t.red} player${t.red === 1 ? "" : "s"}`;
    $("cnt-blue").textContent = `${t.blue} player${t.blue === 1 ? "" : "s"}`;
    $("pick-red").classList.toggle("chosen", st.team === "red");
    $("pick-blue").classList.toggle("chosen", st.team === "blue");
  }
  for (const team of ["red", "blue"]) {
    $("pick-" + team).addEventListener("click", () => {
      unlockAudio(); vibrate(20); tone(team === "red" ? 440 : 660, 0.12, "triangle", 0.5);
      sendToHost({ k: "team", t: team });
    });
  }
  function tugRope(d) {
    // ribbon: -1 (RED's line) … +1 (BLUE's line) -> 20%…80% of the meter (the team zones' edges)
    $("tug-ribbon").style.left = (50 + d.x * 30) + "%";
    $("tug-time").textContent = d.t > 0 ? `${d.t}s left` : "";
  }
  function pull(el) {
    unlockAudio();
    el.classList.add("pressed");
    if (el.id === "prac-pull") {
      if (phase !== "howto" || (st && st.practiced)) return;
      pracPulls++; vibrate(8); tone(200 + pracPulls * 30, 0.06, "square", 0.25);
      if (pracPulls >= 10) practiceGood(); else $("practice-msg").textContent = `Keep going! ${10 - pracPulls} more…`;
      return;
    }
    if (phase !== "racing" || mode !== "tug") return;
    sendToHost({ k: "pull" });
    tugPulls++;
    $("tug-count").textContent = `${tugPulls} pulls`;
    vibrate(8); tone(150 + Math.random() * 60, 0.05, "square", 0.2);
  }
  for (const id of ["pull-btn", "prac-pull"]) {
    const el = $(id);
    el.addEventListener("pointerdown", (e) => { e.preventDefault(); pull(el); });   // every finger counts
    for (const ev of ["pointerup", "pointercancel", "pointerleave"]) el.addEventListener(ev, () => el.classList.remove("pressed"));
    el.addEventListener("contextmenu", (e) => e.preventDefault());
  }
  function renderTugDone() {
    const w = st.winner || "";
    const mine = st.team;
    const series = (st.rounds || 1) > 1;
    const over = phase === "finished";
    let badge = "", emoji = "🤗", total = `You pulled ${st.pulls || tugPulls} times`, note = "";
    if (!over) { badge = "Pulling…"; }
    else if (series && st.final) {
      const gw = st.score.red > st.score.blue ? "red" : st.score.blue > st.score.red ? "blue" : "draw";
      badge = gw === "draw" ? "It's a draw!" : `${gw.toUpperCase()} TEAM WINS!`;
      emoji = gw === mine ? "🏆" : "🤗";
      note = `Final score: RED ${st.score.red} – ${st.score.blue} BLUE` + (gw === mine ? ". Your team won!" : "");
    } else {
      badge = w === "draw" ? "It's a draw!" : `${w.toUpperCase()} TEAM WINS!`;
      emoji = w === mine ? "🏆" : w === "draw" ? "🤝" : "🤗";
      note = series ? `RED ${st.score.red} – ${st.score.blue} BLUE` + (st.next_in > 0 ? ` · next round in ${st.next_in}…` : "")
                    : (w === mine ? "Your team won! Look at the big screen." : "Good pulling! Look at the big screen.");
    }
    $("done-place").textContent = badge;
    $("done-emoji").textContent = emoji;
    $("done-total").textContent = total;
    $("done-total").classList.remove("hidden");
    $("done-note").textContent = note;
    const final = !series || st.final;
    const leave = $("leave-btn");
    if (!(over && final)) { leave.classList.add("hidden"); leave.disabled = true; }
    else if (leave.classList.contains("hidden")) {
      leave.classList.remove("hidden"); leave.disabled = true;
      setTimeout(() => { leave.disabled = false; }, 2000);
    }
    show("done");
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
    if (mode === "kayak") return;   // kayak: tilt only, buttons don't paddle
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
    if (phase !== "racing" || (st && st.place) || mode === "kayak") return;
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
    if (mode === "kayak") splashSound(); else stepSound();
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
    m.textContent = mode === "kayak" ? "Nice paddling! You're ready!" : mode === "tug" ? "Strong! You're ready!" : "Nice jump! You're ready!";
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
    if (mode === "kayak") return;   // kayak: tilt only, no keys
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
    goFullscreen();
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

  // ------------------------------------------- no zoom, full screen --
  // Some phones ignore "user-scalable=no" (accessibility "force zoom", desktop-site mode),
  // so stop the gestures themselves: two-finger pinch, Safari's gesture events, double-tap.
  document.addEventListener("touchmove", (e) => { if (e.touches.length > 1) e.preventDefault(); }, { passive: false });
  for (const ev of ["gesturestart", "gesturechange", "gestureend"]) document.addEventListener(ev, (e) => e.preventDefault());
  document.addEventListener("dblclick", (e) => e.preventDefault(), { passive: false });
  let lastTouchEnd = 0;
  document.addEventListener("touchend", (e) => {
    const now = Date.now();
    if (now - lastTouchEnd < 350 && !(e.target.closest && e.target.closest("input"))) e.preventDefault();   // double-tap zoom
    lastTouchEnd = now;
  }, { passive: false });

  // Full screen hides the address bar and the browser's buttons, so nothing gets pressed by accident.
  // Browsers only allow it right after a tap, so we ask on JOIN and again on any tap if it was left.
  function goFullscreen() {
    const el = document.documentElement;
    const req = el.requestFullscreen || el.webkitRequestFullscreen;
    if (!req || document.fullscreenElement || document.webkitFullscreenElement) return;
    try {
      const p = req.call(el, { navigationUI: "hide" });
      const lock = () => { try { screen.orientation && screen.orientation.lock && screen.orientation.lock("portrait").catch(() => {}); } catch {} };
      if (p && p.then) p.then(lock).catch(() => {}); else lock();
    } catch {}
  }
  document.addEventListener("click", () => { if (session && wantConnection) goFullscreen(); }, true);

  // "Desktop site" mode makes the page tiny and zoomable: point it out.
  function checkDesktopMode() {
    const touch = navigator.maxTouchPoints > 0;
    const tooWide = window.innerWidth > 760 && window.screen && window.screen.width < 760;
    $("desktop-tip").classList.toggle("hidden", !(touch && tooWide));
  }
  checkDesktopMode();
  window.addEventListener("resize", checkDesktopMode);

  // During a race, ask before the back gesture / swipe closes the page.
  window.addEventListener("beforeunload", (e) => {
    if (phase === "racing" || phase === "countdown" || phase === "howto") { e.preventDefault(); e.returnValue = ""; }
  });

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
