#!/bin/sh
# A30 armhf moonlight-embedded launcher (dirtyjobs/moonlight-a30) — v0.3
# No config files to edit: finds Sunshine on the LAN (scan), shows the pairing
# PIN on screen if needed, then lets you pick a Sunshine app with the d-pad.
DIR=/mnt/SDCARD/stream
LOG="$DIR/moonlight-a30.log"
: > "$LOG"
exec >> "$LOG" 2>&1
echo "=== launch $(date) ==="

ROTATE="$(cat "$DIR/rotate.txt" 2>/dev/null)"
[ -n "$ROTATE" ] || ROTATE=90
WIDTH=640
HEIGHT=480
FPS=30
BITRATE=3000
CODEC=h264
CURL=/mnt/SDCARD/spruce/bin/curl
RESULT_FILE=/mnt/SDCARD/App/PyUI/selection.txt

cd "$DIR/bin" || exit 1
. /mnt/SDCARD/spruce/scripts/helperFunctions.sh
# NB: sourcing helperFunctions resets LD_LIBRARY_PATH to Spruce's default, so
# our lib paths must be set AFTER it.
export LD_LIBRARY_PATH="/mnt/SDCARD/spruce/a30/sdl2:$DIR/libs${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# Real ALSA; if audio ever fails (device busy), uncomment the null fallback:
# export ALSA_CONFIG_PATH="$DIR/alsa-null.conf"

WRITER=0
start_writer() { if [ $WRITER -eq 0 ]; then start_pyui_message_writer; WRITER=1; fi; }
stop_writer()  { if [ $WRITER -eq 1 ]; then stop_pyui_message_writer; WRITER=0; fi; }
say() { log_and_display_message "$1"; log_message "A30 moonlight: $1"; }

# --- 1. Which Sunshine PC? host.txt once discovered, else scan the LAN.
HOST="$(cat "$DIR/host.txt" 2>/dev/null)"
if [ -z "$HOST" ]; then
  start_writer
  say "Looking for Sunshine on your network..."
  IP=$(ip -4 -o addr show wlan0 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
  [ -z "$IP" ] && IP=$(ifconfig wlan0 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
  PREFIX="${IP%.*}"
  rm -f /tmp/a30-sh-hosts
  if [ -n "$PREFIX" ] && [ "$PREFIX" != "$IP" ]; then
    # Run the scan in a subshell: `wait` inside it only waits for the scan
    # curls, not for the PyUI message listener started above.
    (
      i=1; batch=0
      while [ $i -le 254 ]; do
        ( c=$($CURL -s -m 1 -o /dev/null -w '%{http_code}' "http://$PREFIX.$i:47989/" 2>/dev/null); [ "$c" = "200" ] && echo "$PREFIX.$i" >> /tmp/a30-sh-hosts ) &
        i=$((i+1)); batch=$((batch+1))
        [ $batch -ge 24 ] && { wait; batch=0; }
      done
      wait
    )
  fi
  HOSTS=$(sort -u /tmp/a30-sh-hosts 2>/dev/null)
  N=$(printf '%s\n' "$HOSTS" | grep -c .)
  if [ "$N" -eq 0 ]; then
    say "No Sunshine PC answered on $PREFIX.0/24. Start Sunshine on your PC and try again."
    sleep 4; stop_writer; exit 1
  elif [ "$N" -eq 1 ]; then
    HOST="$HOSTS"
  else
    JSON="$DIR/host-choices.json"
    { echo "{"; printf '%s\n' "$HOSTS" | while IFS= read -r h; do [ -n "$h" ] && echo "\"$h\": \"$h\","; done; } > "$JSON.raw"
    sed '$ s/,$//' "$JSON.raw" > "$JSON"; echo "}" >> "$JSON"; rm -f "$JSON.raw"
    rm -f "$RESULT_FILE"
    display_option_list "$JSON"
    tries=0; while [ ! -f "$RESULT_FILE" ] && [ $tries -lt 750 ]; do sleep 0.2; tries=$((tries+1)); done
    HOST="$(cat "$RESULT_FILE" 2>/dev/null)"; rm -f "$RESULT_FILE"
    case "$HOST" in EXIT|"") stop_writer; exit 0;; esac
  fi
  echo "$HOST" > "$DIR/host.txt"
fi

# --- 2. App list from Sunshine; pair first if needed.
# First run: gs_init generates the client certificate (load_cert()) on the first
# moonlight command that runs, which on the A33 takes ~30 s. Without a message
# the screen would just be black until it finishes, so show one while it runs.
if [ ! -f "$DIR/keys/client.pem" ]; then
  start_writer
  say "Setting up for first use - generating keys (about 30 s)..."
fi
LIST_OUT="$(./moonlight -keydir "$DIR/keys" list "$HOST" 2>&1)"
APPS="$(printf '%s\n' "$LIST_OUT" | sed -n 's/^[0-9][0-9]*\. //p')"
if [ -z "$APPS" ] && printf '%s' "$LIST_OUT" | grep -q "must pair"; then
  start_writer
  PIN=$(awk 'BEGIN{srand(); print int(rand()*9000)+1000}')
  say "Pairing with $HOST: type PIN $PIN in Sunshine's web page (https://$HOST:47990)"
  attempt=1
  while [ $attempt -le 3 ]; do
    [ $attempt -gt 1 ] && say "Still waiting - type PIN $PIN in Sunshine's web page (https://$HOST:47990)"
    ./moonlight -keydir "$DIR/keys" -pin "$PIN" pair "$HOST" > "$DIR/pair.log" 2>&1
    LIST_OUT="$(./moonlight -keydir "$DIR/keys" list "$HOST" 2>&1)"
    APPS="$(printf '%s\n' "$LIST_OUT" | sed -n 's/^[0-9][0-9]*\. //p')"
    [ -n "$APPS" ] && break
    attempt=$((attempt+1))
  done
  if [ -z "$APPS" ]; then
    say "Pairing failed. Check Sunshine is running and the PIN was entered."
    sleep 4; stop_writer; exit 1
  fi
fi
if [ -z "$APPS" ]; then
  start_writer
  say "Could not reach Sunshine at $HOST (is it running?)"
  sleep 4; stop_writer; exit 1
fi

# --- 3. Pick a Sunshine app (last choice first).
start_writer
LAST="$(cat "$DIR/app.txt" 2>/dev/null)"
JSON="$DIR/moonlight-apps.json"
{
  echo "{"
  if [ -n "$LAST" ]; then
    echo "$APPS" | while IFS= read -r a; do
      [ "$a" = "$LAST" ] && { echo "\"$a\": \"$a\","; break; }
    done
  fi
  echo "$APPS" | while IFS= read -r a; do
    [ -z "$a" ] && continue
    [ "$a" = "$LAST" ] && continue
    echo "\"$a\": \"$a\","
  done
} > "$JSON.raw"
sed '$ s/,$//' "$JSON.raw" > "$JSON"
echo "}" >> "$JSON"
rm -f "$JSON.raw"

rm -f "$RESULT_FILE"
display_option_list "$JSON"
tries=0
while [ ! -f "$RESULT_FILE" ] && [ $tries -lt 1500 ]; do
  sleep 0.2
  tries=$((tries+1))
done
APP="$(cat "$RESULT_FILE" 2>/dev/null)"
rm -f "$RESULT_FILE"
stop_writer
[ "$APP" = "EXIT" ] && exit 0
[ -n "$APP" ] && echo "$APP" > "$DIR/app.txt"
[ -n "$APP" ] || APP="Desktop"
echo "streaming app: $APP"

./moonlight -keydir "$DIR/keys" -rotate "$ROTATE" -platform cedar \
  stream "$HOST" -app "$APP" \
  -width "$WIDTH" -height "$HEIGHT" -fps "$FPS" -bitrate "$BITRATE" -codec "$CODEC"

echo "=== exit $? ==="
