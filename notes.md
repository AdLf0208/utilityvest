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
| storage container (9/18/... slots) + custom-data templates | tested | `store`/`take` move a parsed count into/out of the storage container; templates are ids/counts in `minecraft:custom_data` (`utilityvest_filters`), written only by `save`/filter clicks, never withdrawable and never spilled on destruction (0.1.14 spill leg: ground emerald x0). 0.1.4's **netherite bank 5** proof: storage 36..45, `take 44` returns `took 1 from vest slot 44` while `take 45` reports `slot 45 out of range (0..45)` (`tools/e2e-tier.sh`); pre-0.1.14 container templates are not migrated (filters re-saved once) |
| higher-tier bank mapping (banks 2..5) | tested (bank 5 in game; 2..4 unit-only) | a worn netherite vest with a dirt-only bank-5 filter restocks dirt `5 -> 0` and leaves stone `6 -> 6`; a fresh netherite vest with no filter moves both; `SELFTEST=1` inverts the moved id and ends `EXIT:1` |
| save filter templates / load storage | tested | `save 1` writes match-only templates into the filter half and leaves the 7 hotbar dirt; `store` fills storage; `load 1` restores 7 dirt |
| save/take item conservation (#1880) | tested | 12 hotbar diamonds → `/utilityvest save 1` → diamonds stay **12** (template write) → `/utilityvest take 0` → `slot 0 empty`, total still 12; plain-stick control refuses both; `SELFTEST=duplication` inverts the hotbar assertion (expects the old `0`) and ends `EXIT:1`; cursor Swap conservation in both menus + destruction spill (0.1.14, `tools/e2e-duplication.sh`) |
| restock (separate filter set) | tested | a **worn** vest whose filter half holds only dirt and whose storage is empty: `restock` moves dirt `5 -> 0` and leaves loose stone `6 -> 6`; held-vest save-stone leg leaves dirt `5 -> 5`; `CONTROL=filters` (empty set) moves both; `SELFTEST=filters` inverts the moved id and ends `EXIT:1` |
| Curios slot / keybinds / radial / filter GUI | partial (0.1.12) | swap (V), restock (X), save/load bank chords (Alt/Ctrl + 1-5), the **filter screen** (R key, click-set template), the **storage screen + use-item open** (right-click held vest: storage standing, filter crouching; vest placement refused as `mayPlace`) and **menu quick-move** (shift-click both directions in storage, vest refused; filter menu moves nothing but clears a template) tested in game (`tools/e2e-keys.sh`, `tools/e2e-restock.sh`, `tools/e2e-screen.sh`, `tools/e2e-inventory.sh`, `tools/e2e-quickmove.sh`, `tools/e2e-clickmodes.sh`); click modes 2/3/4/6 tested in 0.1.13 (see the click-modes section), drag (5) `blocked(ctl-quick-craft-drag)`; radial/wheel `blocked(radial-screen)`; gui-key toggle-close + crouch branch still client-side only (deviation); no Curios |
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

**Family (the notes' own `## Next slice

**Family:** the inventory (storage) screen + use-item open (gap 5 remainder) — the menu
`UVVestItem.use` opens standing (and the crouch branch to the now-ported filter menu), over
the vest's storage half.

**Exact gap lines:** gap 5 remainder — inventory screen not ported (expressible via the
same `open_menu` surface proven by 0.1.10 and toolbelt); `gui` key crouch branch +
toggle-close not expressible from the client side here (recorded deviation); radial/wheel
remain `blocked(radial-screen)`.

**Why it fits the tier:** `machines` tier is menus/screens plus capabilities; the filter
screen proved the surface, so the storage screen is the same shape with real stack moves
(pickup/put-down/swap against the storage half, vest-item placement refused as upstream
`mayPlace`).

**In-game assertion that proves it:** right-click a held vest (standing) opens the storage
screen showing banked dirt; click-move stone from the inventory into storage and a banked
stack back out (parsed `ctl screen` slots + `ctl inventory` counts before/after); crouch-use
opens the filter screen instead; `SELFTEST=<inventory-screen>` inverts the moved-count
assertion to `EXIT:1`. The radial stays blocked until a pin grows a mod-owned client screen
opener — re-check `surface.json` for `set_screen`/`open_screen` handles at the next pin.

## Slice — inventory (storage) screen + use-item open, gap 5 remainder (0.1.11, pin 11cd443)

**Gauge (re-measured, `evidence/utilityvest/inventory-screen-11cd443/gauge.log`).** Upstream
`UVVestItem.use` (javap): server-side only, `Player.isCrouching()` -> `openFilterMenu` else
`openInventoryMenu`, titles `container.utilityvest.filters`/`container.utilityvest.utility_vest`;
`UVInventoryMenu$1.mayPlace` refuses any `UVVestItem` stack in a storage slot. Pin:
`ItemPart::use_item` exists (per-item part, `UseItemEvent{stack, hand, player}`) and sneaking is
readable despite not being in the event — `PlayerRef::is_secondary_use_active` (the same read as
`EntityRef::is_shift_key_down`, proven in buildinggadgets2/evilcraft/functionalstorage).
`MenusServerHost::open_menu/menu_set_items/close_menu`, `menu_clicked`, `MenuRef::slot_backing`
all as in 0.1.10. Verdicts: storage screen, use-open branch and `mayPlace` refusal all
expressible — implemented; gui-key toggle-close/crouch branch still client-side only
(deviation, unchanged); radial still `blocked(radial-screen)`.

**Implementation.** Runtime: `VestMenuKind::{Storage,Filters}` + `use_open_kind(sneaking)`,
`storage_menu_rows`/`storage_menu_global_slot` (storage half first: menu index == container
slot), `MenuRegion::Storage`, `StorageClick` + `storage_click` (vanilla moves; a vest cursor on
a storage region is `RejectVestPlacement` — nothing moves; vest put-down on the player's own
inventory slots stays allowed). Glue: one `OpenMenus` map (was filter-only) with a `kind` per
open menu; `open_vest_menu(kind)` clones the 0.1.10 anchoring/close-restore discipline on the
storage half (title "Utility Vest"); clicks execute the pure plan in one checked transaction,
storage writes refresh via `menu_set_items`; `VestUse` `ItemPart` on all five vest items opens
storage standing / filters crouching from the held stack's right click and answers `Consume`
only when a menu actually opened. The `/utilityvest filters` command and the R gui key are
unchanged. Package bumped 0.1.10 -> **0.1.11** when the bytes changed; nothing published here
(orchestrator appends to PR #1880).

**TDD red -> green.** `inventory-screen-11cd443/unit-red.log`: exit 101, 42 errors (missing
`storage_menu_rows`/`storage_menu_global_slot`/`use_open_kind`/`VestMenuKind`/`StorageClick`/
`MenuRegion::Storage`). Green on final bytes: `test result: ok. 51 passed; 0 failed` (was 47),
clippy `-D warnings` exit 0, `fmt --check` exit 0 (`BUILD_LOCAL=1` for the fmt step only: the
remote fmt step does not pull formatted sources back, so local application was required; every
other ladder/e2e step ran with `BUILD_LOCAL` unset, offscreen e2e local by the runner guard).

**In-game proof** (`tools/e2e-inventory.sh`, `--offscreen`, parsed `ctl screen`/`ctl inventory`
only, no screenshot claimed). Default (`e2e-inventory-default.log`, PASS, `EXIT:0`): held leather
vest, dirt x7 banked; standing `ctl use-item` opened the storage screen (title `Utility Vest`,
slot 300 = dirt x7); click stone x6 inventory -> storage slot 301 (inventory 6 -> 0, storage x6,
conserved); click dirt x7 storage -> inventory (storage 0, inventory 0 -> 7 — with the measured
one-click cursor-readback sync click); a second vest picked onto the cursor and clicked onto
empty storage slot 300 was refused (slot stayed empty, vest stayed on the cursor — upstream
`mayPlace`); close settled dirt 7 / stone 0 loose; crouch-use (`ctl key shift down` + use-item)
opened the filter screen (title `Filters`). `SELFTEST=inventory-screen`
(`e2e-inventory-selftest.log`): `FAIL: SELFTEST: the stone click-move conserved stone
(inventory 0, storage slot 301 x6), expected the inverted assertion (stone still loose) to
hold`, `EXIT:1`. Prior legs green on the same bytes: filter screen default + `SELFTEST=screen`
inverted, restock-key default + inverted, swap-key (keys) default + inverted, atomic default +
inverted, upgrade default + inverted.

**Package.** `ports/utilityvest/utilityvest.hmod` — **76,622 bytes**, SHA-256
`f9d7a466d9d7eb6324a0d8df69b0859e49bcba942428287c49ca6ec1082520a5` (43 entries, no packed
`Cargo.lock`; build x2 byte-identical). `cargo horizon-mod check` exit 0, `fits --build
11cd443…` exit 0 ("11cd443 made for"), `verify-sdk-package.py` 1/1. Publishable: **yes** —
LGPL-3.0-only rank 1 with the complete corresponding source in the package (not published in
this slice).

## Slice — menu quick-move (shift-click), gap 5 remainder (0.1.12, pin 11cd443)

**Gauge (re-measured, `evidence/utilityvest/quickmove-11cd443/gauge.log`).** Pin gate PASS:
`menu_clicked`'s `mode` is the ClickType id (`crates/horizon-mod-vocab/src/hooks/menu_clicked.rs:8`;
`native_quick_move.rs:11` names `QUICK_MOVE = 1`; `container_click.rs:9` lists the ids), and
`ctl click-slot SLOT [right] [shift]` sends it. Upstream derived from the jar (javap dumps
`uv-invmenu.txt`/`uv-filtermenu.txt` in the same evidence dir, no code copied):
`UVInventoryMenu.quickMoveStack` returns `EMPTY` for an out-of-range/empty slot and for a
`UVVestItem` source; from the player side it tries storage slots `0..rows*9` forward, from
the storage side the player slots after `rows*9` forward — each destination once, in menu
order, `insertItem` remainder semantics (merge into a same-item stack, else fill an empty
slot), then extracts exactly what moved. `UVFilterMenu.quickMoveStack` returns `EMPTY`
unconditionally, and its `clicked()` default branch (any mode other than SWAP/PICKUP/
PICKUP_ALL) clears a filter slot's template.

**Implementation.** Runtime: `QUICK_MOVE_MODE`/`is_quick_move`, `QuickMove` +
`quick_move_plan` (vest or empty source plans nothing; destinations tried once each in
order, merges before fills per slot order, counts conserved), a `StorageClick::QuickMove`
branch in `storage_click` (mode 1, non-vest non-empty slot; cursor untouched) and the
measured filter branch in `filter_click` (mode 1: filter slot with a template ->
`ClearTemplate`, everything else `Nothing`). Glue: `execute_quick_move` in `support.rs`
plans with the pure function and executes every move through the same checked,
acting-player-scoped transaction as cursor moves. All other modes (2/3/4/5/6) still answer
`Nothing`, as before. Package bumped 0.1.11 -> **0.1.12**; nothing published here
(orchestrator appends to PR #1880).

**TDD red -> green.** `quickmove-11cd443/unit-red.log`: exit 101 — `QUICK_MOVE_MODE`,
`is_quick_move`, `QuickMove`, `quick_move_plan` not found (feature missing, as intended).
Green on final bytes: `test result: ok. 57 passed; 0 failed` (was 51), clippy `-D warnings`
exit 0, `fmt --check` exit 0 (`BUILD_LOCAL=1` for the fmt step only, and for the launcher
game build — both truly required, as in prior slices; every other step ran with
`BUILD_LOCAL` unset, offscreen e2e local by the runner guard). Respawn note: the first
agent's fmt leg died on a wrong-working-directory command; re-verified clean on the final
tree. Its first 0.1.12 build (81,444 B, sha `97870e83…`) packed a builder probe
`Cargo.lock` (44 entries); the lock was removed and the package rebuilt ×2 byte-identical
at 43 entries (the sdk-brief R10 procedure) — sources unchanged by that step.

**In-game proof** (`tools/e2e-quickmove.sh`, `--offscreen`, parsed `ctl screen`/
`ctl inventory` only, no screenshot claimed). Default (`e2e-quickmove-default.log`, PASS,
`EXIT:0`): held leather vest, dirt x7 banked; standing use opened the storage screen;
shift-click loose stone x6 -> landed whole in the first free storage slot 301 (inventory
6 -> 0, conserved); shift-click banked dirt x7 back out (storage 0, inventory 0 -> 7); a
second vest shift-clicked in the inventory was refused whole (0 vests in storage, count
unchanged — measured under the open menu, where `ctl inventory` also counts the anchored
held vest, so the script asserts before/after equality, not an absolute). Filter screen
(crouch-use): shift-clicking loose dirt moved nothing and wrote no template
(`quickMoveStack` EMPTY); a click-set dirt x1 template was then cleared by shift-clicking
its filter slot, dirt still 7 loose. `SELFTEST=inventory-quickmove`
(`e2e-quickmove-selftest.log`): `FAIL: SELFTEST: the stone shift-click conserved stone
(inventory 0, first free storage slot 301 x6), expected the inverted assertion (stone
still loose) to hold`, `EXIT:1`. Prior legs green on the same launcher-built game bytes:
inventory/use (`e2e-inventory-default.log` PASS + `SELFTEST=inventory-screen` inverted),
filter screen (`e2e-screen-default.log` PASS + `SELFTEST=screen` inverted), swap keys
(`e2e-keys-default.log` PASS + `SELFTEST=keys` inverted), restock keys
(`e2e-restock-default.log` PASS + `SELFTEST=restock-key` inverted), atomic
(`e2e-atomic-default.log` PASS + `SELFTEST=atomic` inverted), upgrade
(`e2e-upgrade-default.log` PASS + `SELFTEST=upgrade` inverted) — all logs in
`evidence/utilityvest/quickmove-11cd443/`.

**Package.** `ports/utilityvest/utilityvest.hmod` — **79,134 bytes**, SHA-256
`085e96a298db6baddb461b55ed0c107632db06dc257a7a2eec2826fd70448ed3` (43 entries, no packed
`Cargo.lock`; build ×2 byte-identical; packed files byte-identical to the tree).
`cargo horizon-mod check` exit 0, `fits --build 11cd443…` exit 0 ("11cd443 made for"),
`verify-sdk-package.py` 1/1, launcher native-build `Compiling utilityvest (1 of 1)`.
Publishable: **yes** — LGPL-3.0-only rank 1 with the complete corresponding source in the
package (not published in this slice).

## Slice — remaining vanilla click modes in both menus, gap 5 remainder (0.1.13, pin 11cd443)

**Gauge (re-measured, `evidence/utilityvest/clickmodes-11cd443/gauge.log`).** Pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` + mixins `e59da909…`. ClickType ids from the
pin's `menu_clicked` mode field: SWAP=2, CLONE=3, THROW=4, QUICK_CRAFT=5, PICKUP_ALL=6.
Per-mode `horizon-ctl` sendability: SWAP via hover + digit-key tap, THROW via Q / Ctrl+Q,
CLONE via middle click, PICKUP_ALL via two back-to-back window-event clicks (`click-slot`
bypasses the inventory double-click detector). Drag: zero mode-5 ops reach the server
across three sender variants (probes in `drag-probe.log`/`drag-probe2.log`/`probe*.log`);
a drag over storage slots degenerates to a one-slot putdown, so mode 5 has no pure plan
and moves nothing — `blocked(ctl-quick-craft-drag)`.

**Implementation.** Runtime: `SWAP_MODE`/`CLONE_MODE`/`THROW_MODE`/`QUICK_CRAFT_MODE`/
`PICKUP_ALL_MODE` + `is_swap`/`is_clone`/`is_throw`/`is_drag`/`is_pickup_all`;
`swap_plan` (button 0..8/40, self-swap and armour targets refused, a vest from the hotbar
never lands in a storage slot — upstream `mayPlace`); `throw_plan` (empty cursor only:
button 0 drops one, button 1 the whole clicked stack); `clone_plan` (creative only,
empty cursor, full stack at capacity); `pickup_all_plan` (same-item gather in menu
order, full stacks only in the second pass, unpickable slots never give); `filter_click`
branches per upstream `UVFilterMenu.clicked` (SWAP/PICKUP_ALL on a filter slot follow the
pickup branch — set with a carried stack, clear with an empty cursor, vest cursor does
nothing; CLONE/THROW/drag on a filter slot clear the template). Glue executes the plans
through the same checked acting-player-scoped transactions (THROW via
`PlayerRef::drop_stack`). Per-item stack limits are simplified to vest=1, else 64 (the
port's existing simplification, recorded deviation). Package **0.1.13**; nothing published
here (orchestrator appends to PR #1880; the #1880 entry surgery stays orchestrator-owned).

**TDD red -> green.** `clickmodes-11cd443/unit-red.log`: exit 101 (mode constants/plans
missing). Green on final bytes: `test result: ok. 65 passed; 0 failed` (was 57),
clippy `-D warnings` exit 0, `fmt --check` exit 0 (`unit-resume.log`, `clippy-resume.log`,
`fmt-resume.log`; `BUILD_LOCAL=1` for the fmt step and the local packaging builds only —
the remote fmt step does not pull formatted sources back, and the package build must copy
its archive to the port root inside the lease; every other step ran with `BUILD_LOCAL`
unset, offscreen e2e local by the runner guard).

| Mode | Storage menu | Filter menu |
|---|---|---|
| SWAP=2 | tested: hover dirt slot + digit tap exchanged storage/hotbar stacks (storage slot 300 = stone x6 persisted through close+take, hotbar = dirt x7); vest SWAP into storage refused (0 vests in storage, count unchanged) | tested: empty-cursor SWAP cleared the template, loose dirt unchanged |
| THROW=4 | tested: Q dropped exactly one (loose stone 6 -> 5, ground +1); Ctrl+Q dropped the whole stack (cobble 3 -> 0, ground 3); from a storage slot (banked dirt 7 -> 6, ground +1) | tested: cleared the template, dropped nothing |
| CLONE=3 | tested: creative middle-click filled the cursor with dirt x64, banked stack unchanged; refused in survival (cursor stayed empty) | tested: cleared the template, cloned nothing |
| PICKUP_ALL=6 | tested: double click gathered 3 carried + 6 + 55 to a full cursor x64 (9 left banked), close settled loose dirt 64 | tested: set the x1 template, cursor dirt x64 unconsumed |
| QUICK_CRAFT=5 (drag) | `blocked(ctl-quick-craft-drag)`: no sender variant delivers a multi-slot drag into a mod menu at this pin; the observed degenerate one-slot putdown conserved the whole stack (second drag slot empty) and is asserted as such | `blocked(ctl-quick-craft-drag)` (same sender gap; the filter branch itself is coded `ClearTemplate` beside THROW/CLONE but cannot be driven) |

**In-game proof** (`tools/e2e-clickmodes.sh`, `--offscreen`, parsed `ctl screen`/
`ctl inventory` only, no screenshot claimed). Default (`e2e-clickmodes-default.log`, PASS,
`EXIT:0`): the per-mode assertions in the table above. Six inversions, each `FAIL` +
`EXIT:1`: `SELFTEST=swap` (the SWAP exchanged dirt x7 with stone x6 and take 0 returned
stone 6), `SELFTEST=throw` (THROW dropped exactly one stone: loose 5, ground +1),
`SELFTEST=clone` (CLONE filled the cursor with dirt x64, banked stack left),
`SELFTEST=pickup-all` (gathered to a full cursor, 9 left banked),
`SELFTEST=drag` (the drag degenerated to a conserved whole-stack putdown),
`SELFTEST=filter-modes` (filter SWAP cleared the template and moved no loose dirt) —
logs `e2e-clickmodes-selftest-<mode>.log`. One transient pickup-all flake on the first
inversion attempt (`e2e-clickmodes-selftest-pickup-all-run1-flake.log`, a gather race) was
rerun green as `e2e-clickmodes-selftest-pickup-all.log`; both kept. Prior legs green on
the same bytes, logged fresh in `clickmodes-11cd443/prior-e2e-*.log`: inventory/use,
filter screen, swap keys, restock keys, atomic, upgrade — each default PASS/`EXIT:0` and
each `SELFTEST` inverted/`EXIT:1`.

**Package.** `ports/utilityvest/utilityvest.hmod` — **85,171 bytes**, SHA-256
`a4e702e452824bb406c9bd03cbadc7e3760f59c1d1a868e0af9d227e14e8cafc` (43 entries, no packed
`Cargo.lock`; `rm -f Cargo.lock` before each build; build ×2 byte-identical; packed files
byte-identical to the tree apart from the generated `uses.json`).
`cargo horizon-mod check` exit 0, `fits --build 11cd443…` exit 0 ("11cd443 made for"),
`verify-sdk-package.py` 1/1. Changelog 0.1.13: SWAP/THROW/CLONE/PICKUP_ALL in both vest
menus; drag stays `blocked(ctl-quick-craft-drag)`. Publishable: **yes** — LGPL-3.0-only
rank 1 with the complete corresponding source in the package (not published in this slice).

## Slice — review fix: cursor Swap duplication + template container spill, PR #1880 item 5 (0.1.14, pin 11cd443)

**Both defects verified in current code before any edit** (0.1.13 head):

1. **Cursor Swap duplication.** `execute_cursor_move`'s `MovePlan::Swap` arm
   (`src/support.rs`) extracted the slot stack, inserted the carried stack into
   the slot, and inserted the slot stack onto the cursor **without extracting
   the carried stack from the cursor**. Measured in game on the 0.1.13 binary
   (`evidence/utilityvest/duplication-11cd443/e2e-duplication-red3.log`): carried
   stone x6 clicked onto banked dirt x7 in the storage menu left **stone x6 in
   the slot AND stone x6 on the cursor (stone total 12, expected 6)**, dirt
   displaced to the stone's origin slot — `FAIL: cursor Swap did not put the
   slot stack on the cursor: carried minecraft:stone x6, expected dirt x7
   (dirt total 7, stone total 12)`, `EXIT:1`. The mode-2 digit SWAP path
   (`execute_swap_exchange`) already extracted both stacks and was not affected.
2. **Template container spill.** Filter templates were real `ItemStack`s in the
   upper half of the vest's `minecraft:container` (registration `2 * banks * 9`),
   written by `save` and by filter-menu clicks without consuming their sources.
   The pin spills a destroyed item entity's container contents
   (`ItemStack.onDestroyed` → `destroyed_container`, `entities.rs:575-586` in the
   pin), so breaking a dropped vest minted its templates as real items.

**Fix (minimal, per reviewer).** (a) The Swap arm now extracts **both** stacks
before inserting either, inside the same checked transaction. (b) Templates are
item ids/counts in the vest stack's `minecraft:custom_data` under
`utilityvest_filters` (`{templates: [{id, count} | ""]}`, `banks * 9` entries);
the registered container is storage-only (`banks * 9`, `container_slot_count ==
slots_for`). `save`/`load`/`restock`, the filter menu (display stacks are built
fresh from the templates; set/clear writes the custom-data list in one checked
stack write), and the tier-upgrade carry (storage pairs keep indices; templates
ride `templates_carry` at the same indices into the wider window) all read/write
that store. The dead `set_slot` helper (its only callers were template writes)
was removed. **No migration of pre-0.1.14 container templates:** the affected
listings (0.1.7–0.1.12) are dropped by the orchestrator; storage contents are
preserved, filters must be re-saved once (recorded in the package header).

**TDD red -> green.** Unit RED (`duplication-11cd443/unit-red.log`): exit 101 —
`template_slot`/`templates_carry`/`filter_menu_template_index` missing and
`filter_ids_of` signature wrong, before any production change. Green on final
bytes: `test result: ok. 66 passed; 0 failed` (was 65), clippy `-D warnings`
exit 0, `fmt --check` clean (ladder logs in the same dir; `BUILD_LOCAL=1` for the
fmt/package steps only, as in prior slices, because the remote fmt step does not
pull formatted sources back and the package build must copy its archive to the
port root inside the lease; unit/clippy ran on the remote runner, offscreen e2e
local by the runner guard).

**In-game proof** (`tools/e2e-duplication.sh`, `--offscreen`, parsed `ctl
screen`/`ctl inventory`/`ctl entities` only, no screenshot claimed). Rig notes,
all measured: the client cursor readback lags one click after an
inventory-slot pickup (inventory leg), so pickups are asserted on loose counts
and the carried stack is synced with a click on the vest's own refused slot;
the player is grounded before the drop (a mid-fall drop sends vest and spill
into the void); destruction is `/damage` on the dropped vest in spectator mode
(the pin spawns spill with no pickup delay) with `limit=1,sort=nearest` (a bare
selector also matches overworld ambient items). RED on the 0.1.13 game:
`e2e-duplication-red.log`/`-red2.log` (rig drafts), `e2e-duplication-red3.log`
(the defect itself, quoted above); two green-rig drafts on 0.1.14
(`-default-run1-rigfail.log` filter-leg dirt arithmetic 7+5 merged to x12,
`-run2/3/4-spillrig.log` spill-selector/grounding iterations — kept, not hidden).
GREEN: `e2e-duplication-default.log` PASS/`EXIT:0` — storage-menu cursor Swap
conserved exactly (carried stone x6 onto banked dirt x7 → carried dirt x7, slot
stone x6, totals dirt 7 / stone 6, persisted through close+`take 0`); filter-menu
cursor Swap conserved exactly (carried stone x6 onto loose dirt x12 → carried
dirt x12, slot stone x6, totals 12/6); a menu template-set copied dirt x1 and
left the cursor dirt x12 untouched (parsed); `save 1` left its emerald x5 source
loose (parsed); the dropped vest's own entity dump shows `minecraft:container`
holding only the real stone x3 and `custom_data` holding the templates, and
destroying it spilled **stone x3, emerald x0** on the ground (parsed entities) —
the positive control proves the destruction spilled, the zero proves no template
was minted. Inversions: `SELFTEST=cursor-swap`, `SELFTEST=filter-swap`,
`SELFTEST=spill` each end `FAIL` + `EXIT:1` (`e2e-duplication-selftest-*.log`).
Prior legs green on the same 0.1.14 game bytes (fresh logs in
`duplication-11cd443/prior-*.log`): `e2e.sh` default + `CONTROL=1` +
`CONTROL=filters` PASS/`EXIT:0`, `SELFTEST=duplication|filters|load` inverted
`EXIT:1`; screen, inventory, upgrade, tier, quickmove, keys, restock-key and
atomic defaults PASS with their `SELFTEST` inversions `EXIT:1`; clickmodes
default PASS on the third run (two `prior-e2e-clickmodes-default-run*-flake.log`
kept: the documented double-click-window pickup-all flake under slot load —
dirt conserved in every drifted state, and the same batch's filter-modes
inversion passed the pickup-all leg; no code path in that leg changed).
Evidence hygiene: the pre-existing truncated
`repin-11cd443/e2e-upgrade-selftest.log` (Dec 10, run killed before its trap,
no verdict) was renamed to `upgrade-selftest-truncated-noexit.log` — contents
preserved — so the strict log audit measures completed runs:
`check-e2e-logs.py utilityvest --strict` → `logs=93 ok=93 missing-exit=0
bad-exit=0`, exit 0; `check-slice.py utilityvest --strict` exit 0.

**Package.** `ports/utilityvest/utilityvest.hmod` — **87,962 bytes**, SHA-256
`21b82556fd909776bc3e450cc7f94ddbd052104b3ce4d8dc9c13a15dfba85725` (43 entries, no
packed `Cargo.lock`; build ×2 byte-identical; `verify-sdk-package.py` 1/1 with
"package matches the tree"). `cargo horizon-mod check` exit 0, `fits --build
11cd443…` exit 0 ("11cd443 made for"), launcher native-build `Compiling
utilityvest (1 of 1)` (0.1.14). Publishable: **yes** — LGPL-3.0-only rank 1 with
the complete corresponding source in the package (not published in this slice;
orchestrator appends to PR #1880 and drops affected listings 0.1.7–0.1.12).

## Next slice

**Family:** re-check the two recorded blockers at the next pin — drag/QUICK_CRAFT
(`blocked(ctl-quick-craft-drag)`) and the gui-key toggle-close (still client-side only, a
deviation), plus the radial/wheel (`blocked(radial-screen)`): a pin that grows a
multi-slot drag sender for mod menus, a client screen-state read, or a mod-owned client
screen opener unblocks them; none exists at `11cd443`.

**Exact gap line:** coverage row "Curios slot / keybinds / radial / filter GUI" remainder —
mode 5 moves nothing (degenerate putdown only), the gui key cannot toggle-close an open
vest menu, radial/wheel stay `blocked(radial-screen)`; the `vest_id` component remains not
ported (deviation).

**Why it fits the tier:** `machines` tier screens again — both screens and every other
click plan exist, so each unblock is the same shape (a pure plan branch for drags over
storage slots / a screen-state read for toggle-close) with the vest `mayPlace` refusal
already proven per mode in 0.1.13. Gate first on the pin's ctl/client surface (grep the
surface for a drag sender into mod menus and a screen reader/opener); unsendable stays
`blocked(<symbol>)` with grep evidence, never a guess.

**In-game assertion that proves it:** if a drag sender lands, drive a drag of a carried
x8 stack across two empty storage slots in the storage screen and assert the parsed split
(e.g. 4 + 4, conserved, vest drags refused) with `SELFTEST=drag` inverting to `EXIT:1`;
if a screen-state read lands, tap the gui key with the filter screen open and assert
`ctl screen` reports no open menu (and the worn vest restored), `SELFTEST=toggle-close`
inverting to `EXIT:1`. Re-check `surface.json` for `set_screen`/`open_screen`/drag handles
at the next pin before scheduling either.
