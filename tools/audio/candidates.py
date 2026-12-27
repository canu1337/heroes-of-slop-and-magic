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

JINGLES = ["jingles_extra/*.ogg", "jingles/**/jingles_*.ogg"]
SOFT_UI = ["kenney_interfaceSounds/**/confirmation_*.ogg", "kenney_interfaceSounds/**/maximize_*.ogg",
           "kenney_interfaceSounds/**/pluck_*.ogg", "kenney_interfaceSounds/**/bong_001.ogg",
           "kenney_interfaceSounds/**/select_*.ogg"]
CLOTH = ["RPGsounds_Kenney/**/cloth*.ogg", "RPGsounds_Kenney/**/footstep0[0-4].ogg",
         "kenney_interfaceSounds/**/back_*.ogg", "kenney_interfaceSounds/**/minimize_*.ogg"]
WOOD = ["80-CC0-RPG-SFX_0/**/wood_*.ogg", "80-CC0-RPG-SFX_0/**/item_wood_*.ogg"]
THUDS = WOOD + ["80-CC0-RPG-SFX_0/**/stones_*.ogg", "80-CC0-RPG-SFX_0/**/item_stone_*.ogg",
                "80-CC0-RPG-SFX_0/**/metal_*.ogg", "RPGsounds_Kenney/**/chop.ogg", "RPGsounds_Kenney/**/dropLeather.ogg",
                "kenney_casino-audio/**/die-throw-*.ogg", "kenney_casino-audio/**/chips-collide-*.ogg"]
MAGIC = ["magic/*.ogg", "80-CC0-RPG-SFX_0/**/spell_0*.ogg", "80-CC0-RPG-SFX_0/**/item_gem_*.ogg",
         "80-CC0-RPG-SFX_0/**/item_misc_*.ogg"]
DIE = ["creatures1/die_*.ogg", "creatures1/death_*.ogg", "creatures2/die_*.ogg", "80-CC0-RPG-SFX_0/**/creature_die_*.ogg"]
VOICE_POOLS = {  # creature families (data/units.json "voice")
    "human": ["creatures2/human_*.ogg", "creatures1/grunt_*.ogg", "creatures2/grunt_*.ogg", "creatures1/hurt_*.ogg",
              "creatures1/scream_*.ogg", "creatures1/cough_*.ogg", "creatures1/ooh*.ogg"],
    "goblin": ["creatures1/cute_*.ogg", "creatures1/weird_*.ogg", "creatures2/weird_*.ogg", "creatures1/hurt_*.ogg",
               "creatures1/alien_*.ogg", "creatures2/alien_*.ogg", "creatures1/bug_*.ogg"],
    "beast": ["creatures1/barking_*.ogg", "creatures1/howl_*.ogg", "creatures1/roar_*.ogg", "creatures2/roar_*.ogg",
              "creatures2/attack_*.ogg", "creatures1/monster_*.ogg", "80-CC0-RPG-SFX_0/**/creature_roar_*.ogg"],
    "brute": ["creatures1/troll_*.ogg", "creatures1/grunt_*.ogg", "creatures2/grunt_*.ogg", "creatures1/monster_*.ogg",
              "creatures2/monster_*.ogg", "creatures2/stomp_*.ogg", "80-CC0-RPG-SFX_0/**/creature_monster_*.ogg"],
    "slime": ["creatures2/slime_*.ogg", "80-CC0-RPG-SFX_0/**/creature_slime_*.ogg", "creatures1/spit_*.ogg",
              "creatures1/burble_*.ogg", "creatures1/burp_*.ogg", "creatures1/eat_*.ogg"],
    "fire": ["80-CC0-RPG-SFX_0/**/spell_fire_*.ogg", "magic/*.ogg", "creatures1/breath_*.ogg", "creatures2/breath_*.ogg"],
    "stone": ["80-CC0-RPG-SFX_0/**/stones_*.ogg", "80-CC0-RPG-SFX_0/**/item_stone_*.ogg", "metal_wood/wood_breaking_*.ogg",
              "metal_wood/wood_cracking_*.ogg", "metal_wood/wood_falling_*.ogg", "metal_wood/wood_hit_*.ogg",
              "metal_wood/metal_falling_*.ogg"],
}

POOLS = {
    # Jingles: all 85 (HIT = short stingers, NES = chiptune, PIZZA = pizzicato, SAX, STEEL = steel drums)
    # Jingles share one list in the tool (an assign button per jingle sound).
    "victory": JINGLES, "defeat": JINGLES, "level_up": JINGLES, "new_week": JINGLES, "artifact": JINGLES,
    "encounter": JINGLES, "retreat": JINGLES,
    "back_off": CLOTH,
    "buff": MAGIC + SOFT_UI,
    "shrine": ["jingles_extra/bell_*.ogg", "jingles_extra/shrine_*.ogg"] + MAGIC + SOFT_UI + ["jingles/**/jingles_STEEL*.ogg"],
    "chest": ["80-CC0-RPG-SFX_0/**/lock_*.ogg", "80-CC0-RPG-SFX_0/**/item_misc_*.ogg", "80-CC0-RPG-SFX_0/**/item_coins_*.ogg",
              "RPGsounds_Kenney/**/metalLatch.ogg", "RPGsounds_Kenney/**/doorOpen_*.ogg", "RPGsounds_Kenney/**/handleCoins*.ogg",
              "kenney_casino-audio/**/cards-pack-open-*.ogg", "80-CC0-RPG-SFX_0/**/chain_*.ogg"],
    "death": ["80-CC0-RPG-SFX_0/**/creature_die_*.ogg", "80-CC0-RPG-SFX_0/**/creature_hurt_*.ogg",
              "80-CC0-RPG-SFX_0/**/creature_misc_*.ogg", "80-CC0-RPG-SFX_0/**/creature_slime_*.ogg"] + THUDS,
    "hit": ["80-CC0-RPG-SFX_0/**/creature_hurt_*.ogg", "RPGsounds_Kenney/**/knifeSlice*.ogg"] + THUDS,
    "flag_mine": ["metal_wood/hammer_*.ogg", "metal_wood/metal_hit_*.ogg", "metal_wood/tools_*.ogg",
                  "metal_wood/metal_*.ogg", "metal_wood/wood_hammer_*.ogg"] + WOOD + ["80-CC0-RPG-SFX_0/**/stones_*.ogg", "80-CC0-RPG-SFX_0/**/chain_*.ogg",
                         "RPGsounds_Kenney/**/cloth*.ogg", "kenney_casino-audio/**/chips-stack-*.ogg"],
    "pickup_wood": ["metal_wood/saw*.ogg", "metal_wood/wood_*.ogg", "metal_wood/tools_*.ogg"] + WOOD + ["RPGsounds_Kenney/**/bookPlace*.ogg", "kenney_casino-audio/**/card-place-*.ogg"],
    "shoot": ["weapons/*Shoot*.ogg", "weapons/*Passby*.ogg", "weapons/*Pass.ogg", "weapons/*Approach*.ogg",
              "weapons/Arrow*.ogg", "weapons/*Swing*.ogg", "RPGsounds_Kenney/**/knifeSlice*.ogg", "RPGsounds_Kenney/**/drawKnife*.ogg", "RPGsounds_Kenney/**/cloth*.ogg",
              "RPGsounds_Kenney/**/beltHandle*.ogg", "kenney_interfaceSounds/**/scratch_*.ogg",
              "kenney_interfaceSounds/**/scroll_*.ogg", "kenney_casino-audio/**/card-slide-*.ogg",
              "kenney_casino-audio/**/card-shove-*.ogg"],
    "new_day": JINGLES + SOFT_UI + ["RPGsounds_Kenney/**/bookClose.ogg", "RPGsounds_Kenney/**/bookPlace*.ogg",
                          "kenney_casino-audio/**/card-place-*.ogg", "jingles/**/jingles_STEEL*.ogg"],
    "units_joined": ["creatures2/human_*.ogg", "jingles_extra/Win*.ogg", "RPGsounds_Kenney/**/footstep*.ogg", "RPGsounds_Kenney/**/beltHandle*.ogg",
                     "RPGsounds_Kenney/**/clothBelt*.ogg", "kenney_casino-audio/**/chips-handle-*.ogg",
                     "kenney_casino-audio/**/chips-stack-*.ogg", "80-CC0-RPG-SFX_0/**/chain_*.ogg"] + SOFT_UI,
    "ui_error": ["kenney_interfaceSounds/**/error_*.ogg", "kenney_interfaceSounds/**/back_*.ogg",
                 "kenney_interfaceSounds/**/question_*.ogg", "kenney_interfaceSounds/**/bong_001.ogg",
                 "kenney_casino-audio/**/chips-collide-*.ogg", "RPGsounds_Kenney/**/bookClose.ogg"],
    "round": SOFT_UI + ["kenney_casino-audio/**/card-*.ogg", "kenney_casino-audio/**/dice-*.ogg",
                        "kenney_interfaceSounds/**/tick_*.ogg", "RPGsounds_Kenney/**/bookFlip*.ogg"],
    "music:hub": ["music/hub_*", "music/map_kings_feast.mp3", "music/map_minstrel_dance.mp3", "music/rejoicing.mp3",
                  "music/harvest-season.mp3", "music/exploration.mp3", "music/musicbox*.ogg"],
    "music:map": ["music/map_*", "music/harvest-season.mp3", "music/exploration.mp3", "music/rejoicing.mp3",
                  "music/hub_*"],
    "music:battle": ["music/battle*"],
}
for _v, _pool in VOICE_POOLS.items():
    POOLS[f"hit_{_v}"] = _pool
    POOLS[f"death_{_v}"] = DIE + _pool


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
            base = sid.split("_")[0] if sid.startswith(("hit_", "death_")) else sid
            vol = float(data["sfx"][base]["volume_db"])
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
