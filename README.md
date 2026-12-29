# Heroes of Slop and Magic

A small roguelite take on classic hex-based fantasy strategy, played with toys on a felt mat on a
bedroom floor. Each run is one generated map: explore with your hero, build up your town, recruit an
army, and defeat the Warlord before the time runs out (3 weeks). Between runs, Renown buys
permanent upgrades and unlocks at the War Council.

![The adventure map](docs/screenshots/map.jpg)
![A battle](docs/screenshots/battle.jpg)

- **Adventure map:** generated biomes and layouts, mines, dwellings, shrines, guarded treasure, fog of war.
- **Hex battles:** initiative, retaliation, shooters, flyers, obstacles, hero spells, and a final battle against the Warlord in person.
- **Two factions** with their own mechanics: the Bastion (shield wall, mine garrisons) and the Mire (rot, the bog feeds on the slain).
- **Variety:** rule-changing artifacts (Vampire Fang, Twin Quiver, Dragon Egg...), elite and mixed guards, special monsters, skills with ranks, unit upgrades.
- Mouse, keyboard or gamepad (Steam Deck friendly, 1280×800). An in-game Guide (F1) explains every rule.

## Play

Built with Godot 4.8. Releases are made by `tools/release.sh`: a Linux build
(`heroes-of-slop-<version>-linux.tar.gz`, run `./heroes-of-slop.x86_64`) and a web build.
To run from source, install Godot 4.8 and run `godot --path .` in this folder.

## Development

- `./run_tests.sh [filter]` runs the test suite headless.
- `./sim.sh <army> vs <army>` runs AI-vs-AI battles; `tools/bot.sh N` plays whole runs with a bot.
- Design: `docs/DESIGN.md`. Art pipeline: `docs/ART.md`. Notes for working on the code: `CLAUDE.md`.

This game was written entirely by Claude (Anthropic's AI), directed by its human player; the whole
conversation is in `docs/CONVERSATION.md`. The figures and textures were made with an image model
(Meta Muse Image 2), from prompts in `art/assets.json`.

## Licence

Public domain: the code, data, images and documents are released under the
[Unlicense](LICENSE). Exceptions, which keep their own licences:

- `assets/audio/`: sound effects and music by their authors, all CC0; sources and credits in
  [assets/audio/LICENSES.md](assets/audio/LICENSES.md).
- `assets/fonts/`: Fredoka ([SIL Open Font License](assets/fonts/Fredoka-OFL.txt)) and DejaVu Sans
  ([its licence](assets/fonts/DejaVuSans-LICENSE.txt)).
