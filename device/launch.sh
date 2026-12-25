#!/bin/sh
# A30 armhf moonlight-embedded launcher (dirtyjobs/moonlight-a30)
# Install to /mnt/SDCARD/App/MoonlightA30/launch.sh
# EDIT HOST below to your Sunshine PC's IP address.
DIR=/mnt/SDCARD/stream
LOG="$DIR/moonlight-a30.log"
: > "$LOG"
exec >> "$LOG" 2>&1
echo "=== launch $(date) ==="

HOST=192.168.1.50          # <-- CHANGE ME: Sunshine PC IP
ROTATE="$(cat "$DIR/rotate.txt" 2>/dev/null)"
[ -n "$ROTATE" ] || ROTATE=90
WIDTH=640
HEIGHT=480
FPS=30
BITRATE=3000
CODEC=h264

cd "$DIR/bin" || exit 1
# Real ALSA; if audio ever fails (device busy), uncomment the null fallback:
# export ALSA_CONFIG_PATH="$DIR/alsa-null.conf"
export LD_LIBRARY_PATH="/mnt/SDCARD/spruce/a30/sdl2:$DIR/libs${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# --- Ask Sunshine for its app list and let the user pick one with a d-pad menu.
# Uses Spruce's option-list support (App/BootLogo does the same): a PyUI message
# listener shows the list and writes the chosen value to App/PyUI/selection.txt.
LIST="$(./moonlight -keydir "$DIR/keys" list "$HOST" 2>/dev/null | sed -n 's/^[0-9][0-9]*\. //p')"
APP=""
if [ -n "$LIST" ]; then
  . /mnt/SDCARD/spruce/scripts/helperFunctions.sh
  LAST="$(cat "$DIR/app.txt" 2>/dev/null)"
  JSON="$DIR/moonlight-apps.json"
  {
    echo "{"
    if [ -n "$LAST" ]; then
      echo "$LIST" | while IFS= read -r a; do
        [ "$a" = "$LAST" ] && { echo "\"$a\": \"$a\","; break; }
      done
    fi
    echo "$LIST" | while IFS= read -r a; do
      [ -z "$a" ] && continue
      [ "$a" = "$LAST" ] && continue
      echo "\"$a\": \"$a\","
    done
  } > "$JSON.raw"
  sed '$ s/,$//' "$JSON.raw" > "$JSON"
  echo "}" >> "$JSON"
  rm -f "$JSON.raw"

  RESULT_FILE=/mnt/SDCARD/App/PyUI/selection.txt
  rm -f "$RESULT_FILE"
  start_pyui_message_writer
  display_option_list "$JSON"
  tries=0
  while [ ! -f "$RESULT_FILE" ] && [ $tries -lt 1500 ]; do
    sleep 0.2
    tries=$((tries+1))
  done
  APP="$(cat "$RESULT_FILE" 2>/dev/null)"
  stop_pyui_message_writer
  rm -f "$RESULT_FILE"
  [ "$APP" = "EXIT" ] && exit 0
  [ -n "$APP" ] && echo "$APP" > "$DIR/app.txt"
else
  echo "app list failed (host unreachable?); falling back to app.txt"
  APP="$(cat "$DIR/app.txt" 2>/dev/null)"
fi
[ -n "$APP" ] || APP="Desktop"
echo "streaming app: $APP"

./moonlight -keydir "$DIR/keys" -rotate "$ROTATE" -platform sdl \
  stream "$HOST" -app "$APP" \
  -width "$WIDTH" -height "$HEIGHT" -fps "$FPS" -bitrate "$BITRATE" -codec "$CODEC"

echo "=== exit $? ==="
