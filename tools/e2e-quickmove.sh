#!/usr/bin/env bash
# Shift-click quick-move proof for Utility Vest (0.1.12) — gap 5 remainder.
#
# Upstream (`UVInventoryMenu.quickMoveStack`): a shift-click tries destination
# slots once each in menu order (merge into a same-item stack or fill an
# empty slot), refuses a vest source whole, and extracts exactly what moved.
# `UVFilterMenu.quickMoveStack` returns EMPTY unconditionally, and its
# `clicked()` default branch clears a filter slot's template. At pin 11cd443
# `menu_clicked`'s `mode` is the ClickType id (1 = QUICK_MOVE), so the glue
# plans the shift-click with the pure `quick_move_plan` and executes it in one
# checked transaction. This leg proves, in one game (leather vest, 1 bank,
# held, --offscreen, parsed `ctl screen`/`ctl inventory` only):
#
#   1. Shift-click loose stone x6 in the storage screen: lands whole in the
#      first free storage slot (inventory 6 -> 0, storage x6, conserved).
#   2. Shift-click banked dirt x7 back out: inventory 0 -> 7, storage 0.
#   3. Shift-click a second vest in the inventory: refused whole (upstream
#      vest-source EMPTY) — counts unchanged, nothing in storage.
#   4. Filter screen (crouch-use): shift-click loose dirt moves nothing
#      (quickMoveStack EMPTY); a dirt template set by clicks is then cleared
#      by shift-clicking its filter slot (clicked() default branch).
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-quickmove.sh
#   ... SELFTEST=inventory-quickmove   # inverts the stone-moved assertion: MUST fail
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
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-quickmove.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/quickmove-11cd443/e2e-quickmove-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestQuickmoveE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-quickmove-home.XXXXXX")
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
# Menu-own slots are the >= 300 ids in `ctl screen`; player slots are the rest.
own_slot_with() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot >= 300 and .item == $i)] | first | .slot // empty'; }
own_slot_count() { menu | jq -r --arg i "$1" --argjson s "$2" '[.slots[] | select(.slot == $s)] | first | if .item == $i then .count else 0 end'; }
own_slot_empty() { menu | jq -r '[.slots[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
own_total() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot >= 300 and .item == $i) | .count] | add // 0'; }
inv_slot_with() { menu | jq -r --arg i "$1" '[.slots[] | select(.slot < 300 and .item == $i)] | first | .slot // empty'; }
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

say "== standing use-item opens the storage screen =="
ctl use-item >/dev/null || fail "ctl use-item failed"
ctl wait 20
ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
    || fail "standing use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
ctl wait 10
dump_own "open"
[ "$(title)" = "Utility Vest" ] || fail "storage screen title is '$(title)', expected 'Utility Vest'"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "no banked dirt in the storage slots"
first_free=$(own_slot_empty)
[ -n "$first_free" ] || fail "no empty storage slot in the screen dump"
echo "  banked dirt x7 in storage slot $dirt_own; first free storage slot $first_free"

say "== shift-click loose stone x6: whole stack into the first free storage slot =="
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "no inventory slot holding stone in the screen dump"
echo "  stone inventory menu-slot $stone_inv"
ctl click-slot "$stone_inv" shift >/dev/null || fail "cannot shift-click inventory stone slot $stone_inv"
ctl wait 40
dump_own "stone quick-moved in"
dump_inv "stone quick-moved in"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "shift-click did not move the stone out of the inventory (stone now $(cnt minecraft:stone))"
[ "$(own_total minecraft:stone)" = "6" ] || fail "storage holds x$(own_total minecraft:stone) stone after the shift-click, expected 6 conserved (6 in)"
[ "$(own_slot_count minecraft:stone "$first_free")" = "6" ] \
    || fail "stone landed in storage slot $(own_slot_with minecraft:stone), expected the first free slot $first_free x6 (destination order)"
if [ "$SELFTEST" = "inventory-quickmove" ]; then
    fail "SELFTEST: the stone shift-click conserved stone (inventory 0, first free storage slot $first_free x6), expected the inverted assertion (stone still loose) to hold"
fi
echo "  stone quick-moved: inventory 6 -> 0, storage slot $first_free x6 (first free destination)"

say "== shift-click banked dirt x7 back out: inventory 0 -> 7 =="
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "banked dirt no longer in storage before move-out"
ctl click-slot "$dirt_own" shift >/dev/null || fail "cannot shift-click storage dirt slot $dirt_own"
ctl wait 40
dump_own "dirt quick-moved out"
dump_inv "dirt quick-moved out"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "dirt after shift-click out is $(cnt minecraft:dirt), expected 7 back in the inventory"
[ "$(own_total minecraft:dirt)" = "0" ] || fail "storage still holds x$(own_total minecraft:dirt) dirt after shift-click out: the stack was copied, not moved"
echo "  dirt quick-moved out: storage x7 -> 0, inventory 0 -> 7"

say "== shift-click a vest in the inventory: refused whole (no vest in storage) =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl wait 20
vest_before=$(cnt utilityvest:leather_utility_vest)
# While the storage screen is open, `ctl inventory` counts also include the
# menu-anchored held vest, so the absolute number is one higher than the real
# stacks; the refusal claim is the before/after equality asserted below.
[ "$vest_before" -ge 2 ] || fail "setup: inventory vests are $vest_before, expected held + given (>= 2 under the open menu)"
vest_inv=$(menu | jq -r --argjson h "$held_slot" '[.slots[] | select(.slot < 300 and .item == "utilityvest:leather_utility_vest" and .slot != $h)] | first | .slot // empty')
[ -n "$vest_inv" ] || fail "no second vest inventory slot (held menu slot $held_slot)"
echo "  second vest at inventory menu-slot $vest_inv; vests before shift-click: $vest_before"
ctl click-slot "$vest_inv" shift >/dev/null || fail "cannot shift-click inventory vest slot $vest_inv"
ctl wait 40
dump_own "vest shift-click refused"
[ "$(own_total utilityvest:leather_utility_vest)" = "0" ] \
    || fail "a vest shift-click landed in storage (x$(own_total utilityvest:leather_utility_vest)): upstream vest-source refusal missing"
[ "$(cnt utilityvest:leather_utility_vest)" -eq "$vest_before" ] \
    || fail "vest count changed on shift-click: $vest_before -> $(cnt utilityvest:leather_utility_vest), expected refused whole"
echo "  vest refused: storage vests 0, inventory vests still $vest_before"

say "== close storage; crouch-use opens the filter screen =="
ctl close >/dev/null
ctl wait 20
dump_inv "after storage close"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "after close dirt is $(cnt minecraft:dirt), expected 7"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "after close loose stone is $(cnt minecraft:stone), expected 0 (6 banked)"
ctl key shift down >/dev/null 2>&1 || true
ctl wait 10
ctl use-item >/dev/null || fail "ctl use-item (sneaking) failed"
ctl wait 20
ctl key shift up >/dev/null 2>&1 || true
ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
    || fail "crouch-use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
ctl wait 10
dump_own "filters open"
[ "$(title)" = "Filters" ] || fail "crouch-use opened '$(title)', expected the filter screen 'Filters'"

say "== filter menu: shift-click loose dirt moves nothing (quickMoveStack EMPTY) =="
dirt_inv=$(inv_slot_with minecraft:dirt)
[ -n "$dirt_inv" ] || fail "no inventory slot holding dirt in the filter screen dump"
ctl click-slot "$dirt_inv" shift >/dev/null || fail "cannot shift-click dirt slot $dirt_inv in the filter menu"
ctl wait 40
dump_own "filter inventory shift-click"
[ "$(cnt minecraft:dirt)" -eq 7 ] \
    || fail "filter-menu shift-click moved dirt (inventory now $(cnt minecraft:dirt)): upstream UVFilterMenu.quickMoveStack is EMPTY, expected nothing to move"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter-menu shift-click wrote a dirt slot in the filter half (x$(own_total minecraft:dirt)), expected no template from a shift-click"
echo "  filter-menu inventory shift-click: dirt still 7 loose, no template written"

say "== filter menu: set a dirt template by clicks, then shift-click it cleared =="
filter0=$(own_slot_empty)
[ -n "$filter0" ] || fail "no empty filter slot in the open menu"
ctl click-slot "$dirt_inv" >/dev/null || fail "cannot click inventory dirt slot $dirt_inv"
ctl wait 20
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "pickup did not take the dirt stack onto the cursor (dirt now $(cnt minecraft:dirt))"
ctl click-slot "$filter0" >/dev/null || fail "cannot click filter slot $filter0"
ctl wait 20
[ "$(own_slot_count minecraft:dirt "$filter0")" = "1" ] \
    || fail "filter slot $filter0 holds x$(own_slot_count minecraft:dirt "$filter0") dirt after the template click, expected the one-count copy x1"
echo "  template set: filter slot $filter0 = dirt x1, cursor dirt x$(carried_count)"
ctl click-slot "$dirt_inv" >/dev/null || fail "cannot put the cursor dirt back on inventory slot $dirt_inv"
ctl wait 20
ctl click-slot "$filter0" shift >/dev/null || fail "cannot shift-click filter slot $filter0"
ctl wait 40
dump_own "filter template shift-clicked"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter slot still holds dirt x$(own_total minecraft:dirt) after shift-click: upstream clicked() default clears it"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "dirt after template clear is $(cnt minecraft:dirt), expected 7 loose (template copies are not items)"
echo "  filter-menu filter-slot shift-click: template cleared, dirt still 7 loose"

ctl close >/dev/null
ctl wait 20
dump_inv "final"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "final dirt is $(cnt minecraft:dirt), expected 7"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "final loose stone is $(cnt minecraft:stone), expected 0 (6 banked)"
[ "$(cnt utilityvest:leather_utility_vest)" -ge 1 ] || fail "final: no vest in inventory"

echo "PASS: storage shift-clicks conserved stone 6 -> first free storage slot and dirt x7 -> inventory, a vest shift-click was refused whole, and in the filter menu a shift-click moved nothing but cleared a click-set template; SELFTEST=inventory-quickmove inverts the stone-moved assertion"
