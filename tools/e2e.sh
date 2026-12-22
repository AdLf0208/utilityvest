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
# items banked in bank 2, and a bank-5 template with the items banked at slot 0 - the
# window-copy discriminator, since bank 5's template and storage windows coincide);
# the swap quick-select moves the held pickaxe into storage
# slot 0 and the old slot-0 stack into the main hand; and a worn vest whose filter set
# names only dirt restocks dirt and leaves loose stone; and a held vest's right click
# (use-item) opens the storage screen standing and the filter screen crouching; and a
# leather vest's contents survive the leather->iron upgrade crafted in the real table:
# banked storage keeps its slots and the filter template rides into the wider window; and
# the cursor Swap conserves exact totals in both menus while a menu template-set copies
# one template unconsumed, and a dropped vest destroyed in spectator spills only its real
# stored stacks, never its filter templates - the hosted entry of tools/e2e-duplication.sh.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e.sh
#   ... SELFTEST=1              # the swap hand assertion is inverted: the run MUST fail
#   ... SELFTEST=duplication    # the conservation assertion is inverted: MUST fail
#   ... SELFTEST=filters        # the filter-restock assertion is inverted: MUST fail
#   ... SELFTEST=load           # the template-load assertion is inverted: MUST fail
#   ... SELFTEST=bank2|bank3|bank4|bank5  # a tier's bank restock assertion is inverted: MUST fail
#   ... SELFTEST=bank5-cross   # the bank-5 cross-bank load assertion is inverted: MUST fail
#   ... SELFTEST=take-refusal # the all-or-nothing take refusal is inverted: MUST fail
#   ... SELFTEST=load-refusal # the all-or-nothing load refusal is inverted: MUST fail
#   ... SELFTEST=atomic       # the partial-headroom take refusal is inverted: MUST fail
#   ... SELFTEST=vision-model   # the frame's checker/id assertions are inverted: MUST fail
#   ... SELFTEST=use-open      # the use-item menu title assertion is inverted: MUST fail
#   ... SELFTEST=use-on-open   # the block-click (use_on) menu title assertion is inverted: MUST fail
#   ... SELFTEST=upgrade      # the tier-upgrade carry assertion is inverted: MUST fail
#   ... SELFTEST=cursor-swap|filter-swap|spill  # a duplication-family assertion is inverted: MUST fail
#   ... SELFTEST=swap|throw|clone|pickup-all|filter-modes  # a click-mode assertion is inverted: MUST fail
#   ... SELFTEST=inventory-quickmove  # the shift-click conservation assertion is inverted: MUST fail
#   ... SELFTEST=keys         # the V-key hand assertion is inverted: MUST fail
#   ... SELFTEST=keys-ghost   # the V-leg ghost probe assertion is inverted: MUST fail
#   ... SELFTEST=body-slot    # the remove/body-slot conservation count is inverted: MUST fail
#   ... SELFTEST=body-refuse  # the non-vest body refusal is inverted: MUST fail
#   ... SELFTEST=wear-refuse  # the no-vest wear refusal is inverted: MUST fail
#   ... SELFTEST=wear-swap    # the wear-over-a-worn-vest body id is inverted: MUST fail
#   ... SELFTEST=wear-source  # the wear-from-the-off-hand body id is inverted: MUST fail
#   ... CONTROL=1               # hold a plain stick: every /utilityvest action refuses
#   ... CONTROL=filters         # no filter templates: an empty filter set matches everything
#
# Every assertion reads a parsed ctl reply; the control and the inverted leg are
# what make the default run fail-capable. The cleanup trap always prints EXIT:.
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
# Absolute tools dir: the run cds into a scratch home, so a relative $0 would break later.
HERE=$(cd "$(dirname "$0")" && pwd)
PORT=${PORT:-$CLONE}
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-e2e.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/e2e-default.log}
# Screenshot landing: hosted sets SHOT_DIR to the repo's e2e-shots/ (exported as the
# e2e-shots artifact); local runs keep the frame in the port evidence tree.
SHOT_DIR=${SHOT_DIR:-$CLONE/ports/_shared/evidence/utilityvest/shots}
SELFTEST=${SELFTEST:-0}
CONTROL=${CONTROL:-0}
WORLD=${WORLD:-UtilityVestE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")" "$SHOT_DIR"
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
# The open screen's title as plain text (the reply's title is a text-component list).
menu_title() { ctl screen | jq -r '(.title // "") | if type == "string" then . else map(.text // "") | join("") end'; }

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
# Teleport first so the End's chunks are loaded before the floor fill (a fill
# into unloaded chunks answers "That position is not loaded"), then stand on
# the floor: filling after a high teleport races the fall, and a missing floor
# made the spill rig flaky (run 50729394157 dropped its vest at y=65 instead
# of resting at 80, and run 50732238845 failed the recipe leg from the same).
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "execute in minecraft:the_end run fill -8 79 -8 8 79 12 minecraft:stone"
ctl wait 2
ctl command "execute in minecraft:the_end run tp @s 0 80 0"
ctl wait 10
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
python3 "$HERE/craft_check.py" "$SOCK" "$CTL" 6 80 2 || fail "the recipe check failed"
# craft_check leaves the crafting table screen open; later legs that click in the
# world (use-item) need the playing screen. Close it right away, not just before use.
ctl close >/dev/null 2>&1 || true
ctl wait 2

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
    [ "$dirt_loaded" -eq 0 ] || fail "SELFTEST: the template load restored $dirt_loaded dirt, expected the pre-0.1.5 bank-window rule to restore none (selftest: must fail)"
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
    [ "$after_save" -eq 0 ] || fail "SELFTEST: save left $after_save diamonds in the hotbar, expected the old consuming save (selftest: must fail)"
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
    [ "$held_before" = "minecraft:diamond_pickaxe" ] || fail "SELFTEST: hand was $held_before before swap (selftest, must fail)"
    [ "$hand" = "minecraft:diamond_pickaxe" ] || fail "SELFTEST: swap changed the hand from $held_before to $hand, expected the pickaxe unchanged (selftest, must fail)"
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
    [ "$dirt_after" -eq "$dirt_before" ] || fail "SELFTEST: the filter restock moved dirt ($dirt_before -> $dirt_after), expected the inverted id to stay (selftest: must fail)"
    [ "$stone_after" -lt "$stone_before" ] || fail "SELFTEST: inverted restock did not move stone (selftest: must fail)"
else
    [ "$dirt_after" -lt "$dirt_before" ] || fail "restock left dirt alone although the filter names it"
    [ "$stone_after" -eq "$stone_before" ] || fail "restock moved loose stone, which the filter does not name"
fi

say "== higher-tier banks in game: iron bank 2, gold bank 3, diamond bank 4, netherite bank 5 =="
# The tier table (runtime::BANKS = [1,2,3,4,5]) maps iron/gold/diamond/netherite to 2/3/4/5
# banks of nine. Every tier runs here, bank 5 included (it used to live only in the
# separately-run tools/e2e-tier.sh): save/load address the tier's TOP bank window, a worn
# vest with only that bank's filter restocks the named id and not another, and the
# registered storage handler is exactly banks*9 slots (the last slot is reachable, the
# next is refused with (0..banks*9)).
bank_leg() {
    tier=$1
    bank=$2
    selftest_name=$3
    vest="utilityvest:${tier}_utility_vest"
    bound=$((bank * 9))
    top=$((bound - 1))

    say "-- $tier vest: bank $bank, storage 0..$bound"
    # A worn vest survives `/clear @s` (the 26.3 body equipment slot is outside the
    # inventory set the pin's clear walks), and `wear`/`restock` prefer the held vest,
    # so a leftover worn vest from the previous leg would be displaced into the hand
    # and restock against the wrong filter (run 50143262072: gold restocked 13 with
    # the iron control's empty filter). Remove it first.
    cmd "utilityvest remove"
    ctl command "clear @s"
    ctl wait 2
    ctl give "$vest" 1 >/dev/null
    ctl wait 2
    ctl select "$vest" >/dev/null
    ctl wait 2
    ctl give minecraft:dirt 2 >/dev/null
    ctl wait 2
    ctl select "$vest" >/dev/null
    ctl wait 2
    cmd "utilityvest save $bank"
    chat | grep -q "filter bank $bank of $vest" || fail "$tier: save $bank feedback: $(chat | tail -3)"
    [ "$(cnt minecraft:dirt)" -eq 2 ] || fail "$tier: save $bank consumed the dirt template"

    # Bank the dirt, then load the same bank: a save that wrote another bank's
    # window restores nothing here.
    dirt_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
    [ -n "$dirt_hot" ] || fail "$tier: no dirt hotbar slot after save $bank"
    ctl select "$vest" >/dev/null
    ctl wait 1
    cmd "utilityvest store $dirt_hot"
    chat | grep -q "stored 2 from slot $dirt_hot in $bank bank(s)" || fail "$tier: store feedback: $(chat | tail -3)"
    [ "$(cnt minecraft:dirt)" -eq 0 ] || fail "$tier: dirt did not leave the hotbar"
    ctl select "$vest" >/dev/null
    ctl wait 1
    cmd "utilityvest load $bank"
    chat | grep -q "loaded bank $bank" || fail "$tier: load $bank feedback: $(chat | tail -3)"
    loaded=$(cnt minecraft:dirt)
    echo "  $tier bank $bank: save/load restored dirt $loaded (expected 2) from the bank-$bank template"
    [ "$loaded" -eq 2 ] || fail "$tier: load $bank restored $loaded dirt, not the 2 the bank-$bank template names"

    # Worn: only the top bank's filter names dirt, so restock moves dirt and leaves stone.
    ctl select "$vest" >/dev/null
    ctl wait 1
    cmd "utilityvest wear"
    chat | grep -q "body slot 41" || fail "$tier: could not wear the vest"
    ctl give minecraft:dirt 5 >/dev/null
    ctl wait 2
    ctl give minecraft:stone 6 >/dev/null
    ctl wait 2
    dirt_before=$(cnt minecraft:dirt)
    stone_before=$(cnt minecraft:stone)
    cmd "utilityvest restock"
    dirt_after=$(cnt minecraft:dirt)
    stone_after=$(cnt minecraft:stone)
    echo "  $tier bank $bank restock: dirt $dirt_before -> $dirt_after, stone $stone_before -> $stone_after"
    chat | grep -q "restocked .* item" || fail "$tier: restock feedback: $(chat | tail -3)"
    if [ "$SELFTEST" = "$selftest_name" ]; then
        # Inverted: a restock that matches everything (or reads another bank) moves stone.
        [ "$dirt_after" -eq "$dirt_before" ] || fail "SELFTEST: $tier bank-$bank restock moved dirt ($dirt_before -> $dirt_after), expected the inverted id to stay (selftest: must fail)"
        [ "$stone_after" -lt "$stone_before" ] || fail "SELFTEST: $tier inverted bank-$bank restock did not move stone (selftest: must fail)"
    else
        [ "$dirt_after" -lt "$dirt_before" ] || fail "$tier bank-$bank restock left dirt alone although the bank-$bank filter names it"
        [ "$stone_after" -eq "$stone_before" ] || fail "$tier bank-$bank restock moved loose stone, which the filter does not name"
    fi

    # Storage bound: the last slot of banks*9 is addressable, the next is refused.
    ctl give minecraft:diamond_pickaxe 1 >/dev/null
    ctl wait 2
    ctl select minecraft:diamond_pickaxe >/dev/null
    ctl wait 2
    cmd "utilityvest swap $top"
    # `chat` is newest-first and keeps the last 40 lines, so an earlier leg's swap
    # reply is still in the buffer: filter to this slot and take the newest match.
    swap_line=$(chat | grep "swapped" | grep "slot $top" | head -1 || true)
    echo "  $tier swap $top: ${swap_line:-<none>}"
    echo "$swap_line" | grep -q "into empty vest slot $top" || fail "$tier: swap could not reach storage slot $top: ${swap_line:-<none>}"
    cmd "utilityvest remove"
    chat | grep -q "removed vest to slot" || fail "$tier: could not remove the vest"
    ctl select "$vest" >/dev/null
    ctl wait 1
    cmd "utilityvest take $top"
    take_line=$(chat | grep "from vest slot $top" | head -1 || true)
    echo "  $tier take $top: ${take_line:-<none>}"
    echo "$take_line" | grep -q "took 1 from vest slot $top" || fail "$tier: take $top did not return the parsed count: ${take_line:-<none>}"
    cmd "utilityvest take $bound"
    bound_line=$(chat | grep "slot $bound out of range" | head -1 || true)
    echo "  $tier take $bound: ${bound_line:-<none>}"
    echo "$bound_line" | grep -q "slot $bound out of range (0..$bound)" || fail "$tier: take $bound did not report the storage bound: ${bound_line:-<none>}"

    # Differential: a fresh vest with no filter moves BOTH ids, so the filtered
    # leg's "stone stays" above is the filter, not an inability to move stone.
    ctl command "clear @s"
    ctl wait 2
    ctl give "$vest" 1 >/dev/null
    ctl wait 2
    ctl select "$vest" >/dev/null
    ctl wait 2
    cmd "utilityvest wear"
    chat | grep -q "body slot 41" || fail "$tier: empty-filter control could not wear the vest"
    ctl give minecraft:dirt 5 >/dev/null
    ctl wait 2
    ctl give minecraft:stone 6 >/dev/null
    ctl wait 2
    c_dirt_before=$(cnt minecraft:dirt)
    c_stone_before=$(cnt minecraft:stone)
    cmd "utilityvest restock"
    c_dirt_after=$(cnt minecraft:dirt)
    c_stone_after=$(cnt minecraft:stone)
    echo "  $tier bank $bank empty-filter control: dirt $c_dirt_before -> $c_dirt_after, stone $c_stone_before -> $c_stone_after"
    [ "$c_dirt_after" -lt "$c_dirt_before" ] || fail "$tier: empty-filter control did not move dirt"
    [ "$c_stone_after" -lt "$c_stone_before" ] || fail "$tier: empty-filter control did not move stone"
    # Leave no worn vest behind for the next leg (see the note at the top of this leg).
    cmd "utilityvest remove"
    chat | grep -q "removed vest to slot" || fail "$tier: could not remove the control vest"
}

bank_leg iron 2 bank2
bank_leg gold 3 bank3
bank_leg diamond 4 bank4
bank_leg netherite 5 bank5

say "== cross-bank load: a bank-5 template pulls dirt banked at slot 0 =="
# Bank 5's template window (36..45) EQUALS its storage window, so a `load 5` that copied
# the bank's own storage window would restore nothing from dirt banked at slot 0 (bank 1's
# window) - and the 0.1.16 defect ("load restored bank 1's templates") lived exactly in
# this window arithmetic. The template must pull by name from wherever storage holds it.
cmd "utilityvest remove"
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:netherite_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 5"
chat | grep -q "filter bank 5 of utilityvest:netherite_utility_vest" || fail "cross-bank: save 5 feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 2 ] || fail "cross-bank: save 5 consumed the dirt template"
dirt_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_hot" ] || fail "cross-bank: no dirt hotbar slot after save 5"
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 1
cmd "utilityvest store $dirt_hot"
chat | grep -q "stored 2 from slot $dirt_hot in 5 bank(s)" || fail "cross-bank: store feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "cross-bank: the dirt did not leave the hotbar when banked"
# `store` fills the first free storage slot, which is slot 0 on the fresh vest - and slot 0
# is outside bank 5's window, so a window copy has nothing to restore. Prove the bank-5
# window really is empty before the load: take 36 is refused as empty.
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 1
cmd "utilityvest take 36"
chat | grep -q "slot 36 empty" || fail "cross-bank: the dirt is inside bank 5's window, not at slot 0: $(chat | tail -3)"
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 1
cmd "utilityvest load 5"
chat | grep -q "loaded bank 5" || fail "cross-bank: load 5 feedback: $(chat | tail -3)"
cross_loaded=$(cnt minecraft:dirt)
echo "  bank 5 cross-bank: template dirt x2, dirt banked at slot 0, load 5 restored dirt $cross_loaded (a bank-window copy would restore 0)"
if [ "$SELFTEST" = "bank5-cross" ]; then
    # Inverted: the bank-window copy restores nothing, so expecting 0 must fail against
    # a load that really pulled the template's 2 out of slot 0.
    [ "$cross_loaded" -eq 0 ] || fail "SELFTEST: load 5 restored $cross_loaded dirt from slot-0 storage, expected the inverted bank-window copy to restore none (selftest: must fail)"
else
    [ "$cross_loaded" -eq 2 ] || fail "cross-bank: load 5 restored $cross_loaded dirt, not the 2 the bank-5 template names (the dirt sits at slot 0, outside bank 5's window)"
fi

say "== all-or-nothing: take refuses a full inventory and leaves the vest slot untouched =="
# #1880 items 2+3: take checks that the acting player's main inventory can receive the
# whole stack (can_receive) BEFORE it extracts. A full inventory is refused whole; the
# source stays banked, so clearing one slot and taking again returns exactly the 2.
# An extract-then-give would have nothing left to return.
cmd "utilityvest remove"
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:netherite_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "take-refusal: no dirt hotbar slot"
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 1
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 2 from slot $dirt_slot" || fail "take-refusal: could not bank the dirt: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "take-refusal: the dirt did not leave the hotbar"
# Fill every main-inventory slot (36 = the held vest + 35 stone stacks).
for _ in $(seq 1 35); do ctl give minecraft:stone 64 >/dev/null; done
ctl wait 10
occupied=$(ctl inventory | jq -r '[.hotbar[], .main[] | select(.item != null)] | length')
echo "  take-refusal: main-inventory slots occupied: $occupied (expected 36)"
[ "$occupied" -eq 36 ] || fail "take-refusal: the inventory is not full ($occupied/36 slots)"
cmd "utilityvest take 0"
take_line=$(chat | grep "take refused\|from vest slot 0" | head -1 || true)
echo "  take-refusal: ${take_line:-<none>}"
if [ "$SELFTEST" = "take-refusal" ]; then
    # Inverted: the pre-#1880 take extracted first and gave after, reporting the count
    # even with nowhere to put it. Expecting that unguarded reply must fail now.
    echo "$take_line" | grep -q "took 2 from vest slot 0" || fail "SELFTEST: take refused a full inventory (${take_line:-<none>}), expected the unguarded take to return 2 (selftest: must fail)"
else
    echo "$take_line" | grep -q "take refused: inventory cannot receive 2, vest slot 0 unchanged" || fail "take-refusal: expected the all-or-nothing refusal, got: ${take_line:-<none>}"
fi
# One slot freed: the still-banked 2 come back, proving the refusal extracted nothing.
ctl command "clear @s minecraft:stone 64"
ctl wait 2
cmd "utilityvest take 0"
take2_line=$(chat | grep "from vest slot 0" | head -1 || true)
echo "  take-refusal after clearing one slot: ${take2_line:-<none>}"
echo "$take2_line" | grep -q "took 2 from vest slot 0" || fail "take-refusal: the refused take had extracted the stack (second take: ${take2_line:-<none>})"
[ "$(cnt minecraft:dirt)" -eq 2 ] || fail "take-refusal: dirt after the second take is $(cnt minecraft:dirt), not 2"

say "== all-or-nothing: load refuses when the old hotbar cannot be returned =="
# #1880 items 2+3: load checks that the overflow (old hotbar stacks no template named)
# fits the inventory as it will look AFTER the planned hotbar replaces slots 0..9. A full
# inventory refuses whole: no hotbar write, no draw, no give, and the banked templates stay.
cmd "utilityvest remove"
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:netherite_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
ctl give minecraft:iron_ingot 3 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 5"
chat | grep -q "filter bank 5 of utilityvest:netherite_utility_vest" || fail "load-refusal: save 5 feedback: $(chat | tail -3)"
for id in minecraft:dirt minecraft:iron_ingot; do
    hot=$(ctl inventory | jq -r --arg i "$id" '[.hotbar[] | select(.item == $i) | .slot][0] // empty')
    [ -n "$hot" ] || fail "load-refusal: no $id hotbar slot after save 5"
    ctl select utilityvest:netherite_utility_vest >/dev/null
    ctl wait 1
    cmd "utilityvest store $hot"
    chat | grep -q "stored .* from slot $hot" || fail "load-refusal: could not bank $id: $(chat | tail -3)"
done
[ "$(cnt minecraft:dirt)" -eq 0 ] && [ "$(cnt minecraft:iron_ingot)" -eq 0 ] || fail "load-refusal: the template items did not leave the hotbar"
for _ in $(seq 1 35); do ctl give minecraft:stone 64 >/dev/null; done
ctl wait 10
occupied=$(ctl inventory | jq -r '[.hotbar[], .main[] | select(.item != null)] | length')
echo "  load-refusal: main-inventory slots occupied: $occupied (expected 36)"
[ "$occupied" -eq 36 ] || fail "load-refusal: the inventory is not full ($occupied/36 slots)"
hotbar_before=$(ctl inventory | jq -c '[.hotbar[] | {slot, item, count}]')
cmd "utilityvest load 5"
load_line=$(chat | grep "loaded bank 5\|load refused" | head -1 || true)
echo "  load-refusal: ${load_line:-<none>}"
if [ "$SELFTEST" = "load-refusal" ]; then
    # Inverted: the pre-#1880 load rebuilt the hotbar inside its transaction and gave the
    # overflow back afterwards unchecked. Expecting a successful load must fail now.
    echo "$load_line" | grep -q "loaded bank 5" || fail "SELFTEST: load refused a full inventory (${load_line:-<none>}), expected the unguarded load to move the hotbar (selftest: must fail)"
else
    echo "$load_line" | grep -q "load refused: no room for the old hotbar, nothing moved" || fail "load-refusal: expected the all-or-nothing refusal, got: ${load_line:-<none>}"
fi
hotbar_after=$(ctl inventory | jq -c '[.hotbar[] | {slot, item, count}]')
[ "$hotbar_before" = "$hotbar_after" ] || fail "load-refusal: the hotbar changed on a refused load: $hotbar_before -> $hotbar_after"
# The source is untouched: the banked template items are still in storage.
ctl command "clear @s minecraft:stone 64"
ctl wait 2
cmd "utilityvest take 0"
chat | grep -q "took 2 from vest slot 0" || fail "load-refusal: the refused load had consumed the banked dirt: $(chat | tail -3)"
ctl command "clear @s minecraft:stone 64"
ctl wait 2
cmd "utilityvest take 1"
chat | grep -q "took 3 from vest slot 1" || fail "load-refusal: the refused load had consumed the banked iron: $(chat | tail -3)"

say "== all-or-nothing: take refuses when only part of the stack fits (4 headroom, take 7) =="
# The atomic half of the same refusal family (#1880 item 5): can_receive simulates
# the destination sequentially, so a take of 7 into a single 60-dirt stack (4
# headroom) and no empty slot must be refused whole, not delivered as 4. The
# zero-headroom case is the take-refusal leg above; e2e-atomic.sh asserted this
# partial-headroom case outside the hosted entry.
cmd "utilityvest remove"
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "atomic: no dirt hotbar slot"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 1
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 7 from slot $dirt_slot" || fail "atomic: could not bank the dirt: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "atomic: banking left dirt in the hotbar"
# Every main slot occupied: one dirt-60 stack (headroom 4) + 34 stone-64 stacks.
ctl give minecraft:dirt 60 >/dev/null
ctl wait 2
for _ in $(seq 1 34); do ctl give minecraft:stone 64 >/dev/null; done
ctl wait 10
occupied=$(ctl inventory | jq -r '[.hotbar[], .main[] | select(.item != null)] | length')
echo "  atomic: main-inventory slots occupied: $occupied (expected 36)"
[ "$occupied" -eq 36 ] || fail "atomic: the inventory is not full ($occupied/36 slots)"
[ "$(cnt minecraft:dirt)" -eq 60 ] || fail "atomic: setup dirt is $(cnt minecraft:dirt), not 60"
[ "$(cnt minecraft:stone)" -eq 2176 ] || fail "atomic: setup stone is $(cnt minecraft:stone), not 2176 (34x64)"
echo "  atomic: dirt headroom 4, no empty slot, 7 dirt banked at vest slot 0"
cmd "utilityvest take 0"
take_line=$(chat | grep "take refused\|from vest slot 0" | tail -1 || true)
echo "  atomic: ${take_line:-<none>}"
if [ "$SELFTEST" = "atomic" ]; then
    # Inverted: a partial-delivery take would have crammed 4 dirt in and reported
    # a take. Expecting the whole 7 must fail on the guarded product.
    echo "$take_line" | grep -q "took 7 from vest slot 0" || fail "SELFTEST: take refused a partially full inventory (${take_line:-<none>}), expected the unguarded take to return 7 (selftest: must fail)"
else
    echo "$take_line" | grep -q "take refused: inventory cannot receive 7, vest slot 0 unchanged" || fail "atomic: expected the whole-stack refusal, got: ${take_line:-<none>}"
fi
[ "$(cnt minecraft:dirt)" -eq 60 ] || fail "atomic: the refused take changed inventory dirt to $(cnt minecraft:dirt)"
[ "$(cnt minecraft:stone)" -eq 2176 ] || fail "atomic: the refused take changed inventory stone to $(cnt minecraft:stone)"
# The source stayed whole: with one slot freed the same take returns exactly 7.
ctl command "clear @s minecraft:dirt 60"
ctl wait 2
cmd "utilityvest take 0"
take2_line=$(chat | grep "from vest slot 0" | tail -1 || true)
echo "  atomic after clearing the 60-dirt stack: ${take2_line:-<none>}"
echo "$take2_line" | grep -q "took 7 from vest slot 0" || fail "atomic: the refused take had extracted the stack (second take: ${take2_line:-<none>})"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "atomic: dirt after the second take is $(cnt minecraft:dirt), not 7"

say "== use-item opens the vest menu (standing: storage, crouching: filters) =="
ctl close >/dev/null 2>&1 || true
ctl wait 2
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store 1"
chat | grep -q "stored 7 from slot 1" || fail "use-open: store did not bank the dirt: $(chat | tail -3)"
# The recipe leg parked the player at the crafting table (craft_check.py tps to
# it and aims at it). A right click on a block never reaches the item part at
# this pin (use_item_fallthrough returns None when on_block), so click air:
# back to the platform centre, looking straight up.
ctl command "execute in minecraft:the_end run tp @s 0 80 0"
ctl wait 5
ctl look 0 -90
ctl wait 2
use_reply=$(ctl use-item 2>&1) || fail "use-open: ctl use-item failed: $use_reply"
ctl wait 5
use_title=$(menu_title)
use_banked=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:dirt")] | if length > 0 then "\(.[0].slot)x\(.[0].count)" else empty end')
echo "  use-item standing: reply=$use_reply title='${use_title:-<none>}' banked_dirt=${use_banked:-<none>} screen=$(ctl state | jq -r '.screen // "none"')"
if [ "$SELFTEST" = "use-open" ]; then
    [ "$use_title" != "Utility Vest" ] || fail "SELFTEST: use-item opened the storage menu (title '$use_title'), expected the inverted title assertion (selftest: must fail)"
else
    [ "$use_title" = "Utility Vest" ] || fail "use-item did not open the storage menu: title '${use_title:-<none>}', expected 'Utility Vest' (reply=$use_reply)"
    [ -n "$use_banked" ] || fail "use-item: the storage menu shows no banked dirt (300+ slots: $(ctl screen | jq -c '[.slots[] | select(.slot >= 300 and .item != null)]'))"
fi
ctl close >/dev/null 2>&1 || true
ctl wait 2
ctl key shift down
ctl wait 2
use_reply=$(ctl use-item 2>&1) || fail "use-open: crouching ctl use-item failed: $use_reply"
ctl key shift up
ctl wait 5
use_title=$(menu_title)
echo "  use-item crouching: reply=$use_reply title='${use_title:-<none>}'"
[ "$use_title" = "Filters" ] || fail "crouch-use did not open the filter menu: title '${use_title:-<none>}', expected 'Filters' (reply=$use_reply)"
ctl close >/dev/null 2>&1 || true
ctl wait 2

say "== block click: a non-consuming block falls through to the vest use =="
# A bounded retry around the aim: the reach ray intermittently misses right
# after a teleport or menu close (the documented reach flake, seen in prior
# hosted attempts as "no face of block ... is visible from here"). Three
# attempts with a settle wait between; the final attempt is left to fail.
aim_at() {
    local x=$1 y=$2 z=$3 attempt
    for attempt in 1 2 3 4 5; do
        ctl look 0 0 >/dev/null 2>&1 || true
        if ctl look-at-block "$x" "$y" "$z" >/dev/null 2>&1; then return 0; fi
        echo "  look-at-block $x $y $z attempt $attempt missed; retrying"
        ctl wait 10
    done
    ctl look-at-block "$x" "$y" "$z" >/dev/null
}
# Measured (hosted run 50294673895): a right click on a dirt block opens the
# vest menu through Item.use - use_hand runs the block phase first, and when
# the block consumes nothing the click falls through to use_hand(None), where
# the vest's use part opens the menu (ItemPart::use_on is not reached on the
# on_block path, item_fallthrough.rs). A crafting table consumes the click, so
# its screen opens and the item part never runs (upstream Item.use does not
# run there either). The prior Next-slice premise ("a dirt-wall click does
# nothing") was wrong: it was measured only against a crafting table.
ctl command "execute in minecraft:the_end run setblock 0 80 2 minecraft:dirt"
ctl wait 2
aim_at 0 80 2
ctl wait 2
# The crosshair really is on the block (a failed aim would make the click an air
# click, which the air leg above already covers - so assert the target parsed).
aimed=$(ctl looking-at | jq -r 'if .kind == "block" then .block.block else .kind end')
echo "  crosshair before the dirt click: $aimed"
[ "$aimed" = "minecraft:dirt" ] || fail "use-on: the crosshair is not on the dirt block ($aimed); the click would be an air click"
use_reply=$(ctl use-item 2>&1) || fail "use-on: ctl use-item on a dirt block failed: $use_reply"
ctl wait 5
use_title=$(menu_title)
use_banked=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:dirt")] | if length > 0 then "\(.[0].slot)x\(.[0].count)" else empty end')
echo "  use-item on a dirt block: reply=$use_reply title='${use_title:-<none>}' banked_dirt=${use_banked:-<none>} screen=$(ctl state | jq -r '.screen // "none"')"
if [ "$SELFTEST" = "use-on-open" ]; then
    [ "$use_title" != "Utility Vest" ] || fail "SELFTEST: use-item on a non-consuming block opened the storage menu (title '$use_title'), expected the inverted title assertion (selftest: must fail)"
else
    [ "$use_title" = "Utility Vest" ] || fail "use-on: use-item on a non-consuming block did not open the storage menu: title '${use_title:-<none>}', expected 'Utility Vest' (reply=$use_reply)"
    [ -n "$use_banked" ] || fail "use-on: the storage menu shows no banked dirt (300+ slots: $(ctl screen | jq -c '[.slots[] | select(.slot >= 300 and .item != null)]'))"
fi
ctl close >/dev/null 2>&1 || true
ctl wait 2
# Control: a consuming block never reaches the item part.
ctl command "execute in minecraft:the_end run setblock 0 80 1 minecraft:crafting_table"
ctl wait 2
aim_at 0 80 1
ctl wait 2
aimed=$(ctl looking-at | jq -r 'if .kind == "block" then .block.block else .kind end')
echo "  crosshair before the crafting-table click: $aimed"
[ "$aimed" = "minecraft:crafting_table" ] || fail "use-on control: the crosshair is not on the crafting table ($aimed)"
ctl use-item >/dev/null 2>&1 || true
ctl wait 5
table_title=$(menu_title)
echo "  use-item on a crafting table: title='${table_title:-<none>}'"
[ "$table_title" = "Crafting" ] || fail "use-on control: expected the crafting screen, got title '${table_title:-<none>}'"
ctl close >/dev/null 2>&1 || true
ctl wait 2
ctl command "execute in minecraft:the_end run setblock 0 80 1 minecraft:air" || true
ctl command "execute in minecraft:the_end run setblock 0 80 2 minecraft:air" || true
ctl wait 2
ctl command "clear @s"
ctl wait 2

say "== tier upgrade: leather -> iron in a real table carries storage and the template =="
# The same carry tools/e2e-upgrade.sh proves outside the hosted entry (gap 4): the
# lower vest's storage keeps its indices and its filter templates ride into the
# upgraded tier's wider template window. Bank 7 dirt in a leather vest's storage
# slot 0 and save a stone template, upgrade through the real crafting table, then
# take 0 on the iron vest and restock: the carried template names stone, so stone
# moves and loose dirt stays. An empty-vest control proves the carry invents
# nothing. SELFTEST=upgrade inverts the take assertion (the pre-0.1.7 plain
# recipe destroyed the contents, so it answered `slot 0 empty`) and must fail.
cmd "utilityvest remove"
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "upgrade: no dirt hotbar slot to bank"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 7 from slot $dirt_slot" || fail "upgrade: could not bank the dirt before the upgrade: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "upgrade: banked dirt still in the hotbar"
ctl give minecraft:stone 3 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "upgrade: template save feedback: $(chat | head -3)"
ctl command "clear @s minecraft:stone"
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "upgrade: template stone still loose in the inventory"
ctl give minecraft:iron_ingot 4 >/dev/null
ctl wait 2
python3 "$HERE/upgrade_craft.py" "$SOCK" "$CTL" 6 80 2 || fail "upgrade: the leather->iron craft failed"
ctl close >/dev/null 2>&1 || true
ctl wait 20
[ "$(cnt utilityvest:iron_utility_vest)" -ge 1 ] || fail "upgrade: no iron vest in the inventory after the craft"
[ "$(cnt utilityvest:leather_utility_vest)" -eq 0 ] || fail "upgrade: the leather vest was not consumed by the craft"
# The crafted vest lands in main inventory slot 9, where `ctl select` cannot reach
# (hotbar only): wear takes a vest from any slot, remove hands it back to the hotbar.
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "upgrade: wear did not dress the upgraded vest: $(chat | head -3)"
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "upgrade: remove did not hand back the upgraded vest: $(chat | head -3)"
ctl wait 2
held=$(ctl inventory | jq -r '.held.item // empty')
[ "$held" = "utilityvest:iron_utility_vest" ] || fail "upgrade: upgraded vest is not in hand: '$held'"
cmd "utilityvest take 0"
take_line=$(chat | grep -E "took 7 from vest slot 0|slot 0 empty" | head -1 || true)
echo "  upgrade take reply: ${take_line:-<none>}"
if [ "$SELFTEST" = "upgrade" ]; then
    [ "$take_line" = "slot 0 empty" ] || fail "SELFTEST: upgrade take answered '${take_line:-<none>}', expected the pre-0.1.7 'slot 0 empty' (selftest: must fail)"
else
    [ "$take_line" = "took 7 from vest slot 0" ] || fail "upgrade did not carry the banked dirt: '${take_line:-<none>}'"
    [ "$(cnt minecraft:dirt)" -eq 7 ] || fail "upgrade: carried dirt count is $(cnt minecraft:dirt), not 7"
fi
# The template discriminator: if the carry dropped the stone template the filter
# set would be empty and an empty set matches everything, so restock would move
# dirt too. The template rode into the iron window, so only stone moves.
ctl give minecraft:stone 5 >/dev/null
ctl wait 2
ctl give minecraft:dirt 6 >/dev/null
ctl wait 2
stone_before=$(cnt minecraft:stone)
dirt_before=$(cnt minecraft:dirt)
ctl select utilityvest:iron_utility_vest >/dev/null || fail "upgrade: could not select the iron vest for restock"
ctl wait 2
cmd "utilityvest restock"
stone_after=$(cnt minecraft:stone)
dirt_after=$(cnt minecraft:dirt)
echo "  post-upgrade restock: stone $stone_before -> $stone_after, dirt $dirt_before -> $dirt_after"
chat | grep -q "restocked .* item" || fail "upgrade: restock feedback: $(chat | head -3)"
[ "$stone_after" -lt "$stone_before" ] || fail "upgrade: the carried stone template did not restock stone ($stone_before -> $stone_after)"
[ "$dirt_after" -eq "$dirt_before" ] || fail "upgrade: restock moved loose dirt ($dirt_before -> $dirt_after): the carried template was lost, so the empty filter set matched everything"
# Control: an EMPTY leather vest upgrades to an iron vest that carries nothing.
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl give minecraft:iron_ingot 4 >/dev/null
ctl wait 2
python3 "$HERE/upgrade_craft.py" "$SOCK" "$CTL" 6 80 2 || fail "upgrade control: the leather->iron craft failed"
ctl close >/dev/null 2>&1 || true
ctl wait 20
cmd "utilityvest wear"
cmd "utilityvest remove"
ctl wait 2
cmd "utilityvest take 0"
control_line=$(chat | grep -E "took .* from vest slot 0|slot 0 empty" | head -1 || true)
echo "  upgrade control take reply: ${control_line:-<none>}"
[ "$control_line" = "slot 0 empty" ] || fail "upgrade control: an empty leather vest upgraded to '${control_line:-<none>}', expected 'slot 0 empty'"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "upgrade control: the upgrade produced dirt from nothing"

say "== duplication family: cursor Swap conserves in both menus, destruction spills storage only =="
# The family tools/e2e-duplication.sh proves outside the hosted entry (0.1.14,
# PR #1880 item 5). Neither defect it pinned is covered by the legs above:
# (1) the cursor Swap arm extracted the slot stack but NOT the carried stack,
# so every swap click in both menus duplicated the carried stack; (2) filter
# templates used to be real stacks in the vest's container, so destroying a
# dropped vest minted them. Post-fix a swap exchanges both stacks inside one
# checked transaction, and templates live in minecraft:custom_data, which the
# pin's destroyed_container spill never reads. SELFTEST=cursor-swap|filter-swap|
# spill invert one assertion each and must fail.
carried_item() { ctl screen | jq -r '.carried.item // ""'; }
carried_count() { ctl screen | jq -r '.carried.count // 0'; }
own_slot_with() { ctl screen | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot >= 300 and .item == $i)] | first | .slot // empty'; }
own_slot_count() { ctl screen | jq -r --arg i "$1" --argjson s "$2" '[(.slots // [])[] | select(.slot == $s)] | first | if .item == $i then .count else 0 end'; }
own_total() { ctl screen | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot >= 300 and .item == $i) | .count] | add // 0'; }
own_empty() { ctl screen | jq -r '[(.slots // [])[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
inv_slot_with() { ctl screen | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot < 300 and .item == $i)] | first | .slot // empty'; }
inv_total() { ctl screen | jq -r --arg i "$1" '[(.slots // [])[] | select(.slot < 300 and .item == $i) | .count] | add // 0'; }
carried_total() { ctl screen | jq -r --arg i "$1" 'if .carried.item == $i then (.carried.count // 0) else 0 end'; }
ground_total() { ctl entities 32 item 2>/dev/null | jq -r --arg i "$1" '[.entities[] | select(.type == "minecraft:item" and .item.item == $i) | .item.count] | add // 0'; }
dump_dup() { echo "  duplication[$1]: $(ctl screen | jq -c '[(.slots // [])[] | select(.item != null or .slot >= 300) | {slot, item, count}]' 2>/dev/null), carried $(carried_item) x$(carried_count), title: $(menu_title)"; }
open_storage() {
    ctl use-item >/dev/null || fail "duplication: ctl use-item failed"
    ctl wait 20
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "duplication: use-item did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
    ctl wait 10
    [ "$(menu_title)" = "Utility Vest" ] || fail "duplication: storage screen title is '$(menu_title)', expected 'Utility Vest'"
}
open_filters() {
    ctl close >/dev/null 2>&1 || true
    ctl wait 10
    ctl key shift down >/dev/null 2>&1 || true
    ctl wait 10
    ctl use-item >/dev/null || fail "duplication: ctl use-item (sneaking) failed"
    ctl wait 20
    ctl key shift up >/dev/null 2>&1 || true
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "duplication: crouch-use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
    ctl wait 10
    [ "$(menu_title)" = "Filters" ] || fail "duplication: filter screen title is '$(menu_title)', expected 'Filters'"
}
# The client cursor readback lags one click after an inventory-slot pickup, so
# sync it with a click on the vest's own inventory slot - the one slot the menu
# glue always refuses, a server no-op that still broadcasts the true carried
# stack. Pickups are asserted on loose counts (server truth), never on the lagging
# readback alone.
sync_carried() {
    local vest_slot
    vest_slot=$(inv_slot_with utilityvest:leather_utility_vest)
    [ -n "$vest_slot" ] || fail "duplication sync: no vest inventory slot in the menu"
    ctl click-slot "$vest_slot" >/dev/null || fail "duplication sync: click on the vest slot failed"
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

# Click air (the pin's on-block path never reaches the item use), as the
# use-item phase above does.
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 20
ctl look 0 -90
ctl wait 2
ctl command "clear @s"
ctl wait 2
ctl command "kill @e[type=item]"
ctl wait 10
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt")] | first | .slot // empty')
[ -n "$dirt_hot" ] || fail "duplication: setup dirt did not land in the hotbar"
cmd "utilityvest store $dirt_hot"
chat | grep -q "stored 7" || fail "duplication: setup store did not bank the dirt: $(chat | tail -3)"
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "duplication: setup loose stone is $(cnt minecraft:stone), expected 6"

say "== duplication: cursor Swap in the STORAGE menu (carried stone x6 onto banked dirt x7) =="
open_storage
dump_dup "storage open"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "duplication: the storage menu shows no banked dirt"
[ "$(own_slot_count minecraft:dirt "$dirt_own")" = "7" ] || fail "duplication: banked dirt slot $dirt_own holds x$(own_slot_count minecraft:dirt "$dirt_own"), expected 7"
[ "$(carried_item)" = "" ] || fail "duplication: the cursor is not empty at storage open: $(carried_item) x$(carried_count)"
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "duplication: no loose stone slot in the storage menu"
ctl click-slot "$stone_inv" >/dev/null || fail "duplication: pickup of loose stone failed"
ctl wait 20
[ "$(inv_total minecraft:stone)" -eq 0 ] \
    || fail "duplication: the pickup left stone loose (loose stone $(inv_total minecraft:stone), expected 0)"
sync_carried
wait_carried minecraft:stone 6 \
    || fail "duplication: after pickup+sync the cursor holds $(carried_item) x$(carried_count), expected stone x6"
echo "  duplication: before swap: carried stone x6, banked dirt x7 at slot $dirt_own (dirt total 7, stone total 6)"
ctl click-slot "$dirt_own" >/dev/null || fail "duplication: swap click on banked dirt failed"
ctl wait 30
dump_dup "storage after swap (pre-sync)"
sync_carried
dump_dup "storage after swap (synced)"
dirt_total=$(( $(own_total minecraft:dirt) + $(inv_total minecraft:dirt) + $(carried_total minecraft:dirt) ))
stone_total=$(( $(own_total minecraft:stone) + $(inv_total minecraft:stone) + $(carried_total minecraft:stone) ))
echo "  duplication: after swap: carried $(carried_item) x$(carried_count), storage slot $dirt_own = $(ctl screen | jq -r --argjson s "$dirt_own" '[(.slots // [])[] | select(.slot == $s)] | first | "\(.item) x\(.count)"'), totals dirt=$dirt_total stone=$stone_total"
if [ "$SELFTEST" = "cursor-swap" ]; then
    # Inverted: the pre-0.1.14 Swap arm left the carried stack on the cursor AND
    # in the slot, so expecting the conserved exchange must fail now.
    [ "$(carried_item)" != "minecraft:dirt" ] || [ "$(carried_count)" != "7" ] \
        || fail "SELFTEST: the storage-menu cursor Swap conserved dirt=7 stone=6 exactly (carried dirt x7, slot stone x6), expected the inverted assertion (duplicated carried stack) to hold (selftest: must fail)"
else
    [ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "7" ] \
        || fail "duplication: cursor Swap did not put the slot stack on the cursor: carried $(carried_item) x$(carried_count), expected dirt x7 (dirt total $dirt_total, stone total $stone_total)"
    [ "$(own_slot_count minecraft:stone "$dirt_own")" = "6" ] \
        || fail "duplication: cursor Swap did not put the carried stack in the slot: storage slot $dirt_own stone x$(own_slot_count minecraft:stone "$dirt_own"), expected 6 (dirt total $dirt_total, stone total $stone_total)"
    [ "$dirt_total" -eq 7 ] \
        || fail "duplication: cursor Swap did not conserve dirt: total $dirt_total, expected exactly 7 (duplication or loss)"
    [ "$stone_total" -eq 6 ] \
        || fail "duplication: cursor Swap did not conserve stone: total $stone_total, expected exactly 6 (duplication or loss)"
fi
echo "  duplication: storage cursor Swap conserved: carried dirt x7, slot stone x6, totals dirt 7 / stone 6"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "duplication: after close loose dirt is $(cnt minecraft:dirt), expected 7 (the swapped stack settled)"
cmd "utilityvest take 0"
chat | grep -q "took 6 from vest slot 0" || fail "duplication: persisted swap check: take 0 did not return the swapped stone: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "duplication: after take loose stone is $(cnt minecraft:stone), expected 6"

say "== duplication: cursor Swap in the FILTER menu (carried stone x6 onto loose dirt) =="
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
open_filters
dump_dup "filters open"
[ "$(carried_item)" = "" ] || fail "duplication: the cursor is not empty at filter open: $(carried_item) x$(carried_count)"
stone_inv=$(inv_slot_with minecraft:stone)
dirt_inv=$(inv_slot_with minecraft:dirt)
[ -n "$stone_inv" ] && [ -n "$dirt_inv" ] || fail "duplication: the filter menu lacks loose stone/dirt slots (stone=$stone_inv dirt=$dirt_inv)"
ctl click-slot "$stone_inv" >/dev/null || fail "duplication: pickup of loose stone in the filter menu failed"
ctl wait 20
[ "$(inv_total minecraft:stone)" -eq 0 ] \
    || fail "duplication: the filter-menu pickup left stone loose (loose stone $(inv_total minecraft:stone), expected 0)"
sync_carried
wait_carried minecraft:stone 6 \
    || fail "duplication: after pickup+sync the cursor holds $(carried_item) x$(carried_count), expected stone x6"
dirt_loose=$(inv_total minecraft:dirt)
echo "  duplication: before filter swap: carried stone x6, loose dirt x$dirt_loose (the settled 7 plus the 5 just given, merged)"
ctl click-slot "$dirt_inv" >/dev/null || fail "duplication: swap click on loose dirt in the filter menu failed"
ctl wait 30
dump_dup "filter after swap (pre-sync)"
sync_carried
dump_dup "after filter-menu cursor swap"
dirt_total=$(( $(inv_total minecraft:dirt) + $(carried_total minecraft:dirt) ))
stone_total=$(( $(inv_total minecraft:stone) + $(carried_total minecraft:stone) ))
echo "  duplication: after filter swap: carried $(carried_item) x$(carried_count), totals dirt=$dirt_total stone=$stone_total"
if [ "$SELFTEST" = "filter-swap" ]; then
    [ "$(carried_item)" != "minecraft:dirt" ] || [ "$(carried_count)" != "$dirt_loose" ] \
        || fail "SELFTEST: the filter-menu cursor Swap conserved dirt=$dirt_loose stone=6 exactly (carried dirt x$dirt_loose, slot stone x6), expected the inverted assertion (duplicated carried stack) to hold (selftest: must fail)"
else
    [ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "$dirt_loose" ] \
        || fail "duplication: the filter-menu cursor Swap did not put the clicked stack on the cursor: carried $(carried_item) x$(carried_count), expected dirt x$dirt_loose (dirt total $dirt_total, stone total $stone_total)"
    [ "$(inv_total minecraft:stone)" -eq 6 ] \
        || fail "duplication: the filter-menu cursor Swap did not put the carried stack in the clicked slot: loose stone total $(inv_total minecraft:stone), expected 6 (dirt total $dirt_total, stone total $stone_total)"
    [ "$dirt_total" -eq "$dirt_loose" ] \
        || fail "duplication: the filter-menu cursor Swap did not conserve dirt: total $dirt_total, expected exactly $dirt_loose (duplication or loss)"
    [ "$stone_total" -eq 6 ] \
        || fail "duplication: the filter-menu cursor Swap did not conserve stone: total $stone_total, expected exactly 6 (duplication or loss)"
fi
echo "  duplication: filter-menu cursor Swap conserved: carried dirt x$dirt_loose, clicked slot stone x6, totals dirt $dirt_loose / stone 6"

say "== duplication: a menu template-set copies one template and leaves the cursor untouched =="
f0=$(own_empty)
[ -n "$f0" ] || fail "duplication: no empty filter slot for the template-set leg"
ctl click-slot "$f0" >/dev/null || fail "duplication: template-set click failed"
ctl wait 20
for _ in 1 2 3 4 5 6; do
    [ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] && break
    ctl wait 20 >/dev/null
done
sync_carried
dump_dup "after template set"
[ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] \
    || fail "duplication: template-set: filter slot $f0 holds x$(own_slot_count minecraft:dirt "$f0") dirt, expected the x1 template"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "$dirt_loose" ] \
    || fail "duplication: template-set consumed the cursor: carried $(carried_item) x$(carried_count), expected dirt x$dirt_loose untouched"
echo "  duplication: template-set: filter slot $f0 = dirt x1 template, cursor dirt x$dirt_loose unconsumed"
ctl close >/dev/null
ctl wait 20

say "== duplication: destruction spills real storage only, never a filter template =="
ctl command "clear @s"
ctl wait 2
ctl command "kill @e[type=item]"
ctl wait 10
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:emerald 5 >/dev/null
ctl wait 2
[ "$(cnt minecraft:emerald)" -eq 5 ] || fail "duplication: setup loose emerald is $(cnt minecraft:emerald), expected 5 (the template source)"
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "duplication: save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:emerald)" -eq 5 ] \
    || fail "duplication: save consumed its source: loose emerald is $(cnt minecraft:emerald), expected 5 untouched (template write)"
echo "  duplication: save left the emerald source 5 loose after the template write"
ctl give minecraft:stone 3 >/dev/null
ctl wait 2
stone_hot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:stone")] | first | .slot // empty')
[ -n "$stone_hot" ] || fail "duplication: no stone hotbar slot to store"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $stone_hot"
chat | grep -q "stored 3 from slot $stone_hot" || fail "duplication: store feedback: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "duplication: store left $(cnt minecraft:stone) stone loose, expected 0 (3 real items in storage)"
ctl command "clear @s minecraft:emerald"
ctl wait 2
[ "$(cnt minecraft:emerald)" -eq 0 ] || fail "duplication: could not clear the emerald template source (emerald $(cnt minecraft:emerald))"
echo "  duplication: the vest holds emerald x5 TEMPLATE (source cleared) + stone x3 REAL storage"
# Ground the player before the drop: a mid-fall drop sends the vest (and its
# spill) past the arena floor toward the void, where the counts read miss.
ctl command "execute in minecraft:the_end run tp @s 0 85 0"
ctl wait 40
# The park below targets the nearest item entity: clear the End's other item
# entities first so it can only be the dropped vest (run 50851201656 parked a
# leftover item while the vest fell on, then read y=<none>).
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:item]"
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
vest_held=$(cnt utilityvest:leather_utility_vest)
[ "$vest_held" -ge 1 ] || fail "duplication: the vest is not in hand for the drop"
ctl drop all >/dev/null || fail "duplication: ctl drop all failed"
ctl wait 30
ground_vest=$(ground_total utilityvest:leather_utility_vest)
echo "  duplication: dropped vest on the ground: x$ground_vest"
[ "$ground_vest" -ge 1 ] || fail "duplication: the dropped vest is not on the ground (x$ground_vest)"
# The dropped vest must rest on the arena floor before the damage: a vest that
# falls past it spills its items into the void where the counts read miss.
# Measured y=65 in run 50785624693, y=<none> in 50851201656 and y=77.33 in
# 50858664449: the fall from y=85 reaches ~0.6 blocks/tick and tunnels the
# one-block floor, so park it just above the floor with zero motion and
# re-park while the read is still below it. Park it AWAY from the player:
# run 50921843727 parked it at the player's feet (0.5 80.2 0.5 while the player
# stood at 0.5 80 0.5) and it was picked up within the 10-tick wait, so every
# read answered <none>.
vest_y=""
for park in 1 2 3; do
    ctl command "tp @e[type=minecraft:item,limit=1,sort=nearest] 4.5 80.2 4.5"
    ctl command "data merge entity @e[type=minecraft:item,limit=1,sort=nearest] {Motion:[0.0d,0.0d,0.0d]}"
    ctl wait 10
    vest_y=$(ctl entities 64 item 2>/dev/null | jq -r '[.entities[] | select(.type == "minecraft:item" and .item.item == "utilityvest:leather_utility_vest") | .pos[1]] | first // empty')
    echo "  duplication: dropped vest rest y=${vest_y:-<none>} (park attempt $park)"
    if [ -n "$vest_y" ] && [ "${vest_y%%.*}" -ge 79 ]; then break; fi
done
[ -n "$vest_y" ] && [ "${vest_y%%.*}" -ge 79 ] \
    || fail "duplication: the dropped vest rests at y=${vest_y:-<none>}, below the arena floor; the spill counts would read the void"
# Spectator cannot pick the spill up (the pin spawns it with no pickup delay);
# damage the nearest item entity - the vest just dropped at the player's feet.
# A bare selector also matches the overworld's ambient item entities and the
# damage command refuses multi-match, hence limit+sort.
ctl command "gamemode spectator @s"
ctl wait 10
echo "  duplication: ground items before damage: $(ctl entities 8 item 2>/dev/null | jq -c '[.entities[] | select(.type == "minecraft:item")]' 2>/dev/null)"
dmg=$(ctl command "damage @e[type=minecraft:item,limit=1,sort=nearest] 100 minecraft:generic" 2>&1 || true)
echo "  duplication: damage reply: $dmg"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl command "gamemode creative @s"
ctl wait 30
ground_vest=$(ground_total utilityvest:leather_utility_vest)
ground_emerald=$(ground_total minecraft:emerald)
ground_stone=$(ground_total minecraft:stone)
inv_stone=$(cnt minecraft:stone)
inv_emerald=$(cnt minecraft:emerald)
echo "  duplication: after destruction: ground vest x$ground_vest, emerald x$ground_emerald, stone x$ground_stone; inventory stone x$inv_stone emerald x$inv_emerald"
echo "  duplication: ground items after: $(ctl entities 32 item 2>/dev/null | jq -c '[.entities[] | select(.type == "minecraft:item") | {id:.item.item, count:.item.count}]' 2>/dev/null)"
[ "$ground_vest" -eq 0 ] || fail "duplication: the vest item entity survived the destruction damage (vest x$ground_vest on the ground)"
# Positive control: the 3 real stored stone must exist after destruction - on
# the ground, or (if the pin let the spectator collect) in the inventory.
[ $((ground_stone + inv_stone)) -eq 3 ] \
    || fail "duplication: destruction did not spill the 3 real stored stone (ground x$ground_stone, inventory x$inv_stone): the spill rig proves nothing without its positive control"
if [ "$SELFTEST" = "spill" ]; then
    # Inverted: the pre-0.1.14 container held the template as a real stack, so
    # destruction minted it. Expecting that mint must fail on the fixed product.
    [ $((ground_emerald + inv_emerald)) -ne 0 ] \
        || fail "SELFTEST: destruction spilled only the 3 real stored stone and no emerald template (emerald total x$((ground_emerald + inv_emerald)), stone total x$((ground_stone + inv_stone))), expected the inverted assertion (template spill) to hold (selftest: must fail)"
else
    [ $((ground_emerald + inv_emerald)) -eq 0 ] \
        || fail "duplication: destruction spilled the emerald TEMPLATE as real items (ground x$ground_emerald, inventory x$inv_emerald): templates must not live in minecraft:container"
fi
echo "  duplication: spill proof: real storage stone x3 spilled, emerald template spilled nothing"

say "== click modes: SWAP/THROW/CLONE/PICKUP_ALL in both menus =="
# The remaining vanilla click modes (0.1.13), proven before only by
# tools/e2e-clickmodes.sh, which the hosted entry never runs. The plans are
# pure and unit-tested (swap_plan, throw_plan, clone_plan, pickup_all_plan and
# the filter branches); these legs pin them in game on the hosted entry.
# SELFTEST=swap|throw|clone|pickup-all|filter-modes invert one assertion each.
menu() { ctl screen; }
own_slot_empty() { menu | jq -r '[(.slots // [])[] | select(.slot >= 300 and .item == null)] | first | .slot // empty'; }
inv_slot_count() { menu | jq -r --arg i "$1" --argjson s "$2" '[(.slots // [])[] | select(.slot == $s)] | first | if .item == $i then .count else 0 end'; }
inv_slot_empty_main() { menu | jq -r '[(.slots // [])[] | select(.slot >= 9 and .slot < 36 and .item == null)] | first | .slot // empty'; }
hotbar_slot_with() { ctl inventory | jq -r --arg i "$1" '[.hotbar[] | select(.item == $i)] | first | .slot // empty'; }
centre_of() { ctl ui 2>/dev/null | jq -r --arg id "slot-$1" '[.widgets[] | select(.id == $id)] | first | if . == null then empty else "\(.bounds[0] + .bounds[2]/2) \(.bounds[1] + .bounds[3]/2)" end'; }
hover() { local c; c=$(centre_of "$1"); [ -n "$c" ] || fail "hover: no bounds for slot $1"; ctl scroll-at $c 0 >/dev/null || fail "hover scroll-at failed for slot $1"; }
dump_inv() { echo "  inventory[$1]: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item != null) | {slot, item, count}]}' 2>/dev/null)"; }
dump_own() { echo "  own slots[$1]: $(menu | jq -c '[(.slots // [])[] | select(.slot >= 300) | {slot, item, count}]' 2>/dev/null), carried $(carried_item) x$(carried_count), title: $(menu_title)"; }
sync_cursor() {
    # The client carried readback lags one click after a putdown; a no-op
    # click on an empty slot syncs it (measured in the inventory leg).
    local s
    s=$(inv_slot_empty_main)
    [ -n "$s" ] || fail "sync_cursor: no empty main slot"
    ctl click-slot "$s" >/dev/null || fail "sync click failed"
    ctl wait 10 >/dev/null
}
open_storage() {
    ctl use-item >/dev/null || fail "clickmodes: ctl use-item failed"
    ctl wait 20
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "clickmodes: use-item did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
    ctl wait 10
    [ "$(menu_title)" = "Utility Vest" ] || fail "clickmodes: storage screen title is '$(menu_title)', expected 'Utility Vest'"
}
open_filters() {
    ctl close >/dev/null 2>&1 || true
    ctl wait 10
    ctl key shift down >/dev/null 2>&1 || true
    ctl wait 10
    ctl use-item >/dev/null || fail "clickmodes: ctl use-item (sneaking) failed"
    ctl wait 20
    ctl key shift up >/dev/null 2>&1 || true
    ctl wait-for screen container --timeout 15 >/dev/null 2>&1 \
        || fail "clickmodes: crouch-use did not open a container screen (screen=$(ctl state | jq -r '.screen // ""'))"
    ctl wait 10
    [ "$(menu_title)" = "Filters" ] || fail "clickmodes: filter screen title is '$(menu_title)', expected 'Filters'"
}

# Reset to a known state: held leather vest, dirt x7 banked, stone x6 and
# cobble x3 loose (the standalone script's setup, verbatim).
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 20
ctl look 0 -90
ctl command "clear @s"
ctl wait 2
ctl command "kill @e[type=item]"
ctl wait 10
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
held_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "utilityvest:leather_utility_vest")] | first | .slot // empty')
[ -n "$held_slot" ] || fail "clickmodes: no vest in the hotbar"
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hotbar=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt")] | first | .slot // empty')
[ -n "$dirt_hotbar" ] || fail "clickmodes: dirt did not land in the hotbar"
cmd "utilityvest store $dirt_hotbar"
chat | grep -q "stored 7" || fail "clickmodes: store did not bank the dirt: $(chat | tail -3)"
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
ctl give minecraft:cobblestone 3 >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "clickmodes: loose stone is $(cnt minecraft:stone), expected 6"
echo "  setup: dirt x7 banked, stone x6 loose, cobble x3 loose, vest hotbar slot $held_slot"

say "== click modes: SWAP (hover banked dirt, tap the stone hotbar digit) =="
open_storage
dump_own "open"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "clickmodes: no banked dirt in the storage slots"
stone_hot=$(hotbar_slot_with minecraft:stone)
[ -n "$stone_hot" ] || fail "clickmodes: stone not in the hotbar"
echo "  dirt at storage slot $dirt_own, stone at hotbar slot $stone_hot (digit $((stone_hot + 1)))"
hover "$dirt_own"
ctl key $((stone_hot + 1)) tap >/dev/null || fail "clickmodes: digit tap failed"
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
chat | grep -q "took 6 from vest slot 0" || fail "clickmodes: persisted SWAP check: take 0 did not return the swapped stone: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "clickmodes: after take, loose stone is $(cnt minecraft:stone), expected 6 back"
if [ "$SELFTEST" = "swap" ]; then
    fail "SELFTEST: the SWAP exchanged dirt x7 with stone x6 and take 0 returned stone 6 (persisted), expected the inverted assertion (no exchange) to hold (selftest: must fail)"
fi
echo "  SWAP conserved: storage slot $dirt_own now stone x6 (persisted through close+take), hotbar holds dirt x7"

say "== click modes: SWAP back, and a vest SWAP into storage is refused =="
dirt_hot=$(hotbar_slot_with minecraft:dirt)
[ -n "$dirt_hot" ] || fail "clickmodes: dirt not in the hotbar after the swap"
cmd "utilityvest store $dirt_hot"
chat | grep -q "stored 7" || fail "clickmodes: re-bank of swapped dirt failed: $(chat | tail -3)"
open_storage
[ "$(own_total minecraft:dirt)" = "7" ] || fail "clickmodes: re-banked dirt is x$(own_total minecraft:dirt) in storage, expected 7"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 20
vest_before=$(cnt utilityvest:leather_utility_vest)
vest_hot=$(ctl inventory | jq -r --argjson h "$held_slot" '[.hotbar[] | select(.item == "utilityvest:leather_utility_vest" and .slot != $h)] | first | .slot // empty')
[ -n "$vest_hot" ] || fail "clickmodes: no second vest in the hotbar for the refusal check"
empty_own=$(own_slot_empty)
[ -n "$empty_own" ] || fail "clickmodes: no empty storage slot for the vest SWAP refusal"
hover "$empty_own"
ctl key $((vest_hot + 1)) tap >/dev/null || fail "clickmodes: vest digit tap failed"
ctl wait 30
dump_own "vest swap refused"
[ "$(own_total utilityvest:leather_utility_vest)" = "0" ] \
    || fail "a vest SWAP landed in storage (x$(own_total utilityvest:leather_utility_vest)): upstream mayPlace refusal missing"
[ "$(cnt utilityvest:leather_utility_vest)" -eq "$vest_before" ] \
    || fail "vest count changed on SWAP: $vest_before -> $(cnt utilityvest:leather_utility_vest), expected refused (mayPlace)"
echo "  vest SWAP refused: storage vests 0, vest count still $vest_before"

say "== click modes: THROW (Q one, ctrl+Q the stack, from storage too) =="
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "clickmodes: no loose stone slot before THROW"
ground_before=$(ground_total minecraft:stone)
hover "$stone_inv"
ctl key q tap >/dev/null || fail "clickmodes: q tap failed"
ctl wait 30
dump_inv "after Q one"
[ "$(cnt minecraft:stone)" -eq 5 ] \
    || fail "THROW one: loose stone is $(cnt minecraft:stone), expected 5 (one dropped)"
[ "$(ground_total minecraft:stone)" = "$((ground_before + 1))" ] \
    || fail "THROW one: ground stone is $(ground_total minecraft:stone), expected $((ground_before + 1))"
if [ "$SELFTEST" = "throw" ]; then
    fail "SELFTEST: THROW dropped exactly one stone (loose 5, ground +1), expected the inverted assertion (nothing dropped) to hold (selftest: must fail)"
fi
echo "  THROW one: loose stone 6 -> 5, ground stone +1"
cobble_inv=$(inv_slot_with minecraft:cobblestone)
[ -n "$cobble_inv" ] || fail "clickmodes: no loose cobble slot before ctrl+Q"
hover "$cobble_inv"
ctl key ctrl down >/dev/null
ctl key q tap >/dev/null || fail "clickmodes: ctrl+q tap failed"
ctl key ctrl up >/dev/null
ctl wait 30
[ "$(cnt minecraft:cobblestone)" -eq 0 ] \
    || fail "THROW whole: loose cobble is $(cnt minecraft:cobblestone), expected 0 (whole stack dropped)"
[ "$(ground_total minecraft:cobblestone)" = "3" ] \
    || fail "THROW whole: ground cobble is $(ground_total minecraft:cobblestone), expected 3"
echo "  THROW whole (ctrl+Q): loose cobble 3 -> 0, ground cobble 3"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "clickmodes: banked dirt gone before storage THROW"
ground_dirt_before=$(ground_total minecraft:dirt)
hover "$dirt_own"
ctl key q tap >/dev/null || fail "clickmodes: storage q tap failed"
ctl wait 30
dump_own "after storage THROW"
[ "$(own_total minecraft:dirt)" = "6" ] \
    || fail "storage THROW: banked dirt is x$(own_total minecraft:dirt), expected 6 (one dropped from the clicked slot)"
[ "$(ground_total minecraft:dirt)" = "$((ground_dirt_before + 1))" ] \
    || fail "storage THROW: ground dirt is $(ground_total minecraft:dirt), expected $((ground_dirt_before + 1))"
echo "  THROW from storage: banked dirt 7 -> 6, ground dirt +1"

say "== click modes: CLONE (creative middle click, survival refuses) =="
[ "$(carried_item)" = "" ] || fail "clickmodes: cursor not empty before CLONE: $(carried_item) x$(carried_count)"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "clickmodes: no banked dirt before CLONE"
ctl click "slot-$dirt_own" middle >/dev/null || fail "clickmodes: middle click failed"
ctl wait 30
# The client cursor readback lags one click (measured): a second middle
# click is a server no-op (the cursor is already full, so CLONE refuses)
# and syncs the readback to the cloned stack.
ctl click "slot-$dirt_own" middle >/dev/null || fail "clickmodes: clone sync click failed"
ctl wait 30
dump_own "after clone"
[ "$(carried_item)" = "minecraft:dirt" ] && [ "$(carried_count)" = "64" ] \
    || fail "CLONE: cursor holds $(carried_item) x$(carried_count), expected dirt x64 (creative full-stack copy)"
[ "$(own_total minecraft:dirt)" = "6" ] \
    || fail "CLONE consumed the source: banked dirt is x$(own_total minecraft:dirt), expected 6 unchanged"
if [ "$SELFTEST" = "clone" ]; then
    fail "SELFTEST: CLONE filled the cursor with dirt x64 and left the banked stack, expected the inverted assertion (empty cursor) to hold (selftest: must fail)"
fi
echo "  CLONE: cursor dirt x64, banked dirt still 6"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:dirt)" -ge 64 ] \
    || fail "clickmodes: after close the cloned dirt did not settle in the inventory (dirt $(cnt minecraft:dirt))"
# The End's dragon one-shots a survival player (measured: hosted run
# 50481543264 died "doomed to fall by Ender Dragon" right after the survival
# switch); the refusal leg only needs a non-creative mode, so remove it first.
ctl command "kill @e[type=minecraft:ender_dragon]" >/dev/null || true
ctl wait 20
# The spill leg above leaves the player at y=100; a survival player there falls
# 21 blocks to the y=79 floor and dies (measured: run 50724739021, "fell from a
# high place", FAIL clickmodes: use-item did not open a container screen
# (screen=dead)). Stand on the floor before switching.
ctl command "execute in minecraft:the_end run tp @s 0 80 0"
ctl wait 10
ctl command "gamemode survival @s" >/dev/null
ctl wait 20
open_storage
dirt_own=$(own_slot_with minecraft:dirt)
ctl click "slot-$dirt_own" middle >/dev/null || fail "clickmodes: survival middle click failed"
ctl wait 30
[ "$(carried_item)" = "" ] \
    || fail "survival CLONE gave the cursor $(carried_item) x$(carried_count), expected refusal (creative only)"
ctl command "gamemode creative @s" >/dev/null
ctl wait 20
echo "  CLONE refused in survival (cursor stayed empty); back to creative"

say "== click modes: PICKUP_ALL (double click gathers storage + inventory stacks) =="
ctl close >/dev/null 2>&1 || true
ctl wait 10
open_storage
dump_own "pickup-all open"
# Bank the loose dirt64 into storage slot A (click-move), keep dirt6 at its
# slot, then carry a dirt3 stack and double-click its (now empty) slot.
dirt64_inv=$(inv_slot_with minecraft:dirt)
[ -n "$dirt64_inv" ] || fail "clickmodes: no loose dirt64 stack for PICKUP_ALL setup"
empty_own=$(own_slot_empty)
[ -n "$empty_own" ] || fail "clickmodes: no empty storage slot for the dirt64 bank"
ctl click-slot "$dirt64_inv" >/dev/null || fail "clickmodes: pickup of dirt64 failed"
ctl wait 20
ctl click-slot "$empty_own" >/dev/null || fail "clickmodes: putdown of dirt64 failed"
ctl wait 30
dump_own "dirt64 banked"
[ "$(own_total minecraft:dirt)" = "70" ] \
    || fail "PICKUP_ALL setup: banked dirt is x$(own_total minecraft:dirt), expected 70 (6 + 64)"
# A leftover loose dirt stack merges the give into a bigger stack ("no loose
# dirt x3" on runs 50743028674 and 50753458537). Clear loose dirt first: storage
# lives in the worn vest's container, which /clear never reaches.
ctl command "clear @s minecraft:dirt"
ctl wait 2
ctl give minecraft:dirt 3 >/dev/null
ctl wait 20
d3_inv=$(menu | jq -r '[(.slots // [])[] | select(.slot < 300 and .item == "minecraft:dirt" and .count == 3)] | first | .slot // empty')
[ -n "$d3_inv" ] || fail "clickmodes: no loose dirt x3 stack for PICKUP_ALL"
centre3=$(centre_of "$d3_inv")
[ -n "$centre3" ] || fail "clickmodes: no bounds for dirt3 slot $d3_inv"
echo "  dirt3 at menu slot $d3_inv centre $centre3; double click-at with no wait between"
# The double-click window is 250 ms of game time; under slot load the two
# ctl roundtrips can straddle it (measured flake). Retry the pair from a
# verified reset state (close returns any carried stack; storage intact).
gathered=0
gathered_persisted=0
for attempt in 1 2 3 4 5; do
    ctl click-at $centre3 >/dev/null || fail "clickmodes: first click-at failed"
    ctl click-at $centre3 >/dev/null || fail "clickmodes: second click-at failed"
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
    || fail "clickmodes: after close loose dirt is $(cnt minecraft:dirt), expected 64 (the gathered stack; persisted)"
if [ "$SELFTEST" = "pickup-all" ]; then
    fail "SELFTEST: PICKUP_ALL gathered dirt to a full cursor (64, 9 left banked), expected the inverted assertion (only the carried 3) to hold (selftest: must fail)"
fi
echo "  PICKUP_ALL conserved: cursor dirt x64, banked dirt 9 left, close settled loose dirt 64"
open_storage
[ "$(own_total minecraft:dirt)" = "9" ] \
    || fail "clickmodes: reopened storage holds x$(own_total minecraft:dirt) dirt, expected the persisted 9"

say "== click modes: filter branches (SWAP/THROW/CLONE clear, PICKUP_ALL sets) =="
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
say "== filter SWAP clears =="
f0=$(set_template)
sync_cursor
loose_dirt_before=$(cnt minecraft:dirt)
hover "$f0"
ctl key 1 tap >/dev/null || fail "clickmodes: filter digit tap failed"
ctl wait 30
dump_own "filter swap-clear"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter SWAP: template still x$(own_total minecraft:dirt), expected cleared (empty cursor, upstream branch)"
[ "$(cnt minecraft:dirt)" -eq "$loose_dirt_before" ] \
    || fail "filter SWAP moved loose dirt: $loose_dirt_before -> $(cnt minecraft:dirt)"
if [ "$SELFTEST" = "filter-modes" ]; then
    fail "SELFTEST: filter SWAP cleared the template and moved no loose dirt, expected the inverted assertion (template stays) to hold (selftest: must fail)"
fi
echo "  filter SWAP (empty cursor) cleared the template, loose dirt unchanged"

say "== filter THROW clears and drops nothing =="
f0=$(set_template)
sync_cursor
ground_dirt_before=$(ground_total minecraft:dirt)
hover "$f0"
ctl key q tap >/dev/null || fail "clickmodes: filter q tap failed"
ctl wait 30
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter THROW: template still x$(own_total minecraft:dirt), expected cleared"
[ "$(ground_total minecraft:dirt)" = "$ground_dirt_before" ] \
    || fail "filter THROW dropped dirt to the ground: $ground_dirt_before -> $(ground_total minecraft:dirt), expected nothing dropped (template copies are not items)"
echo "  filter THROW cleared the template and dropped nothing"

say "== filter CLONE clears and clones nothing =="
f0=$(set_template)
sync_cursor
ctl click "slot-$f0" middle >/dev/null || fail "clickmodes: filter middle click failed"
ctl wait 30
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "filter CLONE: template still x$(own_total minecraft:dirt), expected cleared"
[ "$(carried_item)" = "" ] \
    || fail "filter CLONE put $(carried_item) x$(carried_count) on the cursor, expected nothing cloned"
echo "  filter CLONE cleared the template and cloned nothing"

say "== filter PICKUP_ALL sets a template, cursor unconsumed =="
f0=$(own_slot_empty)
[ -n "$f0" ] || fail "clickmodes: no empty filter slot for PICKUP_ALL"
dirt_inv_slot=$(inv_slot_with minecraft:dirt)
[ -n "$dirt_inv_slot" ] || fail "clickmodes: no loose dirt for filter PICKUP_ALL"
cf=$(centre_of "$f0")
[ -n "$cf" ] || fail "clickmodes: no bounds for filter slot $f0"
ctl click-at $(centre_of "$dirt_inv_slot") >/dev/null || fail "clickmodes: pickup click-at failed"
ctl click-at $cf >/dev/null || fail "clickmodes: filter click-at 1 failed"
ctl click-at $cf >/dev/null || fail "clickmodes: filter click-at 2 failed"
ctl wait 30
dump_own "filter pickup-all"
[ "$(own_slot_count minecraft:dirt "$f0")" = "1" ] \
    || fail "filter PICKUP_ALL: slot $f0 holds x$(own_slot_count minecraft:dirt "$f0") dirt, expected the x1 template (upstream branch)"
[ "$(carried_item)" = "minecraft:dirt" ] \
    || fail "filter PICKUP_ALL consumed the cursor stack (cursor $(carried_item) x$(carried_count)), expected the template copy to leave it"
echo "  filter PICKUP_ALL set the x1 template, cursor dirt x$(carried_count) unconsumed"
ctl close >/dev/null
ctl wait 20

say "== quick-move: shift-click conserves in storage, filter menu clears a template =="
# The menu quick-move family (0.1.12), proven before only by tools/e2e-quickmove.sh,
# which the hosted entry never runs. The plans are pure and unit-tested
# (quick_move_plan, quick_move_merges_then_fills_in_destination_order); these legs
# pin them in game on the hosted entry.
# SELFTEST=inventory-quickmove inverts the stone conservation assertion.
ctl close >/dev/null 2>&1 || true
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 20
ctl look 0 -90
ctl command "clear @s"
ctl wait 2
ctl command "kill @e[type=item]"
ctl wait 10
# A worn vest survives `/clear @s` and store prefers it, so remove it first (bank-leg note).
cmd "utilityvest remove"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
held_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "utilityvest:leather_utility_vest")] | first | .slot // empty')
[ -n "$held_slot" ] || fail "quickmove: no vest in the hotbar: $(ctl inventory | jq -c .hotbar)"
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_hotbar=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt")] | first | .slot // empty')
[ -n "$dirt_hotbar" ] || fail "quickmove: dirt did not land in the hotbar"
cmd "utilityvest store $dirt_hotbar"
chat | grep -q "stored 7" || fail "quickmove: store did not bank the dirt: $(chat | tail -3)"
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "quickmove: loose stone is $(cnt minecraft:stone), expected 6"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "quickmove: dirt should be banked, loose dirt is $(cnt minecraft:dirt)"

open_storage
dump_own "quick-move open"
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "quickmove: no banked dirt in the storage slots"
first_free=$(own_slot_empty)
[ -n "$first_free" ] || fail "quickmove: no empty storage slot in the screen dump"
stone_inv=$(inv_slot_with minecraft:stone)
[ -n "$stone_inv" ] || fail "quickmove: no inventory slot holding stone in the screen dump"
echo "  banked dirt x7 at storage slot $dirt_own, first free storage slot $first_free; stone at inventory menu-slot $stone_inv"
ctl click-slot "$stone_inv" shift >/dev/null || fail "quickmove: cannot shift-click inventory stone slot $stone_inv"
ctl wait 40
dump_own "stone quick-moved in"
dump_inv "stone quick-moved in"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "quickmove: shift-click did not move the stone out of the inventory (stone now $(cnt minecraft:stone))"
[ "$(own_total minecraft:stone)" = "6" ] || fail "quickmove: storage holds x$(own_total minecraft:stone) stone after the shift-click, expected 6 conserved (6 in)"
[ "$(own_slot_count minecraft:stone "$first_free")" = "6" ] \
    || fail "quickmove: stone landed in storage slot $(own_slot_with minecraft:stone), expected the first free slot $first_free x6 (destination order)"
if [ "$SELFTEST" = "inventory-quickmove" ]; then
    fail "SELFTEST: the stone shift-click conserved stone (inventory 0, first free storage slot $first_free x6), expected the inverted assertion (stone still loose) to hold (selftest: must fail)"
fi
echo "  stone quick-moved: inventory 6 -> 0, storage slot $first_free x6 (first free destination)"

say "== quick-move: shift-click banked dirt back out (storage 0, inventory 0 -> 7) =="
dirt_own=$(own_slot_with minecraft:dirt)
[ -n "$dirt_own" ] || fail "quickmove: banked dirt no longer in storage before move-out"
ctl click-slot "$dirt_own" shift >/dev/null || fail "quickmove: cannot shift-click storage dirt slot $dirt_own"
ctl wait 40
dump_own "dirt quick-moved out"
dump_inv "dirt quick-moved out"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "quickmove: dirt after shift-click out is $(cnt minecraft:dirt), expected 7 back in the inventory"
[ "$(own_total minecraft:dirt)" = "0" ] || fail "quickmove: storage still holds x$(own_total minecraft:dirt) dirt after shift-click out: the stack was copied, not moved"
echo "  dirt quick-moved out: storage x7 -> 0, inventory 0 -> 7"

say "== quick-move: shift-click a vest in the inventory is refused whole =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl wait 20
vest_before=$(cnt utilityvest:leather_utility_vest)
# Under the open menu `ctl inventory` also counts the anchored held vest, so the
# absolute number is one higher than the real stacks; the refusal is the equality below.
[ "$vest_before" -ge 2 ] || fail "quickmove: inventory vests are $vest_before, expected held + given (>= 2 under the open menu)"
vest_inv=$(menu | jq -r --argjson h "$held_slot" '[(.slots // [])[] | select(.slot < 300 and .item == "utilityvest:leather_utility_vest" and .slot != $h)] | first | .slot // empty')
[ -n "$vest_inv" ] || fail "quickmove: no second vest inventory slot (held menu slot $held_slot)"
echo "  second vest at inventory menu-slot $vest_inv; vests before shift-click: $vest_before"
ctl click-slot "$vest_inv" shift >/dev/null || fail "quickmove: cannot shift-click inventory vest slot $vest_inv"
ctl wait 40
dump_own "vest shift-click refused"
[ "$(own_total utilityvest:leather_utility_vest)" = "0" ] \
    || fail "quickmove: a vest shift-click landed in storage (x$(own_total utilityvest:leather_utility_vest)): upstream vest-source refusal missing"
[ "$(cnt utilityvest:leather_utility_vest)" -eq "$vest_before" ] \
    || fail "quickmove: vest count changed on shift-click: $vest_before -> $(cnt utilityvest:leather_utility_vest), expected refused whole"
echo "  vest refused: storage vests 0, inventory vests still $vest_before"

say "== quick-move: filter menu moves nothing on shift-click, clears a click-set template =="
open_filters
dump_own "filters open"
dirt_inv=$(inv_slot_with minecraft:dirt)
[ -n "$dirt_inv" ] || fail "quickmove: no inventory slot holding dirt in the filter screen dump"
ctl click-slot "$dirt_inv" shift >/dev/null || fail "quickmove: cannot shift-click dirt slot $dirt_inv in the filter menu"
ctl wait 40
dump_own "filter inventory shift-click"
[ "$(cnt minecraft:dirt)" -eq 7 ] \
    || fail "quickmove: filter-menu shift-click moved dirt (inventory now $(cnt minecraft:dirt)): upstream UVFilterMenu.quickMoveStack is EMPTY, expected nothing to move"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "quickmove: filter-menu shift-click wrote a dirt slot in the filter half (x$(own_total minecraft:dirt)), expected no template from a shift-click"
echo "  filter-menu inventory shift-click: dirt still 7 loose, no template written"

filter0=$(own_slot_empty)
[ -n "$filter0" ] || fail "quickmove: no empty filter slot in the open menu"
ctl click-slot "$dirt_inv" >/dev/null || fail "quickmove: cannot click inventory dirt slot $dirt_inv"
ctl wait 20
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "quickmove: pickup did not take the dirt stack onto the cursor (dirt now $(cnt minecraft:dirt))"
ctl click-slot "$filter0" >/dev/null || fail "quickmove: cannot click filter slot $filter0"
ctl wait 20
[ "$(own_slot_count minecraft:dirt "$filter0")" = "1" ] \
    || fail "quickmove: filter slot $filter0 holds x$(own_slot_count minecraft:dirt "$filter0") dirt after the template click, expected the one-count copy x1"
echo "  template set: filter slot $filter0 = dirt x1, cursor dirt x$(carried_count)"
ctl click-slot "$dirt_inv" >/dev/null || fail "quickmove: cannot put the cursor dirt back on inventory slot $dirt_inv"
ctl wait 20
ctl click-slot "$filter0" shift >/dev/null || fail "quickmove: cannot shift-click filter slot $filter0"
ctl wait 40
dump_own "filter template shift-clicked"
[ "$(own_total minecraft:dirt)" = "0" ] \
    || fail "quickmove: filter slot still holds dirt x$(own_total minecraft:dirt) after shift-click: upstream clicked() default clears it"
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "quickmove: dirt after template clear is $(cnt minecraft:dirt), expected 7 loose (template copies are not items)"
echo "  filter-menu filter-slot shift-click: template cleared, dirt still 7 loose"
ctl close >/dev/null
ctl wait 20
[ "$(cnt minecraft:dirt)" -eq 7 ] || fail "quickmove: final dirt is $(cnt minecraft:dirt), expected 7"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "quickmove: final loose stone is $(cnt minecraft:stone), expected 0 (6 banked)"

say "== keybinds: X restock, Alt/Ctrl + bank digit chords, V swap =="
# The key-driven vest actions (0.1.8/0.1.9) were proven only by tools/e2e-keys.sh
# and tools/e2e-restock.sh, which the hosted entry never runs. The pure rules
# (swap_key_presses, swap_key_command, restock_key_command,
# save_load_key_command, bank_for_digit_key) are unit-tested; these legs pin the
# key path in game. No harness command drives the action in these legs: the
# only /utilityvest lines are the setup (store/wear/save/remove) and the final
# take readback. SELFTEST=keys inverts the V-swap hand assertion.
#
# Order: the V swap leg runs LAST. Runs 50499434743 / 50502733837 measured a
# hidden stone stack after its swap+take+clear sequence: the following stone
# give merged into it ("setup loose stone is 13, expected 6") while every dump
# right after the clear read empty. Nothing after the V leg seeds stone, and
# the dumps there localize the stack instead of hiding it.
tap_key() { ctl key "$1" tap >/dev/null 2>&1 || true; ctl wait 40; }
chat_count() { chat | grep -c "$1" || true; }
held() { ctl inventory | jq -r '.held.item // empty'; }
dump_all() { echo "  keys inventory[$1]: $(ctl inventory | jq -c '{counts, selected, held, hotbar, main, armor, offhand, carried}' 2>/dev/null)"; }
reset_player() {
    ctl close >/dev/null 2>&1 || true
    ctl wait 10
    cmd "utilityvest remove"   # a worn vest survives /clear @s
    ctl command "clear @s"
    ctl wait 2
    ctl command "clear @s minecraft:stone"
    ctl wait 2
    # `/clear` never reaches the body equipment slot, and `remove` swaps the
    # selected slot into it, so a non-vest occupant survives every clear: run
    # 50499434743 hid a 7-stone stack there and the next `wear` returned it
    # ("setup loose stone is 13, expected 6"). Clear the body explicitly.
    ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
    ctl wait 2
    ctl command "kill @e[type=item]"
    ctl wait 10
}

say "== keybinds: the X restock key =="
reset_player
dump_all "X leg start"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "keys: $(cnt minecraft:stone) stone survived the reset"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "keys: filter save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 2 ] || fail "keys: save consumed the dirt while writing the filter template"
ctl command "clear @s minecraft:dirt"
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "keys: could not clear the template-source dirt"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "keys: could not wear the filter vest"
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
dump_all "X-leg seeded"
dirt_before=$(cnt minecraft:dirt)
stone_before=$(cnt minecraft:stone)
[ "$dirt_before" -eq 5 ] || fail "keys: setup loose dirt is $dirt_before, expected 5"
[ "$stone_before" -eq 6 ] || fail "keys: setup loose stone is $stone_before, expected 6"
tap_key x
if [ "$(cnt minecraft:dirt)" != "0" ]; then
    echo "  short spelling x did not restock; trying key.keyboard.x"
    tap_key key.keyboard.x
fi
dirt_after=$(cnt minecraft:dirt)
stone_after=$(cnt minecraft:stone)
restock_line=$(chat | grep "restocked" | head -1 || true)
echo "  X key restock: dirt $dirt_before -> $dirt_after, stone $stone_before -> $stone_after"
echo "  restock feedback: ${restock_line:-<none>}"
echo "$restock_line" | grep -q "restocked 5" || fail "keys: the X restock key did not answer 'restocked 5': ${restock_line:-<none>}"
[ "$dirt_after" -eq 0 ] || fail "keys: the X restock key left dirt at $dirt_after, expected 0"
[ "$stone_after" -eq 6 ] || fail "keys: the X restock key moved loose stone to $stone_after, expected it to stay 6"
echo "  X key proven: dirt 5 -> 0, stone 6 -> 6, no restock command sent by the harness"

say "== keybinds: Alt+1 saves bank 1 from the hotbar, Ctrl+1 loads it back =="
# The modifier is held across the digit (down/up), never tapped: a tap releases
# it before the digit event (the long Alt name is the only one ctl accepts).
saved_before=$(chat_count "saved")
ctl key key.keyboard.left.alt down >/dev/null
ctl wait 5
tap_key 1
ctl key key.keyboard.left.alt up >/dev/null
ctl wait 20
saved_after=$(chat_count "saved")
saved_line=$(chat | grep "saved" | head -1 || true)
echo "  saved chat lines: $saved_before -> $saved_after; newest: ${saved_line:-<none>}"
[ "$saved_after" -gt "$saved_before" ] || fail "keys: the Alt+1 save chord produced no new saved reply (before $saved_before, after $saved_after)"
echo "$saved_line" | grep -q "filter bank 1" || fail "keys: the save chord reply does not name filter bank 1: ${saved_line:-<none>}"
ctl give minecraft:dirt 4 >/dev/null
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 4 ] || fail "keys: dirt is $(cnt minecraft:dirt) after giving 4, expected 4"
tap_key x
if [ "$(cnt minecraft:stone)" != "0" ]; then
    echo "  short spelling x did not restock the stone; trying key.keyboard.x"
    tap_key key.keyboard.x
fi
dirt_now=$(cnt minecraft:dirt)
stone_now=$(cnt minecraft:stone)
echo "  after the Alt+1 save chord + X: dirt $dirt_now (must stay 4), stone $stone_now (must move 6 -> 0)"
[ "$dirt_now" -eq 4 ] || fail "keys: the Alt+1 save did not replace the dirt template (dirt moved to $dirt_now)"
[ "$stone_now" -eq 0 ] || fail "keys: the Alt+1 save did not template the stone (stone stayed $stone_now)"

loaded_before=$(chat_count "loaded bank 1")
ctl key ctrl down >/dev/null
ctl wait 5
tap_key 1
ctl key ctrl up >/dev/null
ctl wait 20
loaded_after=$(chat_count "loaded bank 1")
loaded_line=$(chat | grep "loaded bank 1" | head -1 || true)
dirt_now=$(cnt minecraft:dirt)
stone_now=$(cnt minecraft:stone)
echo "  loaded-bank-1 chat lines: $loaded_before -> $loaded_after; newest: ${loaded_line:-<none>}"
echo "  after the Ctrl+1 load chord: dirt $dirt_now (must stay 4), stone $stone_now (must return 0 -> 6)"
[ "$loaded_after" -gt "$loaded_before" ] || fail "keys: the Ctrl+1 load chord produced no new loaded reply (before $loaded_before, after $loaded_after)"
[ "$stone_now" -eq 6 ] || fail "keys: the load chord did not restore the templated stone (stone $stone_now)"
[ "$dirt_now" -eq 4 ] || fail "keys: the load chord lost or duplicated the loose dirt (dirt $dirt_now)"
ctl close >/dev/null 2>&1 || true

reset_player
say "== keybinds: the V swap key (worn vest slot 0 <-> hand) =="
dump_all "V leg start"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
stone_slot=$(ctl inventory | jq -r '.hotbar[] | select(.item == "minecraft:stone") | .slot' | head -1)
[ -n "$stone_slot" ] || fail "keys: no stone hotbar slot to store"
cmd "utilityvest store $stone_slot"
chat | grep -q "stored 7 from slot $stone_slot" || fail "keys: could not seed vest slot 0 with stone: $(chat | head -3)"
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "keys: wear did not dress the body for the key swap"
ctl give minecraft:diamond_pickaxe 1 >/dev/null
ctl wait 2
ctl select minecraft:diamond_pickaxe >/dev/null
ctl wait 2
held_before=$(held)
[ "$held_before" = "minecraft:diamond_pickaxe" ] || fail "keys: the pickaxe is not in hand: $held_before"
tap_key b   # control: a key that matches no binding changes nothing
[ "$(held)" = "minecraft:diamond_pickaxe" ] || fail "keys control: an unbound key changed the hand to $(held)"
ctl key v tap >/dev/null 2>&1 || true
ctl wait 40
if [ "$(held)" = "minecraft:diamond_pickaxe" ]; then
    echo "  short spelling v did not swap; trying key.keyboard.v"
    tap_key key.keyboard.v
fi
dump_all "after V swap"
hand=$(held)
swap_line=$(chat | grep "swapped" | tail -1 || true)
echo "  key-swap feedback: ${swap_line:-<none>}"
echo "  hand after key tap: $hand"
if [ "$SELFTEST" = "keys" ]; then
    # A working key swap replaces the pickaxe with the stored stone, so
    # expecting the pickaxe to remain in hand must fail.
    [ "$hand" = "minecraft:diamond_pickaxe" ] || fail "SELFTEST: the key tap changed the hand from $held_before to $hand, expected the pickaxe unchanged (selftest: must fail)"
else
    echo "$swap_line" | grep -q "minecraft:stone" || fail "keys: the V swap did not name the stored stone: ${swap_line:-<none>}"
    echo "$swap_line" | grep -q "minecraft:diamond_pickaxe" || fail "keys: the V swap did not name the held pickaxe: ${swap_line:-<none>}"
    [ "$hand" = "minecraft:stone" ] || fail "keys: the V swap left $hand in hand, expected minecraft:stone"
    # Ghost leg: the swap's hand write must be addressable by the inventory at
    # once. Runs 50499434743 / 50502733837 measured a hidden 7-stone stack that
    # merged into the next stone give ("setup loose stone is 13") while every
    # dump right after the clear read empty. This leg clears the hand stack,
    # asserts the clear, gives one stone and asserts exactly one: a probe of 8
    # means the hidden stack merged. SELFTEST=keys-ghost expects 8, so it must
    # fail on a product without the hidden stack.
    dump_all "before the ghost clear"
    ctl command "clear @s minecraft:stone"
    ctl wait 2
    ghost_after_clear=$(cnt minecraft:stone)
    dump_all "after the ghost clear"
    ctl give minecraft:stone 1 >/dev/null
    ctl wait 2
    ghost_probe=$(cnt minecraft:stone)
    dump_all "after the ghost probe give"
    echo "  ghost leg: stone after the clear $ghost_after_clear (0 expected), after a 1-stone give $ghost_probe (1 expected; 8 means a hidden stack merged)"
    if [ "$SELFTEST" = "keys-ghost" ]; then
        [ "$ghost_probe" -eq 8 ] || fail "SELFTEST: the ghost probe read $ghost_probe stone after clear+give 1, expected the inverted hidden-stack 8 (selftest: must fail)"
    else
        [ "$ghost_after_clear" -eq 0 ] || fail "keys: clear @s minecraft:stone left $ghost_after_clear stone, expected 0 (the swap's hand write is not addressable)"
        [ "$ghost_probe" -eq 1 ] || fail "keys: a 1-stone give read $ghost_probe, expected 1 (8 means a hidden 7-stone stack merged)"
    fi
    ctl command "clear @s minecraft:stone"
    ctl wait 2
    cmd "utilityvest remove"
    dump_all "after V remove"
    ctl select utilityvest:leather_utility_vest >/dev/null
    ctl wait 2
    dump_all "after V select"
    cmd "utilityvest take 0"
    take_line=$(chat | grep "took" | head -1 || true)
    echo "  take feedback: ${take_line:-<none>}"
    picked=$(cnt minecraft:diamond_pickaxe)
    [ "$picked" -ge 1 ] || fail "keys: vest slot 0 did not hold the pickaxe after the V swap (inventory has $picked)"
    echo "  V key: hand=$hand, vest slot 0 held the pickaxe (take 0 -> $picked)"
    dump_all "after V take"
    ctl command "clear @s"
    ctl wait 2
    dump_all "after the V-leg clear"
    # Diagnostic only, no assertion: the failed runs read empty here and then
    # merged a hidden 7-stone stack into the next give. One stone given now
    # reports 1 when nothing is hidden and 8 when the stack resurfaces.
    ctl give minecraft:stone 1 >/dev/null
    ctl wait 2
    dump_all "after a 1-stone probe give"
    echo "  ghost probe: 1 stone given, stone now $(cnt minecraft:stone) (1 expected; 8 means a hidden 7-stone stack merged)"
    ctl command "clear @s minecraft:stone"
    ctl wait 2
fi

say "== body-slot conservation: remove swaps the selected stack onto the body =="
# `remove` swaps the selected slot with the body equipment slot, and the body is
# invisible to `/clear` and to `ctl inventory` (the pin's counts cover inventory +
# armor + offhand + carried only). Runs 50499434743 / 50502733837 measured the
# consequence: a removed vest put the held 7 stone on the body, /clear could not
# reach it, and the next wear returned it as 13 = 7 + 6. This leg reproduces that
# deliberately and asserts the conservation instead of sequencing around it: the
# stone survives the clear on the body and exactly 7 come back on the next wear.
# SELFTEST=body-slot inverts the returned count, so it must fail on a conserving
# product.
reset_player
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "body-slot: could not wear the vest: $(chat | tail -3)"
body_worn=$(ctl command "data get entity @s equipment.body" 2>&1 || true)
echo "  body read while worn: ${body_worn:-<none>}"
echo "$body_worn" | grep -q "utilityvest:leather_utility_vest" || fail "body-slot: the body read does not name the worn vest (the oracle reads nothing): ${body_worn:-<none>}"
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
ctl select minecraft:stone >/dev/null
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 7 ] || fail "body-slot: setup stone is $(cnt minecraft:stone), expected 7"
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "body-slot: remove feedback: $(chat | tail -3)"
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "body-slot: ctl counts $(cnt minecraft:stone) stone right after remove, expected 0 (the body slot is invisible to it)"
ctl command "clear @s"
ctl wait 2
body_after_clear=$(ctl command "data get entity @s equipment.body" 2>&1 || true)
echo "  body after remove+clear: ${body_after_clear:-<none>}"
echo "$body_after_clear" | grep -q "minecraft:stone" || fail "body-slot: /clear reached the body slot; it no longer names the stone: ${body_after_clear:-<none>}"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
returned=$(cnt minecraft:stone)
echo "  stone returned by the next wear: $returned (7 expected; 0 means lost, 13 a duplicate)"
if [ "$SELFTEST" = "body-slot" ]; then
    [ "$returned" -eq 0 ] || fail "SELFTEST: the next wear returned $returned stone from the body slot, expected the inverted 0 (selftest: must fail)"
else
    [ "$returned" -eq 7 ] || fail "body-slot: the next wear returned $returned stone, expected the 7 remove conserved on the body"
fi
ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
ctl wait 2
body_cleared=$(ctl command "data get entity @s equipment.body" 2>&1 || true)
echo "  body after the explicit clear: ${body_cleared:-<none>}"
if echo "$body_cleared" | grep -q "minecraft:stone"; then
    fail "body-slot: the body still names the stone after item replace: ${body_cleared:-<none>}"
fi

say "== body-slot refusals: remove refuses a non-vest body and an empty body unchanged =="
# `remove` swaps the selected slot with the body slot, so one remove leaves the
# body holding the selected stack and the selected slot holding the vest. From
# that state both refusal branches are asserted: a non-vest body answers
# "body slot is not a vest" (the 50499434743 root-cause line) and an emptied body
# answers "body slot empty", each leaving the body and the selected vest
# unchanged. SELFTEST=body-refuse inverts the non-vest refusal, so it must fail
# on the refusing product.
recent() { ctl messages 4 | jq -r '.chat[]'; }
reset_player
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "body-refuse: could not wear the vest: $(chat | tail -3)"
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
ctl select minecraft:stone >/dev/null
ctl wait 2
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "body-refuse: the first remove did not swap: $(chat | tail -3)"
body_refuse=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
echo "  body before the non-vest refusal: ${body_refuse:-<none>}"
echo "$body_refuse" | grep -q 'count: 7, id: "minecraft:stone"' || fail "body-refuse: the body does not read the 7 stone: ${body_refuse:-<none>}"
vest_refuse=$(cnt utilityvest:leather_utility_vest)
[ "$vest_refuse" -eq 1 ] || fail "body-refuse: setup vest count is $vest_refuse, expected 1"
cmd "utilityvest remove"
refuse_line=$(recent | tail -1)
echo "  non-vest body refusal: ${refuse_line:-<none>}"
if [ "$SELFTEST" = "body-refuse" ]; then
    if recent | grep -q "body slot is not a vest"; then
        fail "SELFTEST: remove refused the non-vest body ('$refuse_line'), expected the inverted assertion (both stacks moved) to hold (selftest: must fail)"
    fi
else
    recent | grep -q "body slot is not a vest" || fail "body-refuse: remove answered '${refuse_line:-<none>}', expected 'body slot is not a vest'"
    body_after_refusal=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
    echo "  body after the non-vest refusal: ${body_after_refusal:-<none>}"
    echo "$body_after_refusal" | grep -q 'count: 7, id: "minecraft:stone"' || fail "body-refuse: the refusal changed the body: ${body_after_refusal:-<none>}"
    [ "$(cnt utilityvest:leather_utility_vest)" -eq "$vest_refuse" ] || fail "body-refuse: the refusal changed the selected vest ($vest_refuse -> $(cnt utilityvest:leather_utility_vest))"
fi
ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
ctl wait 2
body_emptied=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
echo "  body after the explicit clear: ${body_emptied:-<none>}"
cmd "utilityvest remove"
empty_line=$(recent | tail -1)
echo "  empty body refusal: ${empty_line:-<none>}"
recent | grep -q "body slot empty" || fail "body-refuse: remove answered '${empty_line:-<none>}', expected 'body slot empty'"
[ "$(cnt utilityvest:leather_utility_vest)" -eq "$vest_refuse" ] || fail "body-refuse: the empty-body refusal changed the selected vest ($vest_refuse -> $(cnt utilityvest:leather_utility_vest))"

say "== wear refusal: no vest held or carried leaves the body unchanged =="
# `wear` searches every inventory slot (the body included) for a vest; with 7
# stone on the body and no vest anywhere it refuses before any write. The
# body/selected pair is produced exactly as in the body-refuse leg above: wear a
# vest, select 7 stone, remove (the stone goes to the body, the vest to the
# selected slot), then clear the inventory - /clear never reaches the body.
# SELFTEST=wear-refuse inverts the refusal, so it must fail on the refusing product.
reset_player
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "wear-refuse: could not wear the vest: $(chat | tail -3)"
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
ctl select minecraft:stone >/dev/null
ctl wait 2
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "wear-refuse: the remove did not swap: $(chat | tail -3)"
ctl command "clear @s"
ctl wait 2
body_wear_refuse=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
echo "  body before the wear refusal: ${body_wear_refuse:-<none>}"
echo "$body_wear_refuse" | grep -q 'count: 7, id: "minecraft:stone"' || fail "wear-refuse: the body does not read the 7 stone: ${body_wear_refuse:-<none>}"
[ "$(cnt utilityvest:leather_utility_vest)" -eq 0 ] || fail "wear-refuse: a vest is still in the inventory ($(cnt utilityvest:leather_utility_vest))"
cmd "utilityvest wear"
wear_refuse_line=$(recent | tail -1)
echo "  no-vest wear refusal: ${wear_refuse_line:-<none>}"
if [ "$SELFTEST" = "wear-refuse" ]; then
    if recent | grep -q "no vest held or carried"; then
        fail "SELFTEST: wear refused with no vest ('$wear_refuse_line'), expected the inverted assertion (a vest was found) to hold (selftest: must fail)"
    fi
else
    recent | grep -q "no vest held or carried" || fail "wear-refuse: wear answered '${wear_refuse_line:-<none>}', expected 'no vest held or carried'"
    body_after_wear=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
    echo "  body after the wear refusal: ${body_after_wear:-<none>}"
    echo "$body_after_wear" | grep -q 'count: 7, id: "minecraft:stone"' || fail "wear-refuse: the refusal changed the body: ${body_after_wear:-<none>}"
    [ "$(cnt utilityvest:leather_utility_vest)" -eq 0 ] || fail "wear-refuse: the refusal put a vest in the inventory"
fi
ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
ctl wait 2

say "== wear swap: wearing a second vest returns the displaced worn vest to the source slot =="
# `wear` reads the body slot, writes the selected vest into it and writes the
# displaced body stack back into the held vest's source slot. Every wear leg so
# far wore onto an empty body (or onto the 7 stone); here both stacks are vests,
# so a lost or duplicated worn vest would be visible: after wearing leather and
# then iron, the body must name the iron, the leather must be back exactly once
# (in the iron's source slot) and the iron must be gone from the inventory.
# `remove` then swaps the body back into the selected slot: the body holds the
# leather again and the iron is returned. SELFTEST=wear-swap inverts the body id
# assertion, so it must fail on a conserving product.
reset_player
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "wear-swap: could not wear the leather vest: $(chat | tail -3)"
ctl give utilityvest:iron_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
[ "$(cnt utilityvest:iron_utility_vest)" -eq 1 ] || fail "wear-swap: setup iron count is $(cnt utilityvest:iron_utility_vest), expected 1"
cmd "utilityvest wear"
body_swap=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
echo "  body after wearing over a worn vest: ${body_swap:-<none>}"
leather_swap=$(cnt utilityvest:leather_utility_vest)
iron_swap=$(cnt utilityvest:iron_utility_vest)
echo "  counts after the swap: leather $leather_swap (1 expected; 0 means lost, 2 duplicated), iron $iron_swap (0 expected; 2 duplicated)"
if [ "$SELFTEST" = "wear-swap" ]; then
    if echo "$body_swap" | grep -q "utilityvest:iron_utility_vest"; then
        fail "SELFTEST: the wear over a worn vest left the body naming the iron vest ('$body_swap'), expected the inverted assertion (the body unchanged) to hold (selftest: must fail)"
    fi
else
    echo "$body_swap" | grep -q "utilityvest:iron_utility_vest" || fail "wear-swap: the body does not name the iron vest: ${body_swap:-<none>}"
    [ "$leather_swap" -eq 1 ] || fail "wear-swap: leather count is $leather_swap, expected 1 (the displaced worn vest in the iron's source slot; 0 lost, 2 duplicated)"
    [ "$iron_swap" -eq 0 ] || fail "wear-swap: iron count is $iron_swap, expected 0 (the worn one left the inventory; 2 duplicated)"
fi
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "wear-swap: remove feedback: $(chat | tail -3)"
body_returned=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
echo "  body after remove: ${body_returned:-<none>}"
echo "$body_returned" | grep -q "utilityvest:leather_utility_vest" || fail "wear-swap: remove did not put the leather back on the body: ${body_returned:-<none>}"
[ "$(cnt utilityvest:iron_utility_vest)" -eq 1 ] || fail "wear-swap: remove returned $(cnt utilityvest:iron_utility_vest) iron, expected 1"
ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
ctl wait 2

say "== wear source choice: main hand, then off hand, then the worn vest =="
# Upstream `UVVestReference.findFirstAccessible` checks the main hand first, then the
# off hand, then the Curios slots; the port's body equipment slot stands in for Curios.
# `wear` must take the same order instead of the first vest in inventory-slot order.
# Case 1 (the brief's): leather worn, iron in the off hand, empty main hand -> the iron
# is worn and the leather returns to the off hand. Case 2 (the discriminator): leather
# worn, iron in a plain main-inventory slot (not selected) -> the worn vest wins, so
# the body stays leather and the iron stays carried. SELFTEST=wear-source inverts the
# case-1 body id assertion, so it must fail on the preferring product. `ctl select 1`
# selects hotbar slot 0 (ctl numbers hotbar slots 1..9), so the main hand stays empty.
reset_player
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "wear-source: could not wear the leather vest: $(chat | tail -3)"
ctl command "item replace entity @s weapon.offhand with utilityvest:iron_utility_vest 1"
ctl wait 2
ctl select 1 >/dev/null
ctl wait 2
[ "$(cnt utilityvest:iron_utility_vest)" -eq 1 ] || fail "wear-source: setup iron count is $(cnt utilityvest:iron_utility_vest), expected 1 in the off hand"
[ "$(cnt utilityvest:leather_utility_vest)" -eq 0 ] || fail "wear-source: setup leather count is $(cnt utilityvest:leather_utility_vest), expected 0 (worn, not counted)"
cmd "utilityvest wear"
body_source=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
leather_source=$(cnt utilityvest:leather_utility_vest)
iron_source=$(cnt utilityvest:iron_utility_vest)
echo "  wear source (off hand): body ${body_source:-<none>}, leather $leather_source (1 expected; 0 lost, 2 duplicated), iron $iron_source (0 expected; 2 duplicated)"
if [ "$SELFTEST" = "wear-source" ]; then
    if echo "$body_source" | grep -q "utilityvest:iron_utility_vest"; then
        fail "SELFTEST: wear from the off hand left the body naming the iron vest ('$body_source'), expected the inverted assertion (the body unchanged) to hold (selftest: must fail)"
    fi
else
    echo "$body_source" | grep -q "utilityvest:iron_utility_vest" || fail "wear-source: the body does not name the iron vest from the off hand: ${body_source:-<none>}"
    [ "$leather_source" -eq 1 ] || fail "wear-source: leather count is $leather_source, expected 1 (the displaced worn vest in the off hand; 0 lost, 2 duplicated)"
    [ "$iron_source" -eq 0 ] || fail "wear-source: iron count is $iron_source, expected 0 (the off-hand vest went to the body)"
fi
ctl command "item replace entity @s weapon.offhand with minecraft:air" >/dev/null 2>&1 || true
ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
ctl wait 2
reset_player
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "wear-source: could not wear the leather vest for the carried case: $(chat | tail -3)"
ctl command "item replace entity @s container.20 with utilityvest:iron_utility_vest 1"
ctl wait 2
ctl select 1 >/dev/null
ctl wait 2
[ "$(cnt utilityvest:iron_utility_vest)" -eq 1 ] || fail "wear-source: setup carried iron count is $(cnt utilityvest:iron_utility_vest), expected 1"
cmd "utilityvest wear"
body_carried=$(ctl command "data get entity @s equipment.body" 2>&1 | jq -r '.chat[]' 2>/dev/null || true)
iron_carried=$(cnt utilityvest:iron_utility_vest)
leather_carried=$(cnt utilityvest:leather_utility_vest)
echo "  wear source (carried): body ${body_carried:-<none>}, leather $leather_carried (0 expected), iron $iron_carried (1 expected)"
echo "$body_carried" | grep -q "utilityvest:leather_utility_vest" || fail "wear-source: the body left the leather vest for a carried one: ${body_carried:-<none>} (upstream checks the worn accessory slot before plain inventory)"
[ "$iron_carried" -eq 1 ] || fail "wear-source: the carried iron vest count is $iron_carried, expected 1 (untouched: the worn vest wins)"
ctl command "item replace entity @s armor.body with minecraft:air" >/dev/null 2>&1 || true
ctl command "item replace entity @s container.20 with minecraft:air" >/dev/null 2>&1 || true
ctl wait 2

say "== vision frame: the vest's filter screen shows a saved template =="
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 3 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "vision: save feedback: $(chat | tail -3)"
# The held vest's right click (use-item) is asserted in its own phase above;
# this frame uses the command route so the filter screen is deterministic.
cmd "utilityvest filters"
chat | grep -q "filter menu opened" || fail "vision: /utilityvest filters did not open the menu: $(chat | tail -3)"
ctl wait-for screen container --timeout 15 >/dev/null 2>&1 || fail "vision: the filter screen did not open (screen=$(ctl state | jq -r '.screen // "none"'))"
ctl wait 10
# `first` on an empty array is null (which would print "nullxnull" and pass the
# non-empty check), so emit nothing at all when no template is in the dump.
template_dirt=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:dirt")] | if length > 0 then "\(.[0].slot)x\(.[0].count)" else empty end')
template_vest=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == "utilityvest:leather_utility_vest")] | if length > 0 then "\(.[0].slot)x\(.[0].count)" else empty end')
echo "  parsed filter screen templates: vest ${template_vest:-<none>}, dirt ${template_dirt:-<none>}"
[ -n "$template_dirt" ] || fail "vision: no dirt template in the filter screen dump"
shot="$SHOT_DIR/utilityvest-filters.png"
ctl screenshot "$shot" >/dev/null || fail "vision: ctl screenshot failed"
echo "  screenshot: $shot ($(stat -c %s "$shot") bytes, sha256 $(sha256sum "$shot" | cut -d' ' -f1))"
# The parsed model assertion: a vest whose model does not resolve draws the
# missing-texture sprite, magenta (248,0,248) and black quarters
# (horizon-client-render hud.rs MissingTextureAtlasSprite), dimmed by the GUI's
# item light to r == b around 126 with g == 0. The carried vest texture is
# brown, and every other thing on this screen is vanilla, so a resolved model
# leaves no magenta-hued pixel in the frame (measured on the broken frame: the
# predicate matches exactly the two checker icons, 2304 px). The frame itself
# is read-open by the agent for the visual verdict; this count is its parsed
# corroboration. SELFTEST=vision-model inverts both assertions (must fail).
magenta=$(python3 - "$shot" <<'PY'
import sys
try:
    from PIL import Image
except ImportError:
    sys.exit("vision: Pillow is required to read the frame's pixels")
with Image.open(sys.argv[1]) as image:
    data = image.convert("RGBA").tobytes()
print(sum(1 for i in range(0, len(data), 4)
          if data[i + 3] and data[i + 1] <= 10 and data[i] >= 100 and data[i + 2] >= 100
          and abs(data[i] - data[i + 2]) <= 12))
PY
) || fail "vision: could not count the frame's checker pixels"
echo "  parsed vision frame: $magenta missing-texture checker pixel(s)"
if [ "$SELFTEST" = "vision-model" ]; then
    [ "$magenta" -gt 0 ] || fail "SELFTEST: the vest icon rendered without the missing-texture checker ($magenta magenta pixels), expected the inverted checker assertion (selftest: must fail)"
    [ -z "$template_vest" ] || fail "SELFTEST: the filter template slot holds the vest (${template_vest}), expected the inverted id assertion (selftest: must fail)"
else
    [ "$magenta" -eq 0 ] || fail "vision: the vest icon frame shows $magenta missing-texture checker pixel(s), expected 0: the item_model component must name the vest's client item definition"
    [ -n "$template_vest" ] || fail "vision: no vest template in the filter screen dump (slot >= 300)"
fi
ctl close >/dev/null 2>&1 || true

# Diagnostic only (no assertion): can a 4-bank vest's menu open at all? The
# rows=4 window is beyond anything the earlier leather-only menu legs opened, so
# this line records the answer for the notes instead of failing the run either way.
ctl close >/dev/null 2>&1 || true
ctl wait 2
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:diamond_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:diamond_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest filters"
filters_line=$(chat | grep -E "menu opened|failed to open" | head -1 || true)
echo "  diagnostic: 4-bank filter menu: ${filters_line:-<none>} (screen=$(ctl state | jq -r '.screen // "none"'))"
ctl close >/dev/null 2>&1 || true

echo "PASS: five vest ids give and an unknown id is refused, all five recipes craft with their outputs consumed, wear/remove write and clear the body equipment slot, store/take move a parsed 32, save writes a dirt template to the filter half without consuming the hotbar, store fills storage and load restores seven dirt, a filter template cannot be withdrawn so take mints no copy, swap moves a held pickaxe into worn vest storage slot 0 and the old stone into the hand, restock moves only the filter-named stone, a worn vest with a dirt-only filter restocks dirt while leaving loose stone, the iron/gold/diamond/netherite top banks save/load/restock/address their own banks*9 storage, a bank-5 template pulls its dirt back from slot-0 storage (a bank-window copy would restore none), take and load refuse a full inventory whole (the refused take leaves the 2 banked so a later take returns exactly 2; a refused load changes no hotbar slot and keeps the banked templates), take refuses a partially full inventory whole too (7 into 4 headroom: dirt 60 and stone 2176 unchanged, then took 7 once a slot freed), use-item opens the storage menu standing and the filter menu crouching, a leather vest's banked dirt and filter template survive the leather->iron upgrade in the real table (take 0 returns 7, the carried stone template restocks stone while loose dirt stays, an empty vest upgrades empty), cursor Swap conserves exact totals in both menus while a menu template-set leaves the cursor unconsumed and destroying a dropped vest spills only its 3 real stored stone with no emerald template, the click modes SWAP/THROW/CLONE/PICKUP_ALL exchange/drop/clone/gather exactly in the storage menu (a vest SWAP into storage is refused) and clear/set filter templates in the filter menu, the storage menu's shift-clicks conserved stone into the first free storage slot and dirt back out while a vest shift-click was refused whole and a filter-menu shift-click moved nothing but cleared a click-set template, the V key swapped the held pickaxe with worn-vest slot 0 (read back by take), remove conserved the 7-stone selected stack on the body slot so clear could not reach it and the next wear returned exactly 7, remove refused a non-vest body ('body slot is not a vest') and an emptied body ('body slot empty') leaving both unchanged, wear refused a vestless body ('no vest held or carried') leaving the 7-stone body unchanged, wear chose its source in upstream's order (the off hand before the worn vest: the iron came off the off hand and the leather returned there; the worn vest before a plain carried slot: the body stayed leather and the carried iron stayed), the X key restocked the filter-named dirt and left stone, and the Alt+1/Ctrl+1 bank chords re-templated the hotbar and loaded it back (control refuses without a vest; CONTROL=filters matches everything; SELFTEST inverts the swap, SELFTEST=duplication inverts conservation, SELFTEST=filters inverts the moved id, SELFTEST=bank2|bank3|bank4|bank5 invert a tier's moved id, SELFTEST=bank5-cross inverts the cross-bank load count, SELFTEST=take-refusal|load-refusal invert a refusal, SELFTEST=atomic inverts the partial-headroom refusal, SELFTEST=cursor-swap|filter-swap|spill invert the duplication family, SELFTEST=swap|throw|clone|pickup-all|filter-modes invert a click mode, SELFTEST=inventory-quickmove inverts the shift-click conservation, SELFTEST=keys inverts the V-key hand assertion, SELFTEST=keys-ghost inverts the V-leg ghost probe, SELFTEST=body-slot inverts the body-slot returned count, SELFTEST=body-refuse inverts the non-vest body refusal, SELFTEST=wear-refuse inverts the no-vest wear refusal, SELFTEST=wear-source inverts the off-hand wear body id, SELFTEST=vision-model inverts the frame's checker/id assertions, SELFTEST=upgrade inverts the tier-upgrade take, SELFTEST=use-open inverts the use-item menu title, SELFTEST=use-on-open inverts the block-click menu title)"
exit 0
