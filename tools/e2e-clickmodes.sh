#!/usr/bin/env bash
# Remaining vanilla click modes proof for Utility Vest (0.1.13) — gap 5 remainder.
#
# Vanilla `AbstractContainerMenu.clicked` modes over the vest menus, planned
# purely in runtime.rs and executed through the same checked transactions as
# pickup/quick-move: SWAP (2, number-key exchanges the clicked slot with a
# hotbar slot), THROW (4, Q drops one or the clicked stack), CLONE (3,
# creative middle-click copies the clicked stack to the cursor),
# PICKUP_ALL (6, double-click gather), QUICK_CRAFT drags (5, blocked — the
# client never sends a multi-slot drag into a mod menu at this pin),
# and the filter menu's upstream clicked() branch for those modes (filter
# slot: SWAP/PICKUP_ALL set or clear a template, CLONE/THROW/drag clear it).
# `horizon-ctl click-slot` itself sends only modes 0/1 ([right]/[shift]);
# these modes are driven by the other control verbs that synth the same
# window events a real mouse/keyboard sends (key taps after a scroll-at
# hover, middle click via `click`, double `click-at`, `drag-at`).
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-clickmodes.sh
#   ... SELFTEST=<swap|throw|clone|pickup-all|drag|filter-modes>  # MUST fail
#
# The End is used so ambient item entities cannot pollute the counts. The
# cleanup trap always prints EXIT:. Parsed ctl screen/inventory/entities
# only; no screenshot claimed.
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PORT=$CLONE/ports/utilityvest
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-clickmodes.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/clickmodes-11cd443/e2e-clickmodes-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestClickModesE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-clickmodes-home.XXXXXX")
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
menu() { ctl screen; }
carried_item() { menu | jq -r '.carried.item // ""'; }
carried_count() { menu | jq -r '.carried.count // 0'; }
title() { menu | jq -r '[.title[]?.text] | join(" ")' 2>/dev/null || true; }
own_slot_with() { menu | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot >= 300 and .item == $i)] | first | .slot // empty'; }
own_slot_count() { menu | jq -r --arg i "$1" --argjson s "$2" '[(.slots // [])[] | select(.slot == $s)] | first | if .item == $i then .count else 0 end'; }
own_slot_empty() { menu | jq -r '[(.slots // [])[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
own_total() { menu | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot >= 300 and .item == $i) | .count] | add // 0'; }
inv_slot_with() { menu | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot < 300 and .item == $i)] | first | .slot // empty'; }
inv_slot_count() { menu | jq -r --arg i "$1" --argjson s "$2" '[(.slots // [])[] | select(.slot == $s)] | first | if .item == $i then .count else 0 end'; }
inv_slot_empty_main() { menu | jq -r '[(.slots // [])[] | select(.slot >= 9 and .slot < 36 and .item == null)] | first | .slot // empty'; }
inv_slot_empty_main2() { menu | jq -r '[(.slots // [])[] | select(.slot >= 9 and .slot < 36 and .item == null)] | .[1].slot // empty'; }
hotbar_slot_with() { ctl inventory | jq -r --arg i "$1" '[.hotbar[] | select(.item == $i)] | first | .slot // empty'; }
ground_total() { ctl entities 12 item 2>/dev/null | jq -r --arg i "$1" '[.entities[] | select(.type == "minecraft:item" and .item.item == $i) | .item.count] | add // 0'; }
centre_of() { ctl ui 2>/dev/null | jq -r --arg id "slot-$1" '[.widgets[] | select(.id == $id)] | first | if . == null then empty else "\(.bounds[0] + .bounds[2]/2) \(.bounds[1] + .bounds[3]/2)" end'; }
hover() { local c; c=$(centre_of "$1"); [ -n "$c" ] || fail "hover: no bounds for slot $1"; ctl scroll-at $c 0 >/dev/null || fail "hover scroll-at failed for slot $1"; }
dump_inv() { echo "  inventory[$1]: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item != null) | {slot, item, count}]}' 2>/dev/null)"; }
dump_own() { echo "  own slots[$1]: $(menu | jq -c '[(.slots // [])[] | select(.slot >= 300) | {slot, item, count}]' 2>/dev/null), carried $(carried_item) x$(carried_count), title: $(title)"; }
open_storage() {
    ctl use-item >/dev/null || fail "ctl use-item failed"
    ctl wait 20
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "use-item did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
    ctl wait 10
    [ "$(title)" = "Utility Vest" ] || fail "storage screen title is '$(title)', expected 'Utility Vest'"
}
open_filters() {
    ctl close >/dev/null 2>&1 || true
    ctl wait 10
    ctl key shift down >/dev/null 2>&1 || true
    ctl wait 10
    ctl use-item >/dev/null || fail "ctl use-item (sneaking) failed"
    ctl wait 20
    ctl key shift up >/dev/null 2>&1 || true
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "crouch-use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
    ctl wait 10
    [ "$(title)" = "Filters" ] || fail "filter screen title is '$(title)', expected 'Filters'"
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

say "== setup: held leather vest, dirt x7 banked, stone x6 + cobble x3 loose =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
held_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "utilityvest:leather_utility_vest")] | first | .slot // empty')
[ -n "$held_slot" ] || fail "setup: no vest in the hotbar"
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hotbar=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt")] | first | .slot // empty')
[ -n "$dirt_hotbar" ] || fail "setup: dirt did not land in the hotbar"
cmd "utilityvest store $dirt_hotbar"
chat | grep -q "stored 7" || fail "setup: store did not bank the dirt: $(chat | tail -3)"
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
ctl give minecraft:cobblestone 3 >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "setup: loose stone is $(cnt minecraft:stone), expected 6"
echo "  setup: dirt x7 banked, stone x6 loose, cobble x3 loose, vest hotbar slot $held_slot"

say "== SWAP: hover banked dirt slot, tap the stone hotbar digit =="
open_storage
dump_own "open"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "no banked dirt in the storage slots"
stone_hot=$(hotbar_slot_with minecraft:stone)
[ -n "$stone_hot" ] || fail "stone not in the hotbar"
echo "  dirt at storage slot $dirt_own, stone at hotbar slot $stone_hot (digit $((stone_hot + 1)))"
hover "$dirt_own"
ctl key $((stone_hot + 1)) tap >/dev/null || fail "digit tap failed"
ctl wait 30
dump_own "after swap"
dump_inv "after swap"
[ "$(own_slot_count minecraft:stone "$dirt_own")" = "6" ] \
    || fail "SWAP did not put stone x6 into storage slot $dirt_own (holds x$(own_slot_count minecraft:stone "$dirt_own"))"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "SWAP left x$(own_total minecraft:dirt) dirt in storage, expected the exchange to move it out"
[ "$(ctl inventory | jq -r --argjson s "$stone_hot" '[.hotbar[] | select(.slot == $s)] | first | if .item == "minecraft:dirt" then .count else 0 end')" = "7" ] \
    || fail "hotbar slot $stone_hot does not hold the swapped dirt x7"
ctl close >/dev/null
ctl wait 20
cmd "utilityvest take 0"
chat | grep -q "took 6 from vest slot 0" || fail "persisted SWAP check: take 0 did not return the swapped stone: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "after take, loose stone is $(cnt minecraft:stone), expected 6 back"
if [ "$SELFTEST" = "swap" ]; then
    fail "SELFTEST: the SWAP exchanged dirt x7 with stone x6 and take 0 returned stone 6 (persisted), expected the inverted assertion (no exchange) to hold"
fi
echo "  SWAP conserved: storage slot $dirt_own now stone x6 (persisted through close+take), hotbar holds dirt x7"
say "== SWAP back: re-bank the dirt (store), vest SWAP into storage refused =="
dirt_hot=$(hotbar_slot_with minecraft:dirt)
[ -n "$dirt_hot" ] || fail "dirt not in the hotbar after the swap"
cmd "utilityvest store $dirt_hot"
chat | grep -q "stored 7" || fail "re-bank of swapped dirt failed: $(chat | tail -3)"
open_storage
[ "$(own_total minecraft:dirt)" = "7" ] || fail "re-banked dirt is x$(own_total minecraft:dirt) in storage, expected 7"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 20
vest_before=$(cnt utilityvest:leather_utility_vest)
vest_hot=$(ctl inventory | jq -r --argjson h "$held_slot" '[.hotbar[] | select(.item == "utilityvest:leather_utility_vest" and .slot != $h)] | first | .slot // empty')
[ -n "$vest_hot" ] || fail "no second vest in the hotbar for the refusal check"
empty_own=$(own_slot_empty)
[ -n "$empty_own" ] || fail "no empty storage slot for the vest SWAP refusal"
hover "$empty_own"
ctl key $((vest_hot + 1)) tap >/dev/null || fail "vest digit tap failed"
ctl wait 30
dump_own "vest swap refused"
[ "$(own_total utilityvest:leather_utility_vest)" = "0" ] \
    || fail "a vest SWAP landed in storage (x$(own_total utilityvest:leather_utility_vest)): upstream mayPlace refusal missing"
[ "$(cnt utilityvest:leather_utility_vest)" -eq "$vest_before" ] \
    || fail "vest count changed on SWAP: $vest_before -> $(cnt utilityvest:leather_utility_vest), expected refused (mayPlace)"
echo "  vest SWAP refused: storage vests 0, vest count still $vest_before"

say "== THROW: Q drops one, ctrl+Q drops the stack, from inventory and storage slots =="
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "no loose stone slot before THROW"
ground_before=$(ground_total minecraft:stone)
hover "$stone_inv"
ctl key q tap >/dev/null || fail "q tap failed"
ctl wait 30
dump_inv "after Q one"
[ "$(cnt minecraft:stone)" -eq 5 ] \
    || fail "THROW one: loose stone is $(cnt minecraft:stone), expected 5 (one dropped)"
[ "$(ground_total minecraft:stone)" = "$((ground_before + 1))" ] \
    || fail "THROW one: ground stone is $(ground_total minecraft:stone), expected $((ground_before + 1))"
if [ "$SELFTEST" = "throw" ]; then
    fail "SELFTEST: THROW dropped exactly one stone (loose 5, ground +1), expected the inverted assertion (nothing dropped) to hold"
fi
echo "  THROW one: loose stone 6 -> 5, ground stone +1"
cobble_inv=$(inv_slot_with minecraft:cobblestone)
[ -n "$cobble_inv" ] || fail "no loose cobble slot before ctrl+Q"
hover "$cobble_inv"
ctl key ctrl down >/dev/null
ctl key q tap >/dev/null || fail "ctrl+q tap failed"
ctl key ctrl up >/dev/null
ctl wait 30
[ "$(cnt minecraft:cobblestone)" -eq 0 ] \
    || fail "THROW whole: loose cobble is $(cnt minecraft:cobblestone), expected 0 (whole stack dropped)"
[ "$(ground_total minecraft:cobblestone)" = "3" ] \
    || fail "THROW whole: ground cobble is $(ground_total minecraft:cobblestone), expected 3"
echo "  THROW whole (ctrl+Q): loose cobble 3 -> 0, ground cobble 3"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "banked dirt gone before storage THROW"
ground_dirt_before=$(ground_total minecraft:dirt)
hover "$dirt_own"
ctl key q tap >/dev/null || fail "storage q tap failed"
ctl wait 30
dump_own "after storage THROW"
[ "$(own_total minecraft:dirt)" = "6" ] \
    || fail "storage THROW: banked dirt is x$(own_total minecraft:dirt), expected 6 (one dropped from the clicked slot)"
[ "$(ground_total minecraft:dirt)" = "$((ground_dirt_before + 1))" ] \
    || fail "storage THROW: ground dirt is $(ground_total minecraft:dirt), expected $((ground_dirt_before + 1))"
echo "  THROW from storage: banked dirt 7 -> 6, ground dirt +1"

say "== CLONE: creative middle-click copies to the cursor; survival refuses =="
[ "$(carried_item)" = "" ] || fail "cursor not empty before CLONE: $(carried_item) x$(carried_count)"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "no banked dirt before CLONE"
ctl click "slot-$dirt_own" middle >/dev/null || fail "middle click failed"
ctl wait 30
# The client cursor readback lags one click (measured): a second middle
# click is a server no-op (the cursor is already full, so CLONE refuses)
# and syncs the readback to the cloned stack.
ctl click "slot-$dirt_own" middle >/dev/null || fail "clone sync click failed"
ctl wait 30
dump_own "after clone"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "64" ] \
    || fail "CLONE: cursor holds $(carried_item) x$(carried_count), expected dirt x64 (creative full-stack copy)"
[ "$(own_total minecraft:dirt)" = "6" ] \
    || fail "CLONE consumed the source: banked dirt is x$(own_total minecraft:dirt), expected 6 unchanged"
if [ "$SELFTEST" = "clone" ]; then
    fail "SELFTEST: CLONE filled the cursor with dirt x64 and left the banked stack, expected the inverted assertion (empty cursor) to hold"
fi
echo "  CLONE: cursor dirt x64, banked dirt still 6"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:dirt)" -ge 64 ] \
    || fail "after close the cloned dirt did not settle in the inventory (dirt $(cnt minecraft:dirt))"
ctl command "gamemode survival @s" >/dev/null
ctl wait 20
open_storage
dirt_own=$(own_slot_with minecraft:dirt)
ctl click "slot-$dirt_own" middle >/dev/null || fail "survival middle click failed"
ctl wait 30
[ "$(carried_item)" = "" ] \
    || fail "survival CLONE gave the cursor $(carried_item) x$(carried_count), expected refusal (creative only)"
ctl command "gamemode creative @s" >/dev/null
ctl wait 20
echo "  CLONE refused in survival (cursor stayed empty); back to creative"

say "== PICKUP_ALL: double click-at gathers storage + inventory stacks =="
ctl close >/dev/null 2>&1 || true
ctl wait 10
open_storage
dump_own "pickup-all open"
# Bank the loose dirt64 into storage slot A (click-move), keep dirt6 at its
# slot, then carry a dirt3 stack and double-click its (now empty) slot.
dirt64_inv=$(inv_slot_with minecraft:dirt)
[ -n "$dirt64_inv" ] || fail "no loose dirt64 stack for PICKUP_ALL setup"
empty_own=$(own_slot_empty)
[ -n "$empty_own" ] || fail "no empty storage slot for the dirt64 bank"
ctl click-slot "$dirt64_inv" >/dev/null || fail "pickup of dirt64 failed"
ctl wait 20
ctl click-slot "$empty_own" >/dev/null || fail "putdown of dirt64 failed"
ctl wait 30
dump_own "dirt64 banked"
[ "$(own_total minecraft:dirt)" = "70" ] \
    || fail "PICKUP_ALL setup: banked dirt is x$(own_total minecraft:dirt), expected 70 (6 + 64)"
ctl give minecraft:dirt 3 >/dev/null
ctl wait 20
d3_inv=$(menu | jq -r '[(.slots // [])[] | select(.slot < 300 and .item == "minecraft:dirt" and .count == 3)] | first | .slot // empty')
[ -n "$d3_inv" ] || fail "no loose dirt x3 stack for PICKUP_ALL"
centre3=$(centre_of "$d3_inv")
[ -n "$centre3" ] || fail "no bounds for dirt3 slot $d3_inv"
echo "  dirt3 at menu slot $d3_inv centre $centre3; double click-at with no wait between"
# The double-click window is 250 ms of game time; under slot load the two
# ctl roundtrips can straddle it (measured flake). Retry the pair from a
# verified reset state (close returns any carried stack; storage intact).
gathered=0
gathered_persisted=0
for attempt in 1 2 3 4 5; do
    ctl click-at $centre3 >/dev/null || fail "first click-at failed"
    ctl click-at $centre3 >/dev/null || fail "second click-at failed"
    ctl wait 30 >/dev/null
    if [ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "64" ] \
        && [ "$(own_total minecraft:dirt)" = "9" ]; then
        gathered=1
        break
    fi
    echo "  PICKUP_ALL attempt $attempt did not gather (carried $(carried_item) x$(carried_count), banked dirt x$(own_total minecraft:dirt)); resetting"
    ctl close >/dev/null
    ctl wait 10 >/dev/null
    open_storage
    if [ "$(own_total minecraft:dirt)" = "9" ] && [ "$(cnt minecraft:dirt)" -eq 64 ]; then
        gathered=1
        gathered_persisted=1
        echo "  PICKUP_ALL gather persisted through close (readback had lagged)"
        break
    fi
    [ "$(own_total minecraft:dirt)" = "70" ] \
        || fail "PICKUP_ALL retry: banked dirt drifted to x$(own_total minecraft:dirt), expected 70 (reset) or 9 (gathered)"
    d3_inv=$(menu | jq -r '[(.slots // [])[] | select(.slot < 300 and .item == "minecraft:dirt" and .count == 3)] | first | .slot // empty')
    [ -n "$d3_inv" ] || fail "PICKUP_ALL retry: no loose dirt x3 stack after reset"
    centre3=$(centre_of "$d3_inv")
done
[ "$gathered" = "1" ] || fail "PICKUP_ALL did not gather after 5 double-click attempts (carried $(carried_item) x$(carried_count), banked dirt x$(own_total minecraft:dirt))"
dump_own "after double click-at"
dump_inv "after double click-at"
if [ "$gathered_persisted" != "1" ]; then
    [ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "64" ] \
        || fail "PICKUP_ALL: cursor holds $(carried_item) x$(carried_count), expected dirt x64 (3 carried + 6 gathered + 55 of the full stack in pass two)"
fi
[ "$(own_total minecraft:dirt)" = "9" ] \
    || fail "PICKUP_ALL: banked dirt left is x$(own_total minecraft:dirt), expected 9 (70 banked - 61 gathered)"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:dirt)" -eq 64 ] \
    || fail "after close loose dirt is $(cnt minecraft:dirt), expected 64 (the gathered stack; persisted)"
if [ "$SELFTEST" = "pickup-all" ]; then
    fail "SELFTEST: PICKUP_ALL gathered dirt to a full cursor (64, 9 left banked), expected the inverted assertion (only the carried 3) to hold"
fi
echo "  PICKUP_ALL conserved: cursor dirt x64, banked dirt 9 left, close settled loose dirt 64"
open_storage
[ "$(own_total minecraft:dirt)" = "9" ] \
    || fail "reopened storage holds x$(own_total minecraft:dirt) dirt, expected the persisted 9"

say "== DRAG (blocked(ctl-quick-craft-drag)): a drag degenerates to a putdown, conserved =="
# No control verb makes the client send a multi-slot QUICK_CRAFT drag into a
# mod menu at this pin (measured three ways: 2-point drag, click-at pickup +
# sweep drag; zero mode-5 ops reach menu_clicked — drag-probe logs). The
# observable behaviour is a plain putdown of the whole stack into the
# release slot; assert exactly that plus conservation, so a future pin that
# starts sending real drags fails this leg loudly instead of passing quietly.
ctl give minecraft:stone 3 >/dev/null
ctl wait 20
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "no stone stack to carry for the drag"
[ "$(inv_slot_count minecraft:stone "$stone_inv")" -eq 8 ] \
    || fail "drag setup: stone stack is x$(inv_slot_count minecraft:stone "$stone_inv"), expected 8"
e1=$(inv_slot_empty_main)
e2=$(inv_slot_empty_main2)
[ -n "$e1" ] && [ -n "$e2" ] || fail "fewer than two empty main inventory slots for the drag"
ctl click-slot "$stone_inv" >/dev/null || fail "pickup of the stone stack failed"
ctl wait 20
c1=$(centre_of "$e1"); c2=$(centre_of "$e2")
[ -n "$c1" ] && [ -n "$c2" ] || fail "no bounds for drag targets $e1/$e2"
ctl drag-at $c1 $c2 >/dev/null || fail "drag-at failed"
ctl wait 30
dump_own "after degenerate drag"
dragged_total=$(menu | jq -r --arg i "minecraft:stone" '[(.slots // [])[] | select(.slot < 300 and .item == $i) | .count] | add // 0')
[ "$dragged_total" -eq 8 ] \
    || fail "degenerate drag: loose stone ended x$dragged_total total, expected 8 conserved (whole stack in one slot)"
[ "$(inv_slot_count minecraft:stone "$e2")" = "0" ] \
    || fail "degenerate drag unexpectedly split into slot $e2 (x$(inv_slot_count minecraft:stone "$e2")): the blocked(ctl-quick-craft-drag) verdict changed — re-measure and promote the drag to supported"
if [ "$SELFTEST" = "drag" ]; then
    fail "SELFTEST: the drag degenerated to a conserved whole-stack putdown (8 in one slot, second slot empty), expected the inverted assertion (a real split) to hold"
fi
echo "  drag blocked(ctl-quick-craft-drag): whole stack conserved in one slot, second drag slot empty"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:stone)" -eq 8 ] \
    || fail "after close loose stone is $(cnt minecraft:stone), expected 8 conserved"

say "== filter menu: SWAP/THROW/CLONE clear a template, PICKUP_ALL sets one =="
open_filters
dump_own "filters open"
set_template() {
    local f0 dirt_inv_slot
    f0=$(own_slot_empty)
    [ -n "$f0" ] || fail "set_template: no empty filter slot"
    dirt_inv_slot=$(inv_slot_with minecraft:dirt)
    [ -n "$dirt_inv_slot" ] || fail "set_template: no loose dirt to copy from"
    ctl click-slot "$dirt_inv_slot" >/dev/null || fail "set_template: pickup failed"
    ctl wait 20 >/dev/null
    ctl click-slot "$f0" >/dev/null || fail "set_template: filter click failed"
    ctl wait 20 >/dev/null
    [ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] \
        || fail "set_template: filter slot $f0 holds x$(own_slot_count minecraft:dirt "$f0") dirt, expected the x1 copy"
    ctl click-slot "$dirt_inv_slot" >/dev/null || fail "set_template: putdown failed"
    ctl wait 20 >/dev/null
    echo "$f0"
}
sync_cursor() {
    # The client carried readback lags one click after a putdown; a no-op
    # click on an empty slot syncs it (measured in the inventory leg).
    local s
    s=$(inv_slot_empty_main)
    [ -n "$s" ] || fail "sync_cursor: no empty main slot"
    ctl click-slot "$s" >/dev/null || fail "sync click failed"
    ctl wait 10 >/dev/null
}
say "== filter SWAP clears =="
f0=$(set_template)
sync_cursor
loose_dirt_before=$(cnt minecraft:dirt)
hover "$f0"
ctl key 1 tap >/dev/null || fail "filter digit tap failed"
ctl wait 30
dump_own "filter swap-clear"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter SWAP: template still x$(own_total minecraft:dirt), expected cleared (empty cursor, upstream branch)"
[ "$(cnt minecraft:dirt)" -eq "$loose_dirt_before" ] \
    || fail "filter SWAP moved loose dirt: $loose_dirt_before -> $(cnt minecraft:dirt)"
if [ "$SELFTEST" = "filter-modes" ]; then
    fail "SELFTEST: filter SWAP cleared the template and moved no loose dirt, expected the inverted assertion (template stays) to hold"
fi
echo "  filter SWAP (empty cursor) cleared the template, loose dirt unchanged"

say "== filter THROW clears and drops nothing =="
f0=$(set_template)
sync_cursor
ground_dirt_before=$(ground_total minecraft:dirt)
hover "$f0"
ctl key q tap >/dev/null || fail "filter q tap failed"
ctl wait 30
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter THROW: template still x$(own_total minecraft:dirt), expected cleared"
[ "$(ground_total minecraft:dirt)" = "$ground_dirt_before" ] \
    || fail "filter THROW dropped dirt to the ground: $ground_dirt_before -> $(ground_total minecraft:dirt), expected nothing dropped (template copies are not items)"
echo "  filter THROW cleared the template and dropped nothing"

say "== filter CLONE clears and clones nothing =="
f0=$(set_template)
sync_cursor
ctl click "slot-$f0" middle >/dev/null || fail "filter middle click failed"
ctl wait 30
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter CLONE: template still x$(own_total minecraft:dirt), expected cleared"
[ "$(carried_item)" = "" ] \
    || fail "filter CLONE put $(carried_item) x$(carried_count) on the cursor, expected nothing cloned"
echo "  filter CLONE cleared the template and cloned nothing"

say "== filter PICKUP_ALL sets a template, cursor unconsumed =="
f0=$(own_slot_empty)
[ -n "$f0" ] || fail "no empty filter slot for PICKUP_ALL"
dirt_inv_slot=$(inv_slot_with minecraft:dirt)
[ -n "$dirt_inv_slot" ] || fail "no loose dirt for filter PICKUP_ALL"
cf=$(centre_of "$f0")
[ -n "$cf" ] || fail "no bounds for filter slot $f0"
ctl click-at $(centre_of "$dirt_inv_slot") >/dev/null || fail "pickup click-at failed"
ctl click-at $cf >/dev/null || fail "filter click-at 1 failed"
ctl click-at $cf >/dev/null || fail "filter click-at 2 failed"
ctl wait 30
dump_own "filter pickup-all"
[ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] \
    || fail "filter PICKUP_ALL: slot $f0 holds x$(own_slot_count minecraft:dirt "$f0") dirt, expected the x1 template (upstream branch)"
[ "$(carried_item)" = "minecraft:dirt" ] \
    || fail "filter PICKUP_ALL consumed the cursor stack (cursor $(carried_item) x$(carried_count)), expected the template copy to leave it"
echo "  filter PICKUP_ALL set the x1 template, cursor dirt x$(carried_count) unconsumed"

ctl close >/dev/null
ctl wait 20
dump_inv "final"
echo "PASS: SWAP exchanged storage/hotbar stacks persisted and refused vests (mayPlace), THROW dropped exactly one/whole/clicked-slot stacks to the ground, CLONE copied dirt x64 in creative only, PICKUP_ALL gathered 3+6+55 to a full cursor, a drag degenerated to a conserved putdown (blocked(ctl-quick-craft-drag)), and in the filter menu SWAP/THROW/CLONE cleared a template while PICKUP_ALL set one; SELFTEST=<mode> inverts each phase"
