#!/usr/bin/env bash
# Restock/save/load keybind proof for Utility Vest (SDK package, 0.1.9) — gap 2 remainder.
#
# Upstream (`UVKeybindManager`): RESTOCK is a single key (default X) consumed
# on the client; SAVE (default LEFT_ALT) and LOAD (default LEFT_CONTROL) are
# modifier keys held while a bank digit 1..5 is pressed. At pin 11cd443 the
# proven route is a registered key mapping plus `input_key`: a press of the
# bound key (read back with `mod_key`) sends the matching `/utilityvest ...`
# line as the acting player's own chat (`send_chat`), so the proven server
# actions run acting-player-scoped. This leg proves, in one game:
#
#   1. restock: a worn vest filtering only dirt, loose dirt 5 + stone 6;
#      tapping X (no harness-sent restock command anywhere in this leg) moves
#      dirt 5 -> 0, leaves stone 6 -> 6, and answers `restocked 5 ...`.
#      An unbound-key tap controls for "any key press does something".
#   2. save chord: holding Alt and tapping 1 re-saves bank 1 from the current
#      hotbar (now stone only) — proven by the next restock moving stone and
#      leaving freshly given dirt alone.
#   3. load chord: holding Control and tapping 1 loads bank 1 — the templated
#      stone 6 returns to the inventory and the loose dirt stays 4.
#
#   GAME=<launcher-built game> CTL=<control> RES=<resources> tools/e2e-restock.sh
#   ... SELFTEST=restock-key    # inverted dirt assertion: the run MUST fail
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
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/utilityvest-restockkey.sock}
LOG=${LOG:-$CLONE/ports/_shared/evidence/utilityvest/repin-11cd443/e2e-restockkey-default.log}
SELFTEST=${SELFTEST:-0}
WORLD=${WORLD:-UtilityVestRestockE2E}

[ -n "$GAME" ] || { echo "GAME must name a launcher-built horizon-client carrying utilityvest.hmod" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$SOCK")"
exec > >(tee -a "$LOG") 2>&1

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/utilityvest-restock-home.XXXXXX")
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
chat_count() { chat | grep -c "$1" || true; }
dump_inv() { echo "  inventory[$1]: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item != null) | {slot, item, count}], equipment: (.equipment // {})}' 2>/dev/null)"; }

# Tap a key by its short ctl spelling, falling back to the long vanilla name
# only when the short tap changed nothing (the caller checks the effect).
tap_key() {
    ctl key "$1" tap >/dev/null 2>&1 || true
    ctl wait 40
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
ctl launch --game "$GAME" --world "$WORLD" --seed 20261210 --creative --offscreen --wait --resources "$RES"
ctl wait-ready 120
ctl command "time set noon"
ctl command "execute in minecraft:the_end run tp @s 0 100 0"
ctl wait 30
ctl command "fill -8 79 -8 8 79 16 minecraft:stone"
ctl command "kill @e[type=item]"
ctl wait 20

say "== seed a dirt-only filter on a worn vest; loose dirt 5 + stone 6 =="
ctl give utilityvest:leather_utility_vest 1 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
ctl give minecraft:dirt 2 >/dev/null
ctl wait 2
ctl select utilityvest:leather_utility_vest >/dev/null
ctl wait 2
cmd "utilityvest save 1"
chat | grep -q "filter bank 1" || fail "filter save feedback: $(chat | tail -3)"
[ "$(cnt minecraft:dirt)" -eq 2 ] || fail "save consumed the dirt while writing the filter template"
ctl command "clear @s minecraft:dirt"
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 0 ] || fail "could not clear the template-source dirt"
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
[ "$dirt_before" -eq 5 ] || fail "setup: loose dirt is $dirt_before, expected 5"
[ "$stone_before" -eq 6 ] || fail "setup: loose stone is $stone_before, expected 6"
restocked_before=$(chat_count "restocked")
echo "  restocked chat lines before any key tap: $restocked_before"
echo "  harness commands sent so far: save 1 + wear (setup only); no restock command has been sent"
[ "$restocked_before" -eq 0 ] || fail "setup: a restock already answered before the key tap"

say "== control: an unbound key tap changes nothing =="
tap_key b
[ "$(cnt minecraft:dirt)" -eq 5 ] || fail "control: an unbound key tap moved dirt to $(cnt minecraft:dirt)"
[ "$(cnt minecraft:stone)" -eq 6 ] || fail "control: an unbound key tap moved stone to $(cnt minecraft:stone)"
echo "  control: dirt 5, stone 6 after the unbound tap"

say "== the restock keybind (default X) restocks with no harness command =="
tap_key x
if [ "$(cnt minecraft:dirt)" != "0" ]; then
    echo "  short spelling x did not restock; trying key.keyboard.x"
    tap_key key.keyboard.x
fi
dirt_after=$(cnt minecraft:dirt)
stone_after=$(cnt minecraft:stone)
restock_line=$(chat | grep "restocked" | head -1 || true)
echo "  restock-key: dirt $dirt_before -> $dirt_after, stone $stone_before -> $stone_after"
echo "  restock feedback: ${restock_line:-<none>}"
if [ "$SELFTEST" = "restock-key" ]; then
    # A working restock key moves the dirt, so expecting it to stay must fail.
    [ "$dirt_after" -eq 5 ] || fail "SELFTEST: the restock key tap moved dirt ($dirt_before -> $dirt_after), expected it unchanged"
else
    echo "$restock_line" | grep -q "restocked 5" || fail "restock key did not answer 'restocked 5': ${restock_line:-<none>}"
    [ "$dirt_after" -eq 0 ] || fail "restock key left dirt at $dirt_after, expected 0"
    [ "$stone_after" -eq 6 ] || fail "restock key moved loose stone to $stone_after, expected it to stay 6"
    echo "  restock key proven: dirt 5 -> 0, stone 6 -> 6, parsed chat agrees, no harness restock command sent"
fi

say "== save chord: hold Alt, tap 1 — bank 1 templates become the current hotbar (stone) =="
saved_before=$(chat_count "saved")
echo "  saved chat lines before the chord: $saved_before"
ctl key alt down >/dev/null 2>&1 || ctl key key.keyboard.left.alt down >/dev/null 2>&1 || true
ctl wait 5
tap_key 1
ctl key alt up >/dev/null 2>&1 || ctl key key.keyboard.left.alt up >/dev/null 2>&1 || true
ctl wait 20
saved_after=$(chat_count "saved")
saved_line=$(chat | grep "saved" | head -1 || true)
echo "  saved chat lines after Alt+1: $saved_after; newest: ${saved_line:-<none>}"
[ "$saved_after" -gt "$saved_before" ] || fail "save chord (Alt+1) produced no new saved reply (before $saved_before, after $saved_after)"
echo "$saved_line" | grep -q "filter bank 1" || fail "save chord reply does not name filter bank 1: ${saved_line:-<none>}"
dump_inv "after Alt+1 save chord"

say "== discriminator: restock by key now moves stone and leaves new dirt alone =="
ctl give minecraft:dirt 4 >/dev/null
ctl wait 2
[ "$(cnt minecraft:dirt)" -eq 4 ] || fail "setup: dirt is $(cnt minecraft:dirt) after giving 4, expected 4"
tap_key x
if [ "$(cnt minecraft:stone)" != "0" ]; then
    echo "  short spelling x did not restock the stone; trying key.keyboard.x"
    tap_key key.keyboard.x
fi
dirt_now=$(cnt minecraft:dirt)
stone_now=$(cnt minecraft:stone)
echo "  after save chord + restock key: dirt $dirt_now (must stay 4), stone $stone_now (must move 6 -> 0)"
[ "$dirt_now" -eq 4 ] || fail "the Alt+1 save did not replace the dirt template (dirt moved to $dirt_now)"
[ "$stone_now" -eq 0 ] || fail "the Alt+1 save did not template the stone (stone stayed $stone_now)"

say "== load chord: hold Control, tap 1 — bank 1 (stone 6) loads back to the hotbar =="
loaded_before=$(chat_count "loaded bank 1")
echo "  loaded-bank-1 chat lines before the chord: $loaded_before (no load command sent by the harness)"
ctl key ctrl down >/dev/null 2>&1 || ctl key key.keyboard.left.control down >/dev/null 2>&1 || true
ctl wait 5
tap_key 1
ctl key ctrl up >/dev/null 2>&1 || ctl key key.keyboard.left.control up >/dev/null 2>&1 || true
ctl wait 20
loaded_after=$(chat_count "loaded bank 1")
loaded_line=$(chat | grep "loaded bank 1" | head -1 || true)
dirt_now=$(cnt minecraft:dirt)
stone_now=$(cnt minecraft:stone)
dump_inv "after Ctrl+1 load chord"
echo "  loaded-bank-1 chat lines after Ctrl+1: $loaded_after; newest: ${loaded_line:-<none>}"
echo "  after load chord: dirt $dirt_now (must stay 4), stone $stone_now (must return 0 -> 6)"
[ "$loaded_after" -gt "$loaded_before" ] || fail "load chord (Ctrl+1) produced no new loaded reply (before $loaded_before, after $loaded_after)"
[ "$stone_now" -eq 6 ] || fail "load chord did not restore the templated stone (stone $stone_now)"
[ "$dirt_now" -eq 4 ] || fail "load chord lost or duplicated the loose dirt (dirt $dirt_now)"

echo "PASS: the X restock key moved dirt 5 -> 0 and left stone 6 with no harness command, Alt+1 re-saved bank 1 as stone-only (next restock moved stone, left dirt 4), and Ctrl+1 loaded bank 1 back (stone 6, dirt 4); SELFTEST=restock-key inverts the dirt assertion"
