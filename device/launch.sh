#!/bin/sh
# A30 armhf moonlight-embedded launcher (built by dirtyjobs/moonlight-a30)
# Install to /mnt/SDCARD/App/MoonlightA30/launch.sh
DIR=/mnt/SDCARD/stream
LOG="$DIR/moonlight-a30.log"
: > "$LOG"
exec >> "$LOG" 2>&1
echo "=== launch $(date) ==="
echo "DISPLAY_ROTATION=$DISPLAY_ROTATION"

HOST=<sunshine-ip>
APP="$(cat "$DIR/app.txt" 2>/dev/null)"
[ -n "$APP" ] || APP="A30 (4:3)"
ROTATE="$(cat "$DIR/rotate.txt" 2>/dev/null)"
[ -n "$ROTATE" ] || ROTATE=90
WIDTH=640
HEIGHT=480
FPS=30
BITRATE=3000
CODEC=h264

cd "$DIR/bin" || exit 1
# Real ALSA works when launched from the Apps menu: PyUI exits first and
# releases /dev/snd/pcmC0D0p. If it's ever busy, fall back to the null device:
# export ALSA_CONFIG_PATH="$DIR/alsa-null.conf"
export LD_LIBRARY_PATH="/mnt/SDCARD/spruce/a30/sdl2:$DIR/libs${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

./moonlight -keydir "$DIR/keys" -rotate "$ROTATE" -platform sdl \
  stream "$HOST" -app "$APP" \
  -width "$WIDTH" -height "$HEIGHT" -fps "$FPS" -bitrate "$BITRATE" -codec "$CODEC"

echo "=== exit $? ==="
