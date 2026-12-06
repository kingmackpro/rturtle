# rturtle

**rturtle** is a Rednet-based controller and agent system for [CC:Tweaked](https://tweaked.cc/). It turns an Advanced Computer into a universal remote and a Mining Turtle into a remotely controlled executor. The controller discovers agents and their advertised capabilities instead of being tightly coupled to one fixed turtle feature set.

> **Current project version:** 2.4.3  
> **Runtime:** ComputerCraft / CC:Tweaked Lua  
> **Network:** Rednet over wired or wireless modems

## Contents

- [Overview](#overview)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Configuration](#configuration)
- [Controller guide](#controller-guide)
- [Run-mode sequence language](#run-mode-sequence-language)
- [Movement and placement](#movement-and-placement)
- [Turtle inventory commands](#turtle-inventory-commands)
- [External inventory inspection](#external-inventory-inspection)
- [Filtered item transfer](#filtered-item-transfer)
- [Peripheral and attachment behavior](#peripheral-and-attachment-behavior)
- [Protocol and agent capabilities](#protocol-and-agent-capabilities)
- [File layout](#file-layout)
- [Troubleshooting](#troubleshooting)
- [Security notes](#security-notes)
- [Known limitations](#known-limitations)

## Overview

rturtle is split into two roles:

| Role | Computer | Responsibility |
|---|---|---|
| Controller | Advanced Computer (or another CC computer with a modem) | Finds agents, selects a target, requests status/capabilities, and sends commands |
| Agent | Mining Turtle | Receives authenticated requests and performs movement, placement, inventory, and attachment operations |

The controller is intended to stay generic. An agent announces its device kind, version, and capability list during discovery. The controller can ask an agent for its capabilities at runtime and issue generic requests.

The current turtle agent implements movement, turns, placement, turtle inventory operations, compatible external inventory inspection, filtered transfers, cancellation, and right-side attachment management.

## How it works

1. Each device loads its saved configuration from `/rturtle/config.lua`.
2. The boot dispatcher starts either `remote.lua` or `turtle.lua`, based on the configured role.
3. Modems are opened with Rednet.
4. The controller broadcasts a discovery packet.
5. Agents that accept the protocol and shared token respond with their identity and capabilities.
6. The controller selects an agent by its CC computer ID and sends requests.
7. The agent replies with a success/error response and may emit progress events while executing a sequence.

The same shared protocol name and token must be configured on both ends.

## Requirements

- CC:Tweaked computers.
- One Advanced Computer (recommended) for the controller.
- One Mining Turtle for the turtle agent.
- A modem attached to each participating computer.
- HTTP enabled in the CC:Tweaked server configuration for the `wget run` installer.
- For external inventory discovery and item transfers across a network, compatible inventory peripherals and a **wired modem network**.

A wireless modem is enough for Rednet command communication. It is **not** enough for inventory `pushItems()` transfers.

## Installation

Run this on each device:

```lua
wget run https://raw.githubusercontent.com/kingmackpro/rturtle/main/setup.lua
```

In the setup menu:

1. Choose **Install / Update**.
2. If no configuration exists, select the device role:
   - `1` — Advanced Computer remote
   - `2` — Mining Turtle agent
3. Enter a shared token. Use the exact same token on the controller and turtle.
4. On the turtle, optionally set an allowed controller computer ID.
5. Repeat on the other device, selecting the other role and using the same token.

The installer places the runtime under `/rturtle`, creates the configuration, and installs a managed `/startup.lua` entry. If a pre-existing startup file is present, it is backed up as `/startup.lua.rturtle-backup` before rturtle takes over the startup entry.

### Update

After installation, open the setup manager:

```lua
shell.run("/rturtle/setup.lua")
```

Choose **Install / Update**. The manager downloads the runtime files to temporary `.new` paths before moving each downloaded file into place. The saved `/rturtle/config.lua` is kept, so the role, token, and controller restriction are preserved.

The manager updates files sequentially. If a later download fails, files successfully updated earlier in that run may already have been replaced; rerun the updater after network access is restored.

### Configure

Run the setup manager and choose **Configure** to change the role, shared token, or turtle's allowed controller ID.

### Uninstall

Run the setup manager and choose **Uninstall**. You must type `UNINSTALL` to confirm. The manager removes rturtle's managed startup entry and runtime directory, then restores `/startup.lua.rturtle-backup` when present.

## Configuration

The configuration file is:

```
/rturtle/config.lua
```

It stores:

| Field | Meaning |
|---|---|
| `PROTOCOL` | Rednet protocol identifier. The setup manager sets this to `remote_system_v2`. |
| `TOKEN` | Shared authentication token. Must match on controller and agent. |
| `role` | `remote` or `turtle`; selects the runtime started by the boot dispatcher. |
| `controller_id` | Optional numeric controller computer ID on the turtle. When set, requests from other computer IDs are rejected. |

Do not publish your real token or commit a live configuration containing it.

## Controller guide

Start the controller on the Advanced Computer. Its help text lists the available local commands.

| Command | Purpose |
|---|---|
| `help` | Print controller and sequence help |
| `devices` | Broadcast discovery and display responding agents |
| `connect <id>` | Select an agent by its computer ID |
| `disconnect` | Clear the selected target |
| `caps` | Request the selected agent's capability list |
| `status` | Request agent status, fuel, running state, and turtle inventory |
| `inventory` | Request the turtle's 16 inventory slots |
| `send <command> [text]` | Send a direct agent API command |
| `run <sequence>` | Execute a sequence immediately |
| `run` | Enter interactive run mode |
| `cancel` | Request cancellation of the active operation |
| `quit` | Close the controller |

### Typical session

```text
devices
connect 12
caps
status
run
5f
1r
2f
exit
quit
```

Replace `12` with the computer ID reported by discovery. After `run` with no arguments, enter one sequence per line. Type `exit` to leave run mode. Type `cancel` (or `stop`) to request cancellation of the active sequence.

The controller prints responses and execution events asynchronously. A command completion event is emitted after each sequence token finishes.

## Run-mode sequence language

A sequence is a whitespace-separated list of tokens. Tokens execute in order. The current agent accepts a sequence up to 2,000 characters; movement counts are limited to 1–256 per token.

### Quick reference

| Token | Action | Example |
|---|---|---|
| `<count>f` | Move forward without digging; blocks stop movement | `5f` |
| `<count>b` | Move backward | `3b` |
| `<count>u` | Move up without digging; blocks stop movement | `2u` |
| `<count>v` | Move down without digging; blocks stop movement | `2v` |
| `fd<count>` | Dig the block in front without moving | `fd1` |
| `ud<count>` | Dig the block above without moving | `ud1` |
| `vd<count>` | Dig the block below without moving | `vd1` |
| `fmd<count>` | Dig forward if blocked, then move forward that many steps | `fmd5` |
| `umd<count>` | Dig above if blocked, then move up that many steps | `umd2` |
| `vmd<count>` | Dig below if blocked, then move down that many steps | `vmd2` |
| `<count>r` | Turn right | `1r` |
| `<count>l` | Turn left | `1l` |
| `p<slot>` | Place from a turtle slot in front | `p1` |
| `p<slot>u` | Place from a turtle slot above | `p1u` |
| `p<slot>d` | Place from a turtle slot below | `p1d` |
| `m<from>t<to>` | Move a stack between turtle slots | `m1t2` |
| `m<from>t<to>c<count>` | Move up to a count between turtle slots | `m1t2c20` |
| `m<from>c<count>t<to>` | Alternate count placement | `m1c20t2` |
| `e<slot>` | Equip an item as the right upgrade | `e3` |
| `u` | Unequip the right upgrade into an empty slot | `u` |
| `tc` | Inspect all 16 turtle slots | `tc` |
| `tc<slot>` | Inspect one turtle slot | `tc1` |
| `tcf:<filter>` | Find matching items in the turtle inventory | `tcf:andesite_alloy` |
| `ga` | Suck items from the inventory in front | `ga` |
| `da` | Drop turtle inventory into the inventory in front | `da` |
| `df<filter>` | Drop matching items into the inventory in front | `dfminecraft:dirt` |
| `df<filter>.t<slot>` | Drop matching items from one turtle slot | `dfminecraft:dirt.t1` |
| `inv` | Compact overview of detected external inventories | `inv` |
| `inv*` | Detailed external inventory view including empty slots | `inv*` |
| `fi:<filter>` | Find matching items in external inventories | `fi:andesite` |
| `c` | Inspect occupied slots across external inventories | `c` |
| `c<slot>` | Inspect one slot across external inventories | `c1` |
| `s` | Estimate free capacity in external inventories | `s` |
| `g<source-slot>[c<count>][.t<target-slot>]` | Get from the inventory directly in front | `g1c20.t2` |
| `gc<count>f<filter>[.t<target-slot>]` | Extract matching items from detected inventories | `gc32fdirt.t1` |

Tokens are separated by spaces. For example:

```text
5f 1r fd1 fmd5 tc tcf:andesite_alloy
```

## Movement and placement

- Forward, up, and down movement do not dig; obstructing blocks stop movement.
- Backward movement does not dig.
- Movement checks fuel and observes cancellation requests.
- Movement attempts are retried a limited number of times. A blocked move or an unbreakable block returns an error.
- Placement selects the requested turtle slot and calls the corresponding front/up/down place operation.
- Turtle slot numbers are 1–16.

Movement and placement change the world. Check the route, target area, and turtle inventory before sending commands.

## Turtle inventory commands

The turtle has 16 internal inventory slots.

### Inspect

- `tc` returns all 16 slots, including empty slots.
- `tc1` returns information for slot 1.
- `tcf:<filter>` returns matching occupied slots, item IDs, display names, counts, and a total count.

Examples:

```text
tc
tc1
tcf:dirt
tcf:minecraft:dirt
tcf:create:andesite_alloy
tcf:andesite_alloy
tcf:#logs
tcf:*
```

### Move between turtle slots

`m<from>t<to>[c<count>]` moves items using the turtle's inventory transfer API. The source and destination must be different valid slots. The destination must be empty or contain the same item.

Examples:

- `m1t2` — move as much as possible from slot 1 to slot 2.
- `m1t2c20` — move up to 20 items from slot 1 to slot 2.
- `m1c20t2` — equivalent count-first form.

### Pick up and deposit

- `ga` repeatedly sucks items from the inventory in front into available turtle slots.
- `da` attempts to drop the contents of all turtle slots into the inventory in front.
- `df<filter>` drops matching items.
- `df<filter>.t<slot>` limits the filtered drop to one turtle slot.

These simple suck/drop operations use the turtle's normal front-facing inventory interaction. They do not require a wired modem transfer.

## External inventory inspection

rturtle discovers peripherals exposed through CC:Tweaked's generic `inventory` type. This can include compatible modded inventories attached directly or available through a connected wired-modem network.

| Command | Result |
|---|---|
| `inv` | Compact inventory overview: occupied slots, totals, and empty capacity |
| `inv*` | Detailed view including empty slots |
| `fi:<filter>` | Matching items across detected inventories |
| `c` | Occupied slot details across detected inventories |
| `c<slot>` | Contents of the specified slot in every detected inventory that has that slot |
| `s` | Estimated free capacity, empty slots, and partially filled slots |

The compact overview is intended for quick scans. Detailed slot inspection is capped at 120 reported occupied slots per inventory to avoid producing excessively large responses. The `inv*` view includes empty slots and can be large for large inventories.

### Filter syntax

Filters are case-insensitive:

- `dirt` — match the item path `dirt` in any namespace.
- `minecraft:dirt` — match that exact namespaced item ID.
- `andesite_alloy` — match `create:andesite_alloy` and any other namespace with the same item path.
- `create:andesite_alloy` — match only that exact item ID.
- `#logs` — match the vanilla `minecraft:logs` tag.
- `#minecraft:logs` — same explicit tag.
- `#forge:ores` — match that explicitly namespaced tag if the item detail exposes it.
- `*` — match all occupied slots.

**Important:** an unqualified item name matches the path portion after the namespace separator. For example, `andesite_alloy` can match `create:andesite_alloy`. A fully qualified ID is an exact match.

Tag searches depend on the inventory's item detail exposing a `tags` table. If a peripheral does not provide tag data, rturtle cannot infer tags itself.

## Filtered item transfer

### Filtered extraction: external inventory → turtle

Use:

```text
gc<count>f<filter>[.t<turtle-slot>]
```

Examples:

- `gc32fdirt` — request up to 32 matching items into any compatible turtle slot.
- `gc32fdirt.t1` — request up to 32 matching items into turtle slot 1.
- `gc32fminecraft:dirt.t1` — exact namespaced ID, target turtle slot 1.
- `gc64fcreate:andesite_alloy` — request up to 64 Create andesite alloy.
- `gc64fandesite_alloy` — match the item path across namespaces.

The agent scans detected inventory peripherals, checks matching stacks and turtle capacity, then calls the source inventory's `pushItems()` method to transfer items to the turtle's wired-modem local name. The response includes the amount moved, requested amount, remaining amount, filter, destination, and completion state.

**Compatibility requirement:** filtered extraction requires the source inventory and turtle to share a wired modem network. The turtle must have a wired modem so the inventory can address it as a transfer destination. Wireless Rednet communication does not transport inventory items. A `turtle_storage` upgrade is not required for this transfer path.

### Legacy exact-slot extraction

Use:

```text
g<source-slot>[c<count>][.t<turtle-slot>]
```

Examples:

- `g1` — get the stack in source slot 1 from the inventory directly in front.
- `g1.t1` — transfer from source slot 1 into turtle slot 1.
- `g1c20.t2` — transfer up to 20 items from source slot 1 into turtle slot 2.

This legacy form only reads the inventory directly in front of the turtle. It uses that inventory's `pushItems()` method and therefore also requires a wired modem on the turtle. It does not require `turtle_storage`.

### Transfer constraints

- The requested count must be a positive whole number.
- Destination slots, when specified, must be between 1 and 16.
- A destination slot containing a different item cannot receive the transfer.
- Actual transfer amount is limited by source stock, requested count, and turtle capacity.
- The response reports partial transfers rather than assuming the full requested amount moved.

## Peripheral and attachment behavior

### Modem and inventory discovery

- The agent opens every modem found on its six sides for Rednet.
- External inventory discovery uses `peripheral.getNames()` and the generic `inventory` peripheral type.
- An inventory adapter must expose compatible `size()` and `list()` methods. Transfers additionally need `pushItems()`.
- Large inventories may be truncated in detailed output to keep responses manageable.

### Right-side upgrade safety

rturtle intentionally limits attachment management:

- `e<slot>` equips an inventory item using the right-side equip API.
- `u` unequips the right upgrade into an empty turtle inventory slot.
- The left attachment is ignored by attachment management; it can remain a modem while rturtle manages the right attachment.
- A modem detected on the right is treated as protected; equip and unequip are disabled in that case.
- Wireless modem items are blocked from being equipped through rturtle.
- Unequipping requires at least one empty turtle inventory slot.

## Protocol and agent capabilities

The current agent advertises these capability names:

```text
status
capabilities
inventory
exec
move
turn
place
inventory_move
equip_right
unequip_right
get_all
deposit_all
deposit_filter
inventory_inspect
inventory_find
inventory_check
inventory_space
turtle_inventory_find
get_filter
cancel
```

The Rednet messages use the configured protocol and shared token. Requests carry a command and argument table; responses include a status and optional data/error; long-running sequence execution emits events such as start, command completion, and cancellation acknowledgement.

### Direct request commands

The agent currently handles these request command names:

| Request command | Relevant arguments |
|---|---|
| `status` | none |
| `capabilities` | none |
| `inventory` | none |
| `place` | `slot`, optional `direction` (`f`, `u`, `d`) |
| `inventory_move` | `from`, `to`, optional `count` |
| `equip_left` | `slot` |
| `unequip_left` | none |
| `inventory_inspect` | none |
| `inventory_find` | `filter` |
| `turtle_inventory_find` | `filter` |
| `inventory_check` | `slot` |
| `inventory_space` | none |
| `get_filter` | `filter`, `count`, optional `destinationSlot` |
| `get_all` | none |
| `deposit_all` | none |
| `deposit_filter` | `filter`, optional `slot` and `count` |
| `turn` | `direction` (`r` or `l`) |
| `move` | `direction`, optional `count` (clamped to 1–256); never digs |
| `dig` | `direction` (`f`, `u`, or `v`); digs one block without moving |
| `move_dig` | `direction` (`f`, `u`, or `v`), optional `count` (clamped to 1–256); digs obstructions then moves |
| `exec` | `text` or `raw` sequence string |

The controller's `send` command is a low-level request interface. The sequence language is the simplest interface for normal interactive use.

## File layout

| File | Purpose |
|---|---|
| `setup.lua` | Installer, updater, configuration menu, and uninstaller |
| `boot.lua` | Starts the configured controller or turtle agent |
| `remote.lua` | Universal Rednet controller |
| `turtle.lua` | Mining Turtle agent and command implementation |
| `version.txt` | Release version marker |
| `/rturtle/config.lua` | Per-device configuration created on installation |

## Troubleshooting

### No modem attached

The controller and agent both require at least one modem. Attach a modem and restart the program.

### No devices appear

- Run `devices` and wait a few seconds for replies.
- Confirm both devices have modems and Rednet is available.
- Confirm both configurations use the same protocol and token.
- Check that the turtle's `controller_id`, if configured, matches the controller computer ID.
- Ensure the agent is running and not stopped at the shell.

### Agent rejects requests

The protocol, token, or optional controller ID may not match. Re-run the setup manager and configure both devices consistently.

### External inventories are not found

- Confirm the block exposes CC:Tweaked's generic `inventory` peripheral type.
- For remote peripherals, confirm the wired modem network is connected.
- Some modded inventories expose custom APIs but not the generic inventory interface; those are not supported by the current scanner.

### Filtered GET fails

Filtered extraction uses `pushItems()` to push from a source inventory to the turtle. Confirm that:
- The source inventory is detected.
- The turtle is on the same wired modem network.
- A wired modem is attached to the turtle.
- The requested item exists and the destination has room.

A wireless modem can carry the Rednet command but cannot perform the inventory transfer.

### Exact-slot GET fails

The legacy `g<slot>` command needs a compatible inventory directly in front of the turtle and a wired modem attached to the turtle. Check that the source slot exists and contains an item.

### Unequip fails

Free at least one turtle inventory slot. rturtle needs an empty slot to receive the right upgrade. If a modem is on the right, attachment operations are intentionally blocked.

### Startup or configuration problems

Run the setup manager again:

```lua
shell.run("/rturtle/setup.lua")
```

Use **Configure** to correct the role or token, or **Install / Update** to reinstall runtime files while preserving the config.

## Security notes

- The shared token is an authentication check, **not encryption**.
- Rednet packets are not encrypted by rturtle. Do not treat the token as protection against someone who can observe or modify the network traffic.
- Use a private, trusted modem network and keep the token secret.
- Set `controller_id` on the turtle to restrict accepted requests to one controller computer ID.
- Do not expose a trusted Rednet network to untrusted players or computers.
- Commands can move the turtle, explicitly dig blocks, place blocks, and transfer items. Only connect controllers you trust.

## Known limitations

- The current executor is a Mining Turtle agent; other device types need their own agent implementation and advertised capabilities.
- The controller is capability-aware, but the current shipped agent implements the capability set documented above.
- External inventory inspection requires CC:Tweaked's generic `inventory` peripheral type and compatible methods.
- Inventory transfers that use `pushItems()` require a wired modem network; wireless modems are only used for command messaging.
- Tag matching only works when item detail exposes tag metadata.
- The external inventory capacity display estimates empty-slot capacity using 64 items per empty slot. This is an estimate, not a guaranteed capacity for every modded item or inventory.
- Detailed external inventory reports limit occupied-slot output to 120 entries per inventory.
- No in-game integration test is implied by this documentation. Validate behavior in the target modpack and CC:Tweaked version before relying on it in a world.

## License

See the repository's license file, if present.
