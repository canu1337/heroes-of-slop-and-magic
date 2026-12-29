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
- `godot --headless --path . --script res://tools/map_preview.gd -- /abs/out.png SEED` renders a generated map.
- `tools/bot.sh N [same args]` runs the bot on all cores (16) and sums; ~50 s for 40 runs. Use it, not run_bot directly.
- `godot --headless --path . --script res://tools/run_bot.gd -- N [warlord=X] [income=N] [gold=N] [meta=max] [heat=N] [faction=ID] [wl_power=N] [wl_knowledge=N] [verbose]` plays N runs with a bot (also prints a human play-time estimate and how much of the map was used).
- Release: `tools/release.sh [--no-tests]` -> build/release/heroes-of-slop-<ver>-linux.tar.gz (smoke-tested in a
  throwaway XDG_DATA_HOME) and -web.zip (single-threaded web build; needs the web export templates);
  Web engine files are renamed index.<content hash>.* (tools/web/hash_names.py, cache busting); only index.html
  keeps its name and must be served with Cache-Control no-cache (tools/web/Caddyfile.example).
  `tools/serve_web.sh` serves it at localhost:8060; `tools/web_smoke.sh` plays it in Firefox (Xvfb, throwaway
  profile, Marionette via tools/web/marionette.py): menu + an AI battle, frames/s, screenshots in build/web_smoke/,
  fails on engine errors in the browser console. Release web builds can't open another scene: use the
  `battle` script step (dev args go in index.html's GODOT_CONFIG "args" after "--").
  Fonts: Fredoka + bundled DejaVu Sans fallback, no system fonts (test_ui_kit checks every character). Version = project.godot `config/version` (main menu, saved
  in each run as `game_version`; bump it for every release). App icon / splash: `tools/art/app_icon.py`.
  `art/` and `build/` have `.gdignore` (never imported, never exported). Web: no Exit button, no fullscreen at launch.
- Steam Deck (steamdeck.local, user deck, SSH key set up, SteamOS Desktop Mode / Wayland):
  `tools/deploy_deck.sh [run <game args>]` exports a debug build (export_presets.cfg) to `~/Games/heroes-of-slop`
  and optionally launches it on the Deck's screen, e.g. `run --seed=7 "--script=wait:2" --screenshot=/tmp/x.png`,
  then `scp deck@steamdeck.local:/tmp/x.png`. Always pass `--seed` (throwaway profile) so the real one is untouched.
- Run journal / replay: every finished run is archived (state + journal) in `user://runs/` (next to the
  run save; newest 20). `tools/deck_runs.sh` fetches the Deck's to `build/deck_runs/`, then
  `godot --headless --path . --script res://tools/replay.gd -- /abs/file.save [upto=N] [battle=K] [quiet]`
  replays it action by action (prints REPLAY OK if it rebuilds the saved state) and can print a fight blow by blow.
- Display: the project prefers the native Wayland driver (`display_server/driver.linuxbsd`): through
  XWayland, KDE's fractional scaling (the user's desktop is 1.6x) stretched the window and blurred the text.
  Without Wayland (Xvfb, Deck Gaming Mode) Godot falls back to X11 but logs 3 "Can't connect to a Wayland
  display" errors: add `--display-driver x11` where a log must be clean (release.sh does), and to every
  off-screen (Xvfb) run: with WAYLAND_DISPLAY unset it would otherwise try the socket wayland-0 and could
  open on the user's desktop (theirs is wayland-1 today, so it fails only by luck).
- Screenshots render off-screen with Xvfb (installed):
  `xvfb-run -a -s "-screen 0 1280x800x24" godot --path . --display-driver x11 --resolution 1280x800 -- --seed=7 --speed=3 --screenshot=/abs/out.png --shot-after=1.5`
  then Read the PNG. Options: `--autoplay` (AI both sides), `--speed=3` (instant), `--pad` (gamepad cursor),
  `--hover=c,r[,dx,dy]` (cursor + attack direction), `--click=c,r[,dx,dy]` (real OS-level click, then shot).
  `--spellbook` (open it), `--log` (battle log), `--aim=SPELL` (aim a spell; combine with `--hover`).
  Those are for the standalone battle scene (`godot --path . res://scenes/battle_screen.tscn -- ...`).
  The main scene (Game) starts on the main menu (`MainMenu`: Play / Continue, Settings, Exit; `--menu` with `--seed`),
  then the hub; `--seed=N` skips both and uses a throwaway profile
  (add `--profile=/abs.json` / `--save=/abs.save` to use files, `--hub` to show the hub, `--faction=`, `--heat=`,
  `--reveal` to lift the fog).
  Never let tests or dev runs write the real `user://profile.json` or `user://run.save`
  (in tests set `game._args = {"profile": ..., "save": ...}` before adding it to the tree).
  Game also takes `--screenshot=PATH "--script=click:x,y|key:E|pad:A|wait:1|shot:PATH"`
  to drive the whole game with real input events (map tiles in tile coords); script step `settings` opens Settings, `battle` a random battle.
- Prefer `--click` / pushed input events over calling handlers directly when verifying input:
  a root Control with the default mouse filter once swallowed all field clicks while code-level checks passed.

- Idle cost: `xvfb-run -a -s "-screen 0 1280x800x24" godot --path . --resolution 1280x800 --script res://tools/perf_idle.gd -- [secs=6] [lowcpu] [off=scripts|map|side|all]`
  prints frames drawn/s, draw calls/frame and which nodes redrew while idling on the map.
  Hub and map run in low-processor mode (`Game.set_low_cpu`: frames only on change; off in battles).
  Draw many small untextured shapes through `TriBatch` (one draw call), not one draw_* call each.
- Audio: `python3 tools/audio/prepare_sfx.py [packs_dir=build/audio_packs]` rebuilds assets/audio/sfx from the CC0 packs
  (sources in assets/audio/LICENSES.md) and rewrites data/audio.json's "sfx". I can't hear: verify with
  `--audio-log` (game or battle scene) which prints every sound / music switch; the user judges by ear.
  Tests, headless runs, `--screenshot` runs and `--mute` are silent (no playback at all).
  The user reviews sounds with `godot --path . res://tools/sound_check.tscn` (play each file / as in game,
  OK / Wrong / Unsure + note); verdicts land in tools/audio/review.json: read it before changing sounds.
  `python3 tools/audio/candidates.py` lists alternatives per sound (pools in that script) for the tool's
  Alternatives view; the user's "picks" there override prepare_sfx.py's sources (music picks too).
  The packs live in build/audio_packs/ (git-ignored; re-download from LICENSES.md if lost).
  Units have a `voice` (data/units.json: human, goblin, beast, brute, slime, fire, stone): battles play
  `hit_<voice>` / `death_<voice>` via `Audio.play_voiced` when picked, else plain hit / death.
  A music track has "file" or "files" (one picked at random each start; `Audio.music_files`).
- Art: `tools/art/art.py` (Muse Image 2 sprites, see `docs/ART.md`).
- Licence: LICENSE = the plain Unlicense text (keep it pure: GitHub detects it); README.md lists the exceptions: assets/audio (CC0, own credits) and assets/fonts (OFL / DejaVu);
  release.sh ships it as LICENSE.txt. Repo: https://github.com/canu1337/heroes-of-slop-and-magic (public; branch master).
- `python3 tools/transcript.py` rebuilds docs/CONVERSATION.md (the user's prompts + Claude's replies from every
  session of this project, no thinking / tool calls). The user wants it updated from time to time: rerun it
  and commit when a chunk of work is done.

## Architecture
- `src/core/` — pure logic: `Hex` (odd-r offset hex math), `UnitType`, `UnitDB` (loads `data/units.json`),
  `Factions` (`data/factions.json`: Bastion shield wall / garrisons, Mire rot / bog feeds).
- `src/combat/` — `Battle` (deterministic state machine, seeded RNG, event log, hero spells via Act.CAST),
  `Spells` (`data/spells.json`), `Warlords` (`data/warlords.json`: the boss archetypes; the boss is a
  stack with `boss = true` from `hero["boss"]`, killing it wins; fortress walls when `boss.walls`),
  `BattleStack`, `BattleAI` (greedy, value-based, threat-aware positioning).
  Battle traits: `Battle.trait_of(stack, key)` sums the side's traits (hero dict "traits" = artifacts
  `Artifacts.TRAIT_KEYS` + skills' "traits" in data/hero.json), the stack's elite traits (`Elites`, data/elites.json)
  and its unit's "traits" (units.json; also "on_hit" {spell, rounds} and the "spell_immune" ability).
  Map guards: data {unit, count, elite?, extra?: [{unit, count}]}; `RunState.monster_army(data)` builds the army.
- `src/map/` — `AdventureMap` (tiles, pathfinding, guard zones, fog), `MapObject`, `Hero`, `MapGenerator`
  (biomes / layouts / landmarks from `data/biomes.json`, then a random rotation / mirror),
  `Artifacts` (`data/artifacts.json`).
- `src/town/` — `Buildings` (loads `data/buildings.json`; costs, names, dwelling → unit).
- `src/meta/` — `Settings` (volumes, fullscreen, battle speed; `user://settings.json`, `Settings.current`;
  dev runs / tests use path "" unless `--settings=PATH`),
  `Meta` (`data/meta.json`: upgrades, unlocks, difficulty; builds a run's `mods` dict),
  `Profile` (Renown, purchases, save/load at `user://profile.json`; `record_run` banks a run once).
- `src/run/` — `RunSave` (mid-run save: whole RunState via var_to_str, `user://run.save`), `RunState`: the whole run (clock, resources, encounters, recruiting, renown). UI reads `events`.
- `src/ui/` — `Game` (scenes/game.tscn, main scene: menu <-> hub <-> map <-> battle; banks finished runs), `MainMenu` (key art assets/ui/menu_art.jpg = art/assets.json "menu_art"), `HubScreen` (War Council), `MapScreen`/`MapView` (toy sprites via `MapArt`, data/map_art.json; vector fallback), `TownDialog` (build/recruit/market), `MarketDialog`, `HeroDialog`, `RecruitDialog`,
  `Dialog`, `GuideDialog` (the in-game Guide: data/guide.json, F1 / pause menu / War Council; test_guide checks its numbers against the rules: update it when rules change), `UiKit` (labels, buttons, icons from assets/icons, `dialog_frame` = the standard dialog look, `floor_bg`),
  `UiTheme` (global Theme from assets/ui pieces built by tools/art/ui_pieces.py; Fredoka font; type variations
  Inset / Selected / RibbonNavy / RibbonRed / NavyButton / RedButton / Title / Header / Dim), `StatBar`, `Pips`, `Toasts`,
  `HeroCard` / `Minimap` (map HUD), `BattleHeroCard` / `UnitCard` (battle HUD), `ResourceIcons` (vector resource icons, shared by UI and map), `ResourceBar`/`ResourceIcon`
  (icon + amount rows: top bar, costs, income), `BattleScreen` (scenes/battle_screen.tscn; standalone = random dev battles), `BattleField` (grid + highlights), `StackToken` (unit figure on a team disc; hop / tilt / topple tweens), `UnitSprites` (toy sprites, Lanczos-scaled to screen px), `ToyDraw` (sprite + grounded shadows, shared by map and battle), `BattlefieldArt` (data/battlefields.json: felt-mat background + `PropToken` obstacles per terrain; dev `--terrain=`),
  `InputSetup` (actions registered in code), `Audio` (Audio.play(id) / Audio.music(track); ids in data/audio.json;
  buttons click automatically; quit via Audio.quit(tree)), `InputHints` (last device used; `bind` / `bind_tooltip` button hints
  that relabel on device change: never hard-code "[E/Y]" in a label), `Palette`.
- Logic never touches nodes/rendering. UI (later, `src/ui/`) reads state and replays `Battle.events`.
- Content lives in `data/*.json`, not code.

## Conventions
- GDScript with static types; `class_name` for logic classes (tests rely on the global class cache,
  which `run_tests.sh` refreshes with `godot --headless --import`).
- Tests: `extends "res://tests/framework/test_case.gd"`, methods `test_*`, use `check` / `check_eq`.
- Tests must not depend on speed-tie order (it's a seeded coin flip): set positions and use a
  helper to pass the turn to the stack under test.
- UI input logic is tested by instantiating the scene in tests (`tests/test_battle_screen.gd`).
  Test methods may `await` frames (the runner awaits them): containers need a frame or two to lay out
  before clicking controls, and a `queue_free`d dialog still eats clicks until the frame ends.
- Hero stats with artifacts: use `hero.total_attack()` / `total_power()` / `daily_move()` / `all_spells()`;
  the plain fields are the base values (level-ups and shrines change those).
- Summoned stacks have `summoned = true` and slot >= ARMY_SLOTS: never in surviving_army / losses_value.
  Use `get_speed()` / `get_attack()` / `get_defense()` (spell effects), never `type.speed` in battle logic.
- Every public RunState action calls `_j(op, args)` first (the journal); internal calls use the
  `_`-prefixed versions (`_end_day`, `_resolve_battle`, `_battle_request`) so nothing is journaled twice.
  Replays call the public methods, so a new player action needs `_j` or replays break (test_journal).
- New RunState fields must be added to `RunSave.to_dict/from_dict` (test_run_save checks a
  restored run plays on identically).
- `RunState.choices` queues player decisions (level-up rewards, chests); `can_act()` is false until
  `choose(i)` resolves them. The bot and tests must resolve them too.
- Analog triggers are not InputMap actions (each motion event re-fires "pressed"): use
  `InputSetup.trigger_pulled(event, axis)` (edge + hysteresis) for trigger buttons.
- Gamepad A / B are added to `ui_accept` / `ui_cancel` in InputSetup (Godot's defaults have no pad
  buttons). Use `UiKit.focus_later(control)` instead of `grab_focus.call_deferred()`.
- Dialogs add themselves to the `modal` group so MapScreen ignores map input while they are open.
- `tests/test_scripts_compile.gd` loads every script/scene, so parse errors fail the suite.
- Every new logic feature gets tests. Balance changes get checked with the sim tools.
