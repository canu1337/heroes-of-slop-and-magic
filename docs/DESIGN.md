# Heroes of Slop and Magic — Design Document

Working title. A roguelite take on classic hex-based fantasy strategy: each run is
one small adventure map with a hero, a town, a time limit and a final boss.
Between runs, a persistent meta-progression layer unlocks new options.

All factions, units, names and art are original. We borrow genre mechanics
(adventure map + hex tactical battles + town building), not any specific game's content.

Target platforms: Linux desktop and Steam Deck (1280×800, gamepad-first friendly).
Engine: Godot 4.8, GDScript.

---

## 1. The Run

A run is one generated map, played in days and weeks.

| Parameter         | Default                      |
|-------------------|------------------------------|
| Map size          | ~36×36 tiles                 |
| Time limit        | 3 weeks (21 days)            |
| Player heroes     | 1 main hero (more later)     |
| Player town       | 1 starting town              |
| Objective         | Defeat the Warlord           |

### Flow
1. **Start**: hero + small army + town (faction chosen from unlocked ones), meta bonuses applied.
2. **Explore** (days 1–21): move the hero (movement points per day), pick up resources,
   capture mines, fight neutral stacks, visit sites (stat shrines, dwellings, treasure),
   build in town, recruit.
3. **Weekly growth**: on day 1 of each week, town dwellings produce new recruits,
   neutral stacks on the map grow.
4. **The Warlord**: lives in a fortress at the far side of the map. The player can
   assault it at any time. **When the time limit expires, the Warlord marches on the
   player's hero** and the final battle is forced: every run ends with a climax.
5. **End**: win (Warlord defeated) or loss (main hero defeated). Either way the run is scored.

### Scoring → Renown (meta currency)
- Value of resources gathered over the run
- Value of enemy creatures defeated (sum of unit values killed)
- Objective bonus for defeating the Warlord
- Early-win bonus: per day left on the clock
- Losing still pays out, at a reduced rate (e.g. 50%), so every run makes progress.

## 2. Meta Progression (first pass, easy to change)

Spent in a hub between runs with **Renown**:
- **Unlocks**: new factions, new starting heroes, new map sites/events, harder difficulty tiers.
- **Permanent bonuses**: starting gold, starting troops, an extra pre-built town building,
  +1 hero stat, more movement points.
- Difficulty tiers (later): shorter time limits, stronger Warlord, better rewards.

## 3. Tactical Battles

- Hex grid **11 columns × 9 rows**, pointy-top hexes, "odd-r" offset layout.
- Attacker deploys on column 0, defender on column 10. Armies have **5 slots**.
- A few random obstacles in the middle columns (map stays connected).
- **Turn order**: by speed (highest first) each round; ties → a seeded coin flip per round picks which side goes first, then slot order.
- **Actions**: move, melee attack (move adjacent then strike), shoot, wait, defend.
  - *Wait*: act again at the end of the round (waiting stacks act slowest-first). Once per round.
  - *Defend*: +25% defense (min +1) until the stack's next turn.
- **Retaliation**: a stack hit in melee strikes back once per round (unless the
  attacker has `no_retaliation`, or the defender has `unlimited_retaliation`).
- **Ranged**: shooters with shots left can target anyone, unless an enemy stands
  adjacent to them; then they must melee, at half damage.
- **Damage**:
  - base = sum of per-creature rolls in [min, max] (above 10 creatures: 10 rolls scaled up)
  - attack > defense: +5% per point (max +300%); defense > attack: −2.5% per point (max −70%)
  - minimum 1 damage
- Hero stats (attack, defense) add to all their stacks. Spells come later.
- Battle ends when a side has no living stacks. A 100-round cap is a safety net (defender wins).

### Unit abilities (v1)
`flying` (ignores blocking, moves up to speed in hex distance), `double_strike`,
`no_retaliation`, `unlimited_retaliation`. Ranged units have `shots > 0`.

### Battle screen (decided)
- 1280×800 layout: turn-order bar on top, hero panels on the sides, stack info + attack preview
  (damage, kills, expected retaliation) + log + buttons at the bottom. Whole field visible.
- Side-view figures standing on hexes (placeholders now, sprites later).
- Mouse: the part of the enemy hex under the cursor picks where you attack from.
  Gamepad: left stick / d-pad moves a hex cursor, right stick picks the attack side,
  L1/R1 cycle targets, A confirm, B back to active stack, Y wait, X defend, Start auto, Select speed.
- Speeds 1x / 2x / 4x / instant. Auto-battle toggle.
- **Retreat**: available to armies with a hero, on your turn. The army is lost; the hero
  reappears in town with the town's current recruits and loses 2 days.
- **Quick combat**: auto-resolve fights from the map (planned with the map).
- No pre-battle deployment phase: slot order in the army screen decides placement.

## 4. Adventure Map (planned)
- Tile grid with terrain cost (road < grass < rough < swamp), impassable terrain.
- Hero movement points per day, derived from slowest unit + bonuses.
- Objects: resource piles, mines (daily income), neutral stacks, shrines (+stat),
  creature dwellings, treasure chests (gold or XP), the player town, the Warlord's fortress.
- Fog of war.
- Procedural generation from a seed: zones around the player start getting harder
  toward the Warlord.

## 5. Town & Economy (planned)
- Resources: **gold, wood, ore, crystal, ichor**.
- One build per day. Buildings unlock dwellings (tiers 1–5), boost growth, give income.
- Recruiting from dwellings using weekly growth.

## 6. Heroes (planned)
- Stats: attack, defense, (spell power, knowledge later).
- Level up from XP earned in battles: pick one of two stat/skill choices.

## 7. Content (v1)
Two playable factions with 5 tiers each, plus neutrals and a Warlord army.
- **Bastion** (order, steel and sunlight): Levy, Crossbowman, Halberdier, Outrider, Sunblade.
- **Mire** (swamp, rot and slime): Bog Imp, Spitter, Mudhulk, Marsh Wyrm, Rot Hydra.
- Neutrals: Wolf, Bandit, Ogre.

Unit stats live in `data/units.json`.

## 8. Technical Architecture
- `src/core/` — pure logic (hex math, data loading). No nodes, no rendering.
- `src/combat/` — battle state machine + AI. Fully deterministic from a seed.
- `src/map/`, `src/town/`, `src/run/`, `src/meta/` — added as we build them.
- `src/ui/` — scenes and rendering, read state from the logic layer, send actions to it.
- Logic emits an **event log** (move, attack, death, turn...) that the UI plays back as animations.
- Tests: `./run_tests.sh` runs every `tests/test_*.gd` headless.
- Balance: `tools/sim.gd` runs many AI-vs-AI battles to give win rates.

## 9. Roadmap
1. ✅ Design doc, project skeleton
2. ✅ Hex combat logic + AI + tests (balance is preliminary: see sim tools)
3. ✅ Battle screen (placeholder art), playable against AI
4. Adventure map logic + generation + screen
5. Town & economy
6. Run loop: time limit, Warlord, scoring
7. Meta hub
8. Art, audio, gamepad / Steam Deck polish, packaging
