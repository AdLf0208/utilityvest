# Utility Vest — port notes

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

## Class, tier, approach

- **Class `content`, tier `machines`** (ledger row; `horizon/docs/modpacks.md`): the product is a
  wearable item with a container capability and hotbar behaviour, so the shape is content
  (items/recipes/tags) plus native logic (item container + commands). No library/add-on parent:
  it is a core mechanics mod (Curios is a required *library* dependency, handled below).
- First publication **0.1.0** (PR #1880); this version **0.1.3** is an **Update** of that entry
  (`name = "Utility Vest"`, the id stays the machine key `utilityvest`). LGPL-3.0 rank 1, ours on
  `main`, so the title is `Update utilityvest 0.1.3` with the complete corresponding source.
  0.1.2 was verified but never reached upstream (`404`), so no registry/PR API call was made in
  this slice; the orchestrator owns publishing.
- Approach: carry the item content from the jar; re-implement the container and hotbar rules in
  a pure, unit-tested `src/runtime.rs`; bind them to the game in `src/support.rs`; prove every
  family in game through `horizon-ctl`, with a control and a `SELFTEST` that ends `EXIT:1`.

## Licence

LGPL-3.0-only, read from the jar's `META-INF/neoforge.mods.toml` (`license = "LGPL3.0"`) and the
upstream repo. Rank 1 copyleft: publishable under the same licence with the complete
corresponding source, which ships inside the package (`src/`, `tools/gen_content.py`, `LICENSE`,
`LICENSE-NOTICE.md`). Gate checks before dispatch: `dispatch-gate.py` exit 0 (not on `main`; a
first publication), `precheck-mod.py` exit 0 (LGPL rank 1), `licence-gate.py` exit 0.

## Jar inventory (measured: 132 entries, 223,694 bytes)

| Family | In the jar | Port treatment (0.1.0) |
|---|---|---|
| 5 vest items + models + textures | yes | carried (LGPL assets) |
| 5 shaped/upgrade recipes + 5 advancements | yes | carried as plain shaped recipes (deviation) |
| `en_us`/`ja_jp`/`pt_br` lang | yes | carried |
| `utilityvest:utility_vest` tag | yes | carried |
| `curios:body` tag / Curios slot | yes | not carried; vanilla body slot via `set_inventory_slot` |
| Container (two handlers, filters + storage, maxBanks*9 slots each) | yes | one registered item container per tier, split into disjoint storage (lower) and filter-template (upper) halves (0.1.3) |
| `saveHotbar`/`loadHotbar`/`swap`/`collectItems` | yes | `save`/`load`/`restock` + `store`/`take` commands; swap deferred |
| `use` -> inventory/filter menus | yes | not in 0.1.0 (menu GUI needs a rendered screen) |
| Keybinds (open gui, load, save, restock, radial) | yes | `/utilityvest` commands (client→server gap, recorded) |
| Radial menu / filter menu / 4 payloads | yes | not ported (client UI, no client→server action helper) |
| Client config (radial cosmetics) | yes | not ported (no server behaviour) |
| `vest_id`/`last_open_row` components | yes | not ported (an upgrade loses its id — deviation) |

## Gate (Step 0, before any code)

The brief's gate: *a player-equipment or inventory-capability surface; stop `blocked(<symbol>)`
if the pin cannot read it.* **The gate passed** on `0a875da` — evidence:

- `surface.json`/`api-source`: `handle:PlayerRef::inventory_slots`, `handle:PlayerRef::
  set_inventory_slot` (numbers 0..35 main, 36..42 equipment; "a worn slot takes any item") —
  the **vanilla body equipment slot 41** is readable and writable for a player.
- `handle:ItemPlace::Nested`, `handle:ItemPlace::stack|insert|extract|exchange`, `ITEM_ITEMS`
  (`item_place.rs:333`) and `Registrar::item_container` + `ItemContainerProvider` — the vest's
  **item container capability** is registerable and reachable where the stack lives.
- `trait:PlaceProvider` + `ItemsRegistrar::place_provider` ("as an accessory mod exposes its
  slots") corroborate that a mod-defined body place exists if the equipment slot did not.
- `curios` has **0** hits in `surface.json`; `library-review.md:32` records Curios as
  `needs-port — no slots API in tree`. So Curios itself is absent — the port uses the vanilla
  equipment slot and the item-container surface, not a Curios emulation.

Verbatim measurements are in `FINDINGS.md` and the gate logs under
`ports/_shared/evidence/utilityvest/` (grep commands and counts).

### 0.1.3 surface measurement — two halves, not two registrations

- `parts/default_capabilities.rs` keeps `default_item_containers` as a per-item **list** of
  providers, but `parts/installation_tokens/default_capabilities.rs:24-33`
  (`item_container_slots`) returns the **first** provider whose `slots` is `Some`. The game
  therefore reads one slot count per item, so two `item_container` registrations cannot give
  the vest two native handlers.
- The faithful shape at this pin is one registration of `2 * banks * 9` slots: storage in
  `0..banks*9` (the addresses the proven `take`/`store`/`swap` legs already use) and filter
  templates in `banks*9..2*banks*9`. The pure rules `container_slot_count`, `storage_slot`,
  `filter_slot`, `filter_ids_of` and `storage_half_of` define the split; the glue never lets
  `take`/`store`/`swap`/`load` address the filter half.
- No new hook and no new capability: only the already-stamped `Registrar::item_container`.

## TDD red, then green

`src/runtime.rs` was written first with stubs; `cargo test --offline` reported
**`test result: FAILED. 1 passed; 8 failed`** with real assertion failures (e.g.
`left: None right: Some(9)` for `slots_for`), captured in `/tmp/opencode/utilityvest-red.log` and
the evidence dir. After implementation: **`test result: ok. 10 passed; 0 failed`** (the nine
rules plus the engine's `install_parts` acceptance), `cargo clippy --all-targets -- -D warnings`
clean, `cargo fmt --check` clean (`sdk-test.log`, `sdk-clippy.log`, `sdk-fmt.log`).

### 0.1.3 red, then green (two handlers)

`evidence/utilityvest/filters-unit-red.log` — five new rules were added with stubs and run
**before** any glue change: `test result: FAILED. 12 passed; 4 failed`. Verbatim failures:

- `each_tier_registers_two_handlers_worth_of_slots` → `left: None right: Some(18)`
- `filter_and_storage_handlers_are_disjoint_with_storage_first` → `left: None right: Some(0)`
- `filter_ids_are_read_from_the_filter_handler_only` → `index out of bounds: the len is 0`
- `save_writes_templates_to_the_filter_half_and_consumes_no_hotbar_slot` →
  `left: (0, Some(SlotStack { item: "minecraft:dirt", count: 4 }))`,
  `right: (9, Some(...))`

After implementing the two-handler mapping and rewiring `save`/`restock`:
`evidence/utilityvest/sdk-test.log` → `test result: ok. 16 passed; 0 failed` (regenerated
*after* the final build, `Compiling utilityvest v0.1.3`). `sdk-clippy.log` clean,
`sdk-fmt.log` clean. The in-game red from the 0.1.1 game is preserved in
`evidence/utilityvest/e2e-duplication-red.log` (`FAIL: save left 12 diamonds in the hotbar
while banking a copy`) — exactly the hotbar behaviour 0.1.3 restores, now safe because the
copy is a match-only filter template and `take` cannot reach it. The new filter leg's
counterfactual is `e2e-filters-selftest.log` (`FAIL: SELFTEST: the filter restock moved dirt
(5 -> 0), expected the inverted id to stay`, `EXIT:1`).

## Coverage (parity rule)

| Family | Status | In-game assertion |
|---|---|---|
| 5 vest items, models, textures | tested | `ctl give` each id, read back with `ctl inventory`; unknown id refused |
| 5 shaped recipes | tested | craft in game, assert output id + count, ingredients consumed |
| body equipment slot (wear/remove) | tested | `/utilityvest wear` -> slot 41 holds vest; `remove` clears it |
| two item-container halves (9/18/... slots each) | tested | `store`/`take` move a parsed count into/out of the **storage** half; the filter half is written only by `save` and is never withdrawable. 0.1.4 adds the **netherite bank 5** proof: storage 36..45, filter 81..90, `take 44` returns `took 1 from vest slot 44` while `take 45` reports `slot 45 out of range (0..45)` (`tools/e2e-tier.sh`) |
| higher-tier bank mapping (banks 2..5) | tested (bank 5 in game; 2..4 unit-only) | a worn netherite vest with a dirt-only bank-5 filter restocks dirt `5 -> 0` and leaves stone `6 -> 6`; a fresh netherite vest with no filter moves both; `SELFTEST=1` inverts the moved id and ends `EXIT:1` |
| save filter templates / load storage | tested | `save 1` writes match-only templates into the filter half and leaves the 7 hotbar dirt; `store` fills storage; `load 1` restores 7 dirt |
| save/take item conservation (#1880) | tested | 12 hotbar diamonds → `/utilityvest save 1` → diamonds stay **12** (template write) → `/utilityvest take 0` → `slot 0 empty`, total still 12; plain-stick control refuses both; `SELFTEST=duplication` inverts the hotbar assertion (expects the old `0`) and ends `EXIT:1` |
| restock (separate filter set) | tested | a **worn** vest whose filter half holds only dirt and whose storage is empty: `restock` moves dirt `5 -> 0` and leaves loose stone `6 -> 6`; held-vest save-stone leg leaves dirt `5 -> 5`; `CONTROL=filters` (empty set) moves both; `SELFTEST=filters` inverts the moved id and ends `EXIT:1` |
| Curios slot / keybinds / radial / filter GUI | partial (0.1.9) | swap (V), restock (X) and save/load bank chords (Alt/Ctrl + 1-5) tested in game (`tools/e2e-keys.sh`, `tools/e2e-restock.sh`); gui/radial/wheel keys `blocked(radial/filter-screens)`; radial/filter screens not ported; no Curios |
| `swap` quick-select | tested | `ctl chat "/utilityvest swap 0"` with a worn vest (body 41) and a held diamond pickaxe: the pickaxe lands in container slot 0 and the old stone lands in the hand; both read with `ctl inventory` |
| `vest_id` component | not ported | upstream copies a `vest_id` onto the upgraded stack; this port never had the component (deviation) |
| tier upgrade contents (gap 4) | tested (0.1.7) | bank 7 dirt + a stone template in a leather vest, craft iron in a real table: `take 0` → `took 7 from vest slot 0`, and `restock` moves stone `5 -> 0` while leaving dirt `13 -> 13` (template remapped to iron's filter base); empty-vest control `slot 0 empty`; `SELFTEST=upgrade` inverts to `EXIT:1` (`tools/e2e-upgrade.sh`) |

## Verification (0.1.1 — swap slice)

| gate | evidence | result |
|---|---|---|
| red (0.1.0 game, new e2e) | `evidence/utilityvest/e2e-swap-red.log` | `Incorrect argument for command` / `...ilityvest swap 0<--[HERE]` → `FAIL: swap did not name the stored stone: <none>`, `EXIT:1` |
| unit tests (TDD) | `evidence/utilityvest/sdk-test.log` | `test result: ok. 10 passed; 0 failed` (the `swap_index` rule's red is in `red-first.log`) |
| clippy `-D warnings` | `evidence/utilityvest/sdk-clippy.log` | 0 warnings |
| `cargo fmt --check` | run in the same gated step | clean |
| `cargo horizon-mod build` | `evidence/utilityvest/build.log` | exit 0, `Compiling utilityvest (1 of 1)`, `utilityvest.hmod` at the port root |
| `cargo horizon-mod check` | `evidence/utilityvest/check.log` | `46072 bytes, SHA-256 fd8906aa…`, 43 files, `EXIT:0` |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `evidence/utilityvest/fits.log` | `0a875da  made for` (×2), `EXIT:0` |
| second fits line | `evidence/utilityvest/fits-other.log` | `0a875da  made for` (×2), `EXIT:0` |
| `launcher-game.sh run` default | `evidence/utilityvest/e2e-default.log` | `hand=minecraft:stone, vest slot 0=1 pickaxe`, `PASS …`, `EXIT:0` |
| `CONTROL=1` (plain stick) | `evidence/utilityvest/e2e-control.log` | `hold a vest`, `the minecraft:diamond_pickaxe hand unchanged`, `PASS`, `EXIT:0` |
| `SELFTEST=1` (inverted swap hand) | `evidence/utilityvest/e2e-selftest.log` | `FAIL: SELFTEST: swap changed the hand from minecraft:diamond_pickaxe to minecraft:stone`, `EXIT:1` |
| `check-e2e-logs.py utilityvest --strict` | — | `logs=4 ok=4 missing-exit=0 bad-exit=0` |
| `verify-sdk-package.py utilityvest` | — | **1/1** |
| `check-skills.py --notes ports/utilityvest --strict` | — | PASS |

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **46,072 bytes**, SHA-256
`fd8906aaaa421a8799fdd48214f683ce876dea5769f75656e0d9ee5cf31340ea`, 43 entries (no packed
`Cargo.lock`; `src/*.rs` byte-identical to the tree). Two game-found defects were fixed before
this package: (1) the first 0.1.1 build (`42d6b4d4…`) refused `swap` with `hold a vest`, exposing
the `ItemPlace::PlayerSlot` numbering trap; (2) the second (`4372defd…`) moved the held tool into
the container correctly but restored the worn vest from its **pre-swap** stack clone, losing the
container write (`took 7 from vest slot 0` instead of the pickaxe). Both are recorded in
`FINDINGS.md`; the final package passes both assertions.


## Reviewer fix 0.1.2 — item duplication (#1880)

**The duplication path as read.** The reviewer wrote: *"`save` keeps the source stacks, and
`take` returns copies to the player... A player can hold diamonds in the hotbar, run
`/utilityvest save 1`, then run `/utilityvest take 0`, and keep the original diamonds while
receiving a copy. The duplicating commands are registered at permission level 0 and `run`
performs no server-permission check."* Tracing it through `src/support.rs` at 0.1.1:

1. `register_commands` pushes all eight usages with `Command::op(usage, 0)`; `run` accepts any
   `CommandSource::Player` and does no permission check.
2. `save` reads `hotbar_stacks` (slots 0..8), then `set_slot` writes each stack into the bank via
   `ItemPlace::Nested::insert` — a **copy** into the item container. It never touches the source
   hotbar slots.
3. `take` reads that same `Nested` slot, `extract`s its whole count in a transaction, then calls
   `player.give_stack` — minting a real stack while the original is still in the hotbar.

Root cause: upstream's `saveHotbar` writes the hotbar into a **separate `filters` container** as
match templates, and `loadHotbar` pulls the named counts out of `storage`. Deviation #3 collapsed
`filters` and `storage` into one container, so a save template became a withdrawable item.

**Choice — smallest honest fix:** make `save` a conserving **move**. After banking a hotbar
stack, its source slot is cleared in the same transaction, so no copy exists while the source
remains; `take` then moves the only copy back. The held vest is neither banked nor cleared (a vest
is never a filter upstream, and clearing it would make every later `/utilityvest` action refuse
with `hold a vest`). The faithful fix — a distinct filter container — stays the next slice below.
The alternative the reviewer offered (keep the duplicating commands off unless the server opts in)
would leave a crafted duplication primitive behind an opt-in switch; it is not chosen.

**Red, verbatim** (`evidence/utilityvest/e2e-duplication-red.log`, against the unmodified 0.1.1
game, hotbar diamonds → `/utilityvest save 1`):

```
  vest hotbar slot: '0'
  diamond hotbar slot: '1'
  diamonds before save: '12'
  conservation: hotbar diamonds 12 -> 12 right after save (bank slot 1)
FAIL: save left 12 diamonds in the hotbar while banking a copy (duplication)
EXIT:1
```

The game chat in that log also shows `saved 2 hotbar stack(s) to bank 1` while all 12 diamonds
remain in the hotbar — the reviewer's exact sequence. The pure-rule red is
`evidence/utilityvest/dup-unit-red.log`: `left: [] right: [0, 3]` for
`save_removes_only_the_non_vest_source_slots` (`test result: FAILED. 10 passed; 1 failed`).

**Multiplayer warning for the entry description** (the orchestrator patches the listing; no
registry/PR call was made here):

> Multiplayer warning: the vest carries its contents on the item stack and every `/utilityvest`
> action is executable by any player at permission level 0 with no server-side permission check;
> treat it as personal convenience, not secure shared storage, and restrict those commands at the
> proxy if your server needs to.

## Verification (0.1.2 — duplication fix)

| gate | evidence | result |
|---|---|---|
| in-game RED (unmodified 0.1.1 game) | `evidence/utilityvest/e2e-duplication-red.log` | `conservation: hotbar diamonds 12 -> 12 right after save (bank slot 1)`, `FAIL: save left 12 diamonds in the hotbar while banking a copy (duplication)`, `EXIT:1` |
| pure-rule RED | `evidence/utilityvest/dup-unit-red.log` | `left: [] right: [0, 3]`, `test result: FAILED. 10 passed; 1 failed` |
| unit tests (regenerated after the final build) | `evidence/utilityvest/sdk-test.log` | `Compiling utilityvest v0.1.2`, `test result: ok. 11 passed; 0 failed` |
| clippy `-D warnings` + `cargo fmt --check` | `evidence/utilityvest/sdk-clippy.log` | 0 warnings, clean |
| `cargo horizon-mod build` ×2 | `evidence/utilityvest/build.log`, `build-second.log` | both exit 0, byte-identical; launcher build printed `Compiling utilityvest (1 of 1)` |
| `cargo horizon-mod check` | `evidence/utilityvest/check.log` | `utilityvest 0.1.2`, `47242 bytes, SHA-256 9427c83b…5d4fd`, 43 files, `EXIT:0` |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `evidence/utilityvest/fits.log` | `0a875da  made for`, `EXIT:0` |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `evidence/utilityvest/fits-other.log` | `0b14f8a  fits`, `EXIT:0` |
| default e2e (all families + conservation) | `evidence/utilityvest/e2e-default.log` | `conservation: hotbar diamonds 12 -> 0 right after save (bank slot 1)`, `take feedback: took 12 from vest slot 1`, `12 diamonds back`, `PASS`, `EXIT:0` |
| `CONTROL=1` (plain stick) | `evidence/utilityvest/e2e-control.log` | refuses save/take/swap/restock, `16 stone, 12 diamonds` unchanged, `PASS`, `EXIT:0` |
| `SELFTEST=1` (inverted swap hand) | `evidence/utilityvest/e2e-selftest.log` | `FAIL: SELFTEST: swap changed the hand …`, `EXIT:1` |
| `SELFTEST=duplication` (inverted conservation) | `evidence/utilityvest/e2e-dup-selftest.log` | `FAIL: SELFTEST: save conserved 12 -> 0 diamonds, expected the duplicating source to remain`, `EXIT:1` |
| `check-e2e-logs.py utilityvest --strict` | — | `logs=6 ok=6 missing-exit=0 bad-exit=0` (the four prior legs stay green) |
| `verify-sdk-package.py utilityvest` | — | **1/1**, including `package matches the tree` and R9 |
| `check-skills.py --notes ports/utilityvest --strict` | — | PASS |

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **47,242 bytes**, SHA-256
`9427c83b39f94b71373f3339b9fb8e8090dd63ac36b19e688c18c17952f5d4fd`, 43 entries, no packed
`Cargo.lock`; every packed file byte-identical to the final tree. The exported e2e game's
`native-mods.json` names only `utilityvest 0.1.2` (one native tag, no stale one), and the
launcher build printed `Compiling utilityvest (1 of 1)`. No registry, PR or ledger call was made.

## Verification (0.1.3 — separate filter handler)

| gate | evidence | result |
|---|---|---|
| pure-rule RED (before glue) | `evidence/utilityvest/filters-unit-red.log` | `test result: FAILED. 12 passed; 4 failed` — `left: None right: Some(18)`, `left: None right: Some(0)`, `index out of bounds: the len is 0`, `left: (0, Some(...)) right: (9, Some(...))` |
| unit tests (regenerated after the final build) | `evidence/utilityvest/sdk-test.log` | `Compiling utilityvest v0.1.3`, `test result: ok. 16 passed; 0 failed` |
| clippy `-D warnings` / `cargo fmt --check` | `evidence/utilityvest/sdk-clippy.log`, `sdk-fmt.log` | 0 warnings, clean |
| `cargo horizon-mod build` | `evidence/utilityvest/build.log` | exit 0; the `target/horizon-mod` archive was copied to the port root |
| launcher `native-build` | `evidence/utilityvest/launcher-build.log` | `Compiling utilityvest (1 of 1)`, tag `native-0a875da-e98d90ca63e7` (the stale 0.1.2 tag was removed first) |
| `cargo horizon-mod check` | `evidence/utilityvest/check.log` | `utilityvest 0.1.3`, `48792 bytes, SHA-256 77ed6db5…8a06f`, 43 files, `EXIT:0` |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `evidence/utilityvest/fits.log` | `0a875da  made for`, `EXIT:0` |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `evidence/utilityvest/fits-other.log` | `0b14f8a  fits`, `EXIT:0` |
| default e2e (all families) | `evidence/utilityvest/e2e-default.log` | `conservation: hotbar diamonds 12 -> 12`, `slot 0 empty`, `stone 24 -> 0, dirt 5 -> 5`, `worn restock: dirt 5 -> 0, stone 6 -> 6`, `PASS`, `EXIT:0` |
| `CONTROL=1` (plain stick) | `evidence/utilityvest/e2e-control.log` | refuses save/take/swap/restock, `16 stone, 12 diamonds` unchanged, `PASS`, `EXIT:0` |
| `CONTROL=filters` (empty filter set) | `evidence/utilityvest/e2e-filters-control.log` | `empty filter: dirt 5 -> 0, stone 6 -> 0`, `PASS`, `EXIT:0` |
| `SELFTEST=1` (inverted swap hand) | `evidence/utilityvest/e2e-selftest.log` | `FAIL: SELFTEST: swap changed the hand …`, `EXIT:1` |
| `SELFTEST=duplication` (inverted conservation) | `evidence/utilityvest/e2e-dup-selftest.log` | `FAIL: SELFTEST: save left 12 diamonds …`, `EXIT:1` |
| `SELFTEST=filters` (inverted moved id) | `evidence/utilityvest/e2e-filters-selftest.log` | `FAIL: SELFTEST: the filter restock moved dirt (5 -> 0), expected the inverted id to stay`, `EXIT:1` |
| `check-e2e-logs.py utilityvest --strict` | — | `logs=8 ok=8 missing-exit=0 bad-exit=0` (the six prior legs stay green) |
| `verify-sdk-package.py utilityvest` | — | **1/1**, including `package matches the tree` and R9 |
| `check-skills.py --notes ports/utilityvest --strict` | — | PASS |

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **48,792 bytes**, SHA-256
`77ed6db56a539fd90160b9a01f9c00a3dbc74fc0bc2e0761e1956949c7a8a06f`, 43 entries, no packed
`Cargo.lock`; every packed file byte-identical to the final tree. The exported game's
`native-mods.json` names only `utilityvest 0.1.3` (`{'mods': [('utilityvest', '0.1.3')]}`).
No registry, PR or ledger call was made; 0.1.2 was verified but never published upstream.

## Verification (0.1.4 — higher-tier bank mapping)

The artefact's tier table (read from `src/runtime.rs`, not from the previous note): `BANKS =
[1,2,3,4,5]`, `HOTBAR_SLOTS = 9`; container slot counts **18/36/54/72/90**; netherite bank 5 is
storage `36..45` and filter templates `81..90` (`handler_slots(5)=45` + `bank_range(5,5)=(36,45)`).
The earlier 0.1.3 `## Slice — `loadHotbar` template ordering, gap 8 (2026-12-09, SDK 11cd443)

**Re-cut.** `ports/tools/repin-port.sh utilityvest --bump patch --apply` moved `[native] horizon`
`0a875da…` → `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, bumped `0.1.4` → **`0.1.5`**, restaged
`.horizon/sdk/` from `ports/_shared/sdk/11cd443/` and dropped the two retired SDK download caches.
Manifest diff is the two lines only (`version`, `horizon`); `mixins` `e59da909…`, `game = "26.3"`,
`api = "0.2"` and the hand-wrapped `description` are byte-identical. Mixins unchanged, so the
+70 hooks / +135 handles the pin adds are outside this port's surface: it still uses only
`Registrar::item_container`, `PlayerRef::inventory_slots`/`set_inventory_slot`, `ItemPlace::{stack,
insert, extract}` and the command hooks, all of which took no signature change.

**Licence.** LGPL-3.0-only, rank 1 copyleft — unchanged by this slice. The package continues to
carry the complete corresponding source (`src/`, `tools/gen_content.py`, `LICENSE`,
`LICENSE-NOTICE.md`), which is what the copyleft obligation requires; it stays publishable under the
same licence and is not relicensed by the re-cut.

**Family (the notes' own `## Next slice`).** Gap 8: "`load` reads storage directly — upstream
rebuilds the hotbar from the bank's filter templates and first moves matching hotbar stacks into
storage; this port still copies the bank's storage slots into the hotbar … the upstream
hotbar-first rearrangement remains unported."

**What changed.** `runtime::load_plan` is now a three-pass plan over one shared type, `LoadPlan`:

1. `into_storage` — a hotbar stack the bank's templates name is banked into a free storage slot of
   that bank first (upstream's hotbar-first pass), so it is conserved rather than dropped;
2. `draws` — each template pulls its count out of storage, filling the template's **own** hotbar
   slot; the pull spans the whole storage half, not just the loaded bank's window, because `save`
   writes templates for one bank while the items may sit in another;
3. `overflow` — everything the **pre-load** hotbar held that no template named, returned to the
   inventory.

New rule `template_names` is deliberately *not* `matches_filter`: an empty filter set matches
everything for `restock`, but an empty template bank must load and bank nothing — reusing the restock
rule would empty the hotbar into storage on every `load` of a blank bank. That distinction has its
own test.

Glue `support::load` now reads the whole container, feeds `storage_half_of` + the template stack
window, applies the plan inside one transaction (bank → draw → write), and hands the real (component-
carrying) overflow stacks back to the player. It also now anchors a **worn** vest like `save` and
`restock` do, so `load` works while the vest is equipped.

**Two defects found and fixed while making the family pass** (both mine, both caught by the red):

- `overflow` was read from the live hotbar vector *after* pass 2 had rewritten it, so the old stack
  was silently destroyed instead of returned — `left: [] right: [SlotStack { minecraft:stone, 7 }]`.
  Fixed by snapshotting the pre-load hotbar (`before`) and deriving overflow from that.
- Pass 2 accumulated `already + take` per source slot, so a template spread over two storage slots
  minted double the count (`left: Some(dirt 14) right: Some(dirt 7)`). Fixed by filling the slot to
  `wanted.count`, capped by `MAX_STACK`.

**TDD red, verbatim** (`evidence/utilityvest/repin-11cd443/load-unit-red.log`): the new rules were
written into `runtime.rs` first and run before the glue existed — `error[E0425]: cannot find function
`template_names` in this scope` and `error[E0061]: this function takes 5 arguments but 4 arguments
were supplied` at `src/support.rs:417`, i.e. the red was the missing rule, not a missing test.
After the rule and glue existed the suite went `test result: FAILED. 20 passed; 3 failed` on the two
defects above plus one test-contract error; all three are recorded above and now pass.

**Gate lines (this package).**

| gate | evidence | result |
|---|---|---|
| re-cut | `repin-port.sh … --bump patch --apply` | `0.1.5`, `horizon = 11cd443…`, sdk staged, 2 retired caches removed |
| pure-rule RED | `repin-11cd443/load-unit-red.log` | `E0425 template_names` + `E0061 … 5 arguments` at the pre-change call site |
| unit tests | `repin-11cd443/sdk-test.log` → `evidence/utilityvest/sdk-test.log` | `test result: ok. 23 passed; 0 failed` (17 before this slice) |
| clippy `-D warnings` | `repin-11cd443/sdk-clippy.log` | `clippy_exit=0`, 0 warnings |
| `cargo fmt --check` | same run | `fmt_exit=0` |
| `cargo horizon-mod build` | `target/horizon-mod/utilityvest.hmod` | exit 0, `SDK 11cd443`, "portable" |
| `cargo horizon-mod check` | `repin-11cd443/check.log` | `utilityvest 0.1.5 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `52566 bytes, SHA-256 b3b63676…`, `check_exit=0` |
| `fits --build 11cd443…` | `repin-11cd443/fits.log` | `11cd443  made for`, `fits_exit=0` |
| default e2e | `repin-11cd443/e2e-load-default.log` | `template-load: dirt 7 (expected 7), stone 7 (expected 7 as overflow)`, `PASS`, `EXIT:0` |
| `SELFTEST=load` | `repin-11cd443/e2e-load-selftest.log` | `FAIL: SELFTEST: the template load restored 7 dirt, expected the pre-0.1.5 bank-window rule to restore none`, `EXIT:1` |
| `check-e2e-logs.py utilityvest --strict` | — | `logs=13 ok=13 missing-exit=0 bad-exit=0` |
| `verify-sdk-package.py utilityvest` | — | **1/1** (23 tests, 0 clippy warnings, check, fits, skills gate) |
| `check-skills.py --notes ports/utilityvest --strict` | — | `SKILLS GATE: PASS` |

**`fits` needs two things beyond `HORIZON_SDK_BASE`.** With only the channel exported it answered
`has no signed SDK (… 404)` and then `signature doesn't match Horizon's release key`. The channel's
`SHA256SUMS.sig` was verified by hand against both keys in
`ports/_shared/pins/horizon-11cd443/crates/horizon-release-sign/release-keys.txt` over the signed
message form `horizon release sdk-11cd4438f756aa5ed1fb90802dfde0cf7a9e38be\n + SHA256SUMS` — **valid
for the pin's key**, so the file is not tampered with; the tool needed the **launcher's seeded SDK
index**. `ports/tools/launcher-game.sh seed` writes it (and re-materialises the channel); with
`HORIZON_LAUNCHER_HOME` pointing there, `fits` answers `11cd443  made for`. Recorded so the next
re-cut does not spend a cycle on it.

**Delivered `.hmod`**: `ports/utilityvest/utilityvest.hmod`, **52,566 bytes**, SHA-256
`b3b6367613201c4639fb594ff84c4ff62a8bdc5e6a30297b5250684f072a5c46`, 43 entries, no packed
`Cargo.lock`. The port-root file is the promoted `target/horizon-mod/` build — `check` first read the
stale 0.1.4 copy at the root (49,304 B, `186495f1…`) and only named the pin after the new bytes were
copied in, which is exactly the AGENTS "delivered packages live in the port, never in `target/`"
rule. No registry, PR or ledger call was made; publishing is the orchestrator's.

**In-game leg detail.** The discriminator is an **iron** vest (2 banks, 18 storage slots) whose
bank-1 template names dirt, with the nine cobblestone fillers banked into storage 0..9 first so the
7 dirt lands in bank 2 (9..18), then 7 stone in the hotbar and `load 1`. Two harness defects had to
be fixed before the leg was valid, and both are recorded because either would have produced a false
green: (1) `clear @s` **discards the worn/carried vest including its filter half**, so saving a
template and then clearing gave a fresh vest with no template — the leg now saves, stores and loads
on the **same** vest; (2) `ctl give … 1` **merges** into an existing matching stack, so nine
cobblestones collapsed into one slot — the filler loop now gives one, stores it immediately (freeing
the slot), and repeats.

## Next slice` text said "bank 5's upper-half offset (72..81)" — that is bank
**4**'s window; the artefact's bank 5 is **81..90**. The correction is recorded here rather than
rewritten into history.

| gate | evidence | result |
|---|---|---|
| pure-rule RED (bank-5 offset, before the in-game leg) | `evidence/utilityvest/tier-unit-red.log` | with the old one-handler offset (no `handler_slots(banks)` base): `bank_five_maps_to_its_own_storage_and_filter_offsets` → `left: Some(36) right: Some(81)`, `test result: FAILED. 13 passed; 4 failed`; rule restored → green |
| previous-package check (new leg run against 0.1.3) | `evidence/utilityvest/e2e-tier5-old013.log` | `bank-5 restock: dirt 5 -> 0, stone 6 -> 6`; `empty bank-5 filter: dirt 5 -> 0, stone 6 -> 0`; `take 44: took 1 from vest slot 44`; `take 45: slot 45 out of range (0..45)`; `PASS`, `EXIT:0` — the mapping was already correct at 0.1.3, so 0.1.4's product delta is the new bank-5 assertion and this harness, not a behaviour fix |
| bank-5 default (final package) | `evidence/utilityvest/e2e-tier5.log` | same parsed lines, `PASS`, `EXIT:0` |
| bank-5 inversion | `evidence/utilityvest/e2e-tier5-selftest.log` | `FAIL: SELFTEST: the bank-5 filter restock moved dirt (5 -> 0), expected the inverted id to stay`, `EXIT:1` |
| 8 prior e2e legs | `check-e2e-logs.py utilityvest --strict` | all 11 `e2e*.log` end with an `EXIT:` line (`logs=11 ok=11 missing-exit=0 bad-exit=0`); the six prior green legs were re-run against 0.1.4 |
| unit tests / clippy / fmt (after the final build) | `evidence/utilityvest/sdk-test.log`, `sdk-clippy.log`, `sdk-fmt.log` | `Compiling utilityvest v0.1.4`, `test result: ok. 17 passed; 0 failed`; clippy 0 warnings; fmt clean |
| `verify-sdk-package.py utilityvest` | — | **1/1**, including `package matches the tree` and both R9 rows |

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **49,304 bytes**, SHA-256
`186495f1ce528be2f09567c3b577265b5ccbc735257d60a79a21fbb587032d06`, 43 entries, no packed
`Cargo.lock`; every packed file byte-identical to the final tree. The exported game's
`native-mods.json` names only `utilityvest 0.1.4` on the two pinned revisions. No registry, PR or
ledger call was made.

Two harness defects found and fixed while building this leg, both recorded because a control that
silently reads the wrong vest is worse than no control: (1) `ctl clear @s` does **not** clear the
body equipment slot, so the fresh-vest control inherited the previous leg's worn dirt-filter vest
(`dirt 5 -> 0, stone 6 -> 6` — a false failure); each leg now issues `/utilityvest remove` before
`clear @s`. (2) `ctl messages` returns chat **newest-first**, so `grep … | tail -1` selected the
older swap line instead of the take reply; the parsed-reply reads now use `head -1`, and `cmd`
waits 20 ticks before reading. Neither defect was in the mod: they were in the new evidence harness.

## Verification (0.1.6 — atomic transfers, PR #1880 items 5+7)

**Defects at the PR head** (`AdLf0208/utilityvest@945b05c`, the source the 0.1.0 record
`3bf6bcab…` was reviewed from; line numbers in its `src/support.rs`):

- `take:293-304` — extract inside a transaction, then `give_stack` *after* the commit,
  reporting the pre-extract count. A refused/partial give strands the extracted stack.
- `save:332-338` — hotbar copied into the same bank slots `take` withdraws from
  (template == storage), source left intact: the duplication the reviewer named.
- `load:369-386` — bank stacks written to the hotbar inside the transaction *without*
  extracting them from the vest (a copy), old hotbar extracted from vest slots it was
  never in, then given back outside the transaction unchecked.

Local 0.1.5 had fixed the save/load shapes (separate filter half, template-driven
load) but kept two of the atomicity holes: `take` still extracted-then-gave outside
one transaction, and `load` handed its overflow back after the transaction with
unchecked gives; `save`/`swap`/`apply_moves` likewise ignored partial insert/extract
counts and failed `set_inventory_slot` writes.

**Fix (0.1.6).** Every transfer is acting-player-scoped and all-or-nothing:
`run` fails closed on an unavailable acting player (`permission_level` is `None`),
and `acting_vest_ok` re-checks — immediately before each transaction writes — that
the place is that player's own slot still holding a vest. Commands stay at level 0
by design (upstream's vest is a personal item; the scope check is ownership of the
vest stack, not an operator gate). New pure rules `receive_capacity`/`can_receive`
(`src/runtime.rs`) gate `take` (whole-count capacity, refused before extraction) and
`load` (overflow must fit the post-load inventory, refused before any write). All
insert/extract/give counts and `set_inventory_slot` results are checked inside one
transaction whose abort restores everything; `take`'s give and `load`'s overflow
gives ride in that same transaction. `wear`/`remove` and the worn-vest anchor moves
are checked with rollback (remove now swaps with the destination occupant instead of
overwriting it).

**TDD red → green.** `evidence/utilityvest/repin-11cd443/atomic-unit-red.log`:
new tests first — `E0425 receive_capacity/can_receive`, exit 101. After the rules
and glue: `sdk-test.log` → `test result: ok. 28 passed; 0 failed` (incl.
`a_full_inventory_cannot_receive_the_take_count`,
`save_templates_leave_withdrawable_storage_unchanged`,
`load_overflow_must_fit_the_post_load_inventory` — one datum of the last was my own
error, fixed to a truly-full post-load inventory; the rule correctly counted the
planned hotbar's empty slots). Clippy `-D warnings` clean, fmt clean.

**Six reviewer assertions, in game** (`tools/e2e-atomic.sh` on the exact 0.1.6 bytes):

1. save conservation: diamonds 12 → 12, `slot 0 empty` on take, ground 0;
2. no mint: load gains exactly the 12 removed; templates intact after withdraws
   (restock still names only diamonds, second load restores 12, stone 6 conserved);
3. atomic partial failure: take 7 into 4 headroom refused whole (`take refused:
   inventory cannot receive 7, vest slot 0 unchanged`); dirt 60 / stone 2176 / ground 0;
4. full-inventory take: same refusal; after freeing room, `took 7` (60 → 67);
5. acting-player differential: two vests in one inventory — operating A leaves B's
   slot 0 at dirt 5, operating B leaves A's slot 1 at diamond 4. A LAN guest was
   tried first for a true second player: `connect` answers ok but the guest never
   joins (`server` stays null over 6 attempts, host log shows no join), so the
   claim rests on the uuid scope in `acting_vest_ok` plus this differential;
6. fail-capability: `SELFTEST=atomic` → `FAIL … EXIT:1` at assertion 1.

**Rule 7.** `launcher-build.log`: `native-11cd443-ec277d8c243a built and selected
for its instance`, with the same-run `native-mods.json` (0.1.6, both pins, rust
1.99.1) and a receipt tying the tag to the staged sha (see `VALIDATION.md`, now
shipped in the source tree so the receipt's link resolves).

| gate | evidence | result |
|---|---|---|
| check / fits | `repin-11cd443/check.log`, `fits.log` | 0.1.6, 56,587 B, `a96813ef…`, `check_exit=0`; `11cd443 made for`, `fits_exit=0` |
| atomic default / inverted | `repin-11cd443/e2e-atomic-default.log`, `e2e-atomic-selftest.log` | `PASS EXIT:0` / `FAIL EXIT:1` |
| full e2e / load inverted | `repin-11cd443/e2e-default.log`, `e2e-load-selftest.log` | `PASS EXIT:0` / `FAIL EXIT:1` |
| tier5 / inverted | `repin-11cd443/e2e-tier5.log`, `e2e-tier5-selftest.log` | `PASS EXIT:0` / `FAIL EXIT:1` |
| stick control | `repin-11cd443/e2e-control.log` | `PASS EXIT:0` |

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **56,587 bytes**, SHA-256
`a96813ef8c2ec12f6d7316e2f1c69738c101a7d07a1df0fd756565a616932e5b`, 43 entries, no
packed `Cargo.lock`; packed `src/` byte-identical to the tree.

## Verification (0.1.7 — tier upgrades carry their contents, gap 4)

**Surface measurement first** (`evidence/utilityvest/upgrade-surface.log`). The obvious
craft-result hook exists but cannot rewrite a data recipe's result at this pin:
`prepare_item_craft` is `replace`-contract and returns `Option<ItemStack>`, yet its generated
dispatch (`crates/horizon-mod-vocab/generated/mod_api_generated.rs:14666-14667`) returns
early `if result.is_some() { return; }` — it only supplies a result where the game has none
(the engine's own test says so: "No recipe takes one dirt: the result is the mods'",
`native_stations_tests.rs:180`). Its event also carries no grid and no result, and
`player_container_menu` "Refuses crafting tables" (`host/players.rs:306-310`), so the input
vest cannot even be read there. The viable surface is post-take: `item_crafted`
(`hook:item_crafted`, listen) hands the recipe id, the taken stack *with its components*
and the pre-take grid rows; the floating-stack helpers `backend_of(host)::item_container_slots`
/ `item_container_insert_slot` read and rebuild a stack's `minecraft:container` without a
place. So the pre-take rewrite route is `blocked(prepare_item_craft:is_some-guard)` and the
carry is implemented post-take instead — stated plainly rather than faked.

**How the carry lands.** `support::on_item_crafted` recognises a consecutive-tier upgrade
(pure rule `runtime::upgrade_tier`: recipe id == result vest id, grid held the vest one tier
down), reads the lower vest's slots, remaps them with `runtime::upgrade_carry` (storage
keeps its indices; templates move from the lower filter base to the upper vest's — a
verbatim component copy would strand leather templates at iron slots 9..18, inside iron
*storage*, withdrawable and invisible to `restock`), and rebuilds the taken stack slot by
slot, each insert checked whole (a partial insert drops the whole carry). A shift-click
take is already in the inventory and is rewritten at once; a normal click leaves the stack
on the cursor, which no API can reach for a crafting table, so the prepared stack waits in
a per-player pending queue applied by `player_tick_post` — and again at `/utilityvest`
command entry, so the acting player cannot race it — to the first still-empty vest of the
upgraded tier in *their* inventory. Fail-closed throughout: unavailable player, missing
candidate, or a 600-tick expiry drops the carry and the craft stands as the old plain
recipe did. Recorded limits of the post-take shape: contents land on the taken stack when
it reaches the inventory (within a tick of being set down, not before the take), the
candidate is the first empty vest of that tier (a second empty upgraded vest already
carried could receive another vest's contents), and a result dropped on the ground past
the expiry keeps nothing.

**TDD red → green.** `evidence/utilityvest/upgrade-unit-red.log`: the two new rules with
stubs — `test result: FAILED. 29 passed; 2 failed`
(`upgrade_carry_keeps_storage_indices_and_moves_filters_to_the_upper_base`,
`upgrade_tier_recognizes_only_the_consecutive_upgrade_craft`). After the rules and glue:
`upgrade-unit.log` → `test result: ok. 31 passed; 0 failed` (`Compiling utilityvest v0.1.7`),
clippy `-D warnings` clean (`upgrade-clippy.log`), fmt clean (`upgrade-fmt.log`; the first
check's diff is `upgrade-fmt-red.log`). Two compile findings on the way, both recorded:
the floating-stack helpers live on the host `Backend`, not on `Host`
(`backend_of(host)?.item_container_slots/insert_slot`), and the engine-acceptance test
needed `Mod::default()` once `Mod` grew its pending-queue field.

**In game** (`tools/e2e-upgrade.sh`, launcher-built game, exact 0.1.7 bytes): 7 dirt banked
(`stored 7`), a stone template saved, stone cleared, leather→iron crafted in a real table
(`upgrade result -> utilityvest:iron_utility_vest x1`), then `take 0` →
`took 7 from vest slot 0` with the dirt count at 7; post-upgrade `restock` moved stone
`5 -> 0` and left dirt `13 -> 13` — the remap discriminator (a verbatim copy leaves an
empty filter set, which matches everything and would have moved the dirt). Empty-vest
control: `slot 0 empty`. `SELFTEST=upgrade` inverts the take assertion to the pre-0.1.7
`slot 0 empty` and ends `FAIL … EXIT:1`. One harness defect was found and fixed on the way:
the crafted vest lands in main-inventory slot 9 where `ctl select <item>` (hotbar only)
cannot reach it and the script died silently under `set -e`; the leg now hands the vest to
the hand via the proven `wear`/`remove` pair and says so in the script.

| gate | evidence | result |
|---|---|---|
| surface measurement | `evidence/utilityvest/upgrade-surface.log` | `prepare_item_craft` supply-only (`result.is_some()` guard); post-take `item_crafted` + backend container helpers measured present |
| pure-rule RED | `evidence/utilityvest/upgrade-unit-red.log` | `FAILED. 29 passed; 2 failed`, `test_exit=101` |
| unit tests / clippy / fmt | `upgrade-unit.log`, `upgrade-clippy.log`, `upgrade-fmt.log` | 31 passed; 0 warnings; clean |
| check / fits | `upgrade-check.log`, `upgrade-fits.log` | 0.1.7, 61,559 B, `d7ce2e73…`, `check_exit=0`; `11cd443 made for`, `fits_exit=0` |
| launcher native-build | `upgrade-launcher-build.log` | `native-11cd443-43f4f0a14c03 built and selected`, `utilityvest 0.1.7` |
| upgrade default | `repin-11cd443/e2e-upgrade-default.log` | `took 7 from vest slot 0`; `stone 5 -> 0, dirt 13 -> 13`; control `slot 0 empty`; `PASS EXIT:0` |
| upgrade inverted | `repin-11cd443/e2e-upgrade-selftest.log` | `FAIL: SELFTEST: upgrade take answered 'took 7 from vest slot 0', expected the pre-0.1.7 'slot 0 empty'`, `EXIT:1` |
| prior legs on 0.1.7 bytes | `repin-11cd443/e2e-default.log`, `e2e-control.log`, `e2e-load-selftest.log`, `e2e-tier5.log`, `e2e-tier5-selftest.log`, `e2e-atomic-default.log`, `e2e-atomic-selftest.log` | default/control/tier5/atomic `PASS EXIT:0`; the three inverted legs `FAIL EXIT:1` |

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **61,559 bytes**, SHA-256
`d7ce2e73b4c994b4feec3a5391130645f543ffd5a77bf1431bca149b65b8b146`, 43 entries, no packed
`Cargo.lock`. Publishable: yes — LGPL-3.0-only rank 1, complete corresponding source in the
package; not published in this slice (orchestrator owns publishing, on retained PR #1880).

## Verification (0.1.8 — keybind swap, gaps 2+5)

**Measurement first** (`evidence/utilityvest/keybind-11cd443/measurement-1.log`,
`measurement-2.log`). Upstream inventory (jar `en_us.json` + `FINDINGS.md`): keys
`gui` ("Open Gui"), `load`, `save`, `restock`, `radial` ("Open Radial Menu", hold +
number = quick-select), wheel up/down; four payloads (OpenVest, Restock, SaveLoad,
SwapTool). At pin `11cd443` the client→server path **exists**: `input_key` (client,
listen) and `key_mapping_pre` (client, cancel) hooks, `Registrar::register_key_mapping`
(`crates/horizon-mod-vocab/src/parts/key_mappings.rs`), `mod_key`/`consume_click` on
`ClientHost` (`host/client_input.rs`), `PayloadsClientHost::send_payload_to_server`
(`host/payloads.rs`) with a serverbound `IPayloadHandler` registrar, and
`NetworkClientHost::send_chat` (`host/network.rs`, API 404). Prior ports prove the
pieces: `controlling`/`keybindbundles` register mappings, `buildinggadgets2` sends
chat from a client hook on a both-side mod.

**Implemented route.** One registered mapping (`swap`, default `key.keyboard.v`,
label `key.utilityvest.swap` — new `en_us` line via `gen_content.py`, `--check` clean)
plus `input_key`: a fresh press of the key the binding *currently* names
(`ClientHost::mod_key` — saved binding or default; pure rule `swap_key_presses`)
sends `/utilityvest swap 0` as the acting player's own chat (`support::on_input_key`),
so the proven 0.1.6 server swap runs acting-player-scoped and fail-closed; a refused
send mutates nothing locally. The textbook `client_tick_post` + `consume_click` route
was built first and **measured dead in game for this both-side mod** (two debug runs,
`keybind-11cd443/e2e-keys-debug.log` / `e2e-keys-debug2.log`: `input_key` fired with
`host.on("utilityvest") == true` and the right key names, but no click was ever
consumed and no chat was ever sent) — recorded here rather than silently dropped; a
future pin re-check should retest it before switching back.

**TDD red → green.** `unit-red.log`: `E0425 SWAP_KEY_ID/SWAP_KEY_DEFAULT/swap_key_command`,
exit 101. After the rule+glue: 32 passed. Second red for the press-match rule
(`unit-red2.log`, `E0425 swap_key_presses`), then `unit2.log` →
`test result: ok. 33 passed; 0 failed`; clippy `-D warnings` clean, fmt clean.

**In game** (`tools/e2e-keys.sh`, exact 0.1.8 bytes): worn vest with stone ×7 in
storage slot 0, held diamond pickaxe; an unbound-key tap (`key.keyboard.b`) changed
nothing; `ctl key v tap` answered (parsed chat)
`swapped minecraft:diamond_pickaxe x1 into vest slot 0, took minecraft:stone x7 to hand`,
hand read `minecraft:stone` via `ctl inventory`, and `take 0` read back
`took 1 from vest slot 0`. `SELFTEST=keys` inverts the hand assertion → `FAIL … EXIT:1`.
Prior legs re-proven on these bytes: default e2e, stick control, atomic default +
inverted, upgrade default + inverted — all green as recorded in `VALIDATION.md`.

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **63,655 bytes**, SHA-256
`6ee4f02a3f3ddaf689ee0513741b7c5f7f2ee5b4782859b5e2b2e733fb7fd51d`, `check`/`fits`
exit 0 at pin `11cd443`. Publishable: yes — LGPL-3.0-only rank 1, complete
corresponding source in the package; not published in this slice (orchestrator owns
publishing, on retained PR #1880).

## Verification (0.1.9 — remaining keybinds: restock, save/load bank chords)

**Upstream inventory** (jar `en_us.json` + `FINDINGS.md`, `UVKeybindManager`): keys
`gui` ("Open Gui"), `load`, `save`, `restock`, `radial` ("Open Radial Menu", hold +
number = quick-select), wheel up/down (`input.utilityvest.wheel.up/down`, radial-menu
scroll); four payloads (OpenVest, Restock, SaveLoad, SwapTool). Defaults measured
from upstream: restock `GLFW_KEY_X`, save is itself bound to `GLFW_KEY_LEFT_ALT`,
load to `GLFW_KEY_LEFT_CONTROL`, and save/load select the bank with a physical
digit 1..5 pressed while the modifier mapping is held (`event.getKey() - GLFW_KEY_1`,
rows >= 5 refused; SAVE checked before LOAD).

**Bank-selection measurement.** The 0.1.8 route reads both signals a chord needs:
`input_key` events carry the physical key **and** GLFW modifier bits (alt 4,
control 2), and `ClientHost::is_down(mod, id)` reads upstream's own `SAVE.isDown()`
test. So key+number is honestly expressible: pure rule `save_load_key_command`
(digit 1..5 only, fresh press only — a release with modifiers still set must not
re-fire; SAVE wins ties; the modifier bit counts only while the binding still names
that modifier key, so rebinding SAVE away from Alt stops Alt+digit saving),
glue in `support::on_input_key` alongside restock (`binding_presses`) and swap.
Three registered mappings (`restock` X, `save` LEFT_ALT, `load` LEFT_CONTROL;
labels already in `en_us`) send `/utilityvest restock|save <bank>|load <bank>` as
the acting player's own chat. No `client_tick_post`+`consume_click` anywhere
(measured dead at 0.1.8).

**TDD red → green.** `keybinds2-11cd443/unit-red.log` (`E0425 RESTOCK_KEY_ID/
restock_key_command/binding_presses`, exit 101), `unit-red2.log` (save/load chord
rules), `unit-red3.log` (anchor rule). In-game red `e2e-restockkey-red2.log`:
restock and the Alt+1 save chord already worked, but Ctrl+1 load restored the
vest into the body slot instead of the stone — the worn-vest anchor sat in
hotbar slot 2, `load`'s planned hotbar write overwrote it, and the restore moved
the loaded stack. Fixed as `runtime::anchor_slot` (main inventory 9..36 first,
hotbar only as fallback, never the selected slot; unit-tested with the red's
exact occupancy). Green: **40 passed** (was 33), clippy `-D warnings` clean,
`cargo fmt --check` clean (all re-run fresh on the final bytes).

**In game** (`tools/e2e-restock.sh`, exact 0.1.9 bytes, launcher-built game):
worn vest filtering only dirt, loose dirt 5 + stone 6, no harness restock
command sent; unbound-key tap (`b`) changed nothing; `ctl key x tap` → parsed
inventory dirt `5 -> 0`, stone `6 -> 6`, chat `restocked 5 item(s) into the vest`.
The same leg then proves the chords end-to-end: Alt+1 re-saves bank 1 from the
current hotbar (next X restock moves stone `6 -> 0`, leaves dirt `4 -> 4`), and
Ctrl+1 loads bank 1 back (stone `0 -> 6`, dirt stays 4, chat `loaded bank 1: …`).
`SELFTEST=restock-key` inverts the dirt assertion → `FAIL … EXIT:1`. Prior legs
re-proven on these bytes: swap-key default + inverted, atomic (0.1.6) default +
inverted, upgrade (0.1.7) default + inverted (the inverted leg was re-run to
completion after the previous agent's provider death truncated its log).

**Wheel/gui/radial keys.** Measured (`keybinds2-11cd443/wheel-measurement.log`):
`surface.json` has `hook:mouse_scrolling`, but it is *gameplay* hotbar scrolling
(cancel skips hotbar handling) — upstream's wheel cycles the radial row inside
`RadialMenuScreen`, which is not ported, so a standalone wheel mapping would
hijack hotbar selection. Verdicts: wheel `blocked(radial-screen)`, gui/radial
`blocked(radial/filter-screens)` (gap 5). Nothing faked.

Delivered `.hmod`: `ports/utilityvest/utilityvest.hmod`, **67,259 bytes**, SHA-256
`6d475aff239217fc9db736ddba0637da1c02b5d01dcab3c3635403a451404998`, `check`/`fits`
exit 0 at pin `11cd443`. Publishable: yes — LGPL-3.0-only rank 1, complete
corresponding source in the package; not published in this slice (orchestrator owns
publishing, on retained PR #1880).

## Gaps and deviations

1. **Curios body slot** -> vanilla equipment slot 41 (`set_inventory_slot`) — the pin has no
   Curios registry; documented above and proven in game. `swap` reads that slot first.
2. **Keybinds** -> registered mappings on the proven route (0.1.8 swap V; 0.1.9 restock X
   and the save/load bank chords Alt/Ctrl + 1-5), each sending the same server command
   as the player's own chat. Measured at `11cd443`: `input_key` (physical key +
   modifier bits) + `mod_key`/`is_down` + `send_chat` reach the server reliably, while
   the `client_tick_post` + `consume_click` route never counted a click for this
   both-side mod in game (debug logs under `keybind-11cd443/`). Remaining upstream keys:
   `gui`/`radial` `blocked(radial/filter-screens)` and wheel `blocked(radial-screen)`
   (`hook:mouse_scrolling` is gameplay hotbar scroll, not radial row cycling) — the
   `/utilityvest` commands remain the fallback for their actions.
3. **Two handlers in one registration (fixed in 0.1.3)** — upstream's `filters` and `storage`
   are two `ComponentItemHandler`s. The pin reads one slot count per item, so they are now two
   disjoint halves of the single `item_container` (storage lower, filter templates upper).
   `save` is a non-destructive template write again, `restock` matches the filter set, and
   `take`/`store`/`swap`/`load` cannot reach the templates. The one-container conserving-move
   workaround from 0.1.2 is gone; the duplication fix stays intact.
4. **`upgrade` recipe serializer** -> plain shaped recipes, with the contents now carried
   (0.1.7, above). Two pieces of the upstream serializer remain unported: the `vest_id`
   component is not copied (this port never had one), and the carry lands post-take on the
   taken stack rather than inside the recipe's assemble step, because at pin `11cd443`
   `prepare_item_craft` cannot rewrite an existing result (supply-only dispatch) — limits
   recorded in the 0.1.7 section.
5. **Radial/filter GUI, payloads, client config** — screens/payloads/config not ported. The
   radial's quick-select *action* is ported (0.1.1 as `/utilityvest swap <slot>`, 0.1.8 also
   behind the V keybind), using the body equipment slot in place of Curios. A typed
   serverbound payload channel exists at this pin (`PayloadRegistrar::play_to_server`) but
   the chat-command route was chosen: it reuses the proven acting-player-scoped server
   actions verbatim instead of duplicating them behind a second transport.
6. **`swap` two-way move** — `ItemPlace::exchange` consumes the stack it displaces, so the port
   takes the stored stack out first, writes it into the selected hotbar slot, then inserts the
   held stack into the vacated container slot, all in one transaction. Net result matches upstream
   `UVVestCapability.swap`; no item is lost.
7. **Worn vest anchoring** — `inventory_slots` names the body slot 41 but `ItemPlace::PlayerSlot`
   has no body slot (100..103 are armour), so `swap` moves the worn vest into a free main slot for
   the exchange and restores it to 41 afterwards (`set_inventory_slot`, already proven). 0.1.3
   extends the same anchor to `save` and `restock`, so a worn vest can write templates and filter
   a restock while staying equipped.
8. **`load` reads storage directly** — upstream rebuilds the hotbar from the bank's filter
   templates and first moves matching hotbar stacks into storage; this port still copies the
   bank's storage slots into the hotbar and returns the old hotbar as overflow. The filter half
   drives `save` and `restock` only. The observable product behaviour (save template → store
   stacks → load restores the parsed count) is proven in game; the upstream hotbar-first
   rearrangement remains unported.

## Next slice

**Family:** the radial/filter *screens* behind the save/load chords (gap 5) — the
inventory/filter menus the `gui` key opens and the radial quick-select the `radial`
key (hold + number) and wheel cycle drive; every server action they would call
already exists and is proven behind keys/commands.

**Exact gap lines:** gap 5 — "screens/payloads/config not ported"; gap 2 remainder —
`gui`/`radial` `blocked(radial/filter-screens)`, wheel `blocked(radial-screen)`.

**Why it fits the tier:** `machines` tier is menus/screens plus capabilities; the
capability half is done, so the screen half is the remaining shape. First measure
which screen surface the pin offers for a both-side mod (server-built menu via
`native_open_menu` as in other ports, or a client screen), and whether a typed
serverbound payload or the proven own-chat route should carry its clicks.

**In-game assertion that proves it:** open the filter screen for a worn vest
through its registered key/`use` path, set a dirt-only filter in the screen, close
it, and assert a following restock key tap moves loose dirt `5 -> 0` while stone
`6 -> 6` (parsed `ctl inventory` + chat), with a counterfactual (empty filter)
moving both; `SELFTEST=<screen>` inverts the filtered assertion to `EXIT:1`.
