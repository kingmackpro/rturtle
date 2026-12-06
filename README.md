# rturtle

Universal Rednet command and telemetry system for CC:Tweaked.

## Quick installation

On a CC:Tweaked computer with `wget` and shell support:

```sh
wget https://raw.githubusercontent.com/kingmackpro/rturtle/main/install.sh install.sh
sh install.sh
```

Choose Advanced Computer (remote) or Mining Turtle (agent). The installer downloads the selected program and creates a shared token configuration on first run. Copy the same generated token to every peer.

If the shell installer is unavailable in your CC:Tweaked build, manually download the Lua script and set the same `TOKEN` in both programs.

## Manual setup

1. Attach a modem to each device.
2. Download `remote.lua` to the Advanced Computer.
3. Download `turtle.lua` to the Mining Turtle.
4. Set the same long random `TOKEN` in both files.
5. Run `lua turtle.lua` on the turtle and `lua remote.lua` on the controller.

The shared token is authentication, not encryption. Keep the modem network private.

## Remote commands

- `devices` — discover agents
- `connect <id>` — select a device
- `caps` — request capabilities
- `status` — request status
- `send <command> [text]` — send a command name and text
- `run <sequence>` — run a turtle sequence using `exec`
- `cancel` — request cancellation

## Turtle sequence syntax

- `5f` — forward five blocks, digging forward
- `3b` — backward three blocks
- `2u` / `2v` — up / down
- `1r` / `1l` — turn right / left
- `ga` — suck available items from the inventory in front
- `da` — deposit turtle inventory into the inventory in front
- `dfminecraft:dirt` — deposit matching dirt
- `dfminecraft:dirt.t1` — deposit matching dirt from turtle slot 1

Example: `run 5f 1r 5f da`

## Inventory API limitations

The standard CC:Tweaked `turtle.suck()` and `turtle.drop()` APIs cannot select chest source/destination slots. `suck()` also cannot filter incoming items by registry ID. Exact-slot transfers and filtered GET need an inventory-peripheral adapter exposing both inventories. Bulk suck/drop and filtered deposits are supported.

## Protocol

Protocol: `remote_system_v2`. Messages use a shared token, message type, request ID, command/arguments, and response/event payloads. The remote is device-agnostic; future device agents can implement the same protocol and advertise new capabilities.

See [REPORT.md](REPORT.md) for architecture, scope, limitations, and milestones.
