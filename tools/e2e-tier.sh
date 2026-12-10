#!/usr/bin/env bash
# Higher-tier bank mapping for Utility Vest (SDK package, 0.1.4).
#
# The pure tier rules in src/runtime.rs compute 18/36/54/72/90 container slots and
# bank 2..5 offsets, but every earlier in-game leg used the leather vest's single
# bank. This leg proves the mapping that the artefact's `maxBanks` 1..5 declares:
#
#   * a worn netherite vest whose bank-5 filter names only dirt restocks dirt and
#     leaves loose stone (the filter template lives in the upper half at 81..90);
#   * an empty-filter netherite control moves both ids;
#   * storage slot 44 (bank 5, offset 8) is reachable and returns a parsed count,
#     while slot 45 is refused with `slot 45 out of range (0..45)` — the storage
#     half is 45 slots, not the leather vest's 9.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-tier.sh
#   ... SELFTEST=1   # invert the moved id: the run MUST end EXIT:1
#
# Every assertion reads a parsed ctl reply; the inverted leg is what makes the
# default run fail-capable. The cleanup trap always prints EXIT:.
set -Eeuo pipefail

CLONE=${CLONE:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PORT=$CLONE/ports/utilityvest
PIN_BIN=$CLONE/ports/_shared/bin/horizon-1d63e0a5
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-tier5-e2e.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/e2e-tier5.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestTier5E2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-tier5-home.XXXXXX")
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
ctl launch --game "$GAME" --world "$WORLD" --seed 20261125 --creative --offscreen --wait --resources "$RES"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 12 minecraft:stone"
ctl command "kill @e[type=item]"
ctl wait 20

say "== netherite vest: bank-5 filter names only dirt =="
cmd "utilityvest remove"
ctl command "clear @s"
ctl give utilityvest:netherite_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 5"
chat | grep -q "filter bank 5" || fail "bank-5 save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 2 ] || fail "bank-5 save consumed the source dirt template"
ctl command "clear @s minecraft:dirt"
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "could not clear the hotbar dirt"
# The template is in the upper half at 81..90; a vest worn in body slot 41 is
# anchored into a free main slot so its container can be read and written.
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "could not wear the netherite vest"
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
tier_dirt_before=$(cnt minecraft:dirt)
tier_stone_before=$(cnt minecraft:stone)
echo "  bank-5 filter: dirt only; storage empty; loose dirt $tier_dirt_before, stone $tier_stone_before"
cmd "utilityvest restock"
tier_dirt_after=$(cnt minecraft:dirt)
tier_stone_after=$(cnt minecraft:stone)
echo "  bank-5 restock: dirt $tier_dirt_before -> $tier_dirt_after, stone $tier_stone_before -> $tier_stone_after"
chat | grep -q "restocked .* item" || fail "bank-5 restock feedback: $(chat | tail -3)"
if [ "$SELFTEST" = "1" ]; then
    # Inverted: reading the wrong bank (or matching everything) would move stone.
    [ "$tier_dirt_after" -eq "$tier_dirt_before" ] || fail "SELFTEST: the bank-5 filter restock moved dirt ($tier_dirt_before -> $tier_dirt_after), expected the inverted id to stay"
    [ "$tier_stone_after" -lt "$tier_stone_before" ] || fail "SELFTEST: inverted bank-5 restock did not move stone"
else
    [ "$tier_dirt_after" -lt "$tier_dirt_before" ] || fail "bank-5 filter restock left dirt alone although bank 5 names it"
    [ "$tier_stone_after" -eq "$tier_stone_before" ] || fail "bank-5 filter restock moved loose stone, which the filter does not name"
fi

say "== control: a fresh netherite vest with no filter moves both ids =="
cmd "utilityvest remove"
ctl command "clear @s"
ctl give utilityvest:netherite_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "empty-filter control could not wear the netherite vest"
ctl give minecraft:dirt 5 >/dev/null
ctl wait 2
ctl give minecraft:stone 6 >/dev/null
ctl wait 2
ctl_dirt_before=$(cnt minecraft:dirt)
ctl_stone_before=$(cnt minecraft:stone)
cmd "utilityvest restock"
ctl_dirt_after=$(cnt minecraft:dirt)
ctl_stone_after=$(cnt minecraft:stone)
echo "  empty bank-5 filter: dirt $ctl_dirt_before -> $ctl_dirt_after, stone $ctl_stone_before -> $ctl_stone_after"
[ "$ctl_dirt_after" -lt "$ctl_dirt_before" ] || fail "empty bank-5 filter did not move dirt"
[ "$ctl_stone_after" -lt "$ctl_stone_before" ] || fail "empty bank-5 filter did not move stone"

say "== netherite storage half is 45 slots: take 44 works, take 45 is refused =="
cmd "utilityvest remove"
ctl command "clear @s"
ctl give utilityvest:netherite_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:stone 32 >/dev/null
ctl wait 2
store_slot=$(ctl inventory | jq -r '.hotbar[] | select(.item == "minecraft:stone") | .slot' | head -1)
[ -n "$store_slot" ] || fail "no stone hotbar slot for the netherite store"
cmd "utilityvest store $store_slot"
chat | grep -q "stored 32 from slot $store_slot" || fail "netherite store feedback: $(chat | tail -3)"
# Wear the vest, hold a tool and swap into storage slot 44 (bank 5, offset 8).
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest wear"
chat | grep -q "body slot 41" || fail "could not wear the netherite vest for the storage leg"
ctl give minecraft:diamond_pickaxe 1 >/dev/null
ctl wait 2
ctl select minecraft:diamond_pickaxe >/dev/null
ctl wait 2
cmd "utilityvest swap 44"
swap_line=$(chat | grep "swapped" | head -1 || true)
echo "  bank-5 swap feedback: ${swap_line:-<none>}"
echo "$swap_line" | grep -q "into empty vest slot 44" || fail "swap could not reach storage slot 44: ${swap_line:-<none>}"
# Bring the worn vest back to the hand, then read slot 44 and probe the bound.
cmd "utilityvest remove"
chat | grep -q "removed vest to slot" || fail "could not remove the vest after the bank-5 swap"
ctl select utilityvest:netherite_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest take 44"
take_line=$(chat | grep "took\|slot 44" | head -1 || true)
echo "  take 44: ${take_line:-<none>}"
echo "$take_line" | grep -q "took 1 from vest slot 44" || fail "take 44 did not return the parsed count: ${take_line:-<none>}"
cmd "utilityvest take 45"
bound_line=$(chat | grep "slot 45" | head -1 || true)
echo "  take 45: ${bound_line:-<none>}"
echo "$bound_line" | grep -q "slot 45 out of range (0..45)" || fail "take 45 did not report the storage bound: ${bound_line:-<none>}"

echo "PASS: a worn netherite vest with a bank-5 dirt-only filter restocks dirt and leaves stone; a fresh netherite vest with no filter moves both; storage slot 44 returns the parsed count while slot 45 is refused with (0..45) (SELFTEST=1 inverts the moved id)"
exit 0
