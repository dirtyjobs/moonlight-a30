# Moonlight Embedded for the Miyoo A30

Experimental armhf build of [moonlight-embedded 2.7.1](https://github.com/moonlight-stream/moonlight-embedded)
for the **Miyoo A30** running **Spruce 4.7.0** (Allwinner A33, ARMv7, glibc 2.23, 512 MB RAM).

Spruce ships a Moonlight app, but its payload is `aarch64` only (see its `port.json`:
`"arch": ["aarch64"]`) and its app manifest excludes the A30, so it can't run on this
32-bit handheld. This project is a 32-bit build of the same client plus a bundled lib
set, installed under `/mnt/SDCARD/stream/`.

## Install (release)

Download the latest release zip: https://github.com/dirtyjobs/moonlight-a30/releases
(`v0.3.2`: Cedar VE hardware H.264 decode on by default; auto-discovery, on-screen
pairing PIN, d-pad app picker, first-use key generation shown on screen — no config
files to edit and no SSH needed).

1. Put the A30's microSD in a PC and copy `stream/` and `App/` from the zip to the card root.
2. Boot the A30 with Wi-Fi on (Spruce Settings) and start Sunshine on a PC on the same LAN.
3. Spruce → **Apps → Moonlight**.
   - First use only: the client generates its key pair (~30 s on the A33); the screen
     shows "Setting up for first use - generating keys (about 30 s)...".
   - First run: "Looking for Sunshine on your network…" (~15 s scan of your /24; it
     auto-picks the one host or lists several to choose from) and the host is saved to
     `stream/host.txt`.
   - If the A30 isn't paired yet, the screen shows `Pairing with <ip>: type PIN NNNN
     in Sunshine's web page (https://<ip>:47990)`. Open that page, go to PIN, and enter
     the PIN shown. (If Sunshine's `sunshine.conf` has a `csrf_allowed_origins` line,
     the address you opened must be in it or Sunshine rejects the PIN POST.)
   - Then a d-pad list of Sunshine's apps (last pick first, B backs out): pick one and
     the stream starts.
4. Exit the stream with **START + SELECT + L1 + R1**.

`README.txt` inside the zip repeats these steps with the optional 4:3 Sunshine app
trick for removing the bars.

## Status

- [x] moonlight-embedded 2.7.1 builds for armhf (Debian stretch sysroot, glibc 2.24
      headers; the binary only needs GLIBC_2.16 symbols, so it runs on the device's
      glibc 2.23)
- [x] Client + libs run on the A30: `LD_LIBRARY_PATH=/mnt/SDCARD/stream/libs \
      /mnt/SDCARD/stream/bin/moonlight help` prints the normal usage banner
- [x] Pairing: the A30 generates its own client cert on first run, shows a PIN on
      screen and pairs via `moonlight -pin` (entered in Sunshine's web UI). Manual
      API pairing (`pairing_id` + pin) also works; see `notes/a30-findings.md`.
- [x] First stream on the A30: 640x480 @ 30 fps, H.264, 3000 kbps, software decode
      via ffmpeg -> SDL (Spruce's Mali SDL2) -> framebuffer (~65% of one A7 core at
      the time; the Cedar VE path below is now the default).
- [x] Video orientation and aspect: `-rotate 90` with the SDL renderer rotation
      patch, filling the 480x640 panel; Sunshine app "A30 (4:3)" switches the
      host output to 1024x768 for edge-to-edge 4:3 with no bars.
- [x] Sound through the real ALSA device when launched from the Spruce Apps menu
      (PyUI exits first and releases the sound device).
- [x] Packaged as a Spruce app: `/mnt/SDCARD/App/MoonlightA30/` (see `device/`).
- [x] Hardware H.264 decode via the Allwinner Cedar VE (`-platform cedar`, now the
      default in `launch.sh`; `-platform sdl` remains the software fallback). The VE
      outputs YV12 natively, straight into the existing SDL renderer (rotation
      unchanged). Live 640x480@30 stream: ~41% of one A7 core vs ~55% software;
      synthetic bench: 58% vs 82%. Decoder wrapper lifted from MiniFin-a30
      (GPL-2.0-or-later); see `notes/a30-findings.md`.

## Requirements

- **Miyoo A30 only.**
- **Spruce 4.7.0 only** (Spruce / spruceOS on the A30). The app packaging, the
  SDL2 library path (`/mnt/SDCARD/spruce/a30/sdl2`) and the "PyUI exits, app
  runs, menu returns" launch flow are **Spruce-specific**; the A30 has several
  other GUIs (stock firmware, other front-ends), and none of those have been
  tested — this release is not expected to drop into them unchanged.
- A Sunshine host reachable on the LAN (2026 web UI pairing; older Sunshine uses
  the simpler PIN-only page).
- Wi-Fi on the A30 (2.4 GHz only). SSH is no longer needed for install or pairing.

## Hardware notes

- Miyoo A30: Allwinner A33, 4x Cortex-A7 (240 MHz - 1.344 GHz), Mali-400 MP2,
  512 MB RAM, 2.8" 480x640 panel, RTL8188FU 2.4 GHz Wi-Fi, 2600 mAh battery.
- Spruce 4.7.0 rootfs is read-only squashfs + glibc 2.23 (armhf hardfloat); the
  microSD (FAT32) is mounted at `/mnt/SDCARD`.
- The Allwinner A33 has a Cedar VE (H.264 up to 1080p). `-platform cedar` decodes
  on it (libvdecoder/libVE/libvideoengine/libawh264, shipped in `stream/libs/`) and
  renders through the same SDL2 path; `-platform sdl` is the ffmpeg software path.
  Keep the stream small anyway (480x640 native, 30 fps, 2-4 Mbps): the SDL/Mali
  renderer and the A7 cores are still the limit.

## Build recipe

Built on x86_64 with podman + qemu-user-static. The container is an armhf
Debian stretch rootfs (`deb archive.debian.org`), because it is the newest
Debian whose glibc (2.24) still works on the device's 2.23, and it has ffmpeg 3.2
(new enough for moonlight's `avcodec_send_packet` / `avcodec_receive_frame` API
usage).

```sh
podman run --arch arm/v7 -d --name mlbuild \
  -v "$PWD/src:/src:z" -v "$PWD/out:/out:z" -v "$PWD/build:/scripts:z" \
  debian:stretch sleep infinity

# 0. src/moonlight-embedded: git clone --depth 1, submodules, then both patches
#    git submodule update --init --recursive --depth 1
#    git apply "$REPO/patches/moonlight-embedded-a30.patch"
#    git apply "$REPO/patches/moonlight-embedded-cedar.patch"
#    src/ytcedar/cedar/{include,lib}: the Allwinner CedarX headers and the four
#    vendor .so (libvdecoder, libVE, libvideoengine, libawh264), copied from a
#    dirtyjobs/a30-youtube release (App/YouTubeA30/lib) or MiniFin-a30. They are
#    not committed here; the .so ship in the release zip.
# 1. deps + moonlight + initial lib bundle
podman exec mlbuild bash /scripts/build.sh

# 2. curl 8.11.1 against OpenSSL 1.1 (stretch's libcurl is built against
#    OpenSSL 1.0.2 with CURL_OPENSSL_3 symbol versions, which collides with
#    moonlight's OpenSSL 1.1; see notes/why-custom-curl.md)
curl -O https://curl.se/download/curl-8.11.1.tar.gz && cp curl-8.11.1.tar.gz src/
podman exec mlbuild bash /scripts/build_curl.sh

# 3. relink moonlight against the new curl (also -DENABLE_CEDAR=ON: needs the Cedar
#    headers/libs at src/ytcedar/cedar/{include,lib}; the four .so are staged to out/libs)
podman exec mlbuild bash /scripts/rebuild_moonlight.sh

# 4. package the release tree (stream/ + App/MoonlightA30/ + README.txt) + zip
python3 scripts/make_release.py out release moonlight-a30-vX.Y.Z.zip

# Optional: synthetic bench (bench/ from this repo copied to src/bench)
podman exec mlbuild bash /src/bench/build_bench.sh
```

`scripts/make_release.py` takes the launch script, config and icon from
`device/` so the zip can never drift from what is committed.

### Patches

`patches/moonlight-embedded-a30.patch` (applies to upstream `4211b71`):

1. `src/input/evdev.c` — define `input_event_sec` / `input_event_usec` as
   `time.tv_sec` / `time.tv_usec` when the kernel headers are older than the
   names upstream expects (stretch's `linux-libc-dev` 4.9 has `time`).
2. `src/input/sdl.c` — fix an upstream typo in the `!SDL_VERSION_ATLEAST(2, 0, 9)`
   haptic block (`haptic` was never declared); only old-SDL builds hit it.
3. `src/sdl.c`, `src/sdl.h`, `src/main.c` — make the SDL renderer honour
   `-rotate` (upstream ignores it): the window is sized from the display mode,
   and the frame is drawn with `SDL_RenderCopyEx` at `360 - rotate` into an
   aspect-fit rect. On the A30 `-rotate 90`; needed for the portrait panel.

`patches/moonlight-embedded-cedar.patch` (applies on top, same upstream `4211b71`):
adds `ENABLE_CEDAR` to CMake, `-platform cedar` (`platform.c/.h`, `main.c`,
`video.h`) and `src/video/cedar.c` — a Cedar VE H.264 decoder renderer that opens
the `/dev/cedar_dev` decoder via CedarX, requests YV12 output directly, copies the
planes into YV12 buffers and pushes the same `SDL_USEREVENT` frame events the
ffmpeg path does, so the SDL renderer and `-rotate` are untouched. It also resets
the decoder and returns `DR_NEED_IDR` when the VE stops producing pictures (8 AUs
without a frame after a bad/lost unit). Build with `-DENABLE_CEDAR=ON`; the four
Cedar libraries (Allwinner vendor binaries) ship in `stream/libs/`.

### Installing on the device

The FAT32 card can't hold symlinks, so the SONAME links of the two in-tree
libraries are duplicated as real files:

```
/mnt/SDCARD/stream/bin/moonlight
/mnt/SDCARD/stream/libs/...        # ~133 .so files, including libgamestream.so.{2.7.1,4},
                                   # libmoonlight-common.so.{2.7.1,4}, libcurl.so.4
                                   # and the Cedar libs (libvdecoder, libVE,
                                   # libvideoengine, libawh264)
```

Run with:

```sh
cd /mnt/SDCARD/stream/bin
LD_LIBRARY_PATH=/mnt/SDCARD/stream/libs ./moonlight help
```

For development, files are pushed to the A30 by serving a directory on the PC
(`python3 -m http.server 8005`) and fetching from the device with Spruce's curl
(`/mnt/SDCARD/spruce/bin/curl`); the release itself is just the zip copied onto
the SD card.

## Prior art

- [moonlight-embedded](https://github.com/moonlight-stream/moonlight-embedded) —
  the upstream client this is built from (2.7.1); the SDL renderer there ignores
  `-rotate`, hence the patch in `patches/`.
- [LizardByte/Sunshine](https://github.com/LizardByte/Sunshine) — the host side.
- [Zandengoff/MiniFin-a30](https://github.com/Zandengoff/MiniFin-a30) — the Cedar VE
  decoder wrapper in `src/video/cedar.c` is lifted from their `player/`
  (`video_cedar.c`, GPL-2.0-or-later). Thanks for working out the A30 Cedar pieces.
- [dirtyjobs/a30-youtube](https://github.com/dirtyjobs/a30-youtube) — `ytcedar/`, the
  sibling Cedar player this port borrows its access layer and Cedar libs from.
- [spruceUI/Moonlight-spruce](https://github.com/spruceUI/Moonlight-spruce) — Spruce's
  own cross-compiled moonlight builds (64-bit `aarch64`; the reason a 32-bit build
  was needed for the A30).
- [spruceOS App/Moonlight `port.json` (PortMaster "Moonlight New" by JanTrueno)](https://github.com/spruceUI/spruceOS/blob/Development/App/Moonlight/ports/moonlightnew/port.json) —
  its `arch: ["aarch64"]` gate and device list is what excludes the A30.
- XK9274's Moonlight client for the 32-bit Miyoo Mini Plus (OnionOS) — the same
  32-bit ARM class on a weaker SoC, proving software-decoded streaming works on
  Miyoo hardware. (The original `XK9274/moonlight-app-miyoo` repo is gone/renamed;
  a [fork](https://github.com/AlexManev/moonlight-app-miyoo) and the
  [Miyoo Mini Ports entry](https://producdevity.github.io/MiyooMini-Ports/port/moonlight/)
  are still up.)
- [Ducky Obrien — Streaming PC Games to Your Miyoo Mini Plus (w/ Moonlight & Sunshine)](https://duckyobrien.com/2024/02/28/streaming-pc-games-to-your-miyoo-mini-plus-w-moonlight-sunshine/)
  ([video](https://www.youtube.com/watch?v=VbKkk6Hv04k)) — the practical guide
  that went with it.
- A30 hardware/quirks references used while chasing the power, charging and
  SD-card traps: [RetroCompass A30 troubleshooting](https://retrocompass.web.app/en/miyoo/a30/troubleshooting)
  and [Miyoo technical solutions](https://lomiyoo.com/pages/technical-solutions).
- No published report of Moonlight on the Miyoo A30 itself, as of Dec 2026.

## Licence

**GPL-3.0** — see `LICENSE`. This project is a patched build of
[moonlight-embedded](https://github.com/moonlight-stream/moonlight-embedded), which
is GPLv3, so the patch, the combined binary in the release, and the launcher
scripts here are all released under the same licence. That means anyone can use,
modify, redistribute and sell it, as long as derivatives stay GPLv3 and the
source is made available (this repo is the source for the binary).

`src/video/cedar.c` is based on MiniFin-a30 (GPL-2.0-or-later), which is
compatible with this project's GPL-3.0.

The bundled third-party libraries in the release zip (ffmpeg, OpenSSL, libcurl,
SDL2, libevdev, libopus, libgamestream, the Allwinner Cedar libs
`libvdecoder/libVE/libvideoengine/libawh264`, ...) remain under their own
licences.

## Notes

- Host side used for testing: Sunshine on a Linux PC with `capture = wlr` and a
  headless sway session (`WLR_BACKENDS=headless`, 1920x1200). Pairing needs
  Sunshine's web UI PIN page or `POST /api/pin`.
- Device SSH is for development/debugging only — installing, pairing and streaming
  from the app need no SSH. For a shell: `root@<a30-ip>` via dropbear prompts for the
  device password on every call; `authorized_keys` does not persist (root's home is
  on the read-only squashfs rootfs).
- Cedar bench: `bench/cedarbench.c` + `bench/build_bench.sh` (feed an Annex-B clip
  into the Cedar or ffmpeg decoder path through the real SDL renderer; `-m cedar`
  / `-m sdl`). `CEDAR_STATS=1` makes moonlight print a one-line Cedar timing
  summary at stream cleanup. The launch flow matters: streaming over SSH while
  Spruce's PyUI is still running makes the screen flicker between stream and menu
  (PyUI still owns the framebuffer) — launch from the Apps menu.
