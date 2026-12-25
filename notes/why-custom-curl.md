# Why a custom libcurl

The Debian stretch armhf `libcurl.so.4` (7.52.1) is built against **OpenSSL 1.0.2**
and exports its symbols under the version node `CURL_OPENSSL_3`. moonlight-embedded
is built against **OpenSSL 1.1** (`libssl.so.1.1` / `libcrypto.so.1.1`), because
`libgamestream` requires OpenSSL >= 1.1.0. Linking moonlight against the stretch
libcurl produced:

```
/usr/bin/ld: warning: libssl.so.1.0.2, needed by /usr/lib/arm-linux-gnueabihf/libcurl.so, may conflict with libssl.so.1.1
```

Two copies of OpenSSL loaded in one process, and a symbol-version mismatch
(`CURL_OPENSSL_3` vs unversioned) when the curl calls in `libgamestream` are made -
which showed up on the device as `Can't connect to server <ip>` from `moonlight pair`
before any traffic hit the host.

Fix: build curl 8.11.1 from source inside the same stretch container against its
OpenSSL 1.1 headers (`--with-openssl`), then relink moonlight against it:

```sh
./configure --prefix=/opt/curl --with-openssl --disable-ldap --without-libpsl \
  --disable-manual --without-zstd --without-brotli --without-nghttp2 \
  --enable-shared --disable-static
```

The resulting `libcurl.so.4.8.0` needs only `libssl.so.1.1`, `libcrypto.so.1.1`,
`libz.so.1`, `libpthread`, `libc` and exports unversioned symbols, so the relinked
`libgamestream` resolves against it with no version script needed.

`build_curl.sh` and `rebuild_moonlight.sh` in `build/` do exactly this.
