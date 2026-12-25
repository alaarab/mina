#!/usr/bin/env python3
"""Run a command, and stop it once it has said nothing for too long.

    watch-output.py SECONDS COMMAND [ARGUMENT…]

Exits as the command does, or with 75 if it was stopped. For xcodebuild: when the
simulator's home screen crashes under the tests, it waits for good and says nothing,
once for the 33 minutes until the job was over. A test that fails, or takes long
and says so, is never stopped by this.
"""
import os
import signal
import subprocess
import sys
import threading
import time

STOPPED = 75


def main(seconds, command):
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
    heard, stopped = [time.monotonic()], threading.Event()

    def watch():
        while process.poll() is None:
            if time.monotonic() - heard[0] > seconds:
                stopped.set()
                for how in (signal.SIGTERM, signal.SIGKILL):
                    try:
                        os.killpg(process.pid, how)
                        process.wait(timeout=10)
                    except ProcessLookupError:
                        return
                    except subprocess.TimeoutExpired:
                        continue
                return
            time.sleep(min(seconds / 4, 1))

    threading.Thread(target=watch, daemon=True).start()
    for line in process.stdout:
        heard[0] = time.monotonic()
        sys.stdout.buffer.write(line)
        sys.stdout.buffer.flush()
    status = process.wait()
    if stopped.is_set():
        print(f"Stopped: nothing was said for {seconds:g} seconds.", flush=True)
        return STOPPED
    return status if status >= 0 else 128 - status


if __name__ == "__main__":
    sys.exit(main(float(sys.argv[1]), sys.argv[2:]))
