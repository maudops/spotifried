#!/usr/bin/env python3
"""The Live Activity extension as a Mac build made it, for builds without Xcode (WSL).

  scripts/prebuilt-extension.py harvest <ipa built with Xcode>
  scripts/prebuilt-extension.py check
  scripts/prebuilt-extension.py stamp <host Info.plist> <appex Info.plist>

harvest keeps the .appex and the widget's actions from Spotify's merged metadata in
extension/LiveActivity/prebuilt/, with the git blobs of the sources it was built from. Run it on an IPA
built from the current sources. check answers whether those sources are still the same, so a changed
widget is left out rather than shipped stale. stamp gives the appex the host app's bundle id and versions,
as build-extension.sh does.
"""
import json
import os
import plistlib
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PREBUILT = os.path.join(ROOT, "extension", "LiveActivity", "prebuilt")
NAME = "SpotifyGlassLiveActivity"
SOURCES = [
    "extension/LiveActivity/Info.plist",
    "extension/LiveActivity/LiveActivityWidget.swift",
    "tweak/Sources/Shared/LiveActivity/LiveActivityShared.swift",
    "tweak/Sources/Shared/LiveActivity/AppShortcuts.swift",
]


def blobs():
    return subprocess.run(["git", "-C", ROOT, "ls-files", "-s", *SOURCES], check=True, capture_output=True, text=True).stdout


def harvest(ipa):
    with zipfile.ZipFile(ipa) as z:
        names = z.namelist()
        app_dir = next(n for n in names if n.endswith(".app/") and n.count("/") == 2)
        appex = f"{app_dir}PlugIns/{NAME}.appex/"
        shutil.rmtree(PREBUILT, ignore_errors=True)
        for n in names:
            # The signature goes: cyan signs the IPA again.
            if n.startswith(appex) and not n.endswith("/") and "/_CodeSignature/" not in n:
                path = os.path.join(PREBUILT, f"{NAME}.appex", n[len(appex):])
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "wb") as f:
                    f.write(z.read(n))
        # The widget's intents are the mod's (SG...) among Spotify's own.
        merged = json.loads(z.read(f"{app_dir}Metadata.appintents/extract.actionsdata"))
        ours = {k: v for k, v in merged["actions"].items() if k.startswith("SG")}
        meta = os.path.join(PREBUILT, "app", "Metadata.appintents")
        os.makedirs(meta)
        with open(os.path.join(meta, "extract.actionsdata"), "w", newline="\n") as f:
            json.dump({**merged, "actions": ours}, f)
        with open(os.path.join(meta, "version.json"), "wb") as f:
            f.write(z.read(f"{app_dir}Metadata.appintents/version.json"))
    with open(os.path.join(PREBUILT, "sources"), "w", newline="\n") as f:
        f.write(blobs())
    print(f"    {NAME}.appex and {len(ours)} actions kept in {PREBUILT}")


def check():
    try:
        with open(os.path.join(PREBUILT, "sources"), newline="") as f:
            kept = f.read().replace("\r\n", "\n")
    except FileNotFoundError:
        return 1
    return 0 if kept == blobs() else 1


def stamp(host, plist):
    with open(host, "rb") as f:
        app = plistlib.load(f)
    with open(plist, "rb") as f:
        info = plistlib.load(f)
    info["CFBundleIdentifier"] = app["CFBundleIdentifier"] + ".liveactivity"
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        info[key] = app[key]
    with open(plist, "wb") as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)


if __name__ == "__main__":
    command, args = sys.argv[1], sys.argv[2:]
    if command == "harvest":
        harvest(*args)
    elif command == "check":
        sys.exit(check())
    else:
        stamp(*args)
