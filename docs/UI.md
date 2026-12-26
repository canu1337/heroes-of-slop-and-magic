# UI layout and style (approved by the user 2026-12-26; implemented)

Implemented: UiTheme + assets/ui pieces (tools/art/ui_pieces.py), 25 icons (art.py kind "icon", assets/icons),
map HUD, battle HUD, dialog frame, town tabs, hero screen, hub. Unexplored map tiles show the wooden floor.
Button hints follow the device in use (InputHints: keyboard glyphs after keys / mouse, pad glyphs after a
pad; key names follow the keyboard layout). Whole battle log on L / R3 (or click the log lines). Monsters
show a threat badge (icon + tag coloured by rating) in the map context card.

Style: board-game components with a touch of felt (user pick): cream cardboard cards with stitched edges,
navy headers for the player, deep red for the enemy, token-shaped buttons, a chunky rounded font.
The UI pieces lie on the wooden bedroom floor that frames the play area. **No decorative toys on the floor**
(user, 2026-12-26).

## Principles
1. **The board is the star.** The map / battle mat gets the most space; UI cards sit on the floor around it
   and never cover the play area (only transient popups and dialogs do).
2. **Same zones on every screen.** Top = time / turn state. Right (map) or sides (battle) = "who".
   Bottom-left = context card for whatever is under the cursor. **Bottom-right = actions; the main action
   is always the bottom-right-most button** (End day, Retreat-row, Begin run, Done).
3. **Show, don't tell.** Icons + numbers, bars for movement / mana / XP / HP, pips for days and tiers,
   unit sprites instead of unit names wherever a unit is meant. No paragraphs of stats.
4. **Answer "what happens if I press A?" before it happens.** The context card / action preview states the
   result: path cost in days, guard threat, damage and kills, retaliation, free hits.
5. **Details on demand.** Hover (or the pad cursor) shows a card; permanent panels hold only what is needed
   every turn. Events become short toasts that fade; the full log lives behind a key.
6. **Pad parity.** Every button shows its key / pad glyph; the context card lists the pad prompts.

## Adventure map
- Top strip: resources (hover = income per day) | centre ribbon: Week · Day with a 7-pip week track and
  "Warlord marches in N days" (turns red ≤ 5) | Menu (save / settings / quit / full log).
- Right column: Hero card (portrait, level + XP bar, movement bar, mana bar, ATK/DEF/POW/KNW icons, army as
  5 slot cards with sprites and counts, Hero screen button) → minimap (stitched frame, viewport rectangle)
  → Town and End day (red) buttons at the bottom-right.
- Bottom-left context card: object under the cursor with icon, guard + threat badge, path cost in days,
  pad prompts.
- Toasts top-right of the map area for pickups / events.

## Battle
- Top: Round token + turn order as unit cards (sprite + count, side colour header), current card raised;
  hovering a card highlights the stack on the mat and vice versa.
- Sides: slim hero cards (portrait, ATK/DEF/POW, mana bar, Spellbook button on ours; enemy spells on hover).
  Spells are not listed on the side cards (user, 2026-12-26): only in the spellbook (B / LT).
  The whole mat and its floor frame stay visible.
- Bottom: unit card (hovered or active: stats, HP bar, effects) | **action preview, large**: damage, kills,
  retaliation, free hits; last log line, full log on L | action tokens Wait / Defend / Spells / Auto / Speed,
  Retreat set apart in red at the far right.

## Dialogs
- Big cardboard card over a dimmed board: header ribbon (faction colour), close ✕ (B) top-right, primary
  action bottom-right, tabs as felt ribbons switched with LB / RB.
- Town = one dialog with Build | Recruit | Market tabs. Build: dwellings in one row tier 1 → 5 with the unit
  sprite on each card, economy / growth buildings below, a detail card for the selection (gives, cost with
  missing resources in red, requirement chain); "one build per day" shown as a token.
- Hero: portrait + stats | army slot cards with sprites | artifact slots | spellbook tab.
- Encounter: enemy card with sprite, count range, threat badge; Fight / Quick combat / Back off.
- Hub (War Council): faction choice as two big cards with the hero toy, upgrades as a grid of cards
  (icon, tier pips, cost token), Begin run bottom-right.

Wireframes were drawn with PIL for review (map, battle, town); regenerate from this file if needed.
