# A30 findings (2026-12-25)

Everything below was learned on the actual Miyoo A30 (Spruce 4.7.0) against Sunshine
on `sunshine-host` (2026 build, capture=wlr, headless sway 1920x1200).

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
