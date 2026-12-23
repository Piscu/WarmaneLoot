# WarmemeLoot 0.3.6

[![CI](https://github.com/Piscu/WarmemeLoot/actions/workflows/ci.yml/badge.svg)](https://github.com/Piscu/WarmemeLoot/actions/workflows/ci.yml)

Addon for **World of Warcraft 3.3.5a (Interface 30300)** designed for random
raids with a **master looter**: it captures boss drops, keeps them pending and
lets you hand them out at the end of the raid with MS / OS / free rolls, so
players do not leave right after getting their item.

It works in **raids and 5-man parties** (party channel, party roster, party
master looter and party leader are handled). It also works solo for testing.

> Status: offline-validated for Lua 5.1 syntax. It has not been fully tested
> in the live client yet.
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
    addon message. Players with WarmemeLoot get a spec selector popup; players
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
  `WarmemeLootDB`.

## Installation

Folder `Interface/AddOns/WarmemeLoot/` with:

- `WarmemeLoot.toc`
- `core.lua`
- `ui.lua`

## Quick use

1. Join the raid/party and make sure you are master looter.
2. Ask for MS from the **MS** tab (or the **Ask MS** bottom button).
3. Open each boss as usual: items appear under **Pending**.
4. At the end of the raid select an item and press **Roll MS**, **Roll OS** or
   **Roll Free** (or **Assign...** to pick a winner manually).
5. Hand over the item (trade or direct assignment) and it moves to **History**.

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

## Development

The addon is plain Lua 5.1 with no external libraries. GitHub Actions
(`.github/workflows/ci.yml`) checks that every `.lua` file compiles with Lua 5.1
using `lupa` (see `requirements-dev.txt`). There is no automated behavioral test
suite yet; live client testing still needs to be done with
`/console scriptErrors 1`.

To run the same syntax check locally:

```bash
pip install -r requirements-dev.txt
python - <<'PY'
from pathlib import Path
from lupa.lua51 import LuaRuntime

rt = LuaRuntime(unpack_returned_tuples=True)
loadfile = rt.eval("loadfile")
for path in sorted(Path(".").glob("*.lua")):
    result = loadfile(str(path.resolve()))
    if isinstance(result, tuple):
        raise SystemExit(f"Syntax error in {path}: {result[1]}")
    print(f"OK {path}")
PY
```
