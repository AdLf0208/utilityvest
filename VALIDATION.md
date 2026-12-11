# Utility Vest 0.1.10 — validation (gap 5 first screen: filter screen)

Pin: Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game 26.3, api 0.2.
Package: `utilityvest.hmod`, 73,479 bytes, SHA-256
`829c465422132ddecf188648f5a93357fb31dd488fadc8e89291fe0219dacaef`.

| gate | evidence | result |
|---|---|---|
| screen gauge | `screens-11cd443/gauge.log`, `surface-gauge.txt`, `probe.log`, `probe2.log` | filter screen expressible via `open_menu`+`menu_clicked`; radial `blocked(radial-screen)` (no mod-owned client screen opener; `radial` = 4 gamepad-doc hits) |
| pure-rule RED | `screens-11cd443/unit-red.log` | `FAILED. 41 passed; 6 failed`, exit 101 |
| unit tests / clippy / fmt | `screens-11cd443/unit.log`, `clippy.log`, `fmt.log` | 47 passed; 0 warnings; clean |
| check / fits | `screens-11cd443/check.log`, `fits.log` | 0.1.10, 73,479 B, `829c4654…`, exit 0; `11cd443 made for`, exit 0 |
| launcher native-build | `screens-11cd443/launcher-build.log` | exit 0 |
| filter screen (new) | `screens-11cd443/e2e-screen-default.log` | R key opens `Filters`; clicks set dirt x1 template, cursor dirt x5 untouched; restock dirt `5 -> 0`, stone `6 -> 6`; empty-filter counterfactual both moved; `PASS EXIT:0` |
| screen inverted | `screens-11cd443/e2e-screen-selftest.log` | `FAIL: SELFTEST: the screen-set filter restock moved dirt (5 -> 0)…`, `EXIT:1` |
| prior legs on 0.1.10 | `repin-11cd443/e2e-restockkey-default.log`, `e2e-keys-*.log`, `e2e-atomic-*.log`, `e2e-upgrade-default.log`, `e2e-upgrade-selftest.log` | defaults `PASS EXIT:0`; inverted `FAIL EXIT:1` (upgrade-selftest regenerated; previously truncated with no EXIT tail) |

No screenshot is claimed for the screen leg (offscreen renderer, parsed
`ctl screen` readback is the evidence).

---

# Utility Vest 0.1.9 — validation (gap 2 remainder: restock key + save/load bank chords)

Pin: Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game 26.3, api 0.2.
Package: `utilityvest.hmod`, 67,259 bytes, SHA-256
`6d475aff239217fc9db736ddba0637da1c02b5d01dcab3c3635403a451404998` (43 entries;
packed `src/` byte-identical to the tree).

| gate | evidence | result |
|---|---|---|
| pure-rule RED ×3 | `keybinds2-11cd443/unit-red.log`, `unit-red2.log`, `unit-red3.log` | `E0425 RESTOCK_KEY_ID/...` exit 101 etc. |
| in-game RED (anchor in hotbar) | `keybinds2-11cd443/e2e-restockkey-red2.log` | restock + Alt+1 save worked; Ctrl+1 load put the loaded stack in body 41 (`FAIL … EXIT:1`) — fixed by `runtime::anchor_slot` (main inventory first) |
| unit tests / clippy / fmt | `keybinds2-11cd443/unit.log`, `clippy.log`, `fmt.log` (re-run fresh this session) | 40 passed; 0 warnings; clean |
| check / fits | `keybinds2-11cd443/check.log`, `fits.log` (re-run fresh) | 0.1.9, 67,259 B, `6d475aff…`, exit 0; `11cd443 made for`, exit 0 |
| launcher native-build | `keybinds2-11cd443/launcher-build.log` | `native-11cd443-9955ed9b63c1 built and selected`, utilityvest 0.1.9 |
| restock key (new) | `repin-11cd443/e2e-restockkey-default.log` | dirt `5 -> 0`, stone `6 -> 6`, chat `restocked 5 …`, no harness restock command; Alt+1 then Ctrl+1 chords proven in the same leg; `PASS EXIT:0` |
| restock-key inverted | `repin-11cd443/e2e-restockkey-selftest.log` | `FAIL: SELFTEST: the restock key tap moved dirt (5 -> 0)…`, `EXIT:1` |
| swap key (0.1.8) still green | `repin-11cd443/e2e-keys-default.log`, `e2e-keys-selftest.log` | `PASS EXIT:0` / `FAIL EXIT:1` |
| atomic (0.1.6) legs | `repin-11cd443/e2e-atomic-default.log`, `e2e-atomic-selftest.log` | `PASS EXIT:0` / `FAIL EXIT:1` |
| upgrade (0.1.7) legs | `repin-11cd443/e2e-upgrade-default.log`, `e2e-upgrade-selftest.log` | `PASS EXIT:0` / `FAIL EXIT:1` (inverted leg re-run to completion this session; previous run was truncated by a provider death) |
| wheel measurement | `keybinds2-11cd443/wheel-measurement.log` | `hook:mouse_scrolling` is gameplay hotbar scroll; wheel `blocked(radial-screen)`, gui/radial `blocked(radial/filter-screens)` |

---

# Utility Vest 0.1.8 — validation (gaps 2+5: keybind swap reachable from a client key)

Pin: Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game 26.3, api 0.2.
Package: `utilityvest.hmod`, 63,655 bytes, SHA-256
`6ee4f02a3f3ddaf689ee0513741b7c5f7f2ee5b4782859b5e2b2e733fb7fd51d` (43 entries;
promoted from `target/horizon-mod/` to the port root, packed `src/` matches the tree).

**Measurement (gaps 2+5, `keybind-11cd443/measurement-*.log`).** Present at `11cd443`:
`input_key`/`key_mapping_pre` client hooks, `Registrar::register_key_mapping`,
`PayloadsClientHost::send_payload_to_server`, and `NetworkClientHost::send_chat`
(API 404, `crates/horizon-mod-vocab/src/host/network.rs`). The implemented route is
`register_key_mapping` (default `key.keyboard.v`, id `swap`) + `input_key` press matched
against the saved binding via `ClientHost::mod_key` + `send_chat("/utilityvest swap 0")`
— the proven server swap, acting-player-scoped and fail-closed. The textbook
`client_tick_post` + `consume_click` route was measured dead for this both-side mod in
game (debug runs `keybind-11cd443/e2e-keys-debug*.log`: `input_key` fired with
`host.on("utilityvest")==true`, no click was ever consumed), so it is not used.

| gate | evidence | result |
|---|---|---|
| pure-rule RED ×2 | `keybind-11cd443/unit-red.log`, `unit-red2.log` | `E0425 SWAP_KEY_ID/swap_key_command`, then `E0425 swap_key_presses`, exit 101 |
| unit tests | `keybind-11cd443/unit2.log` | `test result: ok. 33 passed; 0 failed` |
| clippy / fmt | `keybind-11cd443/clippy2.log`, `fmt.log` | 0 warnings; clean |
| check / fits | `keybind-11cd443/check.log`, `fits.log` | 0.1.8, 63,655 B, `6ee4f02a…`, `check_exit=0`; `11cd443 made for`, `fits_exit=0` |
| key swap (new) | `repin-11cd443/e2e-keys-default.log` | `swapped minecraft:diamond_pickaxe x1 into vest slot 0, took minecraft:stone x7 to hand`; hand `minecraft:stone`; `take 0` → `took 1 from vest slot 0`; unbound-key control unchanged; `PASS`, `EXIT:0` |
| key inverted | `repin-11cd443/e2e-keys-selftest.log` | `FAIL: SELFTEST: the key tap changed the hand … to minecraft:stone`, `EXIT:1` |
| prior legs on 0.1.8 | `repin-11cd443/e2e-default.log` (via `e2e-default.log`), `e2e-control.log`, `e2e-atomic-default.log`, `e2e-atomic-selftest.log`, `e2e-upgrade-default.log`, `e2e-upgrade-selftest.log` | default/control/atomic/upgrade `PASS EXIT:0`; the two inverted legs `FAIL EXIT:1` |

---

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
