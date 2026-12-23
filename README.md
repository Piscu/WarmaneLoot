# WarmaneLoot 0.4.1

[![CI](https://github.com/Piscu/WarmaneLoot/actions/workflows/ci.yml/badge.svg)](https://github.com/Piscu/WarmaneLoot/actions/workflows/ci.yml)

Addon for **World of Warcraft 3.3.5a (Interface 30300)** designed for random
raids with a **master looter**: it captures boss drops, keeps them pending and
lets you hand them out at the end of the raid with MS / OS / free rolls, so
players do not leave right after getting their item.

It works in **raids and 5-man parties** (party channel, party roster, party
master looter and party leader are handled). It also works solo for testing.

Since 0.4.0, **players who are not the master looter and have the addon see
the drops, rolls, winners and deliveries live in a read-only viewer panel**,
synchronized by the master looter over raid/party addon messages.

> **Rename (0.4.1):** the addon was previously misspelled `WarmemeLoot`. The
> folder, `.toc`, namespace, addon-message prefix and SavedVariables are now
> `WarmaneLoot` / `WarmaneLootDB`. Remove the old `WarmemeLoot` folder and
> install `WarmaneLoot`; the old SavedVariables file is not loaded automatically
> (settings start fresh, and all group members must use the new version for
> viewer sync to work).

> Status: offline-validated with a Lua 5.1 syntax check and an automated
> harness (core sync protocol plus UI viewer/master states with stubs). It has
> not been fully tested in the live client yet.
> To test: `/console scriptErrors 1`, `/reload`, open with `/wl`.

## Features

- **Automatic loot capture:** opening a boss corpse as master looter stores
  every item at or above the minimum quality (default 3 = blue) in the pending
  list. It does nothing if you are not the master looter, and avoids duplicates
  when reopening the same corpse.
- **Deferred distribution:** items stay pending as long as you need; start
  rolls at the end of the raid.
- **MS / OS / free rolls:** announces via raid warning (or raid/party if you are
  not leader/officer), collects `/roll` automatically, shows live rolls with
  each player's declared MS, and resolves when the timer ends (30 s by
  default). Ties trigger a tie-break round only for the tied players (15 s).
- **Main Spec (MS) for random raids:**
  - **MS** tab listing every party/raid member with their declared MS or
    "Missing". Click a player to set their MS manually.
  - **Ask group for MS** button (`/wl ms`): announces in raid/party and sends an
    addon message. Players with WarmaneLoot get a spec selector popup; players
    without the addon can whisper `ms <spec>` (e.g. `ms fury`, `ms holy`,
    `ms resto`). English and Spanish spec names/aliases are accepted.
  - MS is shown next to every `/roll`, in the Assign menu and in History.
  - Optional **Require MS** setting (`/wl requirems on`): ignore MS rolls from
    players with no MS declared.
- **Manual assignment:** menu with party/raid members (class-colored, with MS).
- **Delivery tracking:** detects completed trades and direct master-loot
  assignments, and has a **Mark delivered** button. History tab records player,
  boss, mode, MS and date.
- **Trade window countdown:** BoP items can only be traded for 2 hours in
  3.3.5a; the panel shows the remaining time per item.
- **Graphical interface:** movable panel, tabs, buttons, options panel, add-item
  dialog (paste link/ID/name or drag an item from your bag), MS popup, and a
  minimap button (compatible with MinimapHub). Position and data persist in
  `WarmaneLootDB`.
- **Viewer mode for non-master looters (0.4.0):**
  - If you are in a group but **not** the master looter, the panel becomes
    read-only and shows a **VIEWER** badge (`VIEWER · synced with <ML>`,
    `VIEWER · waiting for <ML>...`, or `VIEWER · no master looter`).
  - The master looter (with the addon) automatically broadcasts a compact
    snapshot of the pending items, live rolls, winners, group MS and the last
    40 delivered items using chunked `WarmaneLoot` addon messages on the RAID
    or PARTY channel. Snapshots are re-sent when state changes and on request
    from observers; a small heartbeat lets observers detect missed updates.
  - **Pending** tab: synced drops with boss/zone, current state (`Pending`,
    `Rolling`, `Winner: <name>`), live roll lists with MS tags and countdowns,
    and the winner with the winning roll.
  - **History** tab: synced deliveries with the player who received each item,
    boss, mode, MS and date (hover a row for the full tooltip).
  - **MS** tab: synced MS for the group; a viewer can set their own MS with
    **Set my MS** or `/wl ms <spec>`, which is sent to the master looter as
    before. Changing other players' MS is restricted to the master looter.
  - All loot-management actions are disabled for viewers (Roll MS/OS/Free,
    Cancel, Resolve, Assign, Mark delivered, Reopen, Add item, Ask MS, Clear
    history); `/wl add`, `/wl history clear` and `/wl ms` (ask) are also
    blocked so a viewer cannot modify the loot state.
  - Works in raids and 5-man parties. Both the master looter and the viewer
    need WarmaneLoot; if the master looter does not have the addon, viewers
    stay in the waiting state and only see the regular chat/raid warnings.
  - Synced viewer data is kept in memory (not saved in `WarmaneLootDB`); it is
    refreshed on login, group/roster/loot-method changes, when opening the
    panel, when the ML broadcasts a change, or when a heartbeat detects a
    newer revision.

## Installation

Folder `Interface/AddOns/WarmaneLoot/` with:

- `WarmaneLoot.toc`
- `core.lua`
- `ui.lua`

## Quick use

**As master looter:**

1. Join the raid/party and make sure you are master looter.
2. Ask for MS from the **MS** tab (or the **Ask MS** bottom button).
3. Open each boss as usual: items appear under **Pending**.
4. At the end of the raid select an item and press **Roll MS**, **Roll OS** or
   **Roll Free** (or **Assign...** to pick a winner manually).
5. Hand over the item (trade or direct assignment) and it moves to **History**.

**As a group member (viewer):**

1. Join the raid/party with WarmaneLoot enabled. When the master looter also
   has the addon, the badge changes to `VIEWER · synced with <name>`.
2. Open `/wl`: **Pending** shows the drops and their state/rolls/winners,
   **History** shows who received each delivered item, and **MS** shows the
   synced MS table. The management buttons are disabled on purpose.
3. Use **Set my MS** (or `/wl ms <spec>`) if the master looter asks for MS.

## Commands

All actions are available from the graphical interface; commands are optional
shortcuts. Spanish aliases are also accepted.

| Command | Description |
|---|---|
| `/wl` or `/wml` | Open or close the panel |
| `/wl add [item]` | Add a pending item (link, ID or name) |
| `/wl list` | List pending items |
| `/wl quality 0-5` | Minimum quality to capture (default 3) |
| `/wl capture on\|off` | Enable or disable automatic capture |
| `/wl time 10-120` | Seconds per roll (default 30) |
| `/wl sound on\|off` | Roll notification sound |
| `/wl minimap` | Show or hide the minimap button |
| `/wl ms` | Ask the group for MS (master looter) |
| `/wl ms <spec>` | Save your own MS (e.g. `/wl ms fury`) |
| `/wl myms` | Open your MS selector |
| `/wl requirems on\|off` | Ignore MS rolls with no MS declared |
| `/wl history clear` | Clear delivery history |
| `/wl help` | Show help |

## Known limitations

- Only captures when you are master looter (or when not in a group, for tests).
- Does not stop a player from leaving the raid; it only manages deferred
  distribution and records.
- BoP items can only be traded for 2 hours after being looted; the addon warns
  with a countdown but cannot extend that window.
- Viewer sync requires the master looter (and the viewer) to have
  WarmaneLoot. Without the addon on the ML side, viewers only see the normal
  chat/raid warnings.
- Viewer snapshots are capped for addon-message size: up to 120 pending items,
  the last 40 deliveries and the current group MS. Pending items are split into
  chunks of 200 bytes (under the 255-byte addon message limit) and sent at a
  paced rate (about 6-7 chunks per second); very large lists take a few seconds
  to arrive.
- Viewer data is in memory only and resets on `/reload`; it is requested again
  automatically. Custom viewer edits (MS of other players, adding items,
  clearing history) are intentionally blocked.

## Sync protocol (v1)

All sync messages use the registered prefix `WarmaneLoot` on `RAID` (or
`PARTY` in a 5-man group):

- `REQ` — an observer asks the master looter for the current snapshot.
- `H1<FS><epoch><FS><rev>` — heartbeat sent by the ML every 8 seconds (epoch
  identifies the ML session, rev increases on every state change). An observer
  with no data or an older rev answers with `REQ` (throttled).
- `D1<FS><epoch><FS><rev><FS><index><FS><total><FS><payload>` — snapshot chunk.
  The payload is a compact `V1` record separated by control characters (`FS`,
  `RS`, `GS`, `KV`) with pending items, history and MS; chunks are reassembled
  by `epoch:rev` and applied only when complete and sent by the current master
  looter. Incomplete buffers expire after 6 seconds and trigger a new `REQ`.

`WL.EncodeSnapshot` / `WL.DecodeSnapshot`, `WL.SendSnapshotNow`,
`WL.HandleSyncAddon` and `WL.UpdateSync` implement the protocol in `core.lua`.

## Development

The addon is plain Lua 5.1 with no external libraries. GitHub Actions
(`.github/workflows/ci.yml`) checks that every `.lua` file compiles with Lua 5.1
and runs the offline harness using `lupa` (see `requirements-dev.txt`).

```bash
pip install -r requirements-dev.txt
python tests/harness_warmaneloot.py
```

The harness loads `core.lua` with WoW API stubs, simulates a master looter and
an observer in a raid, and checks:

- snapshot encode/decode round-trip (pending items, rolls, winners, history,
  MS) and chunking under the 255-byte addon message limit;
- observer snapshot application, sender validation (data from non-ML senders
  is ignored), read-only guards and delivery/history updates;
- incomplete snapshot expiry, `REQ` resync, `REQ` replies and heartbeat-driven
  resyncs;
- solo mode remains full master looter mode;
- a UI phase (with widget stubs) that checks the viewer badge, read-only
  buttons, roll/winner display, History/ MS tabs, waiting state and that the
  master looter keeps full controls.

Live client testing still needs to be done with `/console scriptErrors 1`;
verify two clients in a party/raid: one master looter and one non-ML observer
with the addon, checking drops, live rolls, winners, deliveries, `/reload`
resync and reconnection.
