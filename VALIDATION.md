# Utility Vest 0.1.7 — validation (gap 4: tier upgrades carry their contents)

Pin: Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game 26.3, api 0.2.
Package: `utilityvest.hmod`, 61,559 bytes, SHA-256
`d7ce2e73b4c994b4feec3a5391130645f543ffd5a77bf1431bca149b65b8b146` (43 entries;
promoted from `target/horizon-mod/` to the port root, packed `src/` matches the tree).

## Ladder (all via `ports/tools/build-slot.sh`, `CARGO_INCREMENTAL=0`)

Evidence under `ports/_shared/evidence/utilityvest/` unless a leg names its own log.

| gate | evidence | result |
|---|---|---|
| surface measurement | `upgrade-surface.log` | `prepare_item_craft` supply-only (dispatch `if result.is_some() { return; }`, no grid on event, crafting-table menus refused); `item_crafted` + backend `item_container_slots/insert_slot` measured present — pre-take rewrite `blocked(prepare_item_craft)`, carry implemented post-take |
| pure-rule RED | `upgrade-unit-red.log` | `test result: FAILED. 29 passed; 2 failed`, `test_exit=101` |
| unit tests | `upgrade-unit.log` | `Compiling utilityvest v0.1.7`, `test result: ok. 31 passed; 0 failed` |
| clippy `-D warnings` | `upgrade-clippy.log` | 0 warnings, `clippy_exit=0` |
| `cargo fmt --check` | `upgrade-fmt.log` (diff history: `upgrade-fmt-red.log`) | clean, `fmt_exit=0` |
| `cargo horizon-mod build` | `upgrade-build.log` | exit 0, `Built ./target/horizon-mod/utilityvest.hmod`, promoted to port root |
| `cargo horizon-mod check` | `upgrade-check.log` | `utilityvest 0.1.7 … 61559 bytes, SHA-256 d7ce2e73…`, `check_exit=0` |
| `fits --build 11cd443…` | `upgrade-fits.log` | `11cd443  made for`, `fits_exit=0` |
| launcher native-build | `upgrade-launcher-build.log` | `native-11cd443-43f4f0a14c03 built and selected for its instance`, `utilityvest 0.1.7` |

## In-game legs (launcher-built game, exact delivered bytes above)

| leg | evidence (`repin-11cd443/`) | verdict |
|---|---|---|
| upgrade carry (new) | `e2e-upgrade-default.log` | `took 7 from vest slot 0`; post-upgrade restock `stone 5 -> 0, dirt 13 -> 13`; empty-vest control `slot 0 empty`; `PASS`, `EXIT:0` |
| upgrade inverted | `e2e-upgrade-selftest.log` | `FAIL: SELFTEST: upgrade take answered 'took 7 from vest slot 0', expected the pre-0.1.7 'slot 0 empty'`, `EXIT:1` |
| full e2e (0.1.6 regression) | `e2e-default.log` | `PASS`, `EXIT:0` |
| template-load inverted | `e2e-load-selftest.log` | `FAIL`, `EXIT:1` |
| plain-stick control | `e2e-control.log` | `PASS`, `EXIT:0` |
| bank-5 tier mapping | `e2e-tier5.log` | `PASS`, `EXIT:0` |
| bank-5 inverted | `e2e-tier5-selftest.log` | `FAIL`, `EXIT:1` |
| atomic transfers | `e2e-atomic-default.log` | `PASS`, `EXIT:0` |
| atomic inverted | `e2e-atomic-selftest.log` | `FAIL`, `EXIT:1` |

## What the upgrade leg asserts

1. 7 dirt banked in a leather vest's storage slot 0 and a stone template saved to its
   filter half survive a real leather→iron craft: `take 0` on the iron vest answers
   `took 7 from vest slot 0` (parsed reply) and the dirt count is 7;
2. the template was remapped to iron's filter base (18), not copied verbatim to slot 9
   inside iron storage: `restock` moves loose stone `5 -> 0` and leaves loose dirt
   `13 -> 13` (a verbatim copy leaves an empty filter set, which matches everything);
3. an empty leather vest upgrades empty (`slot 0 empty`) — the carry invents nothing;
4. `SELFTEST=upgrade` inverts assertion 1 and ends `EXIT:1`.
