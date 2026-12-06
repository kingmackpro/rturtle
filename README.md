# rturtle

Universal Rednet controller and agent system for CC:Tweaked.

## Install

On either the Advanced Computer or Mining Turtle, run:

```lua
wget run https://raw.githubusercontent.com/kingmackpro/rturtle/main/setup.lua
```

Choose **Install / Update**, select the device role, and enter the shared token. Repeat on the other device using the same token and the other role.

The setup program installs the selected runtime, a persistent config, and a startup entry. It backs up an existing `startup.lua` before installing its own and restores that backup on uninstall.

## Maintenance

After the first installation, run the installed manager:

```lua
shell.run("/rturtle/setup.lua")
```

Choose **Install / Update** to fetch the latest runtime. The updater downloads each file to a temporary path before replacing the installed copy, and preserves `/rturtle/config.lua`. If a download fails, the current installed file is left in place.

## Controller commands

`devices`, `connect <id>`, `disconnect`, `caps`, `status`, `inventory`, `send <command> [text]`, `run [sequence]`, `cancel`, `help`, `quit`.

Run `run` with no arguments to enter run mode. Submit sequences directly, one per line. Enter `exit` to leave run mode; `quit` closes the controller.

## Turtle sequence syntax

- `5f`: forward five blocks, digging forward.
- `3b`: backward three blocks.
- `2u` / `2v`: up / down.
- `1r` / `1l`: turn right / left.
- `p1`: place the block/item in turtle slot 1 in front; `p1u` / `p1d` place up/down.
- `m1t2`: move the stack from turtle slot 1 to slot 2; `m1t2c20` moves up to 20.
- `e3`: equip the item in slot 3 as the left upgrade. `u`: unequip the left upgrade into an empty inventory slot.
- `tc`: inspect all 16 turtle inventory slots; `tc1`: inspect slot 1 only. `tcf:dirt`, `tcf:minecraft:dirt`, `tcf:#logs`, or `tcf:*` filter the turtle inventory by item ID, tag, or all occupied slots. Unqualified item names match the path across namespaces (e.g. `tcf:dirt` matches `minecraft:dirt` and modded `example:dirt`); a namespaced ID restricts the match. These are separate from `c` / `c1` / `fi:`, which inspect external inventories.
- `ga`: suck available items from the inventory in front.
- `g1`: get the stack from slot 1 of the inventory directly in front.
- `g1.t1`: get from source slot 1 into turtle slot 1.
- `g1c20.t2`: get up to 20 items from source slot 1 into turtle slot 2.

Legacy `g<source-slot>[c<count>][.t<turtle-slot>]` commands use the inventory directly in front and require a wired modem on the turtle so the inventory can push into the turtle. They do not require `turtle_storage`.
- `da`: deposit turtle inventory into the inventory in front.
- `dfdirt` or `dfminecraft:dirt`: deposit matching dirt.
- `dfminecraft:dirt.t1`: deposit matching dirt from turtle slot 1.

## Inventory inspection commands

These commands scan all peripherals exposed with CC:Tweaked's generic `inventory` type, including compatible modded inventories. Inventories attached directly or available over a connected wired-modem network can be discovered. Modded blocks which do not expose the generic inventory interface cannot be inspected by this adapter.

- `inv`: fast inventory overview showing occupied slots only, with counts and totals.
- `inv*`: detailed view showing every slot, including empty slots.
- `fi:dirt` or `fi:minecraft:dirt`: find dirt across detected inventories. An unqualified name matches that item path in any namespace (for example, `fi:andesite` matches `minecraft:andesite` and `create:andesite` if both exist). Use a namespace to restrict the search.
- `fi:#logs` or `fi:#minecraft:logs`: search an item tag; the `minecraft:` namespace is optional for vanilla tags.
- `fi:#minecraft:logs`: find items whose detail exposes the requested item tag.
- `fi:*`: list all occupied slots.
- `c`: inspect every slot in every detected inventory.
- `c1`: inspect slot 1 in every detected inventory; `c2`, etc. work the same way.
- `s`: show per-slot free capacity and aggregate free capacity across detected inventories.

## Filtered extraction

- `gc32fdirt`: find dirt across detected inventories and request up to 32 items into any available turtle slot.
- `gc32fdirt.t1`: same, targeting turtle slot 1.
- Fully qualified IDs such as `gc32fcreate:andesite_alloy` remain supported.
- `gc32fminecraft:dirt.t1`: same, targeting turtle slot 1.

Source inventories and source slots are always auto-detected; there is no source-slot suffix. The optional `.tN` suffix selects only the destination slot in the turtle.

**Compatibility requirement:** filtered extraction uses the source inventory `pushItems()` method to push directly to the turtle modem local name. The source inventory and turtle must share a wired modem network. No `turtle_storage` upgrade is required. Wireless modems cannot carry inventory transfers.

The transfer is limited by the requested count, source contents, and turtle destination capacity. The response reports the actual moved amount and any remainder. Item tags are matched only when the inventory's item detail provides a `tags` table. Unqualified item names match across all namespaces; use a namespace to restrict the search, e.g. `fi:create:andesite`.

## Performance and command batching

Run-mode input is sent as one Rednet request per line. Movement completion is reported at command boundaries rather than once per block.

## Security

The shared token is authentication, not encryption. Keep it private and use a private modem network. For turtle role configuration, set an allowed controller computer ID to restrict which computer can issue commands.
\n\n## Attachment safety\n\nrturtle only calls the left-side equip API. The right attachment is never read or modified. Any modem detected on the left is treated as protected, and wireless modem items cannot be equipped through rturtle. Unequipping requires an empty turtle inventory slot; if the inventory is full, the command reports that no slot is available.\n