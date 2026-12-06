# rturtle — Project Report

**Purpose:** Reusable and extensible Rednet control system for CC:Tweaked.  
**Status:** Initial universal remote and mining-turtle agent implementation.

## Objective

Use one Advanced Computer terminal to discover devices, connect to a device, send generic commands, receive structured responses, display progress/events, and request cancellation. Adding a device capability should not require editing the universal remote.

## Architecture

- **remote.lua:** generic terminal, discovery, target selection, generic request sending, response/event display.
- **turtle.lua:** agent endpoint, capability advertisement, status and inventory reporting, movement, sequence execution, inventory actions.
- **Protocol:** `remote_system_v2`; shared token; request IDs; discover/request/response/event/cancel message types.
- **install.sh:** role picker, download, first-run token prompt and config generation.

## Implemented scope

- Modem detection and Rednet initialization.
- Device discovery and capability listing.
- Generic command envelope and structured responses.
- Progress events and error responses.
- Turtle status, fuel, and inventory reporting.
- Forward/back/up/down movement and turns.
- Space-separated command sequences.
- Bulk inventory suck/drop.
- Filtered deposits from turtle inventory.
- Remote cancellation request handling.

## Known limitations

1. Standard turtle `suck()` and `drop()` do not accept chest source/destination slot numbers.
2. Standard `suck()` cannot filter incoming items by registry ID. Filtered GET needs an inventory-peripheral bridge able to inspect and move from the source inventory.
3. Test on the target CC:Tweaked version before using in a valuable world.
4. The shared token is not encryption. Keep it private and use a private modem network.
5. The shell installer depends on shell and wget support; manual installation remains the fallback.

## Next milestones

- Implement a tested exact-slot inventory adapter.
- Add reliable asynchronous job execution and cancellation tests.
- Add optional controller allowlisting to the setup wizard.
- Publish command metadata so the remote can offer interactive argument prompts.
- Add parser/protocol test coverage.
