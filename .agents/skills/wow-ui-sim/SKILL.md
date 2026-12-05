---
name: wow-ui-sim
description: >-
  Run headless WoW Forever addon tests, Lua error checks, frame-tree dumps, and
  screenshots using Osso/wow-ui-sim (E:\projects\wow-addons\WowSim\wow-sim.exe)
  via scripts/wow-sim.ps1.
---

# WoW UI Simulator (`wow-ui-sim`)

This repository is configured to run [Osso/wow-ui-sim](https://github.com/Osso/wow-ui-sim)
(WoW Forever build `v0.1.41`, installed at `E:\projects\wow-addons\WowSim\wow-sim.exe`)
against `EverythingStatsForNerds` without launching the game client.

Because the repository folder is `everything-stats-for-nerds` while the TOC is
`EverythingStatsForNerds.toc`, always invoke the simulator through
[scripts/wow-sim.ps1](../../../scripts/wow-sim.ps1), which stages a directory
junction at `%TEMP%\esfn-sim-addons\EverythingStatsForNerds` and passes
`--addons-path` and `--allow-ui-version-mismatch`.

## Common Commands

```powershell
# Check for any Lua errors during addon load and startup events
.\scripts\wow-sim.ps1 -NoSavedVars lua-errors

# Run unit/integration tests in tests/*.lua
.\scripts\wow-sim.ps1 -NoSavedVars run-tests EverythingStatsForNerds

# Dump the UI frame tree (no GUI needed)
.\scripts\wow-sim.ps1 -NoSavedVars dump-tree

# Render a headless screenshot (set WOW_SIM_SOFTWARE_RENDER=1 if no GPU)
.\scripts\wow-sim.ps1 -NoSavedVars screenshot -o screenshot.webp

# Execute ad-hoc Lua after startup (or @path/to/script.lua)
.\scripts\wow-sim.ps1 -NoSavedVars --exec-lua "print(EverythingStatsForNerdsDB ~= nil)"
```

## First-Time CASC / Blizzard UI Setup

`wow-sim` needs Blizzard UI files for the Forever (`wowf`) profile:

1. Ensure WoW Forever is installed (auto-detected from Battle.net `product.db`),
   **or** set `WOW_INSTALL_PATH` to your WoW Forever directory, **or** configure
   `%APPDATA%\wow-ui-sim\install-paths.json`:
   ```json
   {
     "install_paths": {
       "wowf": { "install_path": "D:\\Games\\World of Warcraft Forever" }
     }
   }
   ```
2. If your installed Forever client build differs from `1.60.1.70707`, pass
   `--allow-ui-version-mismatch` (enabled by default in `scripts/wow-sim.ps1`).
3. Useful environment variables:
   - `WOW_SIM_NO_SOUND=1` — skip audio init (enabled by default in `scripts/wow-sim.ps1`)
   - `WOW_SIM_SOFTWARE_RENDER=1` — software GPU adapter for headless screenshots
   - `WOW_SIM_BIN` — override path to `wow-sim.exe`
   - `WOW_SIM_CASC=0` — disable CASC asset loading (only works once Blizzard UI is cached)

## Writing `wow-ui-sim` Tests

Place test files in `tests/*.lua` (loaded by `run-tests EverythingStatsForNerds`
after `EverythingStatsForNerds.toc`):

```lua
test("addon initializes", function()
    assertNotNil(EverythingStatsForNerds)
end)

async_test("timer callback fires", function(done)
    C_Timer.After(0, function()
        done(function()
            assertTrue(true)
        end)
    end)
end)
```

Available assertions: `assertEquals`, `assertNotEquals`, `assertTrue`,
`assertFalse`, `assertNil`, `assertNotNil`, `assertError`, `assertType`,
`assertAlmostEquals`, `assertContains`, `assertStartsWith`, `assertEndsWith`,
`assertMatches`, `assertCount`, `assertTableEquals`, `assertTableContains`.

Use `A_Admin` in tests to control simulated player identity, combat, party,
buffs, zone, and economy state.

> [!NOTE]
> Simulator checks validate addon loading, Lua execution, and UI layout in
> `wow-ui-sim`, but do not replace real-client testing for live CASC/server
> behavior.
