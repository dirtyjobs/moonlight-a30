#!/bin/bash
set -e
rm -rf /build && mkdir -p /build && cd /build
cmake /src/moonlight-embedded \
  -DCMAKE_BUILD_TYPE=Release \
  -DENABLE_SDL=ON -DENABLE_FFMPEG=ON -DENABLE_X11=OFF -DENABLE_CEC=OFF -DENABLE_PULSE=OFF \
  -DCURL_LIBRARY=/opt/curl/lib/libcurl.so -DCURL_INCLUDE_DIR=/opt/curl/include \
  >/tmp/cmake2.log 2>&1 || { tail -20 /tmp/cmake2.log; exit 1; }
make -j8 2>&1 | tail -6
mkdir -p /out/bin /out/libs
cp /build/moonlight /out/bin/
cp -a /build/libgamestream/libgamestream.so.2.7.1 /build/libgamestream/libmoonlight-common.so.2.7.1 /out/libs/
cp -f /opt/curl/lib/libcurl.so.4.8.0 /out/libs/libcurl.so.4
objdump -T /build/moonlight | grep -o "GLIBC_[0-9.]*" | sort -u | tr '\n' ' '; echo
objdump -T /build/libgamestream/libgamestream.so.2.7.1 | grep -c "CURL_OPENSSL" || true
