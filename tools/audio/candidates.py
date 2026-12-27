#!/usr/bin/env python3
"""Alternatives for the sounds the user marked wrong, to audition in tools/sound_check.tscn.

    python3 tools/audio/candidates.py [/abs/packs_dir]   (default build/audio_packs)

Writes build/audio_packs/candidates.json: {id: [{"path": pack-relative, "gain_db": float}, ...]}.
gain_db evens out the raw files (peak to -1 dBFS, as prepare_sfx.py does) plus the id's volume in
data/audio.json, so candidates compare fairly. Picks are saved by the tool in tools/audio/review.json
("picks": [pack-relative paths]) and used by prepare_sfx.py.
"""
import json, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKS = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "audio_packs"

JINGLES = ["jingles/**/jingles_*.ogg"]
SOFT_UI = ["kenney_interfaceSounds/**/confirmation_*.ogg", "kenney_interfaceSounds/**/maximize_*.ogg",
           "kenney_interfaceSounds/**/pluck_*.ogg", "kenney_interfaceSounds/**/bong_001.ogg",
           "kenney_interfaceSounds/**/select_*.ogg"]
CLOTH = ["RPGsounds_Kenney/**/cloth*.ogg", "RPGsounds_Kenney/**/footstep0[0-4].ogg",
         "kenney_interfaceSounds/**/back_*.ogg", "kenney_interfaceSounds/**/minimize_*.ogg"]
WOOD = ["80-CC0-RPG-SFX_0/**/wood_*.ogg", "80-CC0-RPG-SFX_0/**/item_wood_*.ogg"]
THUDS = WOOD + ["80-CC0-RPG-SFX_0/**/stones_*.ogg", "80-CC0-RPG-SFX_0/**/item_stone_*.ogg",
                "80-CC0-RPG-SFX_0/**/metal_*.ogg", "RPGsounds_Kenney/**/chop.ogg", "RPGsounds_Kenney/**/dropLeather.ogg",
                "kenney_casino-audio/**/die-throw-*.ogg", "kenney_casino-audio/**/chips-collide-*.ogg"]
MAGIC = ["80-CC0-RPG-SFX_0/**/spell_0*.ogg", "80-CC0-RPG-SFX_0/**/item_gem_*.ogg", "80-CC0-RPG-SFX_0/**/item_misc_*.ogg"]

POOLS = {
    # Jingles: all 85 (HIT = short stingers, NES = chiptune, PIZZA = pizzicato, SAX, STEEL = steel drums)
    "victory": JINGLES, "defeat": JINGLES, "level_up": JINGLES, "new_week": JINGLES, "artifact": JINGLES,
    "encounter": ["jingles/**/jingles_HIT*.ogg", "80-CC0-RPG-SFX_0/**/creature_roar_*.ogg",
                  "80-CC0-RPG-SFX_0/**/creature_monster_*.ogg", "80-CC0-RPG-SFX_0/**/blade_*.ogg",
                  "RPGsounds_Kenney/**/drawKnife*.ogg", "80-CC0-RPG-SFX_0/**/metal_*.ogg"],
    "back_off": CLOTH, "retreat": CLOTH + ["jingles/**/jingles_HIT*.ogg"],
    "buff": MAGIC + SOFT_UI,
    "shrine": MAGIC + SOFT_UI + ["jingles/**/jingles_STEEL*.ogg"],
    "chest": ["80-CC0-RPG-SFX_0/**/lock_*.ogg", "80-CC0-RPG-SFX_0/**/item_misc_*.ogg", "80-CC0-RPG-SFX_0/**/item_coins_*.ogg",
              "RPGsounds_Kenney/**/metalLatch.ogg", "RPGsounds_Kenney/**/doorOpen_*.ogg", "RPGsounds_Kenney/**/handleCoins*.ogg",
              "kenney_casino-audio/**/cards-pack-open-*.ogg", "80-CC0-RPG-SFX_0/**/chain_*.ogg"],
    "death": ["80-CC0-RPG-SFX_0/**/creature_die_*.ogg", "80-CC0-RPG-SFX_0/**/creature_hurt_*.ogg",
              "80-CC0-RPG-SFX_0/**/creature_misc_*.ogg", "80-CC0-RPG-SFX_0/**/creature_slime_*.ogg"] + THUDS,
    "hit": ["80-CC0-RPG-SFX_0/**/creature_hurt_*.ogg", "RPGsounds_Kenney/**/knifeSlice*.ogg"] + THUDS,
    "flag_mine": WOOD + ["80-CC0-RPG-SFX_0/**/stones_*.ogg", "80-CC0-RPG-SFX_0/**/chain_*.ogg",
                         "RPGsounds_Kenney/**/cloth*.ogg", "kenney_casino-audio/**/chips-stack-*.ogg"],
    "pickup_wood": WOOD + ["RPGsounds_Kenney/**/bookPlace*.ogg", "kenney_casino-audio/**/card-place-*.ogg"],
    "shoot": ["RPGsounds_Kenney/**/knifeSlice*.ogg", "RPGsounds_Kenney/**/drawKnife*.ogg", "RPGsounds_Kenney/**/cloth*.ogg",
              "RPGsounds_Kenney/**/beltHandle*.ogg", "kenney_interfaceSounds/**/scratch_*.ogg",
              "kenney_interfaceSounds/**/scroll_*.ogg", "kenney_casino-audio/**/card-slide-*.ogg",
              "kenney_casino-audio/**/card-shove-*.ogg"],
    "new_day": SOFT_UI + ["RPGsounds_Kenney/**/bookClose.ogg", "RPGsounds_Kenney/**/bookPlace*.ogg",
                          "kenney_casino-audio/**/card-place-*.ogg", "jingles/**/jingles_STEEL*.ogg"],
    "units_joined": ["RPGsounds_Kenney/**/footstep*.ogg", "RPGsounds_Kenney/**/beltHandle*.ogg",
                     "RPGsounds_Kenney/**/clothBelt*.ogg", "kenney_casino-audio/**/chips-handle-*.ogg",
                     "kenney_casino-audio/**/chips-stack-*.ogg", "80-CC0-RPG-SFX_0/**/chain_*.ogg"] + SOFT_UI,
    "ui_error": ["kenney_interfaceSounds/**/error_*.ogg", "kenney_interfaceSounds/**/back_*.ogg",
                 "kenney_interfaceSounds/**/question_*.ogg", "kenney_interfaceSounds/**/bong_001.ogg",
                 "kenney_casino-audio/**/chips-collide-*.ogg", "RPGsounds_Kenney/**/bookClose.ogg"],
    "round": SOFT_UI + ["kenney_casino-audio/**/card-*.ogg", "kenney_casino-audio/**/dice-*.ogg",
                        "kenney_interfaceSounds/**/tick_*.ogg", "RPGsounds_Kenney/**/bookFlip*.ogg"],
    "music:hub": ["music/hub_*", "music/map_kings_feast.mp3", "music/map_minstrel_dance.mp3", "music/musicbox*.ogg"],
    "music:battle": ["music/battle_*"],
}


def peak_db(path: Path) -> float:
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostdin", "-i", str(path), "-af", "volumedetect", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    for line in err.splitlines():
        if "max_volume:" in line:
            return float(line.split("max_volume:")[1].split()[0])
    return 0.0


def main() -> None:
    data = json.loads((ROOT / "data" / "audio.json").read_text())
    out, peaks = {}, {}
    for sid, globs in POOLS.items():
        seen, items = set(), []
        if sid.startswith("music:"):
            vol = float(data["music"][sid[6:]]["volume_db"])
        else:
            vol = float(data["sfx"][sid]["volume_db"])
        for g in globs:
            for p in sorted(PACKS.glob(g)):
                rel = str(p.relative_to(PACKS))
                if rel in seen:
                    continue
                seen.add(rel)
                if sid.startswith("music:"):
                    items.append({"path": rel, "gain_db": vol})
                    continue
                if rel not in peaks:
                    peaks[rel] = peak_db(p)
                items.append({"path": rel, "gain_db": round(-1.0 - peaks[rel] + vol, 1)})
        out[sid] = items
        print(f"{sid}: {len(items)} candidates")
    (PACKS / "candidates.json").write_text(json.dumps(out, indent=1) + "\n")


if __name__ == "__main__":
    main()
