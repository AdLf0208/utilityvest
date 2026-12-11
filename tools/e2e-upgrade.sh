#!/usr/bin/env bash
# Tier-upgrade carry proof for Utility Vest (SDK package, 0.1.7) — gap 4.
#
# Upgrading used to be a plain shaped recipe, so crafting the higher tier
# destroyed the lower vest's container contents. Since 0.1.7 the `item_crafted`
# take carries them: storage stacks keep their indices and filter templates
# move to the upgraded tier's filter base.
#
#   1. bank 7 dirt in a leather vest's storage slot 0 and save a stone
#      template into its filter half, upgrade leather->iron through a real
#      crafting table (tools/upgrade_craft.py), then `take 0` on the iron
#      vest must answer `took 7 from vest slot 0` (parsed reply), and a
#      `restock` must move loose stone (the carried template names it) while
#      leaving loose dirt — proving the template landed in the iron FILTER
#      half (base 18), not verbatim at leather's slot 9 inside iron storage,
#      where an empty filter set would have matched both;
#   2. control: an EMPTY leather vest upgrades to an iron vest whose
#      `take 0` answers `slot 0 empty` — the carry invents nothing;
#   3. SELFTEST=upgrade inverts assertion 1 to expect `slot 0 empty` and
#      ends EXIT:1.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-upgrade.sh
#   ... SELFTEST=upgrade        # inverted carry assertion: the run MUST fail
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
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-upgrade.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/repin-11cd443/e2e-upgrade-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestUpgradeE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-upgrade-home.XXXXXX")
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
ctl launch --game "$GAME" --world "$WORLD" --seed 20261210 --creative --offscreen --wait --resources "$RES"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 12 minecraft:stone"
ctl command "kill @e[type=item]"
ctl wait 20

say "== load a leather vest: 7 dirt in storage slot 0, a stone filter template =="
ctl command "clear @s"
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 7 >/dev/null
ctl wait 2
dirt_slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:dirt") | .slot][0] // empty')
[ -n "$dirt_slot" ] || fail "no dirt hotbar slot to bank"
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest store $dirt_slot"
chat | grep -q "stored 7 from slot $dirt_slot" || fail "could not bank the dirt before upgrade: $(chat | head -3)"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "banked dirt still in the hotbar"
ctl give minecraft:stone 3 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "template save feedback: $(chat | head -3)"
ctl command "clear @s minecraft:stone"
ctl wait 2
[ "$(cnt minecraft:stone)" -eq 0 ] || fail "template stone still loose in the inventory"
ctl give minecraft:iron_ingot 4 >/dev/null
ctl wait 2

say "== upgrade leather->iron through the real crafting table =="
python3 "$PORT/tools/upgrade_craft.py" "$SOCK" "$CTL" 6 80 2 || fail "the upgrade craft failed"
ctl close || true
ctl wait 20
[ "$(cnt utilityvest:iron_utility_vest)" -ge 1 ] || fail "no iron vest in the inventory after the upgrade"
[ "$(cnt utilityvest:leather_utility_vest)" -eq 0 ] || fail "the leather vest was not consumed by the upgrade"

say "== the banked dirt survived: take 0 on the iron vest =="
# The crafted vest lands in main inventory slot 9 (click-slot 9 in the table
# screen), where `ctl select <item>` cannot reach it (hotbar only). `wear`
# takes a vest from any inventory slot and `remove` puts it into the selected
# hotbar slot — the same two commands the main e2e proves for the body slot.
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "wear did not dress the upgraded vest: $(chat | head -3)"
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "remove did not hand back the upgraded vest: $(chat | head -3)"
ctl wait 2
held=$(ctl inventory | jq -r '.held.item // empty')
[ "$held" = "utilityvest:iron_utility_vest" ] || fail "upgraded vest is not in hand: '$held'"
cmd "utilityvest take 0"
reply=$(chat | grep -E "took 7 from vest slot 0|slot 0 empty" | head -1 || true)
echo "  upgrade take reply: ${reply:-<none>}"
if [ "$SELFTEST" = "upgrade" ]; then
    # Inverted counterfactual: the pre-0.1.7 plain recipe destroyed the
    # contents, so the reply was `slot 0 empty`. Expecting it must fail now.
    case "$reply" in
        "slot 0 empty") ;;
        *) fail "SELFTEST: upgrade take answered '${reply:-<none>}', expected the pre-0.1.7 'slot 0 empty'" ;;
    esac
    fail "SELFTEST: unreachable (the inverted expectation held)"
else
    [ "$reply" = "took 7 from vest slot 0" ] || fail "upgrade did not carry the banked dirt: '${reply:-<none>}'"
    [ "$(cnt minecraft:dirt)" -eq 7 ] || fail "carried dirt count is $(cnt minecraft:dirt), not 7"
fi

say "== the filter template was remapped, not copied verbatim into storage =="
# Iron filter base is 18 (2 banks), leather's was 9. A verbatim copy would
# strand the stone template at iron slot 9 — inside iron STORAGE — leaving
# the filter set empty, and an empty filter set matches everything: loose
# dirt would move too. The remap puts the template at 18, so restock moves
# stone and leaves dirt.
ctl give minecraft:stone 5 >/dev/null
ctl wait 2
ctl give minecraft:dirt 6 >/dev/null
ctl wait 2
stone_before=$(cnt minecraft:stone)
dirt_before=$(cnt minecraft:dirt)
ctl select utilityvest:iron_utility_vest >/dev/null || fail "could not select the iron vest for restock"
ctl wait 2
cmd "utilityvest restock"
stone_after=$(cnt minecraft:stone)
dirt_after=$(cnt minecraft:dirt)
echo "  post-upgrade restock: stone $stone_before -> $stone_after, dirt $dirt_before -> $dirt_after"
chat | grep -q "restocked .* item" || fail "restock feedback: $(chat | head -3)"
[ "$stone_after" -eq 0 ] || fail "carried stone template did not restock stone ($stone_before -> $stone_after)"
[ "$dirt_after" -eq "$dirt_before" ] || fail "restock moved loose dirt ($dirt_before -> $dirt_after): the template landed in storage, not the filter half"

say "== control: an empty leather vest upgrades to an empty iron vest =="
ctl command "clear @s"
ctl wait 2
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl give minecraft:iron_ingot 4 >/dev/null
ctl wait 2
python3 "$PORT/tools/upgrade_craft.py" "$SOCK" "$CTL" 6 80 2 || fail "the control upgrade craft failed"
ctl close || true
ctl wait 20
cmd "utilityvest wear"
cmd "utilityvest remove"
ctl wait 2
cmd "utilityvest take 0"
reply=$(chat | grep -E "took .* from vest slot 0|slot 0 empty" | head -1 || true)
echo "  control take reply: ${reply:-<none>}"
[ "$reply" = "slot 0 empty" ] || fail "empty-vest upgrade invented contents: '${reply:-<none>}'"
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "control upgrade produced dirt from nothing"

echo "PASS: 7 banked dirt survived leather->iron (take 0: took 7 from vest slot 0), the stone template restocked from the remapped filter half while loose dirt stayed, and an empty vest upgraded empty"
exit 0
