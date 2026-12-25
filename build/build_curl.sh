#!/bin/bash
set -e
cd /src
if [ ! -f /src/curl-8.11.1.tar.gz ]; then echo "missing tarball"; exit 1; fi
rm -rf curl-8.11.1
tar xzf curl-8.11.1.tar.gz
cd curl-8.11.1
./configure --prefix=/opt/curl --with-openssl --disable-ldap --without-libpsl \
  --disable-manual --without-zstd --without-brotli --without-nghttp2 \
  --enable-shared --disable-static >/tmp/curl_conf.log 2>&1
make -j8 >/tmp/curl_make.log 2>&1
make install >/tmp/curl_inst.log 2>&1
echo CURL_OK
ls -l /opt/curl/lib
readelf -d /opt/curl/lib/libcurl.so.4 | grep NEEDED
objdump -T /opt/curl/lib/libcurl.so.4 | grep -o "CURL_[A-Z_]*[0-9]" | sort -u | head -3
