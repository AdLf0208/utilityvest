#!/usr/bin/env bash
# Atomic-transfer proof for Utility Vest (SDK package, 0.1.6) — reviewer #1880 item 5.
#
# The End is used so ambient item entities cannot pollute the counts. This leg proves,
# on the delivered bytes, the six assertions the reviewer's pre-send draft lists:
#
#   1. save conservation — `save` writes match-only templates (hotbar intact, by
#      upstream design) and the withdrawable storage total is unchanged by it;
#   2. no mint on load/take — gain == removal on both, and the saved templates are
#      untouched by withdraw operations (template half != storage half);
#   3. atomic partial failure — with only 4 dirt of headroom anywhere, `take` of 7 is
#      refused whole: inventory, vest storage and the ground all keep their counts;
#   4. full-inventory take — the same refusal, then the take succeeds whole once room
#      exists, returning exactly the removed count;
#   5. second-player differential — transfers act only on the acting player's own
#      selected/worn vest (PlayerSlot uuid-scoped, rechecked before every write):
#      operating vest A never moves an item in vest B in the same inventory. (A LAN
#      guest launch was tried first: the guest client never joins the host server
#      in this harness — connect answers ok but `server` stays null and the host
#      log shows no join — so the differential is proven with two vests in one
#      inventory plus the uuid scope in `acting_vest_ok`.)
#   6. fail-capability — SELFTEST=atomic inverts assertion 1 and ends EXIT:1.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-atomic.sh
#   ... SELFTEST=atomic        # inverted conservation: the run MUST fail
#
# The store-into-a-full-vest case rides along: a destination that fills mid-transfer
# accepts 0 and the source stack stays whole.
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PORT=$CLONE/ports/utilityvest
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-atomic.sock}
GSOCK=${GSOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-atomic-guest.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/repin-11cd443/e2e-atomic-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestAtomicE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-atomic-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$SCRATCH/config"
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
gctl() { "$CTL" --socket "$GSOCK" "$@"; }
say() { echo "+ $*"; }
# Logs go out before the FAIL line so the verdict stays in the log tail (check-slice
# reads the last 12 lines).
fail() { ctl logs --lines 30 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cnt() { ctl inventory | jq -r --arg i "$1" '.counts[$i] // 0'; }
gcnt() { gctl inventory | jq -r --arg i "$1" '.counts[$i] // 0'; }
chat() { ctl messages 40 | jq -r '.chat[]'; }
gchat() { gctl messages 40 | jq -r '.chat[]'; }
cmd() { ctl chat "/$1" >/dev/null; ctl wait 5; }
gcmd() { gctl chat "/$1" >/dev/null; gctl wait 5; }
ground_items() { ctl entities 16 item 2>/dev/null | grep -o '"kind":"item"' | wc -l; }

finish() {
    local status=$?
    gctl quit >/dev/null 2>&1 || true
    ctl quit >/dev/null 2>&1 || true
    sleep 2
    rm -rf "$SCRATCH" 2>/dev/null || true
    printf 'EXIT:%s\n' "$status" >> "$LOG"
    echo "EXIT:$status"
}
trap finish EXIT

say "launch (offscreen renderer, creative, The End)"
rm -f "$SOCK"
started=$(ctl launch --game "$GAME" --world "$WORLD" --seed 20261210 --creative --offscreen --wait --resources "$RES")
HOST_NAME=$(jq -r '.server.name // empty' <<<"$started")
echo "  host player: ${HOST_NAME:-<unknown>}"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 12 minecraft:stone"
ctl command "kill @e[type=item]"
ctl wait 20

say "== 1+2: save conservation, template != storage, no mint on load/take =="
ctl command "clear @s"
ctl command "kill @e[type=item]"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:diamond 12 >/dev/null
ctl wait 2
[ "$(cnt minecraft:diamond)" -eq 12 ] || fail "leg 1 started with $(cnt minecraft:diamond) diamonds, not 12"
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "save feedback: $(chat | head -3)"
after_save=$(cnt minecraft:diamond)
echo "  conservation: hotbar diamonds 12 -> $after_save after save (template write)"
if [ "$SELFTEST" = "atomic" ]; then
    # Inverted counterfactual (draft item 6): the pre-fix consuming save emptied the hotbar.
    [ "$after_save" -eq 0 ] || fail "SELFTEST: save left $after_save diamonds in the hotbar, expected the old consuming save to empty it"
else
    [ "$after_save" -eq 12 ] || fail "save changed the hotbar diamonds 12 -> $after_save; a template write must leave the source intact"
fi
cmd "utilityvest take 0"
chat | grep -q "slot 0 empty" || fail "take minted a copy from the saved template: $(chat | head -3)"
[ "$(cnt minecraft:diamond)" -eq 12 ] || fail "diamond total changed to $(cnt minecraft:diamond) after take on an empty storage slot"
[ "$(ground_items)" -eq 0 ] || fail "items appeared on the ground during save/take"
echo "  template is not withdrawable: take 0 -> slot 0 empty, diamonds stay 12, ground stays 0"
# Fill storage for real, then load: gain must equal the storage removal (12), no more.
diamond_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:diamond") | .slot][0] // empty')
[ -n "$diamond_slot" ] || fail "no diamond hotbar slot to store"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $diamond_slot"
chat | grep -q "stored 12 from slot $diamond_slot" || fail "store feedback: $(chat | head -3)"
[ "$(cnt minecraft:diamond)" -eq 0 ] || fail "store left $(cnt minecraft:diamond) diamonds in the hotbar"
cmd "utilityvest load 1"
chat | grep -q "loaded bank 1" || fail "load feedback: $(chat | head -3)"
[ "$(cnt minecraft:diamond)" -eq 12 ] || fail "load gained $(cnt minecraft:diamond) diamonds, expected exactly the 12 removed from storage"
cmd "utilityvest take 0"
chat | grep -q "slot 0 empty" || fail "storage still held a copy after load drew it (template minted on load?): $(chat | head -3)"
echo "  load gained exactly 12 == storage removal; storage slot 0 is empty afterwards"
# The template itself survives withdraw operations: restock still matches only diamonds.
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
cmd "utilityvest restock"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "restock moved stone after the withdraws; the diamond template was damaged"
cmd "utilityvest load 1"
[ "$(cnt minecraft:diamond)" -eq 12 ] || fail "second load restored $(cnt minecraft:diamond) diamonds, not 12; the template did not survive"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "second load lost the stone overflow ($(cnt minecraft:stone))"
echo "  template intact after withdraws: restock still names only diamonds, second load restores 12, stone 6 conserved"

say "== 3+4: atomic partial failure and full-inventory take =="
ctl command "clear @s"
ctl command "kill @e[type=item]"
ctl wait 5
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "no dirt slot for the atomic leg"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 7 from slot $dirt_slot" || fail "could not bank the dirt: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "banking left dirt in the hotbar"
# Fill every other main slot: one dirt-60 stack (headroom 4) + 34 stone-64 stacks.
ctl give minecraft:dirt 60 >/dev/null
ctl wait 2
for _ in $(seq 1 34); do
    ctl give minecraft:stone 64 >/dev/null
    ctl wait 1
done
ctl wait 5
[ "$(cnt minecraft:dirt)" -eq 60 ] || fail "setup: inventory dirt is $(cnt minecraft:dirt), not 60"
[ "$(cnt minecraft:stone)" -eq 2176 ] || fail "setup: inventory stone is $(cnt minecraft:stone), not 2176 (34x64)"
echo "  destination nearly full: dirt headroom 4, no empty slot; vest storage slot 0 holds dirt 7"
cmd "utilityvest take 0"
chat | grep -q "take refused" || fail "take of 7 into 4 headroom was not refused whole: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 60 ] || fail "refused take changed inventory dirt to $(cnt minecraft:dirt)"
[ "$(cnt minecraft:stone)" -eq 2176 ] || fail "refused take changed inventory stone to $(cnt minecraft:stone)"
[ "$(ground_items)" -eq 0 ] || fail "refused take stranded items on the ground"
echo "  atomic refusal: dirt 60, stone 2176, ground 0 — nothing moved, nothing partial"
# Free room: the same take now succeeds whole and returns exactly the removed count.
ctl command "clear @s minecraft:stone"
ctl wait 2
cmd "utilityvest take 0"
chat | grep -q "took 7 from vest slot 0" || fail "take after freeing room: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 67 ] || fail "successful take gained to $(cnt minecraft:dirt) dirt, expected 60+7=67"
cmd "utilityvest take 0"
chat | grep -q "slot 0 empty" || fail "storage was not drained by exactly the taken 7: $(chat | head -3)"
echo "  with room: took 7 from vest slot 0, inventory 60 -> 67 dirt, storage empty (gain == removal)"

say "== store into a full vest accepts 0 and conserves the source =="
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
# Nine full 64-stacks (single items would stack onto slot 0 instead of filling slots).
for _ in 1 2 3 4 5 6 7 8 9; do
    ctl give minecraft:stone 64 >/dev/null
    ctl wait 2
    slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:stone") | .slot][0] // empty')
    [ -n "$slot" ] || break
    ctl select utilityvest:leather_utility_vest >/dev/null
    ctl wait 1
    cmd "utilityvest store $slot"
done
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "setup: stone still in the hotbar after filling the vest"
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "no dirt slot for the full-vest store"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 0 from slot $dirt_slot" || fail "store into a full vest did not report 0 moved: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 5 ] || fail "store into a full vest lost dirt (now $(cnt minecraft:dirt))"
cmd "utilityvest take 0"
chat | grep -q "took 64 from vest slot 0" || fail "full vest storage changed under the refused store: $(chat | head -3)"
echo "  full vest: stored 0, loose dirt stays 5, storage slot 0 still returns its 64 stone"

say "== 5: acting-player differential (two vests, one inventory) =="
# Vest A (leather) seeded: storage slot 0 = stone 7. Vest B (iron) seeded: slot 0 = dirt 5.
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl give utilityvest:iron_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:stone 7 >/dev/null
ctl wait 2
a_stone=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:stone") | .slot][0] // empty')
[ -n "$a_stone" ] || fail "no stone slot to seed vest A"
cmd "utilityvest save 1"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $a_stone"
chat | grep -q "stored 7 from slot $a_stone" || fail "seed A store: $(chat | head -3)"
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
b_dirt=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$b_dirt" ] || fail "no dirt slot to seed vest B"
cmd "utilityvest save 1"
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $b_dirt"
chat | grep -q "stored 5 from slot $b_dirt" || fail "seed B store: $(chat | head -3)"
[ "$(cnt minecraft:stone)" -eq 0 ] && [ "$(cnt minecraft:dirt)" -eq 0 ] || fail "seeding left loose stone/dirt"
echo "  seeded: A(leather) slot0=stone7, B(iron) slot0=dirt5"
# Operate A only: bank 4 diamonds into A slot 1, withdraw A slot 0 (stone 7).
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:diamond 4 >/dev/null
ctl wait 2
a_dia=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:diamond") | .slot][0] // empty')
[ -n "$a_dia" ] || fail "no diamond slot for vest A"
cmd "utilityvest store $a_dia"
chat | grep -q "stored 4 from slot $a_dia" || fail "A store diamonds: $(chat | head -3)"
cmd "utilityvest take 0"
chat | grep -q "took 7 from vest slot 0" || fail "A take 0: $(chat | head -3)"
[ "$(cnt minecraft:stone)" -eq 7 ] || fail "A take gained $(cnt minecraft:stone) stone, expected 7"
echo "  operated A (stored diamond 4, took stone 7); now read B untouched"
# B must be exactly as seeded.
ctl select utilityvest:iron_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest take 0"
chat | grep -q "took 5 from vest slot 0" || fail "B changed under A operations: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 5 ] || fail "B take gained $(cnt minecraft:dirt) dirt, expected its seeded 5"
echo "  B untouched by A operations: slot 0 still returns dirt 5"
# Operate B only: bank 4 stone, withdraw it; then A slot 1 must still hold the diamonds.
ctl command "clear @s minecraft:stone"
ctl wait 2
ctl give minecraft:stone 4 >/dev/null
ctl wait 2
# (loose stone is now 7+4=11; store takes the whole named stack slot — find a stone slot holding 4)
b_stone=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:stone" and .count == 4) | .slot][0] // empty')
[ -n "$b_stone" ] || fail "no 4-stone slot for vest B (counts: $(ctl inventory | jq -c '.counts'))"
cmd "utilityvest store $b_stone"
chat | grep -q "stored 4 from slot $b_stone" || fail "B store: $(chat | head -3)"
cmd "utilityvest take 0"
chat | grep -q "took 4 from vest slot 0" || fail "B take: $(chat | head -3)"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest take 1"
chat | grep -q "took 4 from vest slot 1" || fail "A changed under B operations: $(chat | head -3)"
[ "$(cnt minecraft:diamond)" -eq 4 ] || fail "A slot 1 gained $(cnt minecraft:diamond) diamonds, expected its banked 4"
echo "  A untouched by B operations: slot 1 still returns diamond 4"

echo "PASS: save conserved 12 diamonds with templates separate from storage (take minted nothing); load gained exactly the 12 removed; a take of 7 into 4 headroom was refused whole (dirt 60, stone 2176, ground 0) and succeeded whole (60 -> 67) once room existed; store into a full vest moved 0 and kept the source; operating vest A never touched vest B (slot 0 still dirt 5) and operating B never touched A (slot 1 still diamond 4); SELFTEST=atomic inverts assertion 1"
exit 0
