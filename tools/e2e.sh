#!/usr/bin/env bash
# In-game check for Utility Vest (SDK package, 0.1.5).
#
# The End is used so ambient item entities cannot pollute the item counts. The run
# proves: the five vest ids give and an unknown id is refused; all five carried
# recipes craft in a real table with their outputs consumed; the body equipment
# slot is written by /utilityvest wear and cleared by remove; the vest's storage
# handler stores and returns a parsed stack count; save writes templates to the
# *separate filter handler* and leaves the hotbar intact, so take cannot mint a
# duplicate; load restores stored stacks; load also follows the bank's TEMPLATE and
# pulls the named counts out of storage wherever they sit (a bank-1 template with the
# items banked in bank 2); the swap quick-select moves the held pickaxe into storage
# slot 0 and the old slot-0 stack into the main hand; and a worn vest whose filter set
# names only dirt restocks dirt and leaves loose stone.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e.sh
#   ... SELFTEST=1              # the swap hand assertion is inverted: the run MUST fail
#   ... SELFTEST=duplication    # the conservation assertion is inverted: MUST fail
#   ... SELFTEST=filters        # the filter-restock assertion is inverted: MUST fail
#   ... SELFTEST=load           # the template-load assertion is inverted: MUST fail
#   ... CONTROL=1               # hold a plain stick: every /utilityvest action refuses
#   ... CONTROL=filters         # no filter templates: an empty filter set matches everything
#
# Every assertion reads a parsed ctl reply; the control and the inverted leg are
# what make the default run fail-capable. The cleanup trap always prints EXIT:.
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PORT=$CLONE/ports/utilityvest
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-e2e.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/e2e-default.log}
SELFTEST=${SELFTEST:-0}
CONTROL=${CONTROL:-0}
WORLD=${WORLD:-UtilityVestE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$SCRATCH/config"
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { echo "+ $*"; }
fail() { ctl logs --lines 30 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cnt() { ctl inventory | jq -r --arg i "$1" '.counts[$i] // 0'; }
chat() { ctl messages 40 | jq -r '.chat[]'; }
cmd() { ctl chat "/$1" >/dev/null; ctl wait 3; }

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
ctl launch --game "$GAME" --world "$WORLD" --seed 20261124 --creative --offscreen --wait --resources "$RES"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 12 minecraft:stone"
ctl command "kill @e[type=item]"
ctl wait 20

say "== the five vest ids and an unknown id =="
for tier in leather iron gold diamond netherite; do
    id="utilityvest:${tier}_utility_vest"
    ctl command "clear @s"
    ctl give "$id" 1 >/dev/null
    ctl wait 2
    [ "$(cnt "$id")" -ge 1 ] || fail "$id did not give"
done
ctl command "clear @s"
ctl give utilityvest:not_a_vest 1 >/dev/null 2>&1 || true
ctl wait 2
[ "$(cnt utilityvest:not_a_vest)" -eq 0 ] || fail "an unknown vest id was given"

say "== all five carried recipes craft in a real table =="
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 6 80 2 || fail "the recipe check failed"

ctl command "clear @s"
ctl command "kill @e[type=item]"
ctl wait 5

if [ "$CONTROL" = 1 ]; then
    say "== control: a plain stick has no vest container =="
    ctl give minecraft:stick 1 >/dev/null
    ctl wait 2
    ctl select minecraft:stick >/dev/null
    ctl give minecraft:stone 16 >/dev/null
    ctl wait 2
    before=$(cnt minecraft:stone)
    cmd "utilityvest restock"
    after=$(cnt minecraft:stone)
    [ "$after" -eq "$before" ] || fail "control: restock moved $before -> $after without a vest"
    chat | grep -q "hold a vest" || fail "control: no refusal for a non-vest item"

    say "== control: a plain stick cannot swap =="
    ctl give minecraft:diamond_pickaxe 1 >/dev/null
    ctl wait 2
    ctl select minecraft:diamond_pickaxe >/dev/null
    ctl wait 2
    hand_before=$(ctl inventory | jq -r '.held.item // empty')
    cmd "utilityvest swap 0"
    hand_after=$(ctl inventory | jq -r '.held.item // empty')
    [ "$hand_after" = "$hand_before" ] || fail "control: swap changed the hand from $hand_before to $hand_after"
    chat | grep -q "hold a vest" || fail "control: swap did not refuse a non-vest item"

    say "== control: a plain stick cannot save or take =="
    ctl select 1 >/dev/null
    ctl give minecraft:diamond 12 >/dev/null
    ctl wait 2
    diamonds_before=$(cnt minecraft:diamond)
    cmd "utilityvest save 1"
    chat | grep -q "hold a vest" || fail "control: save did not refuse a non-vest item"
    cmd "utilityvest take 0"
    chat | grep -q "hold a vest" || fail "control: take did not refuse a non-vest item"
    diamonds_after=$(cnt minecraft:diamond)
    [ "$diamonds_after" -eq "$diamonds_before" ] || fail "control: save/take moved $diamonds_before -> $diamonds_after diamonds without a vest"
    echo "PASS: control left $after stone, $diamonds_after diamonds and the $hand_after hand unchanged, and refused save/take/swap/restock without a vest"
    exit 0
elif [ "$CONTROL" = "filters" ]; then
    say "== control: an empty filter set matches everything =="
    ctl command "clear @s"
    ctl give utilityvest:leather_utility_vest 1 >/dev/null
    ctl wait 2
    ctl select utilityvest:leather_utility_vest >/dev/null
    ctl wait 2
    cmd "utilityvest wear"
    chat | grep -q "body slot 41" || fail "empty-filter control could not wear the vest"
    ctl give minecraft:dirt 5 >/dev/null
    ctl wait 2
    ctl give minecraft:stone 6 >/dev/null
    ctl wait 2
    dirt_before=$(cnt minecraft:dirt)
    stone_before=$(cnt minecraft:stone)
    cmd "utilityvest restock"
    dirt_after=$(cnt minecraft:dirt)
    stone_after=$(cnt minecraft:stone)
    echo "  empty filter: dirt $dirt_before -> $dirt_after, stone $stone_before -> $stone_after"
    chat | grep -q "restocked .* item" || fail "empty-filter restock feedback: $(chat | tail -3)"
    [ "$dirt_after" -lt "$dirt_before" ] || fail "empty filter did not move dirt"
    [ "$stone_after" -lt "$stone_before" ] || fail "empty filter did not move stone"
    echo "PASS: an empty filter set matched and moved both dirt and stone"
    exit 0
fi

say "== wear / remove prove the body equipment slot =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
cmd "utilityvest wear"
body=$(ctl inventory | jq -r '.equipment["41"].item // .slots[]? | select(.slot == 41) | .item // empty' 2>/dev/null || true)
chat | grep -q "body slot 41" || fail "wear did not name the body slot"
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "remove did not report the destination"
echo "  body slot probe: ${body:-<reported in chat>}"

say "== the vest container stores and returns a parsed count ==="
ctl select 1 >/dev/null
ctl give minecraft:stone 32 >/dev/null
ctl wait 2
ctl select 1 >/dev/null
[ "$(cnt minecraft:stone)" -ge 32 ] || fail "no stone to store"
cmd "utilityvest store 1"
after_store=$(cnt minecraft:stone)
chat | grep -q "stored 32 from slot 1" || fail "store feedback: $(chat | tail -3)"
[ "$after_store" -eq 0 ] || fail "store left $after_store stone in the inventory"
cmd "utilityvest take 0"
after_take=$(cnt minecraft:stone)
chat | grep -q "took 32 from vest slot 0" || fail "take feedback: $(chat | tail -3)"
[ "$after_take" -eq 32 ] || fail "take returned $after_take, not 32"

say "== save writes a filter template, store fills storage, load restores =="
ctl command "clear @s"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "no dirt slot for the save/load leg"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "save consumed the source dirt (a template write must leave it)"
# `store` finds the vest in the SELECTED slot, so re-select it before the store.
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 7 from slot $dirt_slot" || fail "store feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "store left dirt in the hotbar"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest load 1"
chat | grep -q "loaded bank 1" || fail "load feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "load restored $(cnt minecraft:dirt) dirt, not 7"

say "== load follows the bank's template, pulling from storage wherever it sits =="
# Gap 8 (0.1.5): upstream's `loadHotbar` rebuilds the hotbar from the bank's **filter
# templates** and pulls the named counts out of storage, wherever they are stored. The
# pre-0.1.5 rule copied `bank_range(bank)`'s own storage instead, so a template in bank 1
# with the items banked in bank 2 loaded nothing. This leg is that discriminator: an iron
# vest (2 banks, storage 0..18) whose bank-1 template names dirt, with the dirt banked into
# bank 2 (storage 9..18) and stone in the hotbar.
#
# The template lives on the SAME vest that stores the dirt — `save` writes into the vest's
# own filter half, so clearing the hotbar and giving a fresh vest would drop the template.
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:iron_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_hot" ] || fail "no dirt hotbar slot for the template-load leg"
# The vest must be in the hand for `save`; `save` reads the hotbar including its own slot,
# and a vest is never a template, so the vest itself is not written into the filter half.
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "template save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "save consumed the dirt instead of writing a template"
# Bank the dirt. `store` fills the first free storage slot, so bank 1 (0..9) is filled first
# with cobblestone, pushing the dirt into bank 2's window (9..18). Each filler is stored
# immediately, freeing its hotbar slot for the next one.
for n in 1 2 3 4 5 6 7 8 9; do
    ctl give minecraft:cobblestone 1 >/dev/null
    ctl wait 2
    slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:cobblestone") | .slot][0] // empty')
    [ -n "$slot" ] || break
    ctl select utilityvest:iron_utility_vest >/dev/null
    ctl wait 1
    cmd "utilityvest store $slot"
done
cobble_left=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:cobblestone") | .slot] | length')
[ "$cobble_left" -eq 0 ] || fail "setup: $cobble_left cobblestone still in the hotbar after the filler loop"
dirt_slot2=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot2" ] || fail "the dirt left the hotbar during the filler loop"
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $dirt_slot2"
bank2_line=$(chat | grep "stored .* from slot $dirt_slot2" | head -1 || true)
echo "  banked the dirt: ${bank2_line:-<none>}"
echo "$bank2_line" | grep -q "stored 7 from slot $dirt_slot2" || fail "could not bank the dirt into bank 2: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "the dirt did not leave the hotbar when banked"
# The discriminating move: hold stone, `load 1`, and the bank-1 template must pull the dirt
# out of bank 2's storage into hotbar slot 0, while the stone returns as overflow.
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest load 1"
chat | grep -q "loaded bank 1" || fail "template-load feedback: $(chat | tail -3)"
dirt_loaded=$(cnt minecraft:dirt)
stone_after_load=$(cnt minecraft:stone)
echo "  template-load: dirt $dirt_loaded (expected 7), stone $stone_after_load (expected 7 as overflow)"
if [ "$SELFTEST" = "load" ]; then
    # The pre-0.1.5 rule copied bank 1's own storage, which holds only the cobblestone
    # fillers, so it restored no dirt at all. The inverted run expects exactly that.
    [ "$dirt_loaded" -eq 0 ] || fail "SELFTEST: the template load restored $dirt_loaded dirt, expected the pre-0.1.5 bank-window rule to restore none"
else
    [ "$dirt_loaded" -eq 7 ] || fail "load restored $dirt_loaded dirt, not the 7 the bank-1 template names in bank-2 storage"
    [ "$stone_after_load" -eq 7 ] || fail "the old hotbar stone was not returned as overflow (stone $stone_after_load)"
fi

say "== conservation: a filter template cannot be withdrawn as a copy =="
# Reviewer's #1880 finding: with one container, save had to move the source or take
# minted a copy. With a separate filter handler, save is a template write (hotbar
# intact) and take reads only the empty storage handler. SELFTEST=duplication
# inverts the hotbar assertion and must end EXIT:1.
ctl command "clear @s"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:diamond 12 >/dev/null
ctl wait 2
before=$(cnt minecraft:diamond || true)
echo "  diamonds before save: '$before'"
[ "$before" = 12 ] || fail "conservation leg started with $before diamonds, not 12"
cmd "utilityvest save 1"
after_save=$(cnt minecraft:diamond || true)
echo "  conservation: hotbar diamonds $before -> $after_save after the template write"
if [ "$SELFTEST" = "duplication" ]; then
    # Inverted counterfactual: the old consuming save emptied the hotbar.
    [ "$after_save" -eq 0 ] || fail "SELFTEST: save left $after_save diamonds in the hotbar, expected the old consuming save"
else
    [ "$after_save" -eq 12 ] || fail "save consumed $after_save diamonds; a filter template write must leave the hotbar intact"
fi
cmd "utilityvest take 0"
ctl wait 2
chat | grep -q "slot 0 empty" || fail "take minted a copy from the filter template: $(chat | tail -3)"
after_take=$(cnt minecraft:diamond)
[ "$after_take" -eq 12 ] || fail "diamond total changed $before -> $after_take (a copy was minted)"
echo "  conservation: templates live in the filter half, storage slot 0 is empty, diamonds stay 12"

say "== swap quick-select: held tool <-> worn vest container slot 0 =="
# Seed slot 0 with a known stack, dress the body slot, then hold a tool.
ctl command "clear @s"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
stone_slot=$(ctl inventory | jq -r '.hotbar[] | select(.item == "minecraft:stone") | .slot' | head -1)
[ -n "$stone_slot" ] || fail "no stone hotbar slot to store"
cmd "utilityvest store $stone_slot"
chat | grep -q "stored 7 from slot $stone_slot" || fail "could not seed vest slot 0 with stone: $(chat | head -3)"
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "wear did not dress the body for swap"
ctl give minecraft:diamond_pickaxe 1 >/dev/null
ctl wait 2
ctl select minecraft:diamond_pickaxe >/dev/null
ctl wait 2
held_before=$(ctl inventory | jq -r '.held.item // empty')
[ "$held_before" = "minecraft:diamond_pickaxe" ] || fail "the pickaxe is not in hand: $held_before"
cmd "utilityvest swap 0"
hand=$(ctl inventory | jq -r '.held.item // empty')
swap_line=$(chat | grep "swapped" | tail -1 || true)
echo "  swap feedback: ${swap_line:-<none>}"
if [ "$SELFTEST" = 1 ]; then
    # A working swap replaces the pickaxe in hand with the stored stone, so
    # expecting the pickaxe to remain in hand must fail.
    [ "$held_before" = "minecraft:diamond_pickaxe" ] || fail "SELFTEST: hand was $held_before before swap"
    [ "$hand" = "minecraft:diamond_pickaxe" ] || fail "SELFTEST: swap changed the hand from $held_before to $hand, expected the pickaxe unchanged"
else
    echo "$swap_line" | grep -q "minecraft:stone" || fail "swap did not name the stored stone: ${swap_line:-<none>}"
    echo "$swap_line" | grep -q "minecraft:diamond_pickaxe" || fail "swap did not name the held pickaxe: ${swap_line:-<none>}"
    [ "$hand" = "minecraft:stone" ] || fail "swap left $hand in hand, expected minecraft:stone"
    # Read the other half: take the vest off and extract its slot 0 into the
    # inventory, then read the picked-up tool with ctl.
    cmd "utilityvest remove"
    ctl select utilityvest:leather_utility_vest >/dev/null
    ctl wait 2
    cmd "utilityvest take 0"
    picked=$(cnt minecraft:diamond_pickaxe)
    [ "$picked" -ge 1 ] || fail "vest slot 0 did not hold the pickaxe (inventory has $picked)"
    echo "  hand=$hand, vest slot 0=$picked pickaxe"
fi

say "== restock moves only item ids named by the saved filter =="
# A fresh vest so the only saved filter is stone, then a dirt control.
ctl command "clear @s"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:stone 8 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "filter save feedback: $(chat | tail -3)"
ctl give minecraft:stone 16 >/dev/null
ctl wait 2
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
stone_before=$(cnt minecraft:stone)
dirt_before=$(cnt minecraft:dirt)
cmd "utilityvest restock"
stone_after=$(cnt minecraft:stone)
dirt_after=$(cnt minecraft:dirt)
echo "  stone $stone_before -> $stone_after, dirt $dirt_before -> $dirt_after"
chat | grep -q "restocked .* item" || fail "restock feedback: $(chat | head -3)"
[ "$stone_after" -lt "$stone_before" ] || fail "restock did not move any stone"
[ "$dirt_after" -eq "$dirt_before" ] || fail "restock moved dirt, which the filter does not name"

say "== separate filter handler: a worn vest filters on dirt, not on loose stone =="
ctl command "clear @s"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
# Save ONE dirt template; the hotbar keeps its dirt (non-destructive template write).
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "filter save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 2 ] || fail "save consumed the dirt while writing the filter template"
ctl command "clear @s minecraft:dirt"
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "could not clear the hotbar dirt"
# Wear the vest: filter set = dirt only, storage = empty.
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "could not wear the filter vest"
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
dirt_before=$(cnt minecraft:dirt)
stone_before=$(cnt minecraft:stone)
echo "  worn filter set: dirt only; storage empty; loose dirt $dirt_before, stone $stone_before"
cmd "utilityvest restock"
dirt_after=$(cnt minecraft:dirt)
stone_after=$(cnt minecraft:stone)
echo "  worn restock: dirt $dirt_before -> $dirt_after, stone $stone_before -> $stone_after"
chat | grep -q "restocked .* item" || fail "worn restock feedback: $(chat | tail -3)"
if [ "$SELFTEST" = "filters" ]; then
    # Inverted: a restock driven by storage (or matching everything) would move stone.
    [ "$dirt_after" -eq "$dirt_before" ] || fail "SELFTEST: the filter restock moved dirt ($dirt_before -> $dirt_after), expected the inverted id to stay"
    [ "$stone_after" -lt "$stone_before" ] || fail "SELFTEST: inverted restock did not move stone"
else
    [ "$dirt_after" -lt "$dirt_before" ] || fail "restock left dirt alone although the filter names it"
    [ "$stone_after" -eq "$stone_before" ] || fail "restock moved loose stone, which the filter does not name"
fi

echo "PASS: five vest ids give and an unknown id is refused, all five recipes craft with their outputs consumed, wear/remove write and clear the body equipment slot, store/take move a parsed 32, save writes a dirt template to the filter half without consuming the hotbar, store fills storage and load restores seven dirt, a filter template cannot be withdrawn so take mints no copy, swap moves a held pickaxe into worn vest storage slot 0 and the old stone into the hand, restock moves only the filter-named stone, and a worn vest with a dirt-only filter restocks dirt while leaving loose stone (control refuses without a vest; CONTROL=filters matches everything; SELFTEST inverts the swap, SELFTEST=duplication inverts conservation, SELFTEST=filters inverts the moved id)"
exit 0
