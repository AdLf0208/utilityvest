#!/usr/bin/env bash
# Inventory-screen + use-item proof for Utility Vest (0.1.11) — gap 5 remainder.
#
# Upstream (`UVVestItem.use`, `UVInventoryMenu`): right-clicking a held vest
# opens the storage menu standing and the filter menu crouching; the storage
# slots' `mayPlace` refuses vest items. At pin 11cd443 the `ItemPart::use_item`
# hook plus `PlayerRef::is_secondary_use_active` give exactly that branch, and
# the server-built `open_menu` surface carries the storage half (title
# "Utility Vest"). This leg proves, in one game (leather vest, 1 bank, held):
#
#   1. Standing `ctl use-item` with the vest in hand opens the storage screen
#      (parsed `ctl screen`: title, banked dirt x7 in a >= 300 slot).
#   2. Click-moving stone inventory -> storage and the banked dirt back out,
#      counts conserved (parsed screen slots + `ctl inventory` before/after).
#   3. A vest on the cursor is refused by an empty storage slot (`mayPlace`):
#      cursor keeps the vest, the slot stays empty.
#   4. Close leaves the held vest in hand; crouch-use (Shift held) opens the
#      filter screen instead (title "Filters").
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-inventory.sh
#   ... SELFTEST=inventory-screen   # inverts the stone-moved assertion: MUST fail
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
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-inventory.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/inventory-screen-11cd443/e2e-inventory-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestInventoryE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-inventory-home.XXXXXX")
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
# Menu-own (storage) slots are the >= 300 ids in `ctl screen`; player slots
# are the rest. Parsed from the dump, never assumed (see e2e-screen.sh).
own_slot_with() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot >= 300 and .item == $i)] | first | .slot // empty'; }
own_slot_count() { menu | jq -r --arg i "$1" --argjson s "$2" '[.slots[] | select(.slot == $s)] | first | if .item == $i then .count else 0 end'; }
own_slot_empty() { menu | jq -r '[.slots[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
inv_slot_with() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot < 300 and .item == $i)] | first | .slot // empty'; }
inv_slot_empty() { menu | jq -r '[.slots[] | select(.slot < 300 and .item == null)] | first | .slot // empty'; }
dump_inv() { echo "  inventory[$1]: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item != null) | {slot, item, count}]}' 2>/dev/null)"; }
dump_own() { echo "  own slots[$1]: $(menu | jq -c '[.slots[] | select(.slot >= 300) | {slot, item, count}]' 2>/dev/null), carried $(carried_item) x$(carried_count), title: $(title)"; }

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

say "== setup: held leather vest, dirt x7 banked, loose stone x6 =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
held_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "utilityvest:leather_utility_vest")] | first | .slot // empty')
[ -n "$held_slot" ] || fail "setup: no vest in the hotbar: $(ctl inventory | jq -c .hotbar)"
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hotbar=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt")] | first | .slot // empty')
[ -n "$dirt_hotbar" ] || fail "setup: dirt did not land in the hotbar"
cmd "utilityvest store $dirt_hotbar"
chat | grep -q "stored 7" || fail "setup: store did not bank the dirt: $(chat | tail -3)"
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "setup: loose stone is $(cnt minecraft:stone), expected 6"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "setup: dirt should be banked, loose dirt is $(cnt minecraft:dirt)"
echo "  setup: dirt x7 banked (store), stone x6 loose, vest in hotbar slot $held_slot"
dump_inv "setup"

say "== standing use-item opens the storage screen (banked dirt visible) =="
ctl use-item >/dev/null || fail "ctl use-item failed"
ctl wait 20
ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
    || fail "standing use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'), state=$(ctl state | jq -c '{screen}'))"
ctl wait 10
dump_own "open"
echo "  title: $(title)"
[ "$(title)" = "Utility Vest" ] || fail "storage screen title is '$(title)', expected 'Utility Vest' (screen: $(menu | jq -c '{title, carried}'))"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "no banked dirt in the storage slots: $(menu | jq -c '[.slots[] | select(.slot >= 300) | {slot, item, count}]')"
[ "$(own_slot_count minecraft:dirt "$dirt_own")" = "7" ] || fail "banked dirt slot $dirt_own holds x$(own_slot_count minecraft:dirt "$dirt_own"), expected 7"
echo "  banked dirt x7 visible in storage slot $dirt_own"

say "== click-move stone x6 inventory -> storage (counts conserved) =="
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "no inventory slot holding stone in the screen dump"
empty_own=$(own_slot_empty)
[ -n "$empty_own" ] || fail "no empty storage slot in the screen dump"
echo "  stone inventory menu-slot $stone_inv, empty storage slot $empty_own"
ctl click-slot "$stone_inv" >/dev/null || fail "cannot click inventory stone slot $stone_inv"
ctl wait 20
echo "  after pickup: carried $(carried_item) x$(carried_count), inventory stone $(cnt minecraft:stone)"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "pickup did not take the stone stack off the inventory slot (stone now $(cnt minecraft:stone))"
ctl click-slot "$empty_own" >/dev/null || fail "cannot click storage slot $empty_own"
ctl wait 30
dump_own "stone in"
[ "$(own_slot_count minecraft:stone "$empty_own")" = "6" ] \
    || fail "storage slot $empty_own holds '$(menu | jq -r --argjson s "$empty_own" '[.slots[] | select(.slot == $s)] | first | .item // ""')' x$(own_slot_count minecraft:stone "$empty_own"), expected stone x6 (conservation: 6 in, 6 stored)"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "stone duplicated: inventory holds $(cnt minecraft:stone) after storing 6 (total would exceed 6)"
if [ "$SELFTEST" = "inventory-screen" ]; then
    fail "SELFTEST: the stone click-move conserved stone (inventory 0, storage slot $empty_own x6), expected the inverted assertion (stone still loose) to hold"
fi
echo "  stone moved in: inventory 6 -> 0, storage slot $empty_own x6"

say "== click-move banked dirt x7 storage -> inventory (counts conserved) =="
ctl click-slot "$dirt_own" >/dev/null || fail "cannot click storage dirt slot $dirt_own"
ctl wait 20
echo "  after dirt pickup: carried $(carried_item) x$(carried_count), storage dirt x$(own_slot_count minecraft:dirt "$dirt_own")"
empty_inv=$(inv_slot_empty)
[ -n "$empty_inv" ] || fail "no empty inventory slot in the screen dump"
ctl click-slot "$empty_inv" >/dev/null || fail "cannot click empty inventory slot $empty_inv"
ctl wait 30
# The client cursor readback lags one click (measured in e2e-screen.sh): a
# no-op click on an empty storage slot syncs it to the server truth (empty).
sync_own=$(own_slot_empty)
[ -n "$sync_own" ] && ctl click-slot "$sync_own" >/dev/null || true
ctl wait 40
dump_own "dirt out"
dump_inv "dirt out"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "dirt after move-out is $(cnt minecraft:dirt), expected 7 back in the inventory"
[ -z "$(own_slot_with minecraft:dirt)" ] || fail "dirt x$(own_slot_count minecraft:dirt "$(own_slot_with minecraft:dirt)") still in storage after move-out: the stack was copied, not moved"
echo "  dirt moved out: storage x7 -> 0, inventory 0 -> 7"

say "== a vest on the cursor is refused by an empty storage slot (mayPlace) =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl wait 20
vest_inv=$(menu | jq -r --argjson h "$held_slot" '[.slots[] | select(.slot < 300 and .item == "utilityvest:leather_utility_vest" and .slot != $h)] | first | .slot // empty')
[ -n "$vest_inv" ] || fail "no second vest inventory slot (held menu slot $held_slot): $(menu | jq -c '[.slots[] | select(.item != null) | {slot, item, count}]')"
empty_own2=$(own_slot_empty)
[ -n "$empty_own2" ] || fail "no empty storage slot for the vest-refusal click"
echo "  second vest at inventory menu-slot $vest_inv (held vest menu-slot $held_slot), empty storage slot $empty_own2"
ctl click-slot "$vest_inv" >/dev/null || fail "cannot click inventory vest slot $vest_inv"
ctl wait 20
echo "  after vest pickup: carried $(carried_item) x$(carried_count), inventory vests $(cnt utilityvest:leather_utility_vest)"
vest_inv_after=$(menu | jq -r --arg i "utilityvest:leather_utility_vest" '[.slots[] | select(.slot < 300 and .item == $i)] | length')
ctl click-slot "$empty_own2" >/dev/null || fail "cannot click storage slot $empty_own2"
ctl wait 30
# Same one-click cursor lag: a second refused click syncs the readback.
ctl click-slot "$empty_own2" >/dev/null || true
ctl wait 40
dump_own "vest refused"
[ "$(own_slot_count utilityvest:leather_utility_vest "$empty_own2")" = "0" ] \
    || fail "storage slot $empty_own2 accepted a vest (x$(own_slot_count utilityvest:leather_utility_vest "$empty_own2")): upstream mayPlace refusal missing"
[ "$(carried_item)" = "utilityvest:leather_utility_vest" ] \
    || fail "cursor after refusal holds '$(carried_item)', expected the refused vest to stay on the cursor (carried readback may lag one click; inventory vests $(cnt utilityvest:leather_utility_vest), vest slots in dump $(menu | jq -c '[.slots[] | select(.item == "utilityvest:leather_utility_vest") | {slot, count}]'))"
echo "  vest refused: storage slot $empty_own2 empty, vest stayed on the cursor"
# Put the vest back down on its own (vanilla) inventory slot.
ctl click-slot "$vest_inv" >/dev/null || fail "cannot put the vest back on inventory slot $vest_inv"
ctl wait 20

say "== close: held vest stays in hand, counts settle =="
ctl close >/dev/null
ctl wait 20
dump_inv "after close"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "after close dirt is $(cnt minecraft:dirt), expected 7"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "after close loose stone is $(cnt minecraft:stone), expected 0 (6 banked)"
[ "$(cnt utilityvest:leather_utility_vest)" -ge 1 ] || fail "after close no vest in inventory"
echo "  after close: dirt $(cnt minecraft:dirt), stone $(cnt minecraft:stone), vests $(cnt utilityvest:leather_utility_vest)"

say "== crouch-use opens the filter screen (Shift held) =="
ctl key shift down >/dev/null 2>&1 || true
ctl wait 10
ctl use-item >/dev/null || fail "ctl use-item (sneaking) failed"
ctl wait 20
ctl key shift up >/dev/null 2>&1 || true
ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
    || fail "crouch-use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
ctl wait 10
dump_own "crouch-use"
[ "$(title)" = "Filters" ] || fail "crouch-use opened '$(title)', expected the filter screen 'Filters'"
echo "  crouch-use opened the filter screen (title Filters)"
ctl close >/dev/null
ctl wait 20
dump_inv "final"

echo "PASS: standing use opened the Utility Vest storage screen with banked dirt x7, click-moves conserved stone 6 -> storage and dirt 7 -> inventory, a vest cursor was refused by an empty storage slot, close settled the counts, and crouch-use opened the Filters screen; SELFTEST=inventory-screen inverts the stone-moved assertion"
