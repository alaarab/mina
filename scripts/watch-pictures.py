#!/usr/bin/env python3
"""Take pictures of the watch app in a watch simulator, without a phone.

    watch-pictures.py MinaWatch.app FOLDER [SECONDS]

The app is a Debug build; `Pose` in MinaWatchApp.swift has the states. All of it, the
start of the simulator too, ends after SECONDS (120), with the pictures there are by
then: this is to look at the watch, and never a reason for a run to fail or to wait.
The most telling ones come first. It prints when each came, to see what the time went to.
"""
import json
from pathlib import Path
import re
import subprocess
import sys
import time

BUNDLE = "com.alaarab.mina.watchkitapp"
PICTURES = ["fed", "asleep", "two -largest", "amount", "viewonly", "asleep -dimmed", "fed -largest", "old", "failed", "sending", "two", "queued", "nursing", "nothing", "setup"]


def smallest_watch(devices):
    """Of the newest watchOS, the watch with the least room: (its id, its name)."""
    found = []
    for runtime, watches in devices.items():
        version = re.search(r"\.watchOS-([\d-]+)$", runtime)
        for watch in watches if version else []:
            size = re.search(r"\((\d+)mm\)", watch["name"])
            if size and watch.get("isAvailable"):
                found.append(([-int(n) for n in version.group(1).split("-")], int(size.group(1)), watch["udid"], watch["name"]))
    return min(found)[2:] if found else None


def main(app, folder, seconds=120):
    started = time.monotonic()

    def simctl(*arguments):
        left = seconds - (time.monotonic() - started)
        if left <= 0:
            raise subprocess.TimeoutExpired("simctl " + arguments[0], seconds)
        return subprocess.run(["xcrun", "simctl", *arguments], check=True, capture_output=True, text=True, timeout=left).stdout

    def say(what):
        print(f"{time.monotonic() - started:5.0f} s  {what}", flush=True)

    folder.mkdir(parents=True, exist_ok=True)
    taken, watch = 0, None
    try:
        watch = smallest_watch(json.loads(simctl("list", "devices", "available", "--json"))["devices"])
        if not watch:
            print("::notice::No watch simulator on this Mac, so no pictures of the watch.")
            return 0
        say(f"starting {watch[1]}")
        simctl("bootstatus", watch[0], "-b")
        say("started")
        simctl("install", watch[0], str(app))
        say("installed")
        for picture in PICTURES:
            simctl("launch", "--terminate-running-process", watch[0], BUNDLE, "-state", *picture.split())
            # The first start of an app takes longer to draw.
            time.sleep(2 if taken else 6)
            simctl("io", watch[0], "screenshot", str(folder / f"{taken + 1:02} {picture}.png"))
            taken += 1
            say(picture)
    except subprocess.TimeoutExpired as late:
        print(f"::notice::The time was up at '{late.cmd if isinstance(late.cmd, str) else ' '.join(late.cmd[1:3])}': {taken} of {len(PICTURES)} pictures of the watch.")
    except (subprocess.CalledProcessError, OSError, ValueError, KeyError) as error:
        print(f"::notice::{taken} of {len(PICTURES)} pictures of the watch: {error} {(getattr(error, 'stderr', '') or '').strip()}")
    finally:
        if watch:
            subprocess.Popen(["xcrun", "simctl", "shutdown", watch[0]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]), Path(sys.argv[2]), *map(float, sys.argv[3:4])))
