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

## 2. Meta Progression
Decided: bonuses are **light to medium**; most long-term progression comes from unlocks and difficulty.
Data in `data/meta.json`; logic in `src/meta/` (`Meta` = definitions + run modifiers, `Profile` = save).
- **Hub ("War Council")** between runs: last run's Renown itemised, career stats, upgrades and unlocks,
  faction + difficulty pickers, Begin run.
- **Profile** saved to `user://profile.json` (atomic write) the moment a run ends (Game checks
  `run.over and not run.recorded` every frame), so quitting after a run never loses Renown.
- **Upgrades** (tiers, rising costs; ~8.5k Renown total ≈ 23 bot runs): War Chest (+400 gold),
  Veterans (+20% starting army), Sword/Shield Drill (+1 attack/defense), Pathfinding (+10% move),
  Scouting (+1 sight), Foundations (pre-built Town Hall → Well → T3 dwelling), Prospecting (+25% mines).
- **Unlocks**: play as the Mire (400). Later: hero classes (after spells/skills), map sites, run variants.
- **Difficulty** 0–8, cumulative, +20% Renown per level; winning at the highest unlocked level unlocks
  the next. Warlord +15%, monsters grow 20%/week, −1 day, −30% starting army, monsters +20%,
  Warlord +15%, town gold −25%, −2 days. The Warlord's size uses the base 21 days.
- Bot check (20 runs each): base 7/20; all upgrades 10/20; all upgrades + difficulty 4: 9/20,
  + difficulty 8: 5/20. Mire (no upgrades) only 3/20: faction balance to revisit after play.

### Saving
- The run is autosaved after every change (and every 20 s for the clock, and on quit); launching
  the game resumes it. Quitting mid-battle resumes at the encounter dialog (same battle seed).
- Pause menu on the map (Esc / Start): Resume, Abandon run (counts as a defeat), Save and quit.
- The save is deleted once the finished run is banked; `run_id` guards against banking twice.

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

## 4. Adventure Map
- 36×36 square tiles, 8-direction movement. A step costs the terrain cost of the tile left:
  road 65, grass 100, dirt 125, sand/snow 150, swamp 175; diagonals ×1.41. Water, forests,
  mountains and rocks block. Hero: 1500 move points per day, sight radius 6, fog of war.
- **Guard zones**: a monster controls its tile and the 8 around it. Entering the zone starts
  the fight; paths can't pass through a zone (only end in it, or on the monster).
- Objects: resource piles and chests (picked up in passing), mines (flagged in passing, daily
  income), shrines (+1 attack/defense, once), creature dwellings (recruit, weekly growth),
  the player's town (recruit), the Warlord's fortress (assault = final battle).
- Weekly: town and dwelling growth, neutral monsters grow by 10%.
- Generation (`MapGenerator`): noise terrain + obstacles, start and fortress per the layout,
  road network (spanning tree over hubs + one loop), sealed pockets filled, then objects placed
  by difficulty = path distance from start. Guards on the main road and next to valuable objects.
  Monster strength 300 → 9500 gold value along a d^2.2 curve.
- **Map variety** (`data/biomes.json`, seeded per run; the first message names the land and its twist):
  - Biome = terrain mix, obstacle density, local monsters (3x as likely) and one twist:
    Green Meadows (none), Drowned Marshes (3 extra chests), Iron Highlands (narrow passes, extra gold + ore mine),
    Burning Sands (4 oases: +600 movement once a day each), Frozen North (half the wandering monsters, stronger;
    extra crystal mine), Old Forest (dense woods, extra wolf dwelling).
  - Layout: corner to corner, fortress at the heart, river (3 fords), ring of peaks in the middle.
  - Landmark: twin portals, dragon's hoard (5000 gold chest, big guard), observatory (reveals radius 14).
  - Then the whole map is rotated / mirrored (8 ways): the start can be in any corner or side.
  - Saves keep `map.biome` / `map.layout`. Changing the generator breaks replays of older runs (same seed, new map).
- Warlord army = rival faction, `warlord_strength` (0.6) × weeks × full (unboosted) growth.
  The Warlord in person (boss, v0.3): 0.8 → Bastion 9%, Mire 25%; then the new maps (biomes, layouts)
  made runs harder (0.7: 14% / 27%); faction traits first had Mire at 89% (the bog fed 20 imps a fight).
  Now (0.6, garrisons 4 / mine, rot 15%, bog 2% up to 6): Bastion 39%, Mire 58% (120 bot runs each).
  0.9 until the smarter battle AI (charges when 1.3x stronger, closes in on the whole army) and the
  shops / Caravan Post: the bot then won Bastion 13%, Mire 37% (120 runs); at 0.8 Bastion 23%, Mire 58%.
  The faction gap (Mire's Warlord fields Bastion troops) is open.
  Tuned with `tools/run_bot.gd` (which builds too): the bot wins 7/20 at 0.9 with town income 1000
  and 2500 starting gold. With income 500 / 1500 gold the bot won only 1/20 even at 0.6: buildings
  are a big gold sink, so the economy was raised (closer to HoMM2: castle 1000/day).
- Hero XP = half the value of enemies killed; levels at 600, 1800, 3600... (`xp_base` in data/hero.json); each level offers a choice
  (see Heroes). Treasure chests stop the hero and offer gold or the same amount as XP (`data/hero.json`).
- Map screen: click a tile to preview the path (green = today, red = later), click again to go.
  Gamepad: stick/d-pad cursor, A preview/go, B clear, right stick scroll, Y end day, X town, LB army,
  Start pause menu. Keyboard: E end day, T town, H army, C centre, Esc pause. Dialog buttons: d-pad + A, B back.
- Army screen: pick a slot, then another to move / swap / merge; split in half; dismiss (not the last stack).
  Slot order = deployment order in battle.
  Encounters offer Fight (battle screen) or Quick combat (AI vs AI).

## 5. Town & Economy
- Resources: **gold, wood, ore, crystal, ichor**. Start: 2500 gold, 5 wood, 5 ore. Town: 1000 gold/day.
- Buildings in `data/buildings.json`, one build per day, from anywhere (recruiting needs the hero at town, or a Caravan Post).
  - Dwellings T1–T5 (T1, T2 pre-built). A new dwelling's first week of growth is available at once;
    only built dwellings grow. T5 needs the faction's rare resource ("$rare": crystal / ichor).
  - Town Hall (+250/day), City Hall (+500/day): pay back in ~6 days, so build early or never.
  - Well (+25% growth), Citadel (+50% growth, needs Barracks-tier dwelling).
  - Marketplace: sell any resource for 100 gold, buy for 400.
  - Shops (bought from anywhere; Shop tab, `ShopPage`): Blacksmith / Bone Forge sells 2 minor + 1 major
    artifact a week at 1.5x value and drills +1 attack / defense; Mage Guild / Witch Hut sells 3 spells a week
    (max level = week, up to 3) and studies +1 power / knowledge. Lessons cost 1500 + 1000 per earlier lesson
    at that shop. Stock seeded per run / shop / week. Bought artifacts don't score (gold mustn't become Renown).
    Added after a playtest: gold had nothing to buy in the last week.
- Renown also counts the treasury left: 1 per 500 gold of resource value.
- Caravan Post / Toad Caravan: recruiting at the town with the hero away sends the creatures by caravan:
  +10% gold, they follow the road (move cost, guards ignored) at 2000 a day, at least 1 day, and join at
  the start of the day they arrive (wait while the army has no free slot). Drawn as a wagon on the map.
  Replaces HoMM's ferry heroes (added after a playtest: walking back each week wasn't fun).
- Weekly growth on day 1 of a week; pools accumulate.
- Pace (bot estimate, all battles manual): ~20 min of clicks; a person probably 35–45 min.
  The map HUD shows real play time; the run-over screen reports it.

## 5b. Battle rules added after playtesting
- Free strikes: a stack that moves away from an adjacent enemy (ends its move not adjacent to it)
  takes one hit from each such enemy first (no retaliation, doesn't use the enemy's retaliation).
  Sidestepping while staying adjacent is free. `Battle.free_strikers(s, dest)`; the AI prices it in;
  the move / attack preview warns ("Leaving: free hit from ...").

## 5c. Monster encounters
- Threat rating (hover + encounter dialog): `RunState.threat(id)` runs 4 seeded AI-vs-AI trial fights
  with the hero's army: Trivial / Easy / Fair / Hard / Deadly, win odds and expected losses. Cached.
- Back off: the encounter dialog offers it for monsters and the fortress (not the Warlord's march):
  the hero steps back to the tile it came from; spent movement stays spent.
- Losing any battle ends the run (user decision, kept after the first Deck playtest).
- Unit balance (tier sweep, equal gold, Bastion win %): T1 50, T2 58, T3 48, T4 60, T5 48/38
  after nerfing Marsh Wyrm (hp 33) and Rot Hydra (dmg 10-15) and buffing Spitter (hp 9, def 3).
  Bot: Bastion 13/40, Mire 9/20.

## 6. Heroes
- Stats: attack, defense, power (spell strength), knowledge (10 mana each).
- Level-up (2026-12-28, "more power scaling"): a seeded +1 primary stat by itself (attack / defense more
  often), then a choice of 3 skills (new or next rank) or, 30% of the time, a spell in the third slot.
  Skills (data/hero.json "perks", ranks up to 3): Logistics, Eagle Eye, Estates, Archery (+15% ranged),
  Offense (+10% melee), Armorer (-8% damage taken), Leadership (+1 speed, max 2), Sorcery (+15% spell damage),
  Mysticism (+2 mana / round), Necromancy (4% of the slain rise as Skeletons), First Aid (10% of the fallen
  return after a win). Battle effects go through the hero's "traits" (see 6c).
- Hero classes: deferred (user decision).
- Hero screen (H / LB, was "Army"): stats and mana with regen, army slots, spellbook (known spells
  with the hero's current numbers; right stick scrolls), artifacts.

## 6b. Magic (battle only for now)
Decided with the user: start with a few spells and learn more; one mana pool for the whole run;
heroes cast (not creatures); schools are Renown unlocks plus a light faction affinity.
Data in `data/spells.json`; logic in `Spells` (defs, numbers) and `Battle` (casting).
- Mana: max = 10 × knowledge; carries over between battles; +30% of max per day on the map,
  +(1 + knowledge/2) per battle round. Mage Towers refill it.
- Casting: once per round, on one of your stacks' turns, without using its action (Act.CAST).
- Schools and spells (amount = base + per_power × power; buffs last 2 + power/2 rounds):
  - Blast: Firebolt, Fireball (radius 1, hits your own stacks too), Chain Lightning (3 jumps, halving).
  - Enchant: Haste, Stoneskin, Bless (max damage), Slow, Weakness.
  - Invocation: Spirit Wolves, Fire Elemental, Earth Elemental (summoned for the battle only).
  - Necromancy: Life Drain (heals your most wounded stack), Raise Dead (revives for good),
    Animate Dead (an enemy corpse rises as skeletons for the battle).
- Access: Blast and Enchant for everyone; Invocation and Necromancy are War Council unlocks (500 each).
  Affinity: Bastion +1 power on Enchant; Mire +1 power on Necromancy and always has the school.
  Scholar upgrade: +1 starting spell per tier (2 tiers). Start: 2 random level-1 spells.
- Learning: 3 Mage Towers per map (spell levels ≤ 1 / 2 / 3 by distance), level-up spell option.
- The Warlord: power 2, knowledge 2, one spell of each level from any school (`warlord_power` /
  `warlord_knowledge` in MapGenerator). Bot: Bastion 6/20, Mire 3/20 (power 3/knowledge 3 gave 2/20).
- AI casting (BattleAI.choose_cast): best spell whose value beats cost × 8 gold per mana.
- Battle UI: Spells [B / LT] opens the spellbook; aim with mouse or cursor (purple outlines = valid
  targets, filled = affected hexes, preview shows damage/kills); right-click / B / Esc cancels.

## 6b2. Monster variety (2026-12-28)
- Elite guards (data/elites.json, `Elites`): 25% of guards past difficulty 0.2 are Frenzied (+3 att, +2 speed),
  Armored (+5 def), Vampiric (35% lifesteal) or Regenerating (15% of max health a round); a coloured glow
  on the map; beating one pays 35% of its army's value in gold.
- Mixed guards: past difficulty 0.3, 35% bring a second, weaker creature (25–40% of the value).
- Neutrals with abilities (units.json traits / on_hit / spell_immune): Skeleton Archer, Fire Imp
  (explodes: 3 per starting imp to all neighbours), Giant Spider (web = slow 2), Goblin Shaman (ranged hex =
  weakness 2), Stone Golem (spell immune), Basilisk (30% stun), Treant (slow 1 on hit, regen 10%), Young Dragon
  (flying, breath hits the hex behind the target). Costs tuned with sim.sh against same-tier units.
- Unit upgrades: town buildings upgrade_1..5 (on the built dwelling's card). Building one upgrades every
  creature of that kind the player owns, free (army, town pool, caravans; later arrivals via `RunState.own_unit`).
  A paid per-stack upgrade was tried first: base creatures arriving later (garrisons, caravans, map dwellings)
  then needed their own army slot and blocked recruiting; the bot fell from 37% to 10-28%.
  Upgraded units (units.json "upgrade_of") are never wild monsters nor in `UnitDB.ids_for_faction`.
- Balance after all of it (bot, 120 runs): warlord_strength 0.6 -> 0.77, xp_base 600: Bastion 38%, Mire 62%.

## 6c. Artifacts
Data in `data/artifacts.json`, logic in `Artifacts` (defs, summing mods) + `Hero` (`total_attack()`
etc., `daily_move()`, `all_spells()`, `battle_stats()`), effects applied in RunState / Battle.
- HoMM2-style: up to 8 carried, all active, no body slots. Found with full slots: a choice
  (RunState.choices, kind "artifact") to swap one (the old one stays on that tile) or leave it.
- Rarities and placement per map: 3 minor (unguarded, near start), 3 major (guarded, mid-map),
  1 relic (guarded, near the Warlord). Seeded on their own RNG; placed last in generation.
- Effects: hero stats; movement; sight; daily resources; recruit gold discount; +speed for all
  troops; mana per round; cheaper spells; +power for a school; granted spells; battle XP bonus;
  creatures that join each week.
- Rule-changing artifacts (2026-12-28): Vampire Fang (lifesteal), Twin Quiver (shooters fire twice),
  Thunder Maul (25% melee stun: the target loses its next turn; never the Warlord, never on retaliation),
  Gravedigger's Ring (Skeletons from the slain), Cloak of Shadows (guard zones shrink to the monster's tile:
  `AdventureMap.stealth`), Hourglass of Ages (+3 days, once), Warlord's Bane (+50% vs the Warlord),
  Bloodblade (+5 attack; each won battle costs every stack 5%), Gambler's Dice (damage 0.5x–2x),
  War Horn (hasted for 2 rounds), Phoenix Feather (relic: the first wiped-out stack rises at half).
  Dragon Egg (counts won battles while carried, `RunState.egg_wins`; at 4 it hatches 1 Young Dragon, waiting
  for a free slot if needed; then +1 dragon each new week while carried). Bot, egg from day 1: Bastion 31% -> 62% (Vampire Fang 55%,
  Sword of Valor 47%); 3 wins / 2 dragons gave 70%.
  Battle-side ones are traits (`Artifacts.TRAIT_KEYS` -> hero "traits" -> `Battle.trait_of`).
- Score: an artifact's "value" counts as gathered the first time it is gained (found_artifacts).
- Meta: Heirloom upgrade starts the run with a random minor artifact per tier (2 tiers).
- The Warlord claims any relic still lying on the map when the final battle starts (never picked
  up, or swapped out and left): `RunState.warlord_relic()`, applied in `_start_encounter` via
  `Artifacts.apply_to_battle_hero`. Relics useless in battle have `warlord_mods` (Endless Purse:
  +2 attack/defense; Seven-League Boots: +1 troop speed). Warned on day 1, on the fortress tile and
  in the final encounter dialog. Bot: Bastion 4/20, Mire 7/20 (was 5 and 8).

## 7. Content (v1)
Two playable factions with 5 tiers each, plus neutrals and a Warlord army.
Each faction has a battle trait (every stack of its units, the Warlord's army too) and a run trait
(`data/factions.json`, `Factions`; shown on the War Council and in the Guide):
- Bastion: **Shield wall** (+1 defense per adjacent allied stack, up to +3; `BattleStack.formation_bonus`,
  kept up to date by `Battle._update_formations`) and **Garrisons** (each week, 2 Levies per held mine in the town pool).
- Mire: **Rot** (melee hits rot the target: a fifth of the hit again at each of the next 2 round starts, no healing
  meanwhile) and **the bog feeds** (after a won battle, Bog Imps join worth 2% of the enemy's losses, up to 6: at 10% / 20 the free imps
  snowballed, Mire won 89%).
- **Bastion** (order, steel and sunlight): Levy, Crossbowman, Halberdier, Outrider, Sunblade.
- **Mire** (swamp, rot and slime): Bog Imp, Spitter, Mudhulk, Marsh Wyrm, Rot Hydra.
- Neutrals: Wolf, Bandit, Goblin, Harpy, Troll, Ogre.
- Summons (faction "summon", never on the map): Spirit Wolf, Fire/Earth Elemental, Skeleton.

Unit stats live in `data/units.json`.

## 8. Technical Architecture
- `src/core/` — pure logic (hex math, data loading). No nodes, no rendering.
- `src/combat/` — battle state machine + AI. Fully deterministic from a seed.
- `src/map/`, `src/town/`, `src/run/`, `src/meta/`.
- `src/ui/` — scenes and rendering, read state from the logic layer, send actions to it.
- Logic emits an **event log** (move, attack, death, turn...) that the UI plays back as animations.
- Tests: `./run_tests.sh` runs every `tests/test_*.gd` headless.
- Balance: `tools/sim.gd` runs many AI-vs-AI battles to give win rates.

## 9. Roadmap
1. ✅ Design doc, project skeleton
2. ✅ Hex combat logic + AI + tests (balance is preliminary: see sim tools)
3. ✅ Battle screen (placeholder art), playable against AI
4. ✅ Adventure map logic + generation + screen
5. ✅ Town & economy (buildings, growth, income, market)
6. ✅ Run loop: time limit, Warlord, scoring
7. ✅ Meta hub (profile, upgrades, Mire unlock, difficulty levels)
8. Art ✅, audio ✅ (sound effects and music picked by ear in tools/sound_check.tscn; creature voices), gamepad / Steam Deck polish, settings ✅ (hub + pause menu), main menu ✅, packaging ✅ (Linux release + web build, v0.2.0; v0.3.0: the Warlord in person, map variety, faction mechanics; v0.4.0: rule-changing artifacts, elite and mixed guards, skills, new monsters, unit upgrades)

## 10. Known issues
- **Web: rare tab hang** (open). About 1 page load in 10–25 in the web smoke test, the tab stops answering
  (Marionette screenshot / navigate time out); the user once saw the whole tab freeze on the War Council. Seen on
  the menu and on the dev battle page (there right as the battle starts: map music logged, battle music never).
  Not the cause: Firefox on the user's Wayland desktop (fixed, still happens on Xvfb), the window resize, hub.ogg.
  A muted run never hung in 9 tries (not conclusive). No threads in game code. Stack captures are blocked by
  Firefox's sandbox; next step: CPU of the content process at the hang (busy loop vs blocked), e.g.
  sample all descendants of the Firefox process (page processes hang off a forkserver). release.sh retries the smoke once.
