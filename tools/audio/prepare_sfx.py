"""Builds the game's sound effects from downloaded CC0 packs (sources listed in assets/audio/LICENSES.md).

    python3 tools/audio/prepare_sfx.py [/abs/dir/with/unzipped/packs]   (default build/audio_packs)

The user's picks from tools/sound_check.tscn (tools/audio/review.json, "picks": pack-relative paths)
replace the default sources below, for sound effects and for music ("music:<track>": the first pick
becomes assets/audio/music/<track>.ogg; then credit it in assets/audio/LICENSES.md from MUSIC_SOURCES).

Each game sound id (data/audio.json) gets one or more variants picked from the packs: trimmed of
leading / trailing silence, peak-normalised, mono 44.1 kHz OGG, in assets/audio/sfx/<id>_<n>.ogg.
At runtime `Audio` picks a variant at random and jitters the pitch, so repeats don't sound robotic.
Volumes (dB) and pitch jitter live in data/audio.json; this script rewrites the "sfx" part of it and
keeps whatever else is there (music). Retune by ear there, not here, unless changing sources.

Packs (folder name under the given dir -> what it is):
  kenney_casino-audio, RPGsounds_Kenney, kenney_interfaceSounds, jingles  (Kenney, CC0)
  80-CC0-RPG-SFX_0  (rubberduck, CC0)
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "audio" / "sfx"
DATA = ROOT / "data" / "audio.json"

# id: (volume dB, pitch jitter, [pack-relative globs])  — first match per glob, in order.
SOURCES = {
    # UI: cardboard and plastic on a table
    "ui_click":      (-8, 0.06, ["kenney_interfaceSounds/**/click_001.ogg", "kenney_interfaceSounds/**/click_002.ogg",
                                 "kenney_interfaceSounds/**/click_003.ogg"]),
    "ui_open":       (-6, 0.05, ["kenney_casino-audio/**/card-slide-1.ogg", "kenney_casino-audio/**/card-slide-4.ogg"]),
    "ui_close":      (-8, 0.05, ["kenney_casino-audio/**/card-place-2.ogg", "kenney_casino-audio/**/card-place-4.ogg"]),
    "ui_tab":        (-8, 0.05, ["kenney_casino-audio/**/card-slide-2.ogg", "kenney_casino-audio/**/card-slide-5.ogg"]),
    "ui_error":      (-10, 0.0, ["kenney_interfaceSounds/**/error_004.ogg"]),
    "buy":           (-5, 0.06, ["kenney_casino-audio/**/chips-stack-1.ogg", "kenney_casino-audio/**/chips-stack-3.ogg",
                                 "kenney_casino-audio/**/chips-stack-4.ogg"]),
    # Adventure map
    "hero_step":     (-14, 0.08, ["kenney_casino-audio/**/chip-lay-1.ogg", "kenney_casino-audio/**/chip-lay-2.ogg",
                                  "kenney_casino-audio/**/chip-lay-3.ogg"]),
    "pickup_gold":   (-5, 0.05, ["RPGsounds_Kenney/**/handleCoins2.ogg", "80-CC0-RPG-SFX_0/**/item_coins_01.ogg",
                                 "80-CC0-RPG-SFX_0/**/item_coins_03.ogg"]),
    "pickup_wood":   (-5, 0.05, ["80-CC0-RPG-SFX_0/**/item_wood_01.ogg", "80-CC0-RPG-SFX_0/**/item_wood_03.ogg"]),
    "pickup_ore":    (-5, 0.05, ["80-CC0-RPG-SFX_0/**/item_stone_02.ogg", "80-CC0-RPG-SFX_0/**/item_stone_03.ogg"]),
    "pickup_gem":    (-6, 0.05, ["80-CC0-RPG-SFX_0/**/item_gem_01.ogg", "80-CC0-RPG-SFX_0/**/item_gem_03.ogg"]),
    "flag_mine":     (-6, 0.03, ["RPGsounds_Kenney/**/metalLatch.ogg"]),
    "chest":         (-6, 0.04, ["RPGsounds_Kenney/**/creak3.ogg", "RPGsounds_Kenney/**/creak1.ogg"]),
    "shrine":        (-6, 0.03, ["80-CC0-RPG-SFX_0/**/spell_01.ogg"]),
    "learn_spell":   (-5, 0.04, ["RPGsounds_Kenney/**/bookFlip1.ogg", "RPGsounds_Kenney/**/bookFlip2.ogg"]),
    "encounter":     (-6, 0.04, ["RPGsounds_Kenney/**/drawKnife1.ogg", "RPGsounds_Kenney/**/drawKnife2.ogg"]),
    "back_off":      (-8, 0.05, ["RPGsounds_Kenney/**/cloth2.ogg", "RPGsounds_Kenney/**/cloth4.ogg"]),
    "new_day":       (-5, 0.04, ["kenney_casino-audio/**/dice-throw-1.ogg", "kenney_casino-audio/**/dice-throw-3.ogg"]),
    "units_joined":  (-6, 0.05, ["kenney_casino-audio/**/chips-collide-1.ogg", "kenney_casino-audio/**/chips-collide-3.ogg"]),
    # Jingles (pizzicato set): placeholders, pick by ear (build/music_candidates/jingles_pizzicato)
    "new_week":      (-4, 0.0, ["jingles/**/jingles_PIZZA04.ogg"]),
    "level_up":      (-4, 0.0, ["jingles/**/jingles_PIZZA01.ogg"]),
    "artifact":      (-4, 0.0, ["jingles/**/jingles_PIZZA08.ogg"]),
    "victory":       (-2, 0.0, ["jingles/**/jingles_PIZZA07.ogg"]),
    "defeat":        (-2, 0.0, ["jingles/**/jingles_PIZZA12.ogg"]),
    # Battle: toys clacking on a felt mat
    "unit_move":     (-12, 0.08, ["kenney_casino-audio/**/chip-lay-1.ogg", "kenney_casino-audio/**/chip-lay-3.ogg"]),
    "melee":         (-5, 0.07, ["80-CC0-RPG-SFX_0/**/blade_01.ogg", "80-CC0-RPG-SFX_0/**/blade_02.ogg",
                                 "80-CC0-RPG-SFX_0/**/blade_03.ogg", "RPGsounds_Kenney/**/chop.ogg"]),
    "shoot":         (-8, 0.06, ["kenney_casino-audio/**/card-shove-1.ogg", "kenney_casino-audio/**/card-shove-3.ogg"]),
    "hit":           (-7, 0.07, ["kenney_casino-audio/**/chips-collide-2.ogg", "kenney_casino-audio/**/chips-collide-4.ogg"]),
    "death":         (-5, 0.06, ["kenney_casino-audio/**/die-throw-1.ogg", "kenney_casino-audio/**/die-throw-2.ogg",
                                 "kenney_casino-audio/**/die-throw-4.ogg"]),
    "cast":          (-6, 0.04, ["80-CC0-RPG-SFX_0/**/spell_02.ogg"]),  # spell_01 "sounds like sneezing" (user)
    "cast_fire":     (-6, 0.04, ["80-CC0-RPG-SFX_0/**/spell_fire_07.ogg", "80-CC0-RPG-SFX_0/**/spell_fire_06.ogg"]),
    "buff":          (-9, 0.04, ["kenney_interfaceSounds/**/glass_001.ogg", "kenney_interfaceSounds/**/glass_004.ogg"]),
    "defend":        (-7, 0.04, ["RPGsounds_Kenney/**/metalClick.ogg"]),
    "wait":          (-10, 0.03, ["kenney_interfaceSounds/**/tick_004.ogg"]),
    "round":         (-9, 0.03, ["kenney_casino-audio/**/card-fan-1.ogg"]),
    "retreat":       (-7, 0.04, ["RPGsounds_Kenney/**/cloth1.ogg"]),
}

MAX_LEN = 2.0  # s; sound effects never run longer
JINGLE_MAX_LEN = 6.0  # jingles (victory, level up, ...) are allowed to finish
JINGLES = {"victory", "defeat", "level_up", "new_week", "artifact", "new_day", "encounter", "retreat"}
VOICES = ["human", "goblin", "beast", "brute", "slime", "fire", "stone"]  # data/units.json "voice"
REVIEW = ROOT / "tools" / "audio" / "review.json"
FIRST_ONLY = {"shoot"}  # source files that repeat the sound (4 arrows in one file): keep the first one
SHORTEN = {"pickup_wood": 0.6}  # s; long sources cut short (with a fade out)

# Music candidates (build/audio_packs/music) -> where they come from (all CC0), for LICENSES.md.
MUSIC_SOURCES = {
    "hub_bards_tale.mp3": "\"Medieval: The Bard's Tale\" by RandomMind, https://opengameart.org/content/medieval-the-bards-tale",
    "hub_old_tower_inn.mp3": "\"Medieval: The Old Tower Inn\" by RandomMind, https://opengameart.org/content/medieval-the-old-tower-inn",
    "map_kings_feast.mp3": "\"Medieval: King's Feast\" by RandomMind, https://opengameart.org/content/medieval-kings-feast",
    "map_minstrel_dance.mp3": "\"Medieval: Minstrel Dance\" by RandomMind, https://opengameart.org/content/medieval-minstrel-dance",
    "map_market_day_loop.mp3": "\"Medieval: Market Day\" by RandomMind, https://opengameart.org/content/medieval-market-day",
    "battle_hope.ogg": "\"Hope (Orchestral battle music)\" by MintoDog, https://opengameart.org/content/hopeorchestral-battle-music",
    "battle_fairy_battles.ogg": "\"Fairy Battles\", https://opengameart.org/content/fairy-battles",
    "battle_heartfelt_loop.ogg": "\"Heartfelt Battle\", https://opengameart.org/content/heartfelt-battle-loopable-fantasy-stringspianohorn",
    "battle_wizards_battlefield.ogg": "\"Wizard's Battlefield\" by MintoDog, https://opengameart.org/content/wizards-battlefield",
    "victory-theme.mp3": "\"Medieval: Victory Theme\" by RandomMind, https://opengameart.org/content/medieval-victory-theme",
    "defeat-theme.mp3": "\"Medieval: Defeat Theme\" by RandomMind, https://opengameart.org/content/medieval-defeat-theme",
    "rejoicing.mp3": "\"Medieval: Rejoicing\" by RandomMind, https://opengameart.org/content/medieval-rejoicing",
    "harvest-season.mp3": "\"Medieval: Harvest Season\" by RandomMind, https://opengameart.org/content/medieval-harvest-season",
    "exploration.mp3": "\"Medieval: Exploration\" by RandomMind, https://opengameart.org/content/medieval-exploration",
    "battle.mp3": "\"Medieval: Battle\" by RandomMind, https://opengameart.org/content/medieval-battle",
}


def ff(*args: str) -> str:
    return subprocess.run(["ffmpeg", "-hide_banner", "-nostdin", "-y", *args], capture_output=True, text=True,
                          check=True).stderr


def peak_db(path: Path) -> float:
    err = ff("-i", str(path), "-af", "volumedetect", "-f", "null", "-")
    for line in err.splitlines():
        if "max_volume:" in line:
            return float(line.split("max_volume:")[1].split()[0])
    return 0.0


def duration(path: Path) -> float:
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def first_gap(path: Path) -> float | None:
    """Start of the first quiet gap (>= 0.1 s under -40 dB) after the sound begins, or None."""
    err = ff("-i", str(path), "-af", "silencedetect=n=-40dB:d=0.1", "-f", "null", "-")
    for line in err.splitlines():
        if "silence_start:" in line:
            t = float(line.split("silence_start:")[1].split()[0])
            if t > 0.05:
                return t
    return None


def build(src: Path, dst: Path, max_len: float = MAX_LEN, first_only: bool = False) -> None:
    trim = ("silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.005,"
            "areverse,silenceremove=start_periods=1:start_threshold=-55dB:start_silence=0.02,areverse")
    tmp = dst.with_suffix(".tmp.wav")
    ff("-i", str(src), "-af", trim, "-ac", "1", "-ar", "44100", "-t", str(max_len), str(tmp))
    if first_only and (gap := first_gap(tmp)) is not None:
        cut = dst.with_suffix(".cut.wav")
        ff("-i", str(tmp), "-t", f"{gap + 0.05:.3f}", str(cut))
        cut.replace(tmp)
    gain = -1.0 - peak_db(tmp)  # peak at -1 dBFS; loudness per sound is set in data/audio.json
    length = duration(tmp)
    fade = 0.15 if length >= max_len - 0.01 and max_len < 1.0 else 0.05
    ff("-i", str(tmp), "-af", f"volume={gain}dB,afade=t=out:st={max(0.0, length - fade):.3f}:d={fade}",
       "-c:a", "libvorbis", "-q:a", "5", str(dst))
    tmp.unlink()


def main() -> None:
    packs = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "audio_packs"
    if not packs.is_dir():
        sys.exit(__doc__)
    review = json.loads(REVIEW.read_text()) if REVIEW.exists() else {}
    picks = {k: v["picks"] for k, v in review.items() if v.get("picks")}
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.ogg"):
        old.unlink()
    sfx = {}
    sources = dict(SOURCES)
    for v in VOICES:  # creature-specific hits / deaths exist only once picked (else plain hit / death)
        for base in ("hit", "death"):
            if f"{base}_{v}" in picks:
                sources[f"{base}_{v}"] = (SOURCES[base][0], SOURCES[base][1], [])
    for sid, (vol, jitter, globs) in sources.items():
        files = []
        if sid in picks:
            globs = picks[sid]  # exact pack-relative paths chosen by ear
        for g in globs:
            hits = sorted(packs.glob(g))
            if not hits:
                sys.exit(f"{sid}: nothing matches {g}")
            dst = OUT / f"{sid}_{len(files) + 1}.ogg"
            max_len = JINGLE_MAX_LEN if sid in JINGLES else SHORTEN.get(sid, MAX_LEN)
            build(hits[0], dst, max_len, sid in FIRST_ONLY)
            files.append(f"res://assets/audio/sfx/{dst.name}")
        sfx[sid] = {"files": files, "volume_db": vol, "pitch_jitter": jitter}
        print(f"{sid}: {len(files)}" + ("  (picked)" if sid in picks else ""))
    data = json.loads(DATA.read_text()) if DATA.exists() else {}
    data["sfx"] = sfx
    data.setdefault("music", {})
    converted = {}  # source -> res path: a track picked for two places (hub and map) is stored once
    for key, chosen in picks.items():
        if not key.startswith("music:"):
            continue
        track = key[len("music:"):]
        music_dir = ROOT / "assets" / "audio" / "music"
        for old in list(music_dir.glob(f"{track}.ogg")) + list(music_dir.glob(f"{track}_*.ogg")):
            if f"res://assets/audio/music/{old.name}" not in converted.values():
                old.unlink()
        files = []
        for i, rel in enumerate(chosen):  # several picks: one of them at random each time the track starts
            src = packs / rel
            if rel in converted:
                files.append(converted[rel])
                continue
            name = f"{track}.ogg" if len(chosen) == 1 else f"{track}_{len(files) + 1}.ogg"
            ff("-i", str(src), "-vn", "-ar", "44100", "-c:a", "libvorbis", "-q:a", "5", str(music_dir / name))
            files.append(f"res://assets/audio/music/{name}")
            converted[rel] = files[-1]
            print(f"music {track}: {src.name}  -> credit in LICENSES.md: {MUSIC_SOURCES.get(src.name, '(unknown source!)')}")
        entry = data["music"].get(track, {"volume_db": -10})
        entry.pop("file", None)
        entry.pop("files", None)
        if len(files) == 1:
            entry["file"] = files[0]
        else:
            entry["files"] = files
        data["music"][track] = entry
    DATA.write_text(json.dumps(data, indent=2) + "\n")


if __name__ == "__main__":
    main()
