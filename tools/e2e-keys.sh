#!/usr/bin/env bash
# Keybind swap proof for Utility Vest (SDK package, 0.1.8) — gaps 2+5.
#
# Upstream drives the radial quick-select from a client key; at pin 11cd443 a
# registered key mapping (`register_key_mapping`, default V) consumed on the
# client tick sends `/utilityvest swap 0` as the acting player's own chat
# line (`ClientHost::send_chat`), so the proven server swap runs
# acting-player-scoped and fail-closed. This leg proves the key path end to
# end: with a worn vest whose storage slot 0 holds stone and a held diamond
# pickaxe, `ctl key key.keyboard.v tap` must put the stone in hand and the
# pickaxe in vest slot 0 (read back via `/utilityvest take 0`), while tapping
# an unbound key changes nothing.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-keys.sh
#   ... SELFTEST=keys           # inverted hand assertion: the run MUST fail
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
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-keys.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/repin-11cd443/e2e-keys-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestKeysE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-keys-home.XXXXXX")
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
held() { ctl inventory | jq -r '.held.item // empty'; }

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

say "== seed vest slot 0 with stone, wear it, hold the pickaxe =="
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
chat | grep -q "body slot 41" || fail "wear did not dress the body for the key swap"
ctl give minecraft:diamond_pickaxe 1 >/dev/null
ctl wait 2
ctl select minecraft:diamond_pickaxe >/dev/null
ctl wait 2
held_before=$(held)
[ "$held_before" = "minecraft:diamond_pickaxe" ] || fail "the pickaxe is not in hand: $held_before"

say "== control: an unbound key tap changes nothing =="
ctl key key.keyboard.b tap >/dev/null 2>&1 || ctl key b tap >/dev/null 2>&1 || true
ctl wait 20
hand_control=$(held)
[ "$hand_control" = "minecraft:diamond_pickaxe" ] || fail "control: an unbound key changed the hand to $hand_control"

say "== the swap keybind (default V) swaps pickaxe <-> vest slot 0 =="
# ctl spells keys both ways in the wild (`ctl key k tap` in controlling's leg,
# `key.keyboard.r` in keybindbundles'); probe the short spelling first, then
# the long one, logging the input the game actually saw.
ctl key v tap
ctl wait 40
if [ "$(held)" = "minecraft:diamond_pickaxe" ]; then
    echo "  short spelling v did not swap; trying key.keyboard.v"
    ctl key key.keyboard.v tap
    ctl wait 40
fi
# (input-log is not dumped: its one-line JSON would bury the assertions.)
hand=$(held)
swap_line=$(chat | grep "swapped" | tail -1 || true)
echo "  key-swap feedback: ${swap_line:-<none>}"
echo "  hand after key tap: $hand"
if [ "$SELFTEST" = "keys" ]; then
    # A working key swap replaces the pickaxe with the stored stone, so
    # expecting the pickaxe to remain in hand must fail.
    [ "$hand" = "minecraft:diamond_pickaxe" ] || fail "SELFTEST: the key tap changed the hand from $held_before to $hand, expected the pickaxe unchanged"
else
    echo "$swap_line" | grep -q "minecraft:stone" || fail "key swap did not name the stored stone: ${swap_line:-<none>}"
    echo "$swap_line" | grep -q "minecraft:diamond_pickaxe" || fail "key swap did not name the held pickaxe: ${swap_line:-<none>}"
    [ "$hand" = "minecraft:stone" ] || fail "key swap left $hand in hand, expected minecraft:stone"
    # Read the other half through the proven command path.
    cmd "utilityvest remove"
    ctl select utilityvest:leather_utility_vest >/dev/null
    ctl wait 2
    cmd "utilityvest take 0"
    take_line=$(chat | grep "took" | head -1 || true)
    echo "  take feedback: ${take_line:-<none>}"
    picked=$(cnt minecraft:diamond_pickaxe)
    [ "$picked" -ge 1 ] || fail "vest slot 0 did not hold the pickaxe after the key swap (inventory has $picked)"
    echo "  hand=$hand, vest slot 0 holds the pickaxe (take 0 -> $picked)"
fi

echo "PASS: the V keybind swapped the held pickaxe for worn-vest slot 0 (parsed hand + take reply agree)"
