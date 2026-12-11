#!/usr/bin/env bash
# End-to-end test: relay + headless Godot host + 3 fake phones + 1 bot-free race.
set -e
cd "$(dirname "$0")/.."
PORT=${PORT:-8099}
(cd relay && PORT=$PORT node server.js > /tmp/r2j_relay.log 2>&1) & RELAY=$!
trap 'kill $RELAY 2>/dev/null' EXIT
sleep 1
godot --headless --path . -- --relay=ws://localhost:$PORT --autostart=3 --track=${TRACK:-20} --mode=${MODE:-sprint} --howto-time=2 --rounds=${ROUNDS:-1} --next-delay=${NEXT_DELAY:-2} --quit-after-race > /tmp/r2j_host.log 2>&1 & HOST=$!
for i in $(seq 1 40); do grep -q "^ROOM" /tmp/r2j_host.log && break; sleep 0.5; done
ROOM=$(grep "^ROOM" /tmp/r2j_host.log | awk '{print $2}')
echo "Room: $ROOM"
(cd relay && timeout ${SIM_TIMEOUT:-40} node test/sim.js "$ROOM" 3 ws://localhost:$PORT)
wait $HOST || true
echo "--- host log"
grep -v "^$" /tmp/r2j_host.log | grep -v "Godot Engine" | head -40
