#!/bin/bash
# Build the synthetic bench against the moonlight tree + Cedar libs (in mlbuild).
set -e
cd /src/moonlight-embedded
gcc -O2 -DHAVE_SDL -DHAVE_CEDAR \
  -I. -Isrc -Ithird_party/moonlight-common-c/src \
  -I/src/ytcedar/cedar/include $(pkg-config --cflags sdl2) \
  /src/bench/cedarbench.c src/sdl.c src/input/sdl.c src/util.c \
  src/video/cedar.c src/video/sdl.c src/video/ffmpeg.c \
  -L/src/ytcedar/cedar/lib -lvdecoder -lVE -lvideoengine -lawh264 \
  -L/build/libgamestream -Wl,-rpath-link,/build/libgamestream \
  /build/libgamestream/libgamestream.so.2.7.1 /build/libgamestream/libmoonlight-common.so.2.7.1 \
  $(pkg-config --libs sdl2) $(pkg-config --libs libavcodec libavutil) \
  -lm -lpthread -ldl \
  -o /out/bin/cedarbench
echo "bench built: $(ls -la /out/bin/cedarbench)"
