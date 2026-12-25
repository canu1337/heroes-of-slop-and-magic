# Art

Style (picked by the user, 2026-12-25): **painted plastic toy miniatures, no base** — glossy factory paint,
chunky proportions, three-quarter view facing right. Team colour is shown in game by a coloured disc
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
