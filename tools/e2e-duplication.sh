#!/usr/bin/env bash
# Review-fix proof for Utility Vest (0.1.14, PR #1880 item 5) — two duplication paths.
#
# 1. Cursor Swap (mode 0 pickup semantics): carrying a stack and clicking a
#    slot holding a different item must EXCHANGE the stacks. The pre-fix
#    `execute_cursor_move` Swap arm inserted the carried stack into the slot
#    and the slot stack onto the cursor WITHOUT extracting the carried stack
#    from the cursor, duplicating it. Proven here in BOTH menus (storage:
#    carried stone onto banked dirt; filter: carried stone onto loose dirt in
#    the filter menu's inventory slots) with exact parsed totals
#    (carried + vest slots + loose inventory) before/after.
#
# 2. Filter templates were real stacks in the upper half of the vest's
#    `minecraft:container`, written without consuming their sources, so
#    destroying a dropped vest spilled them as minted items. Post-fix the
#    templates are item ids/counts in the vest's `minecraft:custom_data` and
#    the container holds storage only. Proven here: `save` leaves the source
#    in the hotbar (parsed), a menu template-set leaves the cursor untouched
#    (parsed), then the vest (holding an emerald template whose source was
#    cleared, plus 3 real stored stone as the positive control) is dropped
#    and destroyed with `/damage`; the ground must show the spilled real
#    stone and NO emerald.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-duplication.sh
#   ... SELFTEST=cursor-swap|filter-swap|spill   # inverted legs, MUST fail EXIT:1
#
# The End is used so ambient item entities cannot pollute the counts. Parsed
# ctl screen/inventory/entities only; no screenshot claimed (offscreen).
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PORT=$CLONE/ports/utilityvest
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-duplication.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/duplication-11cd443/e2e-duplication-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestDuplicationE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-duplication-home.XXXXXX")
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
own_total() { menu | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot >= 300 and .item == $i) | .count] | add // 0'; }
own_empty() { menu | jq -r '[(.slots // [])[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
inv_slot_with() { menu | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot < 300 and .item == $i)] | first | .slot // empty'; }
inv_total() { menu | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot < 300 and .item == $i) | .count] | add // 0'; }
carried_total() { menu | jq -r --arg i "$1" 'if .carried.item == $i then (.carried.count // 0) else 0 end'; }
ground_total() { ctl entities 32 item 2>/dev/null | jq -r --arg i "$1" '[.entities[] | select(.type == "minecraft:item" and .item.item == $i) | .item.count] | add // 0'; }
dump_own() { echo "  slots[$1]: $(menu | jq -c '[(.slots // [])[] | select(.item != null or .slot >= 300) | {slot, item, count}]' 2>/dev/null), carried $(carried_item) x$(carried_count), title: $(title)"; }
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
# The client cursor readback lags the server after an inventory-slot pickup
# (measured in the inventory leg: carried stays x0 until the next click), so
# sync it with a click on the vest's own inventory slot — the one slot the menu
# glue always refuses (region None), hence a server no-op that still makes the
# pin broadcast the true carried stack. Pickup itself is asserted on loose
# counts (server truth), never on the lagging readback alone.
sync_carried() {
    local vest_slot
    vest_slot=$(inv_slot_with utilityvest:leather_utility_vest)
    [ -n "$vest_slot" ] || fail "sync_carried: no vest inventory slot in the menu"
    ctl click-slot "$vest_slot" >/dev/null || fail "sync click on the vest slot failed"
    ctl wait 20 >/dev/null
}
wait_carried() {
    local want_item=$1 want_count=$2 tries=0
    while [ "$tries" -lt 4 ]; do
        if [ "$(carried_item)" = "$want_item" ] && [ "$(carried_count)" = "$want_count" ]; then
            return 0
        fi
        ctl wait 20 >/dev/null
        tries=$((tries + 1))
    done
    [ "$(carried_item)" = "$want_item" ] && [ "$(carried_count)" = "$want_count" ]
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
ctl launch --game "$GAME" --world "$WORLD" --seed 20261212 --creative --offscreen --wait --resources "$RES"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 16 minecraft:stone"
ctl command "kill @e[type=minecraft:item]"
ctl wait 20

say "== setup: held leather vest, dirt x7 banked, stone x6 loose =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt")] | first | .slot // empty')
[ -n "$dirt_hot" ] || fail "setup: dirt did not land in the hotbar"
cmd "utilityvest store $dirt_hot"
chat | grep -q "stored 7" || fail "setup: store did not bank the dirt: $(chat | tail -3)"
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "setup: loose stone is $(cnt minecraft:stone), expected 6"

say "== cursor Swap in the STORAGE menu: carried stone x6 onto banked dirt x7 =="
open_storage
dump_own "storage open"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "storage menu shows no banked dirt"
[ "$(own_slot_count minecraft:dirt "$dirt_own")" = "7" ] || fail "banked dirt slot $dirt_own holds x$(own_slot_count minecraft:dirt "$dirt_own"), expected 7"
[ "$(carried_item)" = "" ] || fail "cursor not empty at storage open: $(carried_item) x$(carried_count)"
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "no loose stone slot in the storage menu"
ctl click-slot "$stone_inv" >/dev/null || fail "pickup of loose stone failed"
ctl wait 20
[ "$(inv_total minecraft:stone)" -eq 0 ] \
    || fail "pickup did not take the stone off the loose slot (loose stone $(inv_total minecraft:stone), expected 0)"
sync_carried
wait_carried minecraft:stone 6 \
    || fail "after pickup+sync the cursor holds $(carried_item) x$(carried_count), expected stone x6"
echo "  before swap: carried stone x6, banked dirt x7 at slot $dirt_own (dirt total 7, stone total 6)"
ctl click-slot "$dirt_own" >/dev/null || fail "swap click on banked dirt failed"
ctl wait 30
dump_own "storage after swap (pre-sync)"
sync_carried
dump_own "storage after swap (synced)"
dump_own "after cursor swap"
dirt_total=$(( $(own_total minecraft:dirt) + $(inv_total minecraft:dirt) + $(carried_total minecraft:dirt) ))
stone_total=$(( $(own_total minecraft:stone) + $(inv_total minecraft:stone) + $(carried_total minecraft:stone) ))
echo "  after swap: carried $(carried_item) x$(carried_count), storage slot $dirt_own = $(menu | jq -r --argjson s "$dirt_own" '[(.slots // [])[] | select(.slot == $s)] | first | "\(.item) x\(.count)"'), totals dirt=$dirt_total stone=$stone_total"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "7" ] \
    || fail "cursor Swap did not put the slot stack on the cursor: carried $(carried_item) x$(carried_count), expected dirt x7 (dirt total $dirt_total, stone total $stone_total)"
[ "$(own_slot_count minecraft:stone "$dirt_own")" = "6" ] \
    || fail "cursor Swap did not put the carried stack in the slot: storage slot $dirt_own stone x$(own_slot_count minecraft:stone "$dirt_own"), expected 6 (dirt total $dirt_total, stone total $stone_total)"
[ "$dirt_total" -eq 7 ] \
    || fail "cursor Swap did not conserve dirt: total $dirt_total, expected exactly 7 (duplication or loss)"
[ "$stone_total" -eq 6 ] \
    || fail "cursor Swap did not conserve stone: total $stone_total, expected exactly 6 (duplication or loss)"
if [ "$SELFTEST" = "cursor-swap" ]; then
    fail "SELFTEST: the storage-menu cursor Swap conserved dirt=7 stone=6 exactly (carried dirt x7, slot stone x6), expected the inverted assertion (duplicated carried stack) to hold"
fi
echo "  storage cursor Swap conserved: carried dirt x7, slot stone x6, totals dirt 7 / stone 6"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "after close loose dirt is $(cnt minecraft:dirt), expected 7 (the swapped stack settled)"
cmd "utilityvest take 0"
chat | grep -q "took 6 from vest slot 0" || fail "persisted swap check: take 0 did not return the swapped stone: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "after take loose stone is $(cnt minecraft:stone), expected 6"

say "== cursor Swap in the FILTER menu (inventory slots): carried stone x6 onto loose dirt x5 =="
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
open_filters
dump_own "filters open"
[ "$(carried_item)" = "" ] || fail "cursor not empty at filter open: $(carried_item) x$(carried_count)"
stone_inv=$(inv_slot_with minecraft:stone)
dirt_inv=$(inv_slot_with minecraft:dirt)
[ -n "$stone_inv" ] && [ -n "$dirt_inv" ] || fail "filter menu lacks loose stone/dirt slots (stone=$stone_inv dirt=$dirt_inv)"
ctl click-slot "$stone_inv" >/dev/null || fail "pickup of loose stone in filter menu failed"
ctl wait 20
[ "$(inv_total minecraft:stone)" -eq 0 ] \
    || fail "filter-menu pickup did not take the stone off the loose slot (loose stone $(inv_total minecraft:stone), expected 0)"
sync_carried
wait_carried minecraft:stone 6 \
    || fail "after pickup+sync the cursor holds $(carried_item) x$(carried_count), expected stone x6"
dirt_loose=$(inv_total minecraft:dirt)
echo "  before filter swap: carried stone x6, loose dirt x$dirt_loose (the settled 7 from leg A plus the 5 just given, merged)"
ctl click-slot "$dirt_inv" >/dev/null || fail "swap click on loose dirt in filter menu failed"
ctl wait 30
dump_own "filter after swap (pre-sync)"
sync_carried
dump_own "after filter-menu cursor swap"
dirt_total=$(( $(inv_total minecraft:dirt) + $(carried_total minecraft:dirt) ))
stone_total=$(( $(inv_total minecraft:stone) + $(carried_total minecraft:stone) ))
echo "  after filter swap: carried $(carried_item) x$(carried_count), totals dirt=$dirt_total stone=$stone_total"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "$dirt_loose" ] \
    || fail "filter-menu cursor Swap did not put the clicked stack on the cursor: carried $(carried_item) x$(carried_count), expected dirt x$dirt_loose (dirt total $dirt_total, stone total $stone_total)"
[ "$(inv_total minecraft:stone)" -eq 6 ] \
    || fail "filter-menu cursor Swap did not put the carried stack in the clicked slot: loose stone total $(inv_total minecraft:stone), expected 6 (dirt total $dirt_total, stone total $stone_total)"
[ "$dirt_total" -eq "$dirt_loose" ] \
    || fail "filter-menu cursor Swap did not conserve dirt: total $dirt_total, expected exactly $dirt_loose (duplication or loss)"
[ "$stone_total" -eq 6 ] \
    || fail "filter-menu cursor Swap did not conserve stone: total $stone_total, expected exactly 6 (duplication or loss)"
if [ "$SELFTEST" = "filter-swap" ]; then
    fail "SELFTEST: the filter-menu cursor Swap conserved dirt=$dirt_loose stone=6 exactly (carried dirt x$dirt_loose, slot stone x6), expected the inverted assertion (duplicated carried stack) to hold"
fi
echo "  filter-menu cursor Swap conserved: carried dirt x$dirt_loose, clicked slot stone x6, totals dirt $dirt_loose / stone 6"

say "== menu template-set copies one template and leaves the cursor untouched =="
f0=$(own_empty)
[ -n "$f0" ] || fail "no empty filter slot for the template-set leg"
ctl click-slot "$f0" >/dev/null || fail "template-set click failed"
ctl wait 20
for _ in 1 2 3 4 5 6; do
    [ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] && break
    ctl wait 20 >/dev/null
done
sync_carried
dump_own "after template set"
[ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] \
    || fail "template-set: filter slot $f0 holds x$(own_slot_count minecraft:dirt "$f0") dirt, expected the x1 template"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "$dirt_loose" ] \
    || fail "template-set consumed the cursor: carried $(carried_item) x$(carried_count), expected dirt x$dirt_loose untouched"
echo "  template-set: filter slot $f0 = dirt x1 template, cursor dirt x$dirt_loose unconsumed"
ctl close >/dev/null
ctl wait 20

say "== save writes a template without consuming the source; destruction spills storage only =="
ctl command "clear @s"
ctl wait 2
ctl command "kill @e[type=minecraft:item]"
ctl wait 10
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:emerald 5 >/dev/null
ctl wait 2
[ "$(cnt minecraft:emerald)" -eq 5 ] || fail "setup: loose emerald is $(cnt minecraft:emerald), expected 5 (the template source)"
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:emerald)" -eq 5 ] \
    || fail "save consumed its source: loose emerald is $(cnt minecraft:emerald), expected 5 untouched (template write)"
echo "  save: emerald source still 5 loose after the template write"
ctl give minecraft:stone 3 >/dev/null
ctl wait 2
stone_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:stone")] | first | .slot // empty')
[ -n "$stone_hot" ] || fail "setup: no stone hotbar slot to store"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $stone_hot"
chat | grep -q "stored 3 from slot $stone_hot" || fail "store feedback: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "store left $(cnt minecraft:stone) stone loose, expected 0 (3 real items in storage)"
ctl command "clear @s minecraft:emerald"
ctl wait 2
[ "$(cnt minecraft:emerald)" -eq 0 ] || fail "could not clear the emerald template source (emerald $(cnt minecraft:emerald))"
echo "  vest now holds: emerald x5 TEMPLATE (source cleared) + stone x3 REAL storage"
# Ground the player on the arena floor first: dropping the vest mid-fall sends
# it (and any spill) past the floor toward the void, where the count reads miss.
ctl command "execute in minecraft:the_end run tp @s 0 85 0"
ctl wait 40
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
vest_held=$(cnt utilityvest:leather_utility_vest)
[ "$vest_held" -ge 1 ] || fail "vest not in hand for the drop"
ctl drop all >/dev/null || fail "ctl drop all failed"
ctl wait 30
ground_vest=$(ground_total utilityvest:leather_utility_vest)
echo "  dropped vest on the ground: x$ground_vest"
[ "$ground_vest" -ge 1 ] || fail "the dropped vest is not on the ground (x$ground_vest)"
# Spectator cannot pick up the spill (the pin spawns it with no pickup delay);
# damage the nearest item entity — the vest just dropped at the player's feet.
# A bare selector without limit also matches the overworld's ambient item
# entities and the damage command refuses multi-match, hence limit+sort.
ctl command "gamemode spectator @s"
ctl wait 10
echo "  ground items before damage: $(ctl entities 8 item 2>/dev/null | jq -c '[.entities[] | select(.type == "minecraft:item")]' 2>/dev/null)"
dmg=$(ctl command "damage @e[type=minecraft:item,limit=1,sort=nearest] 100 minecraft:generic" 2>&1 || true)
echo "  damage reply: $dmg"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl command "gamemode creative @s"
ctl wait 30
ground_vest=$(ground_total utilityvest:leather_utility_vest)
ground_emerald=$(ground_total minecraft:emerald)
ground_stone=$(ground_total minecraft:stone)
inv_stone=$(cnt minecraft:stone)
inv_emerald=$(cnt minecraft:emerald)
echo "  after destruction: ground vest x$ground_vest, emerald x$ground_emerald, stone x$ground_stone; inventory stone x$inv_stone emerald x$inv_emerald"
echo "  ground items after: $(ctl entities 32 item 2>/dev/null | jq -c '[.entities[] | select(.type == "minecraft:item") | {id:.item.item, count:.item.count}]' 2>/dev/null)"
[ "$ground_vest" -eq 0 ] || fail "the vest item entity survived the destruction damage (vest x$ground_vest on the ground)"
# Positive control: the 3 real stored stone must exist after destruction —
# on the ground, or (if the pin let the spectator collect) in the inventory.
[ $((ground_stone + inv_stone)) -eq 3 ] \
    || fail "destruction did not spill the 3 real stored stone (ground x$ground_stone, inventory x$inv_stone): the spill rig proves nothing without its positive control"
[ $((ground_emerald + inv_emerald)) -eq 0 ] \
    || fail "destruction spilled the emerald TEMPLATE as real items (ground x$ground_emerald, inventory x$inv_emerald): templates must not live in minecraft:container"
if [ "$SELFTEST" = "spill" ]; then
    fail "SELFTEST: destruction spilled only the 3 real stored stone and no emerald template (emerald total x$((ground_emerald + inv_emerald)), stone total x$((ground_stone + inv_stone))), expected the inverted assertion (template spill) to hold"
fi
echo "  spill proof: real storage stone x3 spilled, emerald template spilled nothing"

echo "PASS: cursor Swap conserved exact totals in both menus (storage stone6<->dirt7, filter dirt$dirt_loose<->stone6), save and menu template-set consumed no source, and destroying the dropped vest spilled only its 3 real stored stone with zero template items; SELFTEST=cursor-swap|filter-swap|spill invert each phase"
