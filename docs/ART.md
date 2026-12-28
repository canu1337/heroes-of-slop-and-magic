# Art

Style (user, 2026-12-26): **animated-film action-figure toys** — chunky proportions (big head, stocky body),
glossy plastic with ball joints and seams, serious / threatening faces (no smiles), no base. (Painted miniatures
were tried first and rejected: busy and unreadable when small.) Figures face right
(three-quarter view); the game flips the enemy side. Team colour is shown in game by a coloured disc
under each figure (StackToken), not by the plastic.

## Pipeline (`tools/art/art.py`, Meta Muse Image 2)
- Prompts: `art/assets.json` — shared `style`, per-faction `colors`, one entry per asset (`kind`, `color`, `prompt`).
- `gen ID... [--n 2]` — the picked style anchor (`art/picked/style_anchor.png`) is sent as @Image1 reference
  (edits endpoint), raw candidates land in `art/raw/<id>/` (git-ignored, with log.jsonl). ~$0.01/image,
  capped by `ART_BUDGET_USD` (default 5); `spend` shows the total.
- `sheet ID...` → `art/raw/_sheet.png` contact sheet; `pick ID N` → `art/picked/ID.png` (committed).
- `process all` → background keyed out (measured hot-pink, not #FF00FF), despilled, trimmed, 256 px tall
  → `assets/units/<id>.png`. Game code loads them through `UnitSprites` (falls back to a vector figure).
- Key: `$MODEL_API_KEY` / `$META_API_KEY` / `~/.config/heroes-of-slop/model_api_key`. Never print it.

New unit = add its prompt to assets.json, `gen`, `sheet`, `pick`, `process` (test_unit_sprites checks every unit has one).

## Battlefields
**Now felt mats** (user, 2026-12-26: `bff_*` in assets.json, flat felt patterns only — no sewn-on trees/rocks/ponds,
which read as obstacles), same floorboards. The printed-rug version below was the first pick and is gone.
Style B (user pick 2026-12-26): toy battle on a kid's bedroom floor — a play rug printed with the terrain
(grass, dirt, sand, swamp, snow; `assets/battlefields/<terrain>.png`, `bf_*` in assets.json), wooden
floorboards around it, plus **fantasy toy props** on obstacle hexes (`prop_*`, assets/objects/), not household
objects. `data/battlefields.json` maps terrain -> props, prop heights, optional highlight colour.
The battle's terrain is the map tile under the encounter (`RunState._battle_request()["terrain"]`).
UI wish for the redo: keep the floorboards / rug visible as part of the UI (frame the board, don't cover it).

## Adventure map
Objects are `map_*` toys (assets/objects/), mapped in `data/map_art.json` (kind[:faction|resource|terrain] ->
sprite, height / max width in tiles). Trees / rocks reuse the battle props per terrain; mountains have grass,
snow and desert versions. Monsters on the map are their unit sprite.
Terrain (user pick 2026-12-26): **felt patchwork** — `assets/terrain/felt/<terrain>.png` (tex2_felt_* in assets.json, 2048 px,
made tileable by `tools/art/seamless.py in out 576` (one axis at a time: a single 2D blend left a cross seam through the middle); one texture covers 12x12 tiles = MapView.TEX_SIZE), stitched
seams where terrains meet, rounded hand-cut corners where one piece wraps around another, the road a stitched tan felt strip. Rug and plastic-tile looks were tested and rejected. The user may want
felt for battlefields too.

## Main menu art
`menu_art` (art/assets.json, 1536x1024, generated with the sunblade / outrider / halberdier / rot_hydra /
marsh_wyrm sprites as references, `--no-anchor`): the knights charge the swamp monsters on the felt mat,
bedroom behind; the top third stays calm for the title. Picked #0, saved as assets/ui/menu_art.jpg (q90).

## UI icons
All UI icons are toy-plastic renders (`icon_toy_<name>` in art/assets.json: kind "icon" with "toy": true,
drawn in the prop style), processed to assets/icons/icon_toy_*.png; then `python3 tools/art/outline_icons.py`
adds a dark ink outline (readable at 16-24 px) and writes what the game loads: assets/icons/icon_<name>.png
(icon_res_<name>.png for resources). The older flat `icon_*` / `icon_res_*` entries in art/assets.json
(icon_style) are superseded. Prompt rules learned: front views and plain faces read best at 18 px (a
top-down book and an emblem shield did not); avoid purple/pink plastic, the magenta key eats it.
