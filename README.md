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

After the first installation, you do **not** need to fetch the setup program again. Run the local copy:

```lua
shell.run("/rturtle/setup.lua")
```

The local setup manager can configure, update, or uninstall rturtle. Its **Install / Update** option fetches the latest project files from GitHub while preserving `/rturtle/config.lua`.

To install on a new device, run the one-time bootstrap command:

```lua
wget run https://raw.githubusercontent.com/kingmackpro/rturtle/main/setup.lua
```

- **Install / Update:** downloads the newest runtime and preserves config.
- **Configure:** changes role, token, or turtle controller allowlist.
- **Uninstall:** removes rturtle and restores the previous startup file.

The installed setup manager is also stored at `/rturtle/setup.lua`. The shared config lives at `/rturtle/config.lua` and is not overwritten during updates.

## Controller commands

`devices`, `connect <id>`, `disconnect`, `caps`, `status`, `inventory`, `send <command> [text]`, `run [sequence]`, `cancel`, `help`, `quit`.

Run `run` with no arguments to enter run mode. You can then submit sequences directly, one per line (for example, `5f 1r 5f ga da`) without typing `run` each time. Enter `exit` to leave run mode; `quit` closes the controller.

The controller is generic: new agents can implement `remote_system_v2` and advertise their own capabilities without requiring controller code changes.

## Turtle sequence syntax

- `5f`: forward five blocks, digging forward.
- `3b`: backward three blocks.
- `2u` / `2v`: up / down.
- `1r` / `1l`: turn right / left.
- `ga`: suck available items from the inventory in front.
- `da`: deposit turtle inventory into the inventory in front.
- `dfminecraft:dirt`: deposit matching dirt.
- `dfminecraft:dirt.t1`: deposit matching dirt from turtle slot 1.

Example: `run 5f 1r 5f da`.


## Performance and command batching

Run-mode input is sent as **one Rednet request per line**. For example, `5f 1r 5f ga da` is sent as one sequence and parsed/executed on the turtle; individual sequence tokens are not sent as separate network commands. The turtle returns completion information at command boundaries rather than sending a network progress packet for every block.

Movement checks for a block before attempting to dig, avoiding repeated dig attempts and waits when the path is already clear.

## Inventory limitations

The base CC:Tweaked turtle API cannot select chest source/destination slots with `suck()`/`drop()`, and `suck()` cannot filter by item ID. Exact-slot transfers and filtered GET require an inventory-peripheral adapter. Unsupported operations report errors instead of claiming success.

## Security

The shared token is authentication, not encryption. Keep it private and use a private modem network. For turtle role configuration, set an allowed controller computer ID to restrict which computer can issue commands.
