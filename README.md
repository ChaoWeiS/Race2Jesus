# Race2Jesus – Jesus Run Multiplayer Race

A party race for church and youth groups. One **big screen** shows the race; everyone
uses their **phone** as a controller and taps **LEFT, RIGHT, LEFT, RIGHT** to run.
Jesus waits at the finish line and hugs each runner who crosses it.

![Lobby](docs/lobby.jpg)
![Race](docs/race.jpg)
![Phone controller](docs/phone.jpg)
![Hurdles mode instructions](docs/hurdles.jpg)

This is the Godot remake of the Floot version. The Floot version checked the server for
updates every 0.3–2 seconds and saved every footstep to a database, so steps showed up late
on the big screen. This version sends footsteps over **WebSockets** in a few milliseconds.
The big screen runs the race rules itself, so nothing waits on a database.

## How it fits together

```
 phones (browser, no install)          relay (Node.js, tiny)            big screen (Godot)
 ┌───────────────┐   WebSocket   ┌────────────────────────┐  WebSocket  ┌──────────────────┐
 │ LEFT │ RIGHT  │ ────────────▶ │ room codes, passes     │ ──────────▶ │ race rules,      │
 │ name, place   │ ◀──────────── │ messages, serves the   │ ◀────────── │ runners, Jesus,  │
 └───────────────┘               │ phone page + QR code   │             │ crowd, results   │
                                 └────────────────────────┘             └──────────────────┘
```

* **`relay/`**: a small Node server. It hands out 4-letter room codes and forwards messages
  between the phones and the big screen. It also serves the phone page (`relay/public`) and
  the QR code. It doesn't know the game rules.
* **Godot project (repo root)**: the big screen. It is the referee: it checks feet alternate,
  ignores taps faster than ~22 a second, gives places and decides when the race ends.
* **Phones** open a web page. Nothing to install. When the big screen runs from GitHub Pages,
  the phone page is served from there too (`…/Race2Jesus/play/`), so phones always get the newest
  version even if the hosted relay hasn't redeployed. The QR code is drawn in the browser.

## Run it at church (one computer, no internet needed)

Phones and the computer must be on the **same Wi-Fi**.

1. Install [Node.js](https://nodejs.org) (version 18 or newer).
2. Start the relay:
   ```bash
   cd relay
   npm install      # first time only
   npm start
   ```
   It prints the address phones will use, e.g. `http://192.168.1.20:8080/`.
3. Start the big screen. Pick one:
   * **Godot editor**: open this folder in Godot 4.5 and press Play (F5). It uses the online
     relay by default: type `ws://localhost:8080` in the connect box (remembered), or set
     `race2jesus/relay_url` in Project Settings.
   * **Download a build**: open the latest
     [Build game run](../../actions/workflows/build.yml) → *Artifacts* → `Race2Jesus-macOS` or
     `Race2Jesus-Windows`. (The Mac app is not notarised: right-click → Open the first time.)
   * **In a browser**: run `tools/build_web.sh` once, then open `http://localhost:8080/host`.
4. Press **FULL SCREEN** (or F11). People scan the QR code, type their name and they're in.
5. Press **START RACE** (or Enter) once at least 2 runners have joined.

If phones can't connect, the Wi-Fi may block devices from talking to each other (common on
guest networks). Use a phone hotspot or a different network, or use the online setup below.

## Run it online (phones can use mobile data)

1. **Host the relay on Render (free).** On [render.com](https://render.com): *New → Blueprint →*
   pick this repo. `render.yaml` sets it up. You get an address like
   `https://race2jesus-relay.onrender.com`.
   (The free plan sleeps when unused. The first connection can take ~50 seconds to wake it.)
2. **Open the big screen**: https://chaoweis.github.io/Race2Jesus/
   It uses `wss://race2jesus-relay.onrender.com` by default (set in `project.godot` →
   `race2jesus/relay_url`) and creates a new game with a QR code straight away. Another relay:
   add `?relay=wss://...` to the link, or type it into the connect box.
3. Phones scan the QR code as usual.

GitHub Pages is updated automatically by `.github/workflows/build.yml` on every push to `main`.

## Playing

**Races** (pick in the lobby): **1 RACE**, **BEST OF 3** or **BEST OF 5**. In a best-of game the
results after each race show that race's times and everyone's running total. The next race starts
after a 10-second countdown (or press **START NEXT RACE** / Enter). After the last race the
**lowest total time wins**. Didn't finish a race = slowest finisher's time + 10 s. People who join
mid-game wait for the next game.

**Standing still:** once the first runner has finished (or after 20 s of no taps at any time), a
runner who stops tapping gets a big red **5-second countdown** on the TV and on their phone. Any
tap cancels it, and stopping again starts it again. At 0 they're taken out of the race so it can
finish (shown as REMOVED). They can scan the QR code to join the next game.

**Modes** (pick in the lobby, or press M to cycle):

* **SPRINT**: tap LEFT, RIGHT, LEFT, RIGHT. First to Jesus wins.
* **KAYAK**: the track becomes a river and everyone gets a canoe. Hold the phone **upright** and
  **tilt it left, right, left…**: each tilt is a paddle stroke. Jesus waits on the water at the finish.
  An instructions screen with a tilt practice comes first. On iPhones, tap **TURN ON TILT** (Safari
  asks permission). Kayak is **tilt only**: there are no buttons, and the big screen accepts at
  most 8 strokes a second. A phone that sends no tilt readings shows tips and a **TRY AGAIN**
  button. (Tilt needs the https page, so use GitHub Pages or a hosted relay, not a local `http://` relay.)
* **TUG OF WAR WITH JESUS** (not a race, but it's in the same lobby): after scanning, everyone
  taps **RED TEAM** or **BLUE TEAM** on their phone (switching is allowed until the countdown, even on
  the instructions screen). The TV lobby shows both teams; **SHUFFLE TEAMS** splits everyone at
  random, and anyone who hasn't picked joins the smaller team. Then mash the giant **PULL!** button.
  Each team pulls with its members' *average* taps per second, so uneven teams stay fair. Drag the
  ribbon past your team's line to win; after 45 s the team that's ahead wins. Jesus referees from the
  back and runs over to hug the winners. Best of 3 / 5 = first team to win 2 / 3 rounds.
* **HURDLES**: same, but every runner's lane has hurdles (about one every 10 steps).
  At a hurdle the phone flashes **JUMP!** and both buttons turn gold: press **both at the
  same time** (within a quarter of a second) to leap over. Tapping only one foot at a hurdle
  makes you **trip**: you stay stuck at the hurdle, and no steps count, until you press both. Before the countdown, an instructions screen explains
  this on the big screen (with a little animation). Each phone gets a **practice** jump; names
  light up on the big screen as people manage it. It starts by itself after 20 s, or press
  **READY, GO!** / Enter. Results show how many times each runner tripped.

| Where | What |
|---|---|
| Big screen | Choose **SPRINT / HURDLES** (or press M). **START RACE** / Enter starts the 3-2-1 countdown (hurdles: shows the instructions first). **PLAY AGAIN** / Enter after the race. Click **X** next to a name to remove someone. Choose **SHORT / NORMAL / LONG** race. **+ TEST BOT** (or B) adds a computer runner so you can try it alone. F11 = full screen. |
| Phone | Tap the lit-up foot. Wrong foot = buzz and no step. Hurdles: press both when it says JUMP! Steps vibrate and make a sound. **LEAVE GAME** after a race removes you. |

* People who join during a race wait at the start (**NEXT RACE**) and run in the next one.
* Phones go **full screen** (and lock upright) when you tap JOIN, and pinch / double-tap zoom is
  blocked, so nothing gets pressed by accident. If a phone shows everything tiny, its browser is in
  "Desktop site" mode: the page says so. (iPhones don't allow full screen for web pages.)
* If a phone loses signal or the page is refreshed, it rejoins in the same lane automatically.
  It shows **OFFLINE** on the big screen meanwhile.
* If the big screen or the relay drops for a moment, everything reconnects to the same room.
* The race ends when every connected runner has finished. Places, times and DNFs are shown.

## Working on the game

* Godot **4.5** (GL Compatibility renderer, 1920×1080, 16:9).
* Anti-cheat: feet must alternate, and taps are limited to 20 a second on average (short
  bursts allowed, so taps that arrive bunched up on a slow frame or Wi-Fi hiccup still count).
* `scripts/main.gd`: game flow (lobby → countdown → racing → finished), rules, UI.
* `scripts/net.gd`: relay connection (autoload `Net`).
* `scripts/hurdle.gd`, `scripts/howto_demo.gd`: hurdles and the instructions animations.
* `scripts/tug_game.gd`: tug of war rope, ribbon, team line-up and pulling physics.
* `scripts/runner.gd`, `scripts/jesus.gd`, `scripts/audience.gd`, `scripts/background.gd`,
  `scripts/fx.gd`: what's on screen. `scripts/layout.gd` holds positions; `scripts/ui.gd`
  holds colours, fonts and buttons.
* `relay/server.js`: the relay. `relay/public/`: the phone controller (plain HTML/CSS/JS).
* Sprites come from the Floot version (`.github/workflows/fetch-sprites.yml`). Sounds are
  generated by `tools/make_sfx.py`. Fonts: Lilita One and Nunito (SIL Open Font License).

### Testing without phones

```bash
tools/e2e_test.sh                        # relay + headless big screen + 3 fake phones, full race
cd relay && node test/sim.js ABCD 5      # 5 fake phones join room ABCD and race
```

Big-screen command-line options (after `--`): `--relay=ws://host:port`, `--autostart=N`
(start when N runners joined), `--track=N` (steps), `--mode=sprint|hurdles`, `--howto-time=S`,
`--quit-after-race`. `MODE=hurdles TRACK=30 tools/e2e_test.sh` tests a hurdles race.

### Message format (phone ⇄ big screen, through the relay)

* Phone → big screen: `{"k":"step","f":"L"}` or `"R"`, `{"k":"jump"}` (both buttons at a hurdle),
  `{"k":"practice"}` (did a practice jump on the instructions screen).
* Big screen → phone: `{"k":"st","ph":"lobby|countdown|racing|finished","steps":12,"track":50,
  "place":0,"n":3,"color":"#ff5a5f","name":"Chao","players":5,"next":"R","mode":"hurdles",
  "hurdles":[8,17,25,33,42],"trips":0,"practiced":false}`. Phases also include `"howto"`.
