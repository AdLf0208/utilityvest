#!/usr/bin/env python3
"""Craft one leather->iron vest upgrade in a real 26.3 crafting table.

Called by tools/e2e-upgrade.sh with the open game's control socket. Slots
100..108 are the 3x3 grid (row-major) and 200 the result, as craft_check.py
uses. The iron pattern is " a "/"aba"/" a " with a=iron_ingot and b=the
leather vest already loaded in the inventory; the taken result is clicked
into the inventory (slot 9) exactly as craft_check.py does for its recipes.
"""
import json
import subprocess
import sys


def main():
    sock, ctl, x, y, z = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]

    def run(*args):
        out = subprocess.run([ctl, "--socket", sock, *args], text=True, capture_output=True)
        try:
            return json.loads(out.stdout)
        except json.JSONDecodeError:
            raise SystemExit(f"ctl {' '.join(args)}: {out.stdout}{out.stderr}")

    def wait(ticks=4):
        run("wait", str(ticks))

    def slots():
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"no menu is open: {screen}")
        return screen["slots"]

    def find(item):
        for slot in slots():
            if slot.get("item") == item:
                return slot["slot"]
        raise SystemExit(f"missing {item} in the inventory")

    def place(item, targets):
        slot = find(item)
        run("click-slot", str(slot))
        wait(1)
        for target in targets:
            run("click-slot", str(target), "right")
            wait(1)
        run("click-slot", str(slot))
        wait(2)

    try:
        run("close")
    except SystemExit:
        pass
    wait(5)
    run("setblock", x, y, z, "minecraft:air")
    run("setblock", x, y, z, "minecraft:crafting_table")
    wait(2)
    run("command", f"tp @s {float(x) - 0.5} {y} {float(z) + 0.5}")
    wait(3)
    # The table's menu can lag the interact reply (screen readback is one step
    # behind) or the click can be swallowed right after a previous screen
    # closes - measured as a hosted flake in run 50468737768 where the next
    # read saw no menu at all, and again in run 50790847785 where the leftover
    # inventory screen (it has slots too) passed the old check and then closed.
    # Require the crafting table's own title and retry the interact otherwise,
    # closing a stale screen between attempts.
    def title_of(screen):
        title = screen.get("title")
        if isinstance(title, str):
            return title
        if isinstance(title, list):
            return "".join(part.get("text", "") for part in title if isinstance(part, dict))
        return ""

    screen = None
    for attempt in range(1, 4):
        print(f"interact ({attempt}):", run("interact", x, y, z))
        wait(5)
        screen = run("screen")
        if "slots" in screen and title_of(screen) == "Crafting":
            break
        try:
            run("close")
        except SystemExit:
            pass
        wait(3)
    else:
        raise SystemExit(f"the crafting table menu did not open: {screen}")

    place("minecraft:iron_ingot", ["101", "103", "105", "107"])
    place("utilityvest:leather_utility_vest", ["104"])

    got_item, got_count = None, 0
    for slot in slots():
        if slot["slot"] == 200:
            got_item, got_count = slot.get("item"), slot.get("count", 0)
    print(f"upgrade result -> {got_item} x{got_count}")
    if got_item != "utilityvest:iron_utility_vest" or got_count != 1:
        print(f"FAIL: expected utilityvest:iron_utility_vest x1, got {got_item} x{got_count}")
        return 1
    run("click-slot", "200")
    wait(5)
    run("click-slot", "9")
    wait(3)
    made = run("inventory")["counts"].get("utilityvest:iron_utility_vest", 0)
    print(f"  iron vest reached inventory: {made}")
    if made < 1:
        print("FAIL: the crafted iron vest did not reach the inventory")
        return 1
    print("PASS: leather->iron upgrade crafted and taken into the inventory")
    return 0


if __name__ == "__main__":
    sys.exit(main())
