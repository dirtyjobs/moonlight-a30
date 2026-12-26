# A30 findings (2026-12-25)

> Chronological engineering log: later sections supersede earlier ones (marked
> "Superseded" where noted). README.md is the current-state summary.

Everything below was learned on the actual Miyoo A30 (Spruce 4.7.0) against Sunshine
on the test host PC (2026 build, capture=wlr, headless sway 1920x1200).

## Pairing

- **`-keydir` must be a writable path on the card.** Without it moonlight's default
  key dir is `$HOME/.cache/moonlight` (`/root/.cache/...`), the rootfs is read-only
  squashfs, `load_unique_id`/`load_cert` fails and the only symptom is
  `Can't connect to server <ip>` (no network traffic). Use
  `-keydir /mnt/SDCARD/stream/keys`.
- First run generates a client certificate (RSA 2048 via LiGenerateCertificate) which
  took ~30 s on the A33.
- **Sunshine 2026 pairing API needs a `pairing_id`.** `moonlight pair` posts the
  pairing request, then Sunshine lists it at `GET /api/pin` with a 32-hex `id`
  (`{"pairings":[{"address":"...","id":"...","name":"roth"}]}`). Submit with:

  ```sh
  curl -sk -u <user>:<pass> https://<host>:47990/api/pin        # read id
  curl -sk -u <user>:<pass> -X POST https://<host>:47990/api/pin \
    -H 'Content-Type: application/json' \
    -d '{"pairing_id":"<id>","pin":"<4-digit PIN moonlight printed>","name":"MiyooA30"}'
  ```

  The old payload without `pairing_id` is rejected (400, "pairing_id must contain
  exactly 32 hexadecimal characters"). A stale pending session gives `409 A pairing
  session with this uniqueid already exists`; restart Sunshine to clear it.
  moonlight waits ~60 s for the PIN.
- Pairing works; `moonlight list <ip>` then shows Sunshine's app list. Pair data and
  the client cert live in the `-keydir` directory on the card and survive reboots.

## Streaming

Working command (first success, 2026-12-25):

```sh
cd /mnt/SDCARD/stream/bin
ALSA_CONFIG_PATH=/mnt/SDCARD/stream/alsa-null.conf \
LD_LIBRARY_PATH=/mnt/SDCARD/spruce/a30/sdl2:/mnt/SDCARD/stream/libs \
./moonlight -keydir /mnt/SDCARD/stream/keys -platform sdl \
  stream <sunshine-ip> -app Desktop -width 640 -height 480 -fps 30 -bitrate 3000 -codec h264
```

- **Use the Spruce SDL2 (`/mnt/SDCARD/spruce/a30/sdl2`), not the stretch one.** It has
  the Mali EGL/fbdev driver (`MALI_CreateWindow ... done`, `current_mode 480x640`).
  Stretch's libSDL2 finds no video driver and dies with `SDL: could not create window`.
- **Video decode is software (ffmpeg h264 decoder) via SDL + Mali renderer.** At
  640x480@30, 3000 kbps it used ~65% of one Cortex-A7 core (31% of the whole 4-core
  system in top, 258 user ticks per 2 s). Frame stream starts immediately; Sunshine
  reported normal 2.4 ms frame processing.
- **Audio fails with the device busy** (`ALSA: Couldn't open audio device: Device or
  resource busy`) because PyUI (`MainUI`) holds `/dev/snd/pcmC0D0p` open. Workaround:
  ALSA null default device via `ALSA_CONFIG_PATH`:

  ```
  pcm.!default { type null }
  ctl.!default { type hw card 0 }
  ```

  This lets the stream run silently (harmless `Invalid CTL hw:0` warnings). *(Superseded:
  from the Apps menu the real ALSA device works — see "Working setup" below; the
  null config remains as a fallback.)*
- **Display orientation is still wrong / letterboxed.** *(Superseded — fixed by the
  SDL rotation patch + `-rotate 90`; Sunshine app "A30 (4:3)" removes the bars; see
  "Working setup" below.)* The first 640x480 stream rendered as 480x360 with black
  bands top/bottom (verified by fbgrab on the host sway background `#101014`).
- `-viewonly` was used to skip the gamepad mapping requirement; without it the
  embedded (non-SDL) platforms need `-mapping <file>` (SDL platform handles its own
  controllers via SDL GameController DB).
- `moonlight` stdout is block-buffered over ssh without a tty; use `ssh -tt` (or our
  helper's `SSH_PTY=1`) to see the debug log live.

## Left to do (at the time; all resolved below)

- Rotation fix and input: resolved — rotation patch + `-rotate 90`; SDL handles the
  pad itself (no `-mapping` needed on the SDL platform).
- Free the audio device: resolved — real ALSA works when launched from the Apps menu.
- Package as a Spruce app: done — `/mnt/SDCARD/App/MoonlightA30/` (see `device/`).

## Working setup (2026-12-25)

All of the above iterated to a fully working A30 stream:

- **Device app**: `/mnt/SDCARD/App/MoonlightA30/` — `config.json` (label "Moonlight",
  `devices:["MIYOO_A30"]`) and `launch.sh` (copies in `device/`). Launched from
  Spruce's Apps menu: PyUI exits, principal.sh runs launch.sh with the screen and
  sound device free, PyUI returns when moonlight exits.
- **Rotation is a moonlight patch**: upstream SDL renderer ignores `-rotate`.
  The patch in `patches/moonlight-embedded-a30.patch` stores stream + display
  sizes, makes a panel-sized window, and draws with `SDL_RenderCopyEx` at
  `360 - rotate` with an aspect-fit destination rect. On the A30 **`-rotate 90`**
  (270 was upside down) and stream **640x480** -> fills the 480x640 panel exactly.
- **No bars / no stretch**: the host headless sway output is 16:10 (1920x1200),
  the panel is 4:3. A Sunshine app **"A30 (4:3)"** does
  `swaymsg -- output HEADLESS-1 mode --custom 1024x768@60Hz` in `prep-cmd`
  (`undo` restores 1920x1200@60Hz) and launches Steam Big Picture (same detached
  command as its tile). **The `--` is required** — without it swaymsg treats
  `--custom` as its own option and exits 1, which makes Sunshine refuse the
  launch ("Failed to start the specified application" in moonlight).
- `app.txt` on the card remembers the last Sunshine app picked (pre-selected next
  time); `rotate.txt` overrides the rotate value (default 90).
- **Audio works via real ALSA** from the menu: earlier `Device or resource busy`
  only happened when moonlight was started over SSH while PyUI held
  `/dev/snd/pcmC0D0p`. `alsa-null.conf` remains as a silent fallback.
- **Exit combo on the A30**: START + SELECT + L1 + R1 (the "Play" button in
  moonlight docs is SDL's START, not the A30's MENU). If it doesn't catch,
  killing the `moonlight` process over SSH returns cleanly to the Spruce menu.
- Host side during testing: Sunshine on the test host PC with `capture = wlr`,
  run as a transient user unit (sway headless + sunshine) rather than the host's
  normal system streaming unit, because the desktop session held seatd's seat.
  (Done: original Sunshine web password restored; the `MiyooA30` pairing kept.)

## Scope

The app packaging, `/mnt/SDCARD/spruce/a30/sdl2` SDL2 and the Spruce app launch flow are Spruce 4.7.0 specific. Other A30 GUIs/firmwares are untested and not expected to work without adapting paths and app registration.

## App picker (v0.1.1, tested on the A30 2026-12-25)

On launch the app now runs `moonlight list <host>`, builds an option-list JSON
(`/mnt/SDCARD/stream/moonlight-apps.json`) and shows it through Spruce's
`start_pyui_message_writer` + `display_option_list` (the mechanism App/BootLogo
uses). The pick is written by PyUI to `/mnt/SDCARD/App/PyUI/selection.txt`,
is saved to `app.txt` (and moved to the first row next time), and the stream
starts with it. B writes `EXIT` and returns to the menu. (In v0.2 the failure
path changed: discovery errors now show a message on screen instead of silently
falling back.)

## v0.2 launcher: auto-discovery + on-screen pairing (tested 2026-12-25)

`device/launch.sh` no longer needs `HOST` edited or an SSH pairing step:

- **Discovery**: scans the A30's /24 for port 47989 (`curl -m 1` per host, batches of
  24 background curls, whole scan ~15 s), saves the pick in `host.txt`, shows an
  option list if several answer. `PS:` the scan runs in a **subshell** — a bare
  `wait` in the main script also waits for Spruce's PyUI message-listener process
  (`start_pyui_message_writer`) and hangs forever.
- **Pairing**: if `moonlight list` says `You must pair with the PC first`, the
  script picks a random 4-digit PIN, shows it via `log_and_display_message`, and runs
  `moonlight -keydir ... -pin <PIN> pair <host>` (the `-pin` option lets moonlight
  use a PIN we chose, so there is nothing to parse out of buffered stdout). Up to 3
  attempts, then it re-lists.
- **Pitfall**: sourcing `spruce/scripts/helperFunctions.sh` **resets
  `LD_LIBRARY_PATH`** to Spruce's default. Source it first, then export our
  `spruce/a30/sdl2:stream/libs` path — otherwise `moonlight` fails with
  `libgamestream.so.4: cannot open shared object file`, which looks like "host
  unreachable".
- **Sunshine CSRF**: the PIN POST is checked against `csrf_allowed_origins` when
  that option is set in `sunshine.conf`. The URL the user opens (e.g.
  `https://<sunshine-ip>:47990`) must be in that list or Sunshine answers with a
  CSRF error and the web UI reports "Pairing Failed: Check if the PIN is typed
  correctly" even though the PIN is right. Default Sunshine installs without the
  option are fine.


## Cedar VE hardware decode (v0.3 dev, tested on the A30 2026-12-25)

`-platform cedar` (now the default in `device/launch.sh`) replaces ffmpeg's
software H.264 decode with the Allwinner VE through CedarX
(`libvdecoder/libVE/libvideoengine/libawh264` in `stream/libs/`; headers at
`src/ytcedar/cedar/include` on the build host, access layer lifted from
MiniFin-a30 / `ytcedar/video_cedar.c`).

- **VE outputs YV12 natively.** Setting `VConfig.eOutputPixelFormat =
  PIXEL_FORMAT_YV12` makes `RequestPicture()` return planar fmt 4 (640x480,
  stride 640, planes Y/V/U at the right offsets), which matches the SDL YV12
  texture. The MiniFin approach (`PIXEL_FORMAT_YUV_MB32_420` +
  `ConvertPixelFormat()` to NV21 + de-interleave) cost 10.3 ms/frame of CPU on
  the A33; the direct YV12 plane copy costs ~2 ms. The old path stays as a
  fallback if the picture format is MB32.
- **Bench** (`bench/cedarbench.c`, 640x480@30 High 3000k, 300 frames, same SDL
  renderer + `-rotate 90`, CPU = % of one A7 core over the 10 s run):
  | path | CPU | submit avg |
  |---|---|---|
  | `-m sdl` (ffmpeg software) | 82.3% | 22.9 ms |
  | `-m cedar` MB32 + ConvertPixelFormat | 72.3% | 13.6 ms |
  | `-m cedar` native YV12 (default) | 58.2% | 5.3 ms (decode ~2.7, copy 2.0, push 0.6) |
- **Live Sunshine stream** (640x480@30 3000k, app "A30 (4:3)", 10 s window
  sampled from `/proc/<pid>/stat`, launched through the real Spruce flow):
  cedar 41.2% of one core, 496/499 AUs decoded, submit 3.1 ms; `-platform sdl`
  54.5%. `CEDAR_STATS=1` prints `Cedar stream: N in, M out, ...` at cleanup.
- **DON'T stream over SSH while PyUI is running.** PyUI keeps drawing the
  framebuffer, so the screen flickers between the stream and the Spruce menu,
  and moonlight burns ~2x the CPU fighting for the fb (86.6% measured). The real
  launch flow (Apps menu, or `/tmp/cmd_to_run.sh` + closing MainUI, as principal.sh
  does) stops PyUI first; captures taken that way are clean and the CPU is 41%.
- **Stall watchdog.** One live run stalled after 57 frames: cedarc logged
  `H264CheckNewFrame: here1: the first slice of the frame is not 0` and then
  `DecodeVideoStream` kept returning success while `ValidPictureNum()` stayed 0
  forever. `cedar.c` now counts AUs with no output picture; after 8 it logs
  `Cedar: no picture for 8 AUs, resetting decoder`, calls `ResetVideoDecoder()`
  and returns `DR_NEED_IDR` so Limelight asks the host for a keyframe.
- **Flicker check in menu flow** (2026-12-25): `fbgrab` of `/dev/fb0` during a
  live cedar stream and during a live sdl stream both show the game picture
  (no Spruce UI) and the stream decodes ~30 fps.

- **Plane order (fixed in v0.3.1):** `SDL_UpdateYUVTexture` takes the planes in
  Y,U,V order whatever the texture format is (SDL swaps for its YV12 texture
  internally; the ffmpeg path passes AV_PIX_FMT_YUV420P data[0]=Y, data[1]=U,
  data[2]=V). Cedar's YV12 output has pData1=Cr(V), pData2=Cb(U), so those
  must land in the buffers handed to SDL as data[2]/data[1] respectively.
  Writing them in YV12 order gave a perfectly sharp stream with every red
  rendered blue (Cb/Cr swapped). Verified deterministically with a solid-red
  H.264 clip through `cedarbench -m cedar` + fbgrab: the fb read (255,0,0).
  The earlier testsrc2 colour-bar check could not catch it — swapped bars still
  look like a test pattern.
- **Black screen on reconnect = Sunshine `/resume`, not video.** `serverinfo`
  can keep `<currentgame>NNN</currentgame>` / `SUNSHINE_SERVER_BUSY` after the
  detached Steam app dies (e.g. Steam's SIGSEGV at 20:17 was followed by the
  next two connects showing the `#101014` swaybg): moonlight then calls
  `/resume` (see `gs_start_app` in libgamestream), which skips the app's
  `prep-cmd` and `detached` launch commands, so nothing restarts Steam and
  Sunshine captures the empty HEADLESS-1. Clear it with
  `moonlight -keydir ... quit <host>` (state goes back to
  `SUNSHINE_SERVER_FREE`, next stream issues `/launch` and `steam-stream`
  starts Steam again). A tracked `cmd` app (instead of detached-only) would
  let Sunshine notice the app exit itself.

## v0.3.2: first-run message while keys are generated (2026-12-25)

`gs_init()` generates the client certificate on the first moonlight command that
runs (`load_cert()`), which in the app flow is `moonlight list` inside `launch.sh`
— before the launcher had put anything on screen, so a fresh card was black for
the whole keygen. `device/launch.sh` now checks `keys/client.pem` before the list
call: if missing it starts the PyUI message writer and shows "Setting up for
first use - generating keys (about 30 s)..." while moonlight runs. Verified on
the A30 with the keys dir temporarily moved aside: the message appears
(fbgrab) instead of black, then the normal flow continues; keys restored.
