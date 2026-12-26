#!/usr/bin/env python3
"""Assemble the release tree (stream/ + App/MoonlightA30/ + README.txt) and zip it.

Usage:  python3 scripts/make_release.py <out_dir> <release_dir> [<zip_path>]

  <out_dir>       the build container's /out (bin/moonlight + libs/)
  <release_dir>   staging dir to fill (e.g. ~/build/moonlight-a30/release)
  <zip_path>      optional: write the zip there (FAT32-safe: symlinks materialised)

Launch/config/icon files are taken from device/ in this repo so the zip cannot
drift from what is committed.
"""
import os, shutil, sys, zipfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEV = os.path.join(REPO, "device")

README_TXT = """Moonlight (armhf) for the Miyoo A30 on Spruce 4.7.0
====================================================

What this is
------------
A 32-bit armhf build of moonlight-embedded 2.7.1 with a rotation patch, the
Allwinner Cedar VE hardware H.264 decoder (-platform cedar, default) and a
bundled lib set, packaged as a Spruce app. Spruce's own Moonlight port is
64-bit only and does not support the A30.

Requirements
------------
- Miyoo A30 only.
- Spruce 4.7.0 (spruceOS) on the A30 only. The app packaging, the SDL2 path
  /mnt/SDCARD/spruce/a30/sdl2 and the PyUI launch flow are Spruce-specific. The
  A30 has other GUIs/firmwares (stock, other front-ends) — untested, and this
  will not work in them without adapting paths and app registration.
- Sunshine host on the LAN; Wi-Fi on the A30 (no SSH needed).

Install
-------
1. Power off the A30 and put its microSD in your PC.
2. Copy the folders "stream" and "App" from this archive onto the card root,
   merging/overwriting. Result on the card:
      /mnt/SDCARD/stream/bin/moonlight
      /mnt/SDCARD/stream/libs/...           (bundle of .so files)
      /mnt/SDCARD/stream/alsa-null.conf
      /mnt/SDCARD/App/MoonlightA30/config.json
      /mnt/SDCARD/App/MoonlightA30/launch.sh
      /mnt/SDCARD/App/MoonlightA30/icon.png
3. Boot the A30, turn Wi-Fi on in Spruce Settings, and start Sunshine on a PC
   on the same network.
4. In Spruce: Apps -> Moonlight.
   - First use only: the client generates its key pair (~30 s on the A33) while
     the screen shows "Setting up for first use - generating keys (about 30 s)...".
   - It scans your network for Sunshine (~15 s; "Looking for Sunshine on your
     network..."). One host is picked automatically; several show a d-pad list.
     The pick is saved in /mnt/SDCARD/stream/host.txt.
   - First time only: the A30 generates its certificate (~30 s black screen),
     then shows  Pairing with <ip>: type PIN NNNN in Sunshine's web page
     (https://<ip>:47990). Open that page on the PC, go to PIN, type the PIN.
     NOTE: if Sunshine's sunshine.conf has a csrf_allowed_origins line, the
     address you open must be listed there or Sunshine rejects the PIN.
   - A d-pad list of Sunshine's apps appears (last pick first; B backs out).
     Pick one and it streams. Video is 640x480@30, H.264, 3 Mbps, rotated 90
     degrees to fill the A30 panel, hardware-decoded on the Cedar VE
     (-platform cedar; -platform sdl is the software fallback). Exit: hold
     START + SELECT + L1 + R1.

Optional: no black bars
------------------------
The A30 panel is 4:3. If your Sunshine captures a 16:10/16:9 desktop you get
thin bars. On a headless sway stack (like the one this was built for) add a
Sunshine app that switches the output to 4:3 for the stream, e.g. "A30 (4:3)"
with prep-cmd:
   do:   swaymsg -- output HEADLESS-1 mode --custom 1024x768@60Hz
   undo: swaymsg -- output HEADLESS-1 mode --custom 1920x1200@60Hz
(point app.txt at that app). On Windows/X11 the same idea works with your
display mode tool of choice.

Notes
-----
- Built and tested on one Miyoo A30 with Spruce 4.7.0 (December 2026).
  Spruce versions before 4.7.0 are untested.
- Only 2.4 GHz Wi-Fi (RTL8188FU). H.264 is decoded on the Cedar VE
  (-platform cedar); the software ffmpeg path is still available as
  -platform sdl. Start low and adjust WIDTH/HEIGHT/FPS/BITRATE.
- Keys and pairing live only in /mnt/SDCARD/stream/keys (generated per device).
- Log: /mnt/SDCARD/stream/moonlight-a30.log
- Source and build recipe: https://github.com/dirtyjobs/moonlight-a30
  moonlight-embedded is GPLv3; the Cedar decoder wrapper is based on
  MiniFin-a30 (GPL-2.0-or-later); bundled libraries are their respective
  licences.
"""

def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    out_dir, release_dir = sys.argv[1], sys.argv[2]
    zip_path = sys.argv[3] if len(sys.argv) > 3 else None

    if os.path.isdir(release_dir):
        shutil.rmtree(release_dir)
    bin_dir = os.path.join(release_dir, "stream/bin")
    libs_dir = os.path.join(release_dir, "stream/libs")
    app_dir = os.path.join(release_dir, "App/MoonlightA30")
    for d in (bin_dir, libs_dir, app_dir):
        os.makedirs(d)

    shutil.copy2(os.path.join(out_dir, "bin/moonlight"), os.path.join(bin_dir, "moonlight"))
    nlibs = 0
    for name in sorted(os.listdir(os.path.join(out_dir, "libs"))):
        src = os.path.join(out_dir, "libs", name)
        if os.path.islink(src):
            src = os.path.realpath(src)
        if os.path.isfile(src):
            shutil.copy2(src, os.path.join(libs_dir, name))
            nlibs += 1
    # FAT32 cannot hold symlinks: the SONAME links of the in-tree libs are real copies
    for base in ("libgamestream", "libmoonlight-common"):
        src = os.path.join(libs_dir, base + ".so")
        dst = os.path.join(libs_dir, base + ".so.4")
        if not os.path.exists(dst):
            shutil.copy2(src, dst)
    if not os.path.exists(os.path.join(libs_dir, "libcurl.so")):
        shutil.copy2(os.path.join(libs_dir, "libcurl.so.4"), os.path.join(libs_dir, "libcurl.so"))
    nlibs += 5

    shutil.copy2(os.path.join(DEV, "launch.sh"), os.path.join(app_dir, "launch.sh"))
    os.chmod(os.path.join(app_dir, "launch.sh"), 0o755)
    shutil.copy2(os.path.join(DEV, "config.json"), os.path.join(app_dir, "config.json"))
    shutil.copy2(os.path.join(DEV, "icon.png"), os.path.join(app_dir, "icon.png"))

    with open(os.path.join(release_dir, "stream/alsa-null.conf"), "w") as f:
        f.write("pcm.!default {\n    type null\n}\nctl.!default {\n    type hw\n    card 0\n}\n")
    with open(os.path.join(release_dir, "README.txt"), "w") as f:
        f.write(README_TXT)
    print("release tree ready:", release_dir, "(%d libs)" % nlibs)

    if zip_path:
        tmp = zip_path + ".tmp"
        with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as z:
            for root, dirs, files in os.walk(release_dir):
                for f in sorted(files):
                    p = os.path.join(root, f)
                    z.write(p, os.path.relpath(p, release_dir))
        os.replace(tmp, zip_path)
        print("wrote", zip_path, "%.1f MB" % (os.path.getsize(zip_path) / 1e6))

if __name__ == "__main__":
    main()
