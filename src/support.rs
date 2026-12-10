//! Game-side glue for the Utility Vest.
//!
//! [`crate::runtime`] holds every rule; this module is the only one that reads the game and writes
//! it back. The vest is used from the player's main hand (upstream `UVVestReference.fromHand`),
//! its nine-slot banks live in the item's container component (the pin's `item_container`
//! provider), and the body equipment slot (41) is written through `PlayerRef::set_inventory_slot`
//! to prove the wearable surface the pin exposes.
//!
//! Upstream's keybinds are client-side listen hooks here; the server actions are therefore
//! exposed as `/utilityvest ...` commands, which the dispatcher delivers to `run_mod_command`
//! (recorded as a deviation in `notes.md`).

use std::collections::{BTreeMap, BTreeSet};

use mod_api::{
    Command, CommandArgumentValue, CommandInvocation, CommandSource, Flow, Host, HostTransaction,
    ItemPlace, ItemResource, ItemStack, PlayerRef, RegisterCommandsEvent, Registrar,
    RunModCommandEvent, ServerHost, Text, Transaction,
};

use crate::runtime::{
    BANKS, HOTBAR_SLOTS, Move, SlotStack, VEST_IDS, can_receive, container_slot_count,
    filter_ids_of, is_vest, load_plan, restock_plan, save_plan, slots_for, storage_half_of,
    swap_index,
};

/// The player body equipment slot in `inventory_slots` numbering (`PlayerRef::set_inventory_slot`).
const BODY_SLOT: u32 = 41;

/// Declare each vest item's container: two `banks * 9` handlers (filters then storage),
/// copied from upstream `UVRegistry`'s `maxBanks` (1 to 5). The pin registers one item
/// container provider per item and the game reads its first slot count, so the two
/// upstream `ComponentItemHandler`s are two disjoint halves of that one registration.
pub fn declare(r: &mut dyn Registrar) {
    for id in VEST_IDS {
        let key = r.item_key(id);
        r.item_container(&key, move |_: &dyn Host| container_slot_count(id));
    }
}

/// The `/utilityvest` usages, all at permission level 0 so a player can drive them in game.
pub fn register_commands(event: &mut RegisterCommandsEvent<'_>) {
    for usage in [
        "utilityvest wear",
        "utilityvest remove",
        "utilityvest store <slot:integer>",
        "utilityvest take <slot:integer>",
        "utilityvest save <bank:integer>",
        "utilityvest load <bank:integer>",
        "utilityvest restock",
        "utilityvest swap <slot:integer>",
    ] {
        event.commands.push(Command::op(usage, 0));
    }
}

/// The canonical line of a parsed invocation (literals plus validated arguments).
fn command_words(invocation: &CommandInvocation) -> Vec<String> {
    let mut words = invocation.literals.clone();
    for argument in &invocation.arguments {
        match &argument.value {
            CommandArgumentValue::String(text) => words.push(text.clone()),
            CommandArgumentValue::Integer(value) => words.push(value.to_string()),
            _ => {}
        }
    }
    words
}

/// Dispatch one parsed `/utilityvest` line, answering the player with the parsed result.
pub fn run(host: &mut dyn ServerHost, event: &mut RunModCommandEvent<'_>) -> Flow {
    let words = command_words(event.command);
    if words.first().map(String::as_str) != Some("utilityvest") {
        return Flow::Continue;
    }
    let CommandSource::Player { player, .. } = event.source else {
        return Flow::Continue;
    };
    let player = *player;
    // Fail closed on a stale or unavailable acting player, before any dispatch: the
    // command's own level is 0 (a personal vest is every player's own), so the
    // authorization for a transfer is that the acting player is available *now* and
    // the vest it acts on sits in that player's own inventory (checked again
    // immediately before each write, in `acting_vest_ok`).
    if !player_available(host, player) {
        let _ = player.tell(host, Text::literal("unavailable player"));
        return Flow::Cancel;
    }
    let action = words.get(1).map(String::as_str).unwrap_or_default();
    let argument = words
        .get(2)
        .and_then(|word| word.parse::<i32>().ok())
        .unwrap_or(-1);
    let answer = match (action, argument) {
        ("wear", _) => wear(host, player),
        ("remove", _) => remove(host, player),
        ("store", slot) if slot >= 0 => store(host, player, slot as u32),
        ("take", slot) if slot >= 0 => take(host, player, slot as usize),
        ("save", bank) if bank > 0 => save(host, player, bank as u8),
        ("load", bank) if bank > 0 => load(host, player, bank as u8),
        ("restock", _) => restock(host, player),
        ("swap", slot) if slot == -1 || slot >= 0 => swap(host, player, usize::try_from(slot).ok()),
        _ => return Flow::Continue,
    };
    let _ = player.tell(host, Text::literal(answer));
    Flow::Cancel
}

/// Whether the acting player is available to authorize a write right now. A stale or
/// unavailable player handle answers `None` and every transfer fails closed.
fn player_available(host: &dyn Host, player: PlayerRef) -> bool {
    player.permission_level(host).is_some()
}

/// Whether `place` is still the acting player's own vest, checked immediately before
/// a transaction writes: the place must be that player's slot and still hold a vest.
/// This scopes every transfer to the acting player — a second player acting on their
/// own inventory can never name (let alone move) this player's vest through it.
fn acting_vest_ok(host: &mut dyn ServerHost, player: PlayerRef, place: &ItemPlace) -> bool {
    if !player_available(host, player) {
        return false;
    }
    let ItemPlace::PlayerSlot { player: owner, .. } = place else {
        return false;
    };
    if *owner != player.uuid() {
        return false;
    }
    place
        .stack(host)
        .is_some_and(|stack| is_vest(&stack.item().id(&*host)))
}

/// The acting player's main inventory (slots 0..36) as plain stacks, `None` padding
/// empty slots — the snapshot the pure receiving-capacity rules read.
fn main_snapshot(host: &dyn Host, player: PlayerRef) -> Vec<Option<SlotStack>> {
    let mut slots: Vec<Option<SlotStack>> = vec![None; 36];
    if let Some(inventory) = player.inventory_slots(host) {
        for (slot, stack) in inventory {
            if slot < 36 {
                slots[slot as usize] = Some(SlotStack {
                    item: stack.item().id(host),
                    count: stack.count(),
                });
            }
        }
    }
    slots
}

/// The place of the vest in the player's selected hotbar slot, if that stack is a vest.
fn held_vest(host: &dyn Host, player: PlayerRef) -> Option<ItemPlace> {
    let selected = player.selected_slot(host)?;
    let (slot, stack) = player
        .inventory_slots(host)?
        .into_iter()
        .find(|(slot, _)| *slot as usize == selected)?;
    if !is_vest(&stack.item().id(host)) {
        return None;
    }
    Some(ItemPlace::PlayerSlot {
        player: player.uuid(),
        slot: slot as i32,
    })
}

/// The place of a vest the player can act on: the selected held stack first, then a worn
/// vest anchored in a free main slot (the pin has no `ItemPlace` for body slot 41). The
/// returned anchor must be restored after the writes so the moved container travels with
/// the stack back into the body slot.
fn placed_vest(host: &mut dyn ServerHost, player: PlayerRef) -> Option<(ItemPlace, Option<u32>)> {
    if let Some(place) = held_vest(&*host, player) {
        return Some((place, None));
    }
    let inventory = player.inventory_slots(host)?;
    let worn = inventory
        .iter()
        .find(|(slot, _)| *slot == BODY_SLOT)
        .map(|(_, stack)| stack.clone())
        .filter(|stack| is_vest(&stack.item().id(&*host)))?;
    if !player_available(host, player) {
        return None;
    }
    let selected = player.selected_slot(host).unwrap_or(0) as u32;
    let occupied: BTreeSet<u32> = inventory.iter().map(|(slot, _)| *slot).collect();
    let free = (0..36).find(|slot| !occupied.contains(slot) && *slot != selected)?;
    // Write the anchor slot first and clear the body slot second, so a failed write
    // never strands the vest nowhere; on the second failure the anchor copy is undone.
    if player.set_inventory_slot(host, free, Some(worn)).is_err() {
        return None;
    }
    if player.set_inventory_slot(host, BODY_SLOT, None).is_err() {
        let _ = player.set_inventory_slot(host, free, None);
        return None;
    }
    Some((
        ItemPlace::PlayerSlot {
            player: player.uuid(),
            slot: free as i32,
        },
        Some(free),
    ))
}

/// Put an anchored vest back into the body slot, carrying the *current* stack (its
/// component was mutated by the action, so the pre-action clone would lose the writes).
fn finish_worn(host: &mut dyn ServerHost, player: PlayerRef, anchor: Option<u32>) {
    if let Some(free) = anchor {
        restore_worn_vest(host, player, free);
    }
}

/// The item id and bank count of the vest at `place`.
fn vest_at(host: &mut dyn ServerHost, place: &ItemPlace) -> Option<(String, u8)> {
    let stack = place.stack(host)?;
    let id = stack.item().id(&*host);
    let tier = VEST_IDS.iter().position(|vest| *vest == id)?;
    Some((id, BANKS[tier]))
}

/// One slot of the vest item's container.
fn nest(place: &ItemPlace, slot: usize) -> ItemPlace {
    ItemPlace::Nested {
        parent: Box::new(place.clone()),
        slot,
    }
}

/// Read `slots` nested container slots as plain `(item id, count)` stacks. Used both for
/// the lower (storage) half and, with the full slot count, for the whole container.
fn read_slots(
    host: &mut dyn ServerHost,
    place: &ItemPlace,
    slots: usize,
) -> Vec<Option<SlotStack>> {
    (0..slots)
        .map(|index| {
            nest(place, index).stack(host).map(|stack| SlotStack {
                item: stack.item().id(&*host),
                count: stack.count(),
            })
        })
        .collect()
}

/// Set one container slot to `stack` (empty clears it), inside `tx`. Returns whether
/// the slot now holds exactly `stack`: a partial extract or insert is a failure the
/// caller must abort the whole transaction on, never a silent partial write.
fn set_slot(
    host: &mut dyn ServerHost,
    tx: &Transaction,
    place: &ItemPlace,
    slot: usize,
    stack: Option<&ItemStack>,
) -> bool {
    let place = nest(place, slot);
    if let Some(current) = place.stack(host) {
        let resource = ItemResource::of(&current);
        if place.extract(host, tx, &resource, current.count()) != current.count() {
            return false;
        }
    }
    if let Some(stack) = stack
        && place.insert(host, tx, &ItemResource::of(stack), stack.count()) != stack.count()
    {
        return false;
    }
    true
}

/// Read the player's nine hotbar stacks (slot order 0..9) as owned stacks.
fn hotbar_stacks(host: &dyn Host, player: PlayerRef) -> Vec<Option<ItemStack>> {
    let inventory = player.inventory_slots(host).unwrap_or_default();
    (0..HOTBAR_SLOTS)
        .map(|slot| {
            inventory
                .iter()
                .find(|(index, _)| *index as usize == slot)
                .map(|(_, stack)| stack.clone())
        })
        .collect()
}

/// Apply pure restock moves to the real vest and inventory, atomically. Returns the count that
/// actually went into the vest (the world is the source of truth, the plan only proposes).
fn apply_moves(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    place: &ItemPlace,
    inventory: &[(u32, ItemStack)],
    moves: &[Move],
) -> u32 {
    if !acting_vest_ok(host, player, place) {
        return 0;
    }
    let mut taken: BTreeMap<u32, u32> = BTreeMap::new();
    let result = host.transaction(|host, tx| {
        if !acting_vest_ok(host, player, place) {
            return Err(());
        }
        for movement in moves {
            let Some((_, stack)) = inventory
                .iter()
                .find(|(slot, _)| *slot == movement.inv_slot)
            else {
                continue;
            };
            let resource = ItemResource::of(stack);
            let went = nest(place, movement.vest_slot).insert(host, tx, &resource, movement.count);
            if went > 0 {
                *taken.entry(movement.inv_slot).or_default() += went;
            }
        }
        for (slot, amount) in &taken {
            let Some((_, stack)) = inventory.iter().find(|(index, _)| index == slot) else {
                continue;
            };
            let mut left = stack.clone();
            let count = left.count();
            let _ = left.set_count(count.saturating_sub(*amount));
            // Checked: an unchecked failure here would leave the source stack in place
            // while the vest already holds its copy — a minted duplicate.
            if player
                .set_inventory_slot(host, *slot, (count > *amount).then_some(left))
                .is_err()
            {
                return Err(());
            }
        }
        Ok::<(), ()>(())
    });
    if result.is_err() {
        return 0;
    }
    taken.values().sum()
}

/// Move the held vest into the body equipment slot, swapping out whatever it held.
/// Both writes are checked and the first is rolled back if the second fails, so a
/// failed wear neither duplicates the vest (written to the body but not cleared from
/// its slot) nor loses the stack it displaced.
pub fn wear(host: &mut dyn ServerHost, player: PlayerRef) -> String {
    if !player_available(host, player) {
        return "unavailable player".to_owned();
    }
    let Some(slots) = player.inventory_slots(host) else {
        return "no inventory".to_owned();
    };
    let Some((from, vest)) = slots
        .iter()
        .find(|(_, stack)| is_vest(&stack.item().id(&*host)))
        .cloned()
    else {
        return "no vest held or carried".to_owned();
    };
    let worn = slots
        .iter()
        .find(|(slot, _)| *slot == BODY_SLOT)
        .map(|(_, stack)| stack.clone());
    if player
        .set_inventory_slot(host, BODY_SLOT, Some(vest.clone()))
        .is_err()
    {
        return "wear failed: nothing moved".to_owned();
    }
    if player.set_inventory_slot(host, from, worn.clone()).is_err() {
        let _ = player.set_inventory_slot(host, BODY_SLOT, worn);
        return "wear failed: nothing moved".to_owned();
    }
    format!("worn vest in body slot {BODY_SLOT}")
}

/// Move the body-slot vest back into the player's selected hotbar slot, swapping with
/// whatever that slot holds (never overwriting it — the occupant goes to the body
/// slot, so `remove` conserves both stacks, and a failed second write rolls the
/// first back).
pub fn remove(host: &mut dyn ServerHost, player: PlayerRef) -> String {
    if !player_available(host, player) {
        return "unavailable player".to_owned();
    }
    let inventory = player.inventory_slots(host).unwrap_or_default();
    let worn = inventory
        .iter()
        .find(|(slot, _)| *slot == BODY_SLOT)
        .map(|(_, stack)| stack.clone());
    let Some(worn) = worn else {
        return "body slot empty".to_owned();
    };
    if !is_vest(&worn.item().id(&*host)) {
        return "body slot is not a vest".to_owned();
    }
    let destination = player.selected_slot(host).unwrap_or(0) as u32;
    let occupant = inventory
        .iter()
        .find(|(slot, _)| *slot == destination)
        .map(|(_, stack)| stack.clone());
    if player
        .set_inventory_slot(host, destination, Some(worn))
        .is_err()
    {
        return "remove failed: nothing moved".to_owned();
    }
    if player
        .set_inventory_slot(host, BODY_SLOT, occupant.clone())
        .is_err()
    {
        let _ = player.set_inventory_slot(host, destination, occupant);
        return "remove failed: nothing moved".to_owned();
    }
    format!("removed vest to slot {destination}")
}

/// Insert an inventory stack into the held vest (upstream `insertWithOverflow`).
pub fn store(host: &mut dyn ServerHost, player: PlayerRef, slot: u32) -> String {
    let Some(place) = held_vest(host, player) else {
        return "hold a vest".to_owned();
    };
    let Some((id, banks)) = vest_at(host, &place) else {
        return "hold a vest".to_owned();
    };
    let Some(inventory) = player.inventory_slots(host) else {
        return "no inventory".to_owned();
    };
    let Some((_, stack)) = inventory.iter().find(|(index, _)| *index == slot) else {
        return format!("slot {slot} empty");
    };
    let current = read_slots(host, &place, slots_for(&id).unwrap_or(0) as usize);
    let plain = [(
        slot,
        SlotStack::new(&stack.item().id(&*host), stack.count()),
    )];
    let moves = restock_plan(&plain, &[], &current);
    let moved = apply_moves(host, player, &place, &inventory, &moves);
    format!("stored {moved} from slot {slot} in {banks} bank(s)")
}

/// Extract one vest container slot into the player's inventory.
pub fn take(host: &mut dyn ServerHost, player: PlayerRef, slot: usize) -> String {
    let Some(place) = held_vest(host, player) else {
        return "hold a vest".to_owned();
    };
    let Some((id, _)) = vest_at(host, &place) else {
        return "hold a vest".to_owned();
    };
    let total = slots_for(&id).unwrap_or(0) as usize;
    if slot >= total {
        return format!("slot {slot} out of range (0..{total})");
    }
    let target = nest(&place, slot);
    let Some(stack) = target.stack(host) else {
        return format!("slot {slot} empty");
    };
    let count = stack.count();
    // All-or-nothing, checked before anything is extracted (#1880 items 3+4): the
    // acting player's main inventory must be able to receive the whole stack. The
    // old code extracted in a transaction and gave *after* it committed, so a full
    // inventory stranded the extracted stack on the ground (or lost it on a give
    // refusal) while reporting the pre-extract count as taken.
    let incoming = [SlotStack::new(&stack.item().id(&*host), count)];
    if !can_receive(&main_snapshot(host, player), &incoming) {
        return format!(
            "take refused: inventory cannot receive {count}, vest slot {slot} unchanged"
        );
    }
    if !acting_vest_ok(host, player, &place) {
        return "unavailable player".to_owned();
    }
    // One transaction now carries both halves: the extract (checked against the
    // count actually removed) and the give (an abort restores the extract), and the
    // reply reports the count the transaction actually removed.
    let result = host.transaction(|host, tx| {
        if !acting_vest_ok(host, player, &place) {
            return Err(());
        }
        let resource = ItemResource::of(&stack);
        if target.extract(host, tx, &resource, count) != count {
            return Err(());
        }
        player.give_stack(host, stack.clone()).map_err(|_| ())?;
        Ok::<u32, ()>(count)
    });
    match result {
        Ok(removed) => format!("took {removed} from vest slot {slot}"),
        Err(()) => "take failed: nothing moved".to_owned(),
    }
}

/// Copy the player's hotbar into one bank of the vest's **filter handler** (upstream
/// `saveHotbar`). Templates are match-only: the source hotbar is left intact and no
/// withdrawable item is minted, which is the root fix for reviewer #1880's duplication.
pub fn save(host: &mut dyn ServerHost, player: PlayerRef, bank: u8) -> String {
    let Some((place, anchor)) = placed_vest(host, player) else {
        return "hold a vest".to_owned();
    };
    let Some((id, banks)) = vest_at(host, &place) else {
        finish_worn(host, player, anchor);
        return "hold a vest".to_owned();
    };
    let hotbar = hotbar_stacks(host, player);
    let plain: Vec<Option<SlotStack>> = hotbar
        .iter()
        .map(|stack| {
            stack.as_ref().map(|stack| SlotStack {
                item: stack.item().id(&*host),
                count: stack.count(),
            })
        })
        .collect();
    let Some(writes) = save_plan(&plain, bank, banks) else {
        finish_worn(host, player, anchor);
        return format!("bank {bank} out of range (1..={banks})");
    };
    let written = writes.iter().filter(|(_, stack)| stack.is_some()).count();
    // The pure plan names the filter-half slots; the bytes written are the real hotbar
    // stacks so components (and therefore `isSameItem` matching) survive the copy.
    let targets: Vec<usize> = writes.into_iter().map(|(slot, _)| slot).collect();
    if !acting_vest_ok(host, player, &place) {
        finish_worn(host, player, anchor);
        return "unavailable player".to_owned();
    }
    // Checked slot writes inside one transaction: a partial template write aborts the
    // whole save instead of leaving a half-written bank behind a success reply.
    let result = host.transaction(|host, tx| {
        if !acting_vest_ok(host, player, &place) {
            return Err(());
        }
        let mut ok = true;
        for (offset, slot) in targets.into_iter().enumerate() {
            let stack = hotbar.get(offset).and_then(Option::as_ref);
            ok = set_slot(host, tx, &place, slot, stack) && ok;
        }
        if ok { Ok::<(), ()>(()) } else { Err(()) }
    });
    finish_worn(host, player, anchor);
    if result.is_err() {
        return "save failed".to_owned();
    }
    format!("saved {written} hotbar template(s) to filter bank {bank} of {id}")
}

/// Load one bank of the vest into the hotbar (upstream `loadHotbar`). The bank's **filter
/// templates** decide the hotbar, not the bank's storage: a matching hotbar stack is banked
/// into storage first, each template then draws its count out of storage, and whatever no
/// template named returns to the inventory as overflow.
pub fn load(host: &mut dyn ServerHost, player: PlayerRef, bank: u8) -> String {
    let Some((place, anchor)) = placed_vest(host, player) else {
        return "hold a vest".to_owned();
    };
    let Some((id, banks)) = vest_at(host, &place) else {
        finish_worn(host, player, anchor);
        return "hold a vest".to_owned();
    };
    let total = container_slot_count(&id).unwrap_or(0) as usize;
    let container = read_slots(host, &place, total);
    let storage = storage_half_of(&container, banks);
    let templates = filter_ids_of(&container, banks);
    // `load` needs the template *stacks* (each count is the amount to restore), so rebuild them
    // from the same upper half `filter_ids_of` reads rather than re-reading the world.
    let template_stacks: Vec<Option<SlotStack>> = container
        .iter()
        .skip(templates.len())
        .take(templates.len())
        .cloned()
        .collect();
    let hotbar = hotbar_stacks(host, player);
    let plain_hotbar: Vec<Option<SlotStack>> = hotbar
        .iter()
        .map(|stack| {
            stack.as_ref().map(|stack| SlotStack {
                item: stack.item().id(&*host),
                count: stack.count(),
            })
        })
        .collect();
    let Some(plan) = load_plan(bank, banks, &storage, &template_stacks, &plain_hotbar) else {
        finish_worn(host, player, anchor);
        return format!("bank {bank} out of range (1..={banks})");
    };
    // The plan names storage slots; the bytes moved are the real stores, so components survive.
    let storage_len = banks as usize * HOTBAR_SLOTS;
    let real_storage: Vec<Option<ItemStack>> = (0..storage_len)
        .map(|slot| nest(&place, slot).stack(host))
        .collect();
    let drawn: Vec<(usize, Option<ItemStack>)> = plan
        .draws
        .iter()
        .map(|draw| {
            (
                draw.storage_slot,
                real_storage.get(draw.storage_slot).cloned().flatten(),
            )
        })
        .collect();
    // Build the hotbar stacks the plan promises, from the real stores, before any write.
    let planned_hotbar: Vec<Option<ItemStack>> = plan
        .hotbar_after
        .iter()
        .enumerate()
        .map(|(hotbar_slot, wanted)| {
            let wanted = wanted.as_ref()?;
            // Prefer a real stack already drawn for this hotbar slot's item.
            let drawn_stack = drawn
                .iter()
                .filter_map(|(_, stack)| stack.as_ref())
                .find(|stack| stack.item().id(&*host) == wanted.item);
            let _ = hotbar_slot;
            drawn_stack.and_then(|stack| {
                let mut stack = stack.clone();
                stack.set_count(wanted.count).ok()?;
                Some(stack)
            })
        })
        .collect();
    // All-or-nothing gate (#1880 items 2+3): the overflow (old hotbar stacks no
    // template named) must fit the inventory as it will look *after* the planned
    // hotbar replaces slots 0..9. If it cannot, refuse before any write — the old
    // code removed the hotbar in the transaction and handed the overflow back
    // afterwards with unchecked gives, stranding it on the ground on failure.
    let mut post_load = main_snapshot(host, player);
    for (slot, stack) in plan.hotbar_after.iter().enumerate().take(HOTBAR_SLOTS) {
        post_load[slot] = stack.clone();
    }
    if !can_receive(&post_load, &plan.overflow) {
        finish_worn(host, player, anchor);
        return "load refused: no room for the old hotbar, nothing moved".to_owned();
    }
    // The real overflow stacks (components intact), matched to unused hotbar stacks
    // by item and count before any write.
    let mut used: BTreeSet<usize> = BTreeSet::new();
    let mut overflow_real: Vec<ItemStack> = Vec::new();
    for stack in &plan.overflow {
        let index = hotbar.iter().enumerate().find(|(index, held)| {
            !used.contains(index)
                && held.as_ref().is_some_and(|held| {
                    held.item().id(&*host) == stack.item && held.count() == stack.count
                })
        });
        if let Some((index, Some(real))) = index {
            used.insert(index);
            overflow_real.push((*real).clone());
        }
    }
    if !acting_vest_ok(host, player, &place) {
        finish_worn(host, player, anchor);
        return "unavailable player".to_owned();
    }
    let result = host.transaction(|host, tx| {
        if !acting_vest_ok(host, player, &place) {
            return Err(());
        }
        let mut ok = true;
        // Pass 1: bank the matching hotbar stacks this bank has room for.
        for movement in &plan.into_storage {
            let Some(stack) = hotbar.get(movement.hotbar_slot).and_then(Option::as_ref) else {
                continue;
            };
            let resource = ItemResource::of(stack);
            if nest(&place, movement.storage_slot).insert(host, tx, &resource, movement.count)
                != movement.count
                || player
                    .set_inventory_slot(host, movement.hotbar_slot as u32, None)
                    .is_err()
            {
                ok = false;
            }
        }
        // Pass 2: pull each template's count out of the slots the plan named.
        for draw in &plan.draws {
            let Some(stack) = drawn
                .iter()
                .find(|(slot, _)| *slot == draw.storage_slot)
                .and_then(|(_, stack)| stack.as_ref())
            else {
                continue;
            };
            let resource = ItemResource::of(stack);
            if nest(&place, draw.storage_slot).extract(host, tx, &resource, draw.count)
                != draw.count
            {
                ok = false;
            }
        }
        // Pass 3: write exactly the planned hotbar (what the templates pulled, nothing else).
        for (slot, stack) in planned_hotbar.iter().enumerate() {
            if player
                .set_inventory_slot(host, slot as u32, stack.clone())
                .is_err()
            {
                ok = false;
            }
        }
        // Overflow gives ride in the same transaction: a refusal aborts the whole
        // load (hotbar, bank and inventory all restored), never a stranded stack.
        for stack in &overflow_real {
            if player.give_stack(host, stack.clone()).is_err() {
                ok = false;
            }
        }
        if ok { Ok::<(), ()>(()) } else { Err(()) }
    });
    finish_worn(host, player, anchor);
    if result.is_err() {
        return "load failed: nothing moved".to_owned();
    }
    let filled = plan
        .hotbar_after
        .iter()
        .filter(|stack| stack.is_some())
        .count();
    format!("loaded bank {bank}: {filled} hotbar stack(s), returned old hotbar")
}

/// Move every inventory stack named by the vest's **filter handler** into its storage
/// handler (upstream `collectItems`). An empty filter set matches everything; otherwise
/// only item ids named by `save` are moved, independently of what storage currently holds.
pub fn restock(host: &mut dyn ServerHost, player: PlayerRef) -> String {
    let Some((place, anchor)) = placed_vest(host, player) else {
        return "hold a vest".to_owned();
    };
    let Some((id, banks)) = vest_at(host, &place) else {
        finish_worn(host, player, anchor);
        return "hold a vest".to_owned();
    };
    let total = container_slot_count(&id).unwrap_or(0) as usize;
    let container = read_slots(host, &place, total);
    let filters = filter_ids_of(&container, banks);
    let storage = storage_half_of(&container, banks);
    let Some(inventory) = player.inventory_slots(host) else {
        finish_worn(host, player, anchor);
        return "no inventory".to_owned();
    };
    let plain: Vec<(u32, SlotStack)> = inventory
        .iter()
        .filter(|(slot, _)| *slot < 36)
        .map(|(slot, stack)| {
            (
                *slot,
                SlotStack::new(&stack.item().id(&*host), stack.count()),
            )
        })
        .collect();
    let moves = restock_plan(&plain, &filters, &storage);
    let moved = apply_moves(host, player, &place, &inventory, &moves);
    finish_worn(host, player, anchor);
    format!("restocked {moved} item(s) into the vest")
}

/// Quick-select swap (upstream `UVVestCapability.swap`): the held stack goes into container slot
/// `idx`, and that slot's stack comes into the hand. `None` means the first empty slot (upstream's
/// `-1`). A worn vest is preferred, with a held one as the fallback.
///
/// `ItemPlace::exchange` consumes the stack it displaces, so a two-way swap takes the stored
/// stack out first, writes it into the selected hotbar slot, then inserts the held stack into the
/// now-empty container slot — all in one transaction so a partial write cannot lose either stack.
pub fn swap(host: &mut dyn ServerHost, player: PlayerRef, idx: Option<usize>) -> String {
    let Some(inventory) = player.inventory_slots(host) else {
        return "no inventory".to_owned();
    };
    let Some(hand_slot) = player.selected_slot(host) else {
        return "no selected slot".to_owned();
    };
    // The pin's `inventory_slots` names the body slot 41, but `ItemPlace::PlayerSlot` uses
    // 100..103 for armour and has no body slot at all, so a worn vest cannot be an `ItemPlace`
    // where it sits. Anchor it in a free main slot for the duration of the swap, then restore it.
    let worn = inventory
        .iter()
        .find(|(slot, _)| *slot == BODY_SLOT)
        .map(|(_, stack)| stack.clone())
        .filter(|stack| is_vest(&stack.item().id(&*host)));
    let (place, anchor) = match worn {
        Some(vest) => {
            let occupied: BTreeSet<u32> = inventory.iter().map(|(slot, _)| *slot).collect();
            let Some(free) =
                (0..36).find(|slot| !occupied.contains(slot) && *slot != hand_slot as u32)
            else {
                return "no free slot to reach the worn vest".to_owned();
            };
            if !player_available(host, player)
                || player
                    .set_inventory_slot(host, free, Some(vest.clone()))
                    .is_err()
            {
                return "no free slot to reach the worn vest".to_owned();
            }
            if player.set_inventory_slot(host, BODY_SLOT, None).is_err() {
                let _ = player.set_inventory_slot(host, free, None);
                return "no free slot to reach the worn vest".to_owned();
            }
            (
                ItemPlace::PlayerSlot {
                    player: player.uuid(),
                    slot: free as i32,
                },
                Some(free),
            )
        }
        None => match held_vest(host, player) {
            Some(place) => (place, None),
            None => return "hold a vest".to_owned(),
        },
    };

    let id = match place.stack(host) {
        Some(stack) => stack.item().id(&*host),
        None => {
            if let Some(free) = anchor {
                restore_worn_vest(host, player, free);
            }
            return "hold a vest".to_owned();
        }
    };
    let total = slots_for(&id).unwrap_or(0) as usize;
    let answer = swap_at(host, player, &place, total, idx, hand_slot as u32);
    if let Some(free) = anchor {
        restore_worn_vest(host, player, free);
    }
    answer
}

/// Move the anchored vest back to the body slot, carrying the *current* stack: the container
/// component was mutated by the swap, so writing the pre-swap clone back would lose the move.
fn restore_worn_vest(host: &mut dyn ServerHost, player: PlayerRef, free: u32) {
    let updated = player.inventory_slots(host).and_then(|slots| {
        slots
            .into_iter()
            .find(|(slot, _)| *slot == free)
            .map(|(_, stack)| stack)
    });
    // Body slot first, anchor slot second: a failed body write leaves the vest in
    // the anchor slot (visible, recoverable) instead of nowhere.
    if player.set_inventory_slot(host, BODY_SLOT, updated).is_ok() {
        let _ = player.set_inventory_slot(host, free, None);
    }
}

/// The two-way stack exchange at an `ItemPlace` the pin can address, inside one transaction.
fn swap_at(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    place: &ItemPlace,
    total: usize,
    idx: Option<usize>,
    hand_slot: u32,
) -> String {
    let current = read_slots(host, place, total);
    let Some(slot) = swap_index(idx, &current) else {
        return format!("slot out of range (0..{total})");
    };
    let inventory = player.inventory_slots(host).unwrap_or_default();
    let held = inventory
        .iter()
        .find(|(number, _)| *number == hand_slot)
        .map(|(_, stack)| stack.clone());
    if !acting_vest_ok(host, player, place) {
        return "unavailable player".to_owned();
    }
    let target = nest(place, slot);
    let old = target.stack(host);
    // Checked counts in one transaction: a partial extract or insert aborts the
    // swap whole, so neither side's stack is stranded half-moved.
    let result = host.transaction(|host, tx| {
        if !acting_vest_ok(host, player, place) {
            return Err(());
        }
        let mut ok = true;
        if let Some(stack) = &old {
            let resource = ItemResource::of(stack);
            if target.extract(host, tx, &resource, stack.count()) != stack.count() {
                ok = false;
            }
        }
        if ok
            && player
                .set_inventory_slot(host, hand_slot, old.clone())
                .is_err()
        {
            ok = false;
        }
        if ok
            && let Some(stack) = &held
            && target.insert(host, tx, &ItemResource::of(stack), stack.count()) != stack.count()
        {
            ok = false;
        }
        if ok { Ok::<(), ()>(()) } else { Err(()) }
    });
    if result.is_err() {
        return "swap failed".to_owned();
    }
    match (held, old) {
        (Some(tool), Some(stored)) => format!(
            "swapped {} x{} into vest slot {slot}, took {} x{} to hand",
            tool.item().id(&*host),
            tool.count(),
            stored.item().id(&*host),
            stored.count()
        ),
        (Some(tool), None) => format!(
            "swapped {} x{} into empty vest slot {slot}, took nothing to hand",
            tool.item().id(&*host),
            tool.count()
        ),
        (None, stored) => format!(
            "took {} from vest slot {slot} to the empty hand",
            stored
                .map(|stack| format!("{} x{}", stack.item().id(&*host), stack.count()))
                .unwrap_or_else(|| "nothing".to_owned())
        ),
    }
}
