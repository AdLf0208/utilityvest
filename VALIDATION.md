# Utility Vest 0.1.6 — validation (PR #1880 items 5 and 7)

Pin: Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game 26.3, api 0.2.
Package: `utilityvest.hmod`, 56,587 bytes, SHA-256
`a96813ef8c2ec12f6d7316e2f1c69738c101a7d07a1df0fd756565a616932e5b` (43 entries;
packed `src/` byte-identical to this tree at the tag).

## Ladder (all via `ports/tools/build-slot.sh`, `CARGO_INCREMENTAL=0`)

| gate | evidence (`ports/_shared/evidence/utilityvest/repin-11cd443/`) | result |
|---|---|---|
| pure-rule RED (new tests, no code) | `atomic-unit-red.log` | `E0425 receive_capacity/can_receive`, exit 101 |
| unit tests | `sdk-test.log` | `test result: ok. 28 passed; 0 failed`, `test_exit=0` |
| clippy `-D warnings` | `sdk-clippy.log` | 0 warnings, `clippy_exit=0` |
| `cargo fmt --check` | `sdk-fmt.log` | clean |
| `cargo horizon-mod build` | `sdk-build.log` | exit 0, `target/horizon-mod/utilityvest.hmod` promoted to port root |
| `cargo horizon-mod check` | `check.log` | `utilityvest 0.1.6 … 56587 bytes, SHA-256 a96813ef…`, `check_exit=0` |
| `fits --build 11cd443…` (seeded SDK index) | `fits.log` | `11cd443  made for`, `fits_exit=0` |
| launcher native-build (Rule 7) | `launcher-build.log` + `native-mods.json` | `native-11cd443-ec277d8c243a built and selected for its instance.`; same-run record names utilityvest 0.1.6, both pins, rust 1.99.1, target client; receipt append ties the tag to the staged sha above |

## In-game legs (launcher-built game, exact delivered bytes above)

| leg | evidence | verdict |
|---|---|---|
| atomic transfers (6 reviewer assertions) | `e2e-atomic-default.log` | `PASS`, `EXIT:0` |
| atomic inverted | `e2e-atomic-selftest.log` | `FAIL: SELFTEST: save left 12 diamonds in the hotbar…`, `EXIT:1` |
| full e2e (recipes, wear/remove, store/take, save/load, swap, restock) | `e2e-default.log` | `PASS`, `EXIT:0` |
| template-load inverted | `e2e-load-selftest.log` | `FAIL: SELFTEST: the template load restored 7 dirt…`, `EXIT:1` |
| bank-5 tier mapping | `e2e-tier5.log` | `PASS`, `EXIT:0` |
| bank-5 inverted | `e2e-tier5-selftest.log` | `FAIL: SELFTEST: the bank-5 filter restock moved dirt…`, `EXIT:1` |
| plain-stick control | `e2e-control.log` | `PASS`, `EXIT:0` |

## What the atomic leg asserts

1. save conservation — hotbar diamonds 12 → 12 (match-only template write, upstream
   design); take on the template slot answers `slot 0 empty`, ground stays 0;
2. no mint — load gains exactly the 12 removed from storage; templates survive
   withdraw operations (restock still names only diamonds; second load restores 12);
3. atomic partial failure — take of 7 with only 4 dirt headroom anywhere is refused
   whole: inventory (dirt 60, stone 2176), vest and ground all unchanged;
4. full-inventory take — same refusal, then `took 7` whole (60 → 67) once room exists;
5. acting-player differential — operating vest A never moves vest B's contents and
   vice versa (two-vest differential; a LAN guest client never joined the host
   server in this harness, recorded in `notes.md`);
6. fail-capability — `SELFTEST=atomic` inverts assertion 1 and ends `EXIT:1`.
