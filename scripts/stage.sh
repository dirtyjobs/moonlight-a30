#!/bin/bash
# Pull the staged bundle out of the build container and push it to the A30.
# Run on the host that has podman (sunshine-host in this project).
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
cd "$HERE"

# 1. stage
podman exec mlbuild bash -c '
  mkdir -p /out/bin /out/libs
  cp /build/moonlight /out/bin/
  cp -a /build/libgamestream/libgamestream.so.2.7.1 /build/libgamestream/libmoonlight-common.so.2.7.1 /out/libs/ || true
  cp -f /opt/curl/lib/libcurl.so.4.8.0 /out/libs/libcurl.so.4 || true
'
tar czf fix1.tar.gz -C out bin/moonlight libs/libgamestream.so.2.7.1 libs/libmoonlight-common.so.2.7.1 libs/libcurl.so.4

# 2. serve and fetch (FAT32 has no symlinks, so duplicate the SONAME links as files)
echo "Serve $HERE on http://<host>:8005 and on the A30 run:"
cat <<'EOF'
cd /mnt/SDCARD/stream
/mnt/SDCARD/spruce/bin/curl -s -o fix1.tar.gz http://<host>:8005/fix1.tar.gz
tar xzf fix1.tar.gz
cd libs
cp -f libgamestream.so.2.7.1 libgamestream.so.4 && cp -f libgamestream.so.2.7.1 libgamestream.so
cp -f libmoonlight-common.so.2.7.1 libmoonlight-common.so.4 && cp -f libmoonlight-common.so.2.7.1 libmoonlight-common.so
EOF
