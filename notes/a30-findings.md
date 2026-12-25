# A30 findings (2026-12-25)

Everything below was learned on the actual Miyoo A30 (Spruce 4.7.0) against Sunshine
on the Sunshine host (2026 build, capture=wlr, headless sway 1920x1200).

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

  This lets the stream run silently (harmless `Invalid CTL hw:0` warnings). Next
  step for real audio: stop PyUI's audio or launch moonlight as a PyUI app so PyUI
  releases the device.
- **Display orientation is still wrong / letterboxed.** Panel is 480x640 portrait
  (Spruce rotates the UI via `DISPLAY_ROTATION=270`); a 640x480 stream renders as
  480x360 with black bands top/bottom (verified by fbgrab: uniform host sway
  background `#101014` in the middle). Next: try `DISPLAY_ROTATION=270` in the
  environment (Spruce SDL2 honours it for PyUI), or a 480x640 stream mode.
- `-viewonly` was used to skip the gamepad mapping requirement; without it the
  embedded (non-SDL) platforms need `-mapping <file>` (SDL platform handles its own
  controllers via SDL GameController DB).
- `moonlight` stdout is block-buffered over ssh without a tty; use `ssh -tt` (or our
  helper's `SSH_PTY=1`) to see the debug log live.

## Left to do

- Rotation fix (see above) and input (SDL gamepad mapping / `-mapping`).
- Free the audio device for audible sound (or accept silent + host audio via
  `-localaudio`).
- Package as a PyUI app (`/mnt/SDCARD/App/MoonlightA30/` with `config.json` including
  `MIYOO_A30`, launch script setting `ALSA_CONFIG_PATH`, `LD_LIBRARY_PATH`,
  `-keydir`, stopping/starting PyUI the way Spruce expects).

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
- `app.txt` on the card selects the Sunshine app (`A30 (4:3)`); `rotate.txt`
  selects the rotate value (90).
- **Audio works via real ALSA** from the menu: earlier `Device or resource busy`
  only happened when moonlight was started over SSH while PyUI held
  `/dev/snd/pcmC0D0p`. `alsa-null.conf` remains as a silent fallback.
- **Exit combo on the A30**: START + SELECT + L1 + R1 (the "Play" button in
  moonlight docs is SDL's START, not the A30's MENU). If it doesn't catch,
  killing the `moonlight` process over SSH returns cleanly to the Spruce menu.
- Host side: Sunshine on Cybertron (host PC) (2026 build, capture=wlr) run for testing as a
  user unit `ml-test` (sway headless + sunshine) rather than the system
  `game-stream` unit, because the Tessel desktop session holds seatd's seat.
  Restoring the original Sunshine web password after testing is a matter of
  copying `username`/`salt`/`password` back from `sunshine_state.json.bak-*`
  while keeping the `root.named_devices` list (the A30 pairing is in there).

## Scope

The app packaging, `/mnt/SDCARD/spruce/a30/sdl2` SDL2 and the Spruce app launch flow are Spruce 4.7.0 specific. Other A30 GUIs/firmwares are untested and not expected to work without adapting paths and app registration.

## App picker (v0.1.1, tested on the A30 2026-12-25)

On launch the app now runs `moonlight list <host>`, builds an option-list JSON
(`/mnt/SDCARD/stream/moonlight-apps.json`) and shows it through Spruce's
`start_pyui_message_writer` + `display_option_list` (the mechanism App/BootLogo
uses). The pick is written by PyUI to `/mnt/SDCARD/App/PyUI/selection.txt`,
is saved to `app.txt` (and moved to the first row next time), and the stream
starts with it. B writes `EXIT` and returns to the menu. If `moonlight list`
fails (host down) it falls back to `app.txt` / `Desktop`.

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
