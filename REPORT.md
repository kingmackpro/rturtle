# rturtle — Project Report

**Version:** 2.1.0  
**Purpose:** Universal Rednet control plane for CC:Tweaked computers and turtles.

## Design

One generic Advanced Computer terminal discovers agents, selects a device, sends command requests, and receives structured responses and progress events. Device-specific behavior stays on the agent, so adding an agent capability does not require changing the controller.

## Files

- \`setup.lua\`: interactive installer and maintenance manager.
- \`config.lua\`: persistent per-device configuration; retained across updates.
- \`startup.lua\`: managed boot entry, with backup/restore behavior.
- \`boot.lua\`: selects the configured runtime role.
- \`remote.lua\`: generic controller terminal.
- \`turtle.lua\`: mining-turtle agent.
- \`version.txt\`: release marker.

## Installer behavior

1. Select controller or turtle role.
2. Enter one shared token.
3. Optionally restrict turtle commands to a controller computer ID.
4. Download runtime files.
5. Install a startup entry and preserve any existing startup script as a backup.
6. On later updates, replace runtime files but retain \`config.lua\`.
7. Provide configure and uninstall actions.

## Implemented features

- Modem detection and Rednet initialization.
- Device discovery and capability advertisement.
- Generic request/response/event message structure.
- Status and inventory reporting.
- Turtle movement, turning, and sequence execution.
- Bulk suck/drop inventory operations.
- Filtered deposit from turtle inventory.
- Cancellation requests during sequence execution.
- Persistent setup configuration and startup integration.

## Known limitations

- Standard \`turtle.suck()\` and \`turtle.drop()\` cannot address chest slots.
- Standard \`suck()\` cannot filter incoming items by registry ID.
- Exact chest-slot movement and filtered GET need a compatible inventory-peripheral adapter.
- The setup script requires CC:Tweaked HTTP API access.
- The shared token is not encrypted in transit.
- Test on the exact modpack/CC:Tweaked release before using in a valuable world.

## Next milestones

- Implement and test a peripheral-based inventory adapter.
- Add parser/protocol automated tests.
- Add command metadata and generic argument prompts.
- Add multi-device task scheduling and resumable jobs.
