#!/usr/bin/env bash
# Filter-screen proof for Utility Vest (SDK package, 0.1.10) — gap 5, first screen.
#
# Upstream (`UVFilterMenu`/`UVFilterScreen`, opened by crouch-use or the GUI
# key): the filter slots hold one-count template copies; a click with a
# carried stack copies one item into the slot unconsumed, a vest is rejected
# with `ERROR_REJECTED` and the container closes, an empty cursor clears.
# At pin 11cd443 the server-built menu surface (`open_menu` + `menu_clicked`,
# which moves nothing by itself) carries exactly this: the GUI key (default
# R) sends `/utilityvest filters`, the mod opens its chest menu over the
# vest's filter half, and clicks execute the pure `filter_click` plan.
# This leg proves, in one game (leather vest, 1 bank, worn — so the anchor
# and its restore are exercised too):
#
#   1. `ctl key r tap` opens the filter screen (parsed `ctl menu`: carried
#      empty, no template in the menu's own slots >= 300).
#   2. Clicking the dirt inventory slot picks the whole stack onto the
#      cursor; clicking filter slot 300 writes a dirt x1 template and
#      leaves the cursor dirt x5 untouched (upstream's copy semantics —
#      no item is consumed or duplicated by setting a filter).
#   3. Clicking the inventory slot puts the cursor back down; closing the
#      menu restores the worn vest to body slot 41 (parsed inventory).
#   4. The restock key (X) now moves loose dirt 5 -> 0 and leaves stone
#      6 -> 6: the filter was set *through the screen*, no harness filter
#      command was sent anywhere in this leg.
#   5. Counterfactual: a fresh vest with an empty filter restocks both
#      (upstream empty-filter behaviour).
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-screen.sh
#   ... SELFTEST=screen     # inverted filtered assertion: the run MUST fail
#
# The End is used so ambient item entities cannot pollute the counts. The
# cleanup trap always prints EXIT:.
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PORT=$CLONE/ports/utilityvest
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-screen.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/screens-11cd443/e2e-screen-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestScreenE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-screen-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$SCRATCH/config"
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { echo "+ $*"; }
fail() { ctl logs --lines 30 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cnt() { ctl inventory | jq -r --arg i "$1" '.counts[$i] // 0'; }
chat() { ctl messages 40 | jq -r '.chat[]'; }
cmd() { ctl chat "/$1" >/dev/null; ctl wait 20; }
# The native menu's readback is `ctl screen` (slot ids: 0-8 hotbar, 9-35
# inventory, 300+ container) — `ctl menu` reports the player inventory only.
menu() { ctl screen; }
carried_item() { menu | jq -r '.carried.item // ""'; }
carried_count() { menu | jq -r '.carried.count // 0'; }
# Menu-own (filter) slots are the >= 300 ids in `ctl screen`; player-inventory
# slots are the rest. Both are parsed, never assumed by index arithmetic
# alone: the first filter slot id is read from the dump.
filter_slot_with() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot >= 300 and .item == $i)] | first | .slot // empty'; }
filter_slot_empty() { menu | jq -r '[.slots[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
inv_slot_with() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot < 300 and .item == $i)] | first | .slot // empty'; }
body_vest() {
    ctl inventory | jq -r '[paths(scalars) as $p | select($p[-1] == "item") | getpath($p)] | map(select(. == "utilityvest:leather_utility_vest")) | length'
}
dump_inv() { echo "  inventory[$1]: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item != null) | {slot, item, count}], equipment: (.equipment // {})}' 2>/dev/null)"; }

tap_key() {
    ctl key "$1" tap >/dev/null 2>&1 || true
    ctl wait 40
}

finish() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 2
    rm -rf "$SCRATCH" 2>/dev/null || true
    printf 'EXIT:%s\n' "$status" >> "$LOG"
    echo "EXIT:$status"
}
trap finish EXIT

say "launch (offscreen renderer, creative, The End)"
rm -f "$SOCK"
ctl launch --game "$GAME" --world "$WORLD" --seed 20261211 --creative --offscreen --wait --resources "$RES"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 16 minecraft:stone"
ctl command "kill @e[type=item]"
ctl wait 20

say "== setup: worn leather vest, loose dirt 5 + stone 6, NO filter set anywhere =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "could not wear the vest: $(chat | tail -3)"
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 5 ] || fail "setup: loose dirt is $(cnt minecraft:dirt), expected 5"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "setup: loose stone is $(cnt minecraft:stone), expected 6"
echo "  setup: dirt 5, stone 6, vest worn; harness has sent only wear (setup)"
dump_inv "setup"

say "== the GUI key (default R) opens the filter screen with no template =="
tap_key r
if ! ctl wait-for screen container --timeout 15 >/dev/null 2>&1; then
    echo "  short spelling r did not open a container screen; trying key.keyboard.r"
    tap_key key.keyboard.r
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "the GUI key did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
fi
ctl wait 10
echo "  screen at open: $(menu | jq -c '{carried, title: [.title[].text], own: [.slots[] | select(.slot >= 300) | {slot, item, count}]}' 2>/dev/null)"
[ "$(carried_item)" = "" ] || fail "cursor is not empty at menu open: $(carried_item) x$(carried_count)"
[ -z "$(filter_slot_with minecraft:dirt)" ] || fail "a dirt template is already in the filter before any click"
filter0=$(filter_slot_empty)
[ -n "$filter0" ] || fail "no empty filter slot in the open menu: $(menu | jq -c '.slots | length')"
echo "  filter slot ids start at $filter0; carried empty; no dirt template yet"

say "== click the dirt inventory slot: whole stack onto the cursor =="
dirt_slot=$(inv_slot_with minecraft:dirt)
[ -n "$dirt_slot" ] || fail "no inventory slot holding dirt in the screen dump: $(menu | jq -c '[.slots[] | select(.item != null) | {slot, item, count}]')"
echo "  dirt inventory slot in menu ids: $dirt_slot"
ctl click-slot "$dirt_slot" >/dev/null || fail "cannot click inventory dirt slot $dirt_slot"
ctl wait 20
echo "  after pickup: carried(client readback) $(carried_item) x$(carried_count), inventory dirt $(cnt minecraft:dirt)"
# Measured (probe2): the server extracts the slot stack onto the cursor at
# once (inventory dirt drops to 0), but the client cursor readback in
# `ctl screen` lags one click — it shows the dirt only after the next click
# syncs. Assert the server truth here; the cursor contents are asserted
# exactly, after the template click below.
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "pickup did not take the whole dirt stack off the inventory slot (dirt now $(cnt minecraft:dirt))"

say "== click filter slot $filter0: one dirt template written, cursor untouched =="
ctl click-slot "$filter0" >/dev/null || fail "cannot click filter slot $filter0"
ctl wait 20
template_count=$(menu | jq -r --argjson s "$filter0" '[.slots[] | select(.slot == $s)] | first | .count // 0')
template_item=$(menu | jq -r --argjson s "$filter0" '[.slots[] | select(.slot == $s)] | first | .item // ""')
echo "  filter slot $filter0 now: $template_item x$template_count; carried $(carried_item) x$(carried_count); inventory dirt $(cnt minecraft:dirt)"
[ "$template_item" = "minecraft:dirt" ] || fail "filter slot holds '$template_item', expected minecraft:dirt (screen: $(menu | jq -c '.slots[] | select(.slot >= 300)'))"
[ "$template_count" = "1" ] || fail "filter template is x$template_count, expected upstream's one-count copy x1"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "5" ] \
    || fail "setting the filter consumed or changed the cursor: $(carried_item) x$(carried_count), expected dirt x5 (copy semantics)"

say "== click the inventory slot again: cursor back down; close; vest restored worn =="
ctl click-slot "$dirt_slot" >/dev/null || fail "cannot click inventory slot $dirt_slot to put the cursor down"
ctl wait 20
# Same one-click client readback lag as the pickup (measured in probe2): the
# server truth is the inventory slot now holding the dirt again.
slot_dirt=$(menu | jq -r --argjson s "$dirt_slot" '[.slots[] | select(.slot == $s)] | first | .count // 0')
echo "  after put-down: inventory slot $dirt_slot holds x$slot_dirt (carried readback lags: $(carried_item) x$(carried_count))"
[ "$slot_dirt" = "5" ] || fail "put-down did not return the dirt stack to inventory slot $dirt_slot (holds x$slot_dirt)"
# `ctl inventory` still counts the lagging client cursor here (dirt reads
# x10: slot x5 + stale carried x5); the post-close counts below are the
# converged truth.
ctl close >/dev/null
ctl wait 20
body_n=$(body_vest)
echo "  after close: vests visible in inventory JSON: $body_n; dirt $(cnt minecraft:dirt), stone $(cnt minecraft:stone)"
dump_inv "after close"
# `ctl inventory` does not report body slot 41 at all: the setup dump above
# (vest worn, wear chat proven) has the identical shape — equipment {},
# vest absent from counts. So worn-ness is proven functionally by the next
# step: restock anchors the worn vest from body slot 41 and moves dirt only
# if the vest is really there carrying the screen-set filter. The anchor
# slot must however be clear of the vest in the reported inventory.
[ "$body_n" -eq 0 ] || fail "vest visible in inventory after close ($body_n): the worn anchor was not restored to body slot 41"
[ "$(cnt minecraft:dirt)" -eq 5 ] || fail "dirt after close is $(cnt minecraft:dirt), expected 5"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "stone after close is $(cnt minecraft:stone), expected 6"

say "== the screen-set filter now drives restock (X): dirt 5 -> 0, stone 6 -> 6 =="
tap_key x
if [ "$(cnt minecraft:dirt)" != "0" ]; then
    echo "  short spelling x did not restock; trying key.keyboard.x"
    tap_key key.keyboard.x
fi
dirt_after=$(cnt minecraft:dirt)
stone_after=$(cnt minecraft:stone)
restock_line=$(chat | grep "restocked" | head -1 || true)
echo "  screen-filter restock: dirt 5 -> $dirt_after, stone 6 -> $stone_after; chat: ${restock_line:-<none>}"
if [ "$SELFTEST" = "screen" ]; then
    # The screen-set filter restocks the dirt, so expecting it to stay must fail.
    [ "$dirt_after" -eq 5 ] || fail "SELFTEST: the screen-set filter restock moved dirt (5 -> $dirt_after), expected it unchanged"
else
    [ "$dirt_after" -eq 0 ] || fail "screen-set dirt filter did not restock the dirt (stayed $dirt_after)"
    [ "$stone_after" -eq 6 ] || fail "screen-set dirt filter restocked the stone too (6 -> $stone_after): the filter set through the screen is not dirt-only"
    echo "$restock_line" | grep -q "restocked 5" || fail "restock did not answer 'restocked 5': ${restock_line:-<none>}"
    echo "  screen filter proven: template written by clicks only, restock moved dirt 5 -> 0, stone 6 -> 6"
fi

say "== counterfactual: a fresh vest with an empty filter restocks both =="
cmd "utilityvest remove"
ctl command "clear @s"
ctl wait 10
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
ctl give minecraft:dirt 3 >/dev/null
ctl wait 2
ctl give minecraft:stone 2 >/dev/null
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 3 ] || fail "counterfactual setup: dirt is $(cnt minecraft:dirt), expected 3"
[ "$(cnt minecraft:stone)" -eq 2 ] || fail "counterfactual setup: stone is $(cnt minecraft:stone), expected 2"
tap_key x
if [ "$(cnt minecraft:dirt)" != "0" ]; then
    echo "  short spelling x did not restock; trying key.keyboard.x"
    tap_key key.keyboard.x
fi
echo "  empty-filter restock: dirt 3 -> $(cnt minecraft:dirt), stone 2 -> $(cnt minecraft:stone)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "empty filter did not restock the dirt (stayed $(cnt minecraft:dirt))"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "empty filter did not restock the stone (stayed $(cnt minecraft:stone)): upstream empty-filter matches everything"

echo "PASS: the R key opened the filter screen, clicks set a dirt x1 template without consuming the cursor, close restored the worn vest, restock moved dirt 5 -> 0 and left stone 6 -> 6, and an empty-filter vest restocked both; SELFTEST=screen inverts the filtered assertion"
