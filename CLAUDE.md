# Heroes of Slop and Magic

Roguelite hex-strategy game (adventure map + tactical hex battles + meta progression).
Claude writes all of the code; no human reads it. Optimise for correctness, tests and
clarity for future Claude sessions. See `docs/DESIGN.md` for the game design and roadmap.

## Tooling
- Godot 4.8 is installed system-wide: `godot` (from pacman). Do not download engine binaries.
- Shell is zsh: unquoted `$VAR` does not word-split; use `${=VAR}` or write scripts.
- `./run_tests.sh [filter]` — imports the project, then runs all `tests/test_*.gd` headless.
  Fails on any test failure or GDScript error.
- `./sim.sh <army> vs <army> [n=200]` — AI-vs-AI battle sim. Army = `unit:count,unit:count`.
- `tools/tier_sweep.sh` — Bastion vs Mire, same tier, equal gold (`N=60` env for fewer runs).
- Screenshots render off-screen with Xvfb (installed):
  `xvfb-run -a -s "-screen 0 1280x800x24" godot --path . --resolution 1280x800 -- --seed=7 --speed=3 --screenshot=/abs/out.png --shot-after=1.5`
  then Read the PNG. Options: `--autoplay` (AI both sides), `--speed=3` (instant), `--pad` (gamepad cursor),
  `--hover=c,r[,dx,dy]` (cursor + attack direction), `--click=c,r[,dx,dy]` (real OS-level click, then shot).
- Prefer `--click` / pushed input events over calling handlers directly when verifying input:
  a root Control with the default mouse filter once swallowed all field clicks while code-level checks passed.

## Architecture
- `src/core/` — pure logic: `Hex` (odd-r offset hex math), `UnitType`, `UnitDB` (loads `data/units.json`).
- `src/combat/` — `Battle` (deterministic state machine, seeded RNG, event log),
  `BattleStack`, `BattleAI` (greedy, value-based, threat-aware positioning).
- `src/ui/` — `BattleScreen` (scenes/battle_screen.tscn, the current main scene; dev mode rolls random
  battles), `BattleField` (grid + highlights), `StackToken` (side-view placeholder figure),
  `InputSetup` (actions registered in code), `Palette`.
- Logic never touches nodes/rendering. UI (later, `src/ui/`) reads state and replays `Battle.events`.
- Content lives in `data/*.json`, not code.

## Conventions
- GDScript with static types; `class_name` for logic classes (tests rely on the global class cache,
  which `run_tests.sh` refreshes with `godot --headless --import`).
- Tests: `extends "res://tests/framework/test_case.gd"`, methods `test_*`, use `check` / `check_eq`.
- Tests must not depend on speed-tie order (it's a seeded coin flip): set positions and use a
  helper to pass the turn to the stack under test.
- UI input logic is tested by instantiating the scene in tests (`tests/test_battle_screen.gd`).
- `tests/test_scripts_compile.gd` loads every script/scene, so parse errors fail the suite.
- Every new logic feature gets tests. Balance changes get checked with the sim tools.
