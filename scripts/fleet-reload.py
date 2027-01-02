#!/usr/bin/env python3
"""Preview or reload live Pi editors in Herdr Core, including local sessions."""

import argparse
import json
import os
import re
import subprocess
import sys
import time


IDLE = {"done", "idle"}
EXCLUDED = {"martin-vps", "martin-vps-us"}
RESOURCES = "keybindings, extensions, skills, prompts, themes, and context files"
ERRORS = (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError)


def hc(*args):
    return json.loads(subprocess.check_output(["hc", *args, "--json"], timeout=10,
                                              stderr=subprocess.PIPE))


def eligible(address, turn):
    info = hc("get", address)
    status = info.get("status") or {}
    return (info["state"] == "live" and info["turn"] == turn and info["reported"]
            and info["screen"] == "exact" and status.get("app") == "pi"
            and status.get("state") in IDLE)


def screen(address):
    data = hc("read", address)
    if not data["complete"] or data["how"] != "screen":
        raise ValueError("incomplete screen")
    return [line.rstrip() for line in data["text"].splitlines()]


def editor(lines, typed=False):
    # A scrolled transcript hides the new receipt. Preserve its position.
    if any("↓ Jump to latest message" in line for line in lines):
        return False
    # Match the deployed pi-powerline layout, including both editor borders.
    if typed:
        if len(lines) < 5 or not re.fullmatch(r"→ reload\s+Reload " + RESOURCES, lines[-2]):
            return False
        lines = lines[:-2] + lines[-1:]
    return (len(lines) >= 4 and lines[-4].startswith("─ ") and lines[-4].endswith("──")
            and lines[-3] == ("❯ /reload" if typed else "❯")
            and re.fullmatch("─{10,}", lines[-2]) is not None)


def reload_one(address, turn, apply):
    if not eligible(address, turn) or not editor(screen(address)):
        return "SKIP changed, draft or unknown editor"
    if not apply:
        return "READY"
    time.sleep(0.3)
    before = screen(address)
    if not editor(before) or not eligible(address, turn):
        return "SKIP editor or status changed"
    # hc send wraps commands in <hc> and rejects done with --if idle.
    hc("keys", address, *"/reload")
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        if editor(screen(address), typed=True):
            if eligible(address, turn) and editor(screen(address), typed=True):
                break
            return "FAILED changed before Enter, inspect editor"
        time.sleep(0.1)
    else:
        return "FAILED command not confirmed, inspect editor"
    hc("keys", address, "enter")
    deadline = time.monotonic() + 20
    receipt = " Reloaded " + RESOURCES
    loading = False
    while time.monotonic() < deadline:
        lines = screen(address)
        loading |= " Reloading " + RESOURCES + "..." in lines
        if editor(lines) and receipt in lines and (loading or lines.count(receipt) > before.count(receipt)):
            if hc("get", address)["turn"] != turn:
                return "FAILED turn changed during reload"
            return "RELOADED"
        time.sleep(0.15)
    return "FAILED no fresh reload confirmation"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="preview only (default)")
    mode.add_argument("--apply", action="store_true", help="type /reload into verified idle Pi editors")
    parser.add_argument("machines", nargs="*", help="Herdr machine names or local (default: all)")
    args = parser.parse_args()
    try:
        machines = {"local"}
        for machine in hc("machine", "ls")["machines"]:
            aliases = {str(machine.get(k, "")).lower().split("@")[-1].split(".")[0]
                       for k in ("name", "host", "target")}
            if not aliases & EXCLUDED:
                machines.add(machine["name"])
        if set(args.machines) - machines:
            parser.error("unknown or excluded machine")
        scope = set(args.machines) or machines
        inventory = hc("ls")
    except ERRORS as error:
        parser.exit(1, f"Cannot read Herdr inventory: {error}\n")
    failed = False
    for machine in inventory["machines"]:
        if machine["name"] in scope and machine["state"] != "connected":
            print(machine["name"], "UNAVAILABLE")
            failed = True
    for item in inventory["terminals"]:
        address = item["address"]
        if (address.rpartition("/")[0] or "local") not in scope or item.get("agent") != "pi":
            continue
        if address == os.getenv("HC_TERMINAL_ID"):
            result = "SKIP self"
        elif item["state"] != "live" or item.get("status") not in IDLE:
            result = f"SKIP {item.get('status')}"
        else:
            try:
                result = reload_one(address, item["turn"], args.apply)
            except ERRORS as error:
                result = f"FAILED {type(error).__name__}, inspect terminal"
        print(address, result, flush=True)
        failed |= result.startswith("FAILED")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
