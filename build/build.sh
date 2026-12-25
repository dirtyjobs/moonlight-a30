#!/bin/bash
# Build moonlight-embedded for Miyoo A30 (armv7l, glibc 2.23) inside an armhf Debian stretch rootfs.
set -e
echo "== sources =="
cat > /etc/apt/sources.list <<'EOF'
deb http://archive.debian.org/debian stretch main contrib non-free
deb http://archive.debian.org/debian-security stretch/updates main contrib non-free
EOF
apt-get -o Acquire::Check-Valid-Until=false update >/tmp/apt.log 2>&1 || { tail -20 /tmp/apt.log; exit 1; }
echo "== install deps =="
DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Check-Valid-Until=false install -y --no-install-recommends \
  build-essential cmake pkg-config \
  libevdev-dev libudev-dev libopus-dev \
  libsdl2-dev libasound2-dev \
  libavcodec-dev libavutil-dev libswscale-dev \
  libssl-dev libcurl4-openssl-dev libexpat1-dev uuid-dev libavahi-client-dev \
  zlib1g-dev ca-certificates >/tmp/apt2.log 2>&1 || { tail -30 /tmp/apt2.log; exit 1; }
echo "== configure =="
rm -rf /build && mkdir -p /build && cd /build
cmake /src/moonlight-embedded \
  -DCMAKE_BUILD_TYPE=Release \
  -DENABLE_SDL=ON -DENABLE_FFMPEG=ON -DENABLE_X11=OFF -DENABLE_CEC=OFF -DENABLE_PULSE=OFF \
  2>&1 | tail -25
echo "== make =="
make -j8 2>&1 | tail -15
echo "== stage =="
mkdir -p /out/bin /out/libs
cp /build/moonlight /out/bin/
cp -a /build/libgamestream/libgamestream.so* /build/libgamestream/libmoonlight-common.so* /out/libs/ 2>/dev/null || find /build -name "libgamestream.so*" -o -name "libmoonlight-common.so*" | xargs -I{} cp -a {} /out/libs/
for lib in $(ldd /build/moonlight | awk '{print $3}' | grep -v '^$'); do
  base=$(basename "$lib")
  case "$base" in
    libc.so*|libm.so*|libpthread.so*|libdl.so*|librt.so*|ld-linux*) ;;
    *) cp -aL "$lib" /out/libs/ ;;
  esac
done
for lib in $(ldd /build/libgamestream/libgamestream.so 2>/dev/null | awk '{print $3}' | grep -v '^$'); do
  base=$(basename "$lib"); case "$base" in libc.so*|libm.so*|libpthread.so*|libdl.so*|librt.so*|ld-linux*) ;; *) cp -aL "$lib" /out/libs/ ;; esac
done
echo "== versions =="
objdump -T /build/moonlight | grep -o "GLIBC_[0-9.]*" | sort -u | tr '\n' ' '; echo
ls -la /out/bin /out/libs | head -60
